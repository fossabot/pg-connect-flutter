import 'dart:async';
import 'dart:math';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import '../../core/api/api_client.dart';
import '../../core/api/data_providers.dart';
import '../../shared/widgets/design_widgets.dart';

String newRegistrationId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

final razorpayLauncherProvider = Provider<Future<void> Function(Json)>((ref) => (options) async {
  final gateway = Razorpay();
  final result = Completer<void>();
  gateway.on(Razorpay.EVENT_PAYMENT_SUCCESS, (PaymentSuccessResponse response) {
    if (!result.isCompleted) result.complete();
  });
  gateway.on(Razorpay.EVENT_PAYMENT_ERROR, (PaymentFailureResponse response) {
    if (!result.isCompleted) result.completeError(StateError(response.message ?? 'Checkout did not complete.'));
  });
  try {
    gateway.open(options);
    await result.future.timeout(const Duration(minutes: 3));
  } finally {
    gateway.clear();
  }
});

class RazorpayCheckoutScreen extends ConsumerStatefulWidget {
  const RazorpayCheckoutScreen({super.key, this.checkoutId, this.booking, this.invoiceId})
      : assert(checkoutId != null || booking != null || invoiceId != null);
  final String? checkoutId, invoiceId;
  final Json? booking;
  @override
  ConsumerState<RazorpayCheckoutScreen> createState() => _RazorpayCheckoutScreenState();
}

class _RazorpayCheckoutScreenState extends ConsumerState<RazorpayCheckoutScreen> with WidgetsBindingObserver {
  final storage = const FlutterSecureStorage();
  Json? checkout;
  bool busy = false, opening = false;
  String? error;
  String get storageKey => widget.invoiceId != null ? 'razorpay_invoice_${widget.invoiceId}' :
    'razorpay_booking_${widget.booking?['bedId']}_${widget.booking?['withFood']}_${widget.booking?['moveInDate']}_${widget.booking?['pricingVersion']}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && checkout != null) check();
  }
  Future<void> update(Json? value) async {
    if (value == null || value['id'] is! String || value['status'] is! String) {
      throw const FormatException('Missing checkout response.');
    }
    if (widget.checkoutId == null && ['PAID', 'CANCELLED'].contains(value['status'])) {
      await storage.delete(key: storageKey);
    }
    ref.invalidate(bookingsProvider);
    ref.invalidate(invoicesProvider);
    if (mounted) setState(() => checkout = value);
  }
  Future<void> load() async {
    if (busy) return;
    setState(() { busy = true; error = null; });
    try {
      final dio = ref.read(apiClientProvider).dio;
      if (widget.checkoutId != null) {
        await update((await dio.get<Json>('/customer/checkouts/${widget.checkoutId}')).data);
      } else {
        var key = await storage.read(key: storageKey);
        if (key == null) {
          key = newRegistrationId();
          await storage.write(key: storageKey, value: key);
        }
        await update((await dio.post<Json>(widget.invoiceId != null
          ? '/customer/rent-checkouts' : '/customer/booking-checkouts',
          data: {...?widget.booking, if (widget.invoiceId != null) 'invoiceId': widget.invoiceId, 'idempotencyKey': key})).data);
      }
    } catch (e) {
      if (mounted) setState(() => error = apiError(e));
    } finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> check() async {
    if (busy || checkout == null) return;
    setState(() { busy = true; error = null; });
    try {
      await update((await ref.read(apiClientProvider).dio.post<Json>('/customer/checkouts/${checkout!['id']}/reconcile')).data);
    } catch (e) {
      if (mounted) setState(() => error = apiError(e));
    } finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> pay() async {
    if (opening || busy || checkout == null) return;
    final current = checkout!;
    if (current['bookingId'] != null) {
      final expires = current['expiresAt'] is String ? DateTime.tryParse(current['expiresAt'] as String) : null;
      if (expires == null) {
        setState(() => error = 'Invalid checkout expiry. Check payment status before retrying.');
        return;
      }
      if (!expires.isAfter(DateTime.now())) {
        await check();
        if (mounted && error == null) setState(() => error = 'Checkout hold expired. No new payment was started.');
        return;
      }
    }
    final key = current['keyId'];
    final order = current['gatewayOrderId'];
    if (current['testMode'] != true || current['testCheckoutEnabled'] != true ||
        key is! String || !key.startsWith('rzp_test_') || order is! String) {
      setState(() => error = 'Razorpay test payments are not configured. Live payments are disabled.');
      return;
    }
    setState(() { opening = true; error = null; });
    var failed = false;
    try {
      await ref.read(razorpayLauncherProvider)({
        'key': key, 'order_id': order, 'amount': ((current['amount'] as num) * 100).round(),
        'currency': 'INR', 'name': 'PG Connect (TEST)',
        'description': current['bookingId'] == null ? 'Rent payment' : 'Booking advance',
      });
    } catch (e) {
      failed = true;
    } finally {
      if (mounted) {
        setState(() => opening = false);
        await check();
        if (mounted && failed && checkout?['status'] != 'PAID' && error == null) {
          setState(() => error = 'Checkout did not complete. Check payment status before retrying.');
        }
      }
    }
  }
  Future<void> cancel() async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Cancel checkout or booking?'),
      content: const Text('The bed is released immediately. Any captured booking advance is refunded in full before owner-recorded check-in. Refund processing is not instant.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep booking')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Cancel and release')),
      ]));
    if (confirmed != true || !mounted) return;
    setState(() { busy = true; error = null; });
    try {
      await update((await ref.read(apiClientProvider).dio.post<Json>('/customer/checkouts/${checkout!['id']}/cancel')).data);
    } catch (e) {
      if (mounted) setState(() => error = apiError(e));
    } finally {
      ref.invalidate(bookingsProvider);
      if (mounted) setState(() => busy = false);
    }
  }
  @override
  Widget build(BuildContext context) {
    final current = checkout;
    final expired = current?['expiresAt'] is String &&
        (DateTime.tryParse(current!['expiresAt'] as String)?.isBefore(DateTime.now()) ?? false);
    final canPay = current?['status'] == 'OPEN' && !expired;
    final confirmed = current?['status'] == 'PAID' &&
        (current?['bookingId'] == null || current?['bookingStatus'] == 'APPROVED');
    return Scaffold(appBar: AppBar(title: const Text('Test payment')), body: ListView(
      padding: const EdgeInsets.all(20), children: [
        const EditorialHeading('Secure your stay', fontSize: 28),
        const SizedBox(height: 16),
        const Text('RAZORPAY TEST MODE ONLY. No live payment or bank transfer.'),
        const SizedBox(height: 16),
        if (busy) const LinearProgressIndicator(),
        if (error != null) Text(error!, style: const TextStyle(color: Colors.red)),
        if (current == null)
          OutlinedButton(onPressed: busy ? null : load, child: const Text('Retry checkout'))
        else ...[
          Text('Amount: INR ${(current['amount'] as num).toStringAsFixed(2)}',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
          const SizedBox(height: 12),
          Text(confirmed ? 'Payment verified by server. ${current['bookingId'] == null ? 'Invoice paid.' : 'Bed confirmed; no owner approval needed.'}' :
            expired || current['status'] == 'CANCELLED' ? 'Checkout ended. This bed is not reserved.' :
            current['status'] == 'PAID' ? 'Payment captured, but the bed is not confirmed. See refund status below.' :
            'Payment not yet verified. Do not assume the bed is booked.'),
          if (current['expiresAt'] != null) Text('Hold ends: ${current['expiresAt']}'),
          const SizedBox(height: 12),
          if (canPay) FilledButton(onPressed: busy || opening ? null : pay,
            child: Text(opening ? 'Checkout open...' : 'Pay in Razorpay test mode')),
          OutlinedButton(onPressed: busy ? null : check, child: const Text('Check payment / refund status')),
          if (current['status'] != 'CANCELLED' && (!confirmed || current['bookingId'] != null))
            TextButton(onPressed: busy || opening ? null : cancel, child: const Text('Cancel checkout / booking')),
          for (final refund in (current['refunds'] as List<dynamic>? ?? []))
            Padding(padding: const EdgeInsets.only(top: 12), child:
              Text('Refund: INR ${refund['amount']} - ${refund['status']}\n${refund['reason']}')),
        ],
      ]));
  }
}
