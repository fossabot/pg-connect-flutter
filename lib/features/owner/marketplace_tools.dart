import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/api_client.dart';
import '../../core/api/data_providers.dart';
import '../../shared/widgets/async_view.dart';
import '../../shared/widgets/design_widgets.dart';
import '../../shared/widgets/pricing_summary.dart';
import '../payments/razorpay_checkout_screen.dart' show newRegistrationId;
import 'owner_inventory_screen.dart' show requiredText, validNonNegativeAmount, validAmount;

class BookingEnquiriesScreen extends ConsumerWidget {
  const BookingEnquiriesScreen({super.key, this.owner = false});
  final bool owner;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(appBar: AppBar(title: const Text('Future move-in enquiries')),
    body: AsyncView<List<Json>>(value: ref.watch(bookingEnquiriesProvider(owner)),
      retry: () => ref.invalidate(bookingEnquiriesProvider(owner)), builder: (items) =>
        ListView(padding: const EdgeInsets.all(20), children: [
          const Text('Enquiries only: no payment or bed reservation. The owner can contact the customer about future availability.'),
          if (items.isEmpty) const Padding(padding: EdgeInsets.only(top: 20), child: Text('No enquiries yet.')),
          for (final item in items) Card(child: ListTile(
            title: Text('${item['propertyName']} - ${item['roomName']}'),
            subtitle: Text('${item['moveInDate']} - ${item['withFood'] == true ? 'With food' : 'Without food'}'
              '${owner ? '\n${item['tenantName']} - ${item['tenantPhone']}' : ''}'))),
        ])));
}

class OwnerSettlementScreen extends ConsumerWidget {
  const OwnerSettlementScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(appBar: AppBar(title: const Text('Weekly settlements')),
    body: AsyncView<Json>(value: ref.watch(settlementStatementProvider),
      retry: () => ref.invalidate(settlementStatementProvider), builder: (item) =>
        RefreshIndicator(onRefresh: () async {
          ref.invalidate(settlementStatementProvider);
          await ref.read(settlementStatementProvider.future);
        }, child: ListView(padding: const EdgeInsets.all(20), physics: const AlwaysScrollableScrollPhysics(), children: [
          const EditorialHeading('Owner statement', fontSize: 28),
          const SizedBox(height: 12),
          const Text('TEST LEDGER ONLY. Weekly simulations run Monday at 09:00 India time. No bank transfers are made.'),
          const SizedBox(height: 16),
          DesignPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Total balance: INR ${item['balance']}'),
            Text('Available after check-in: INR ${item['availableBalance']}'),
            Text('Refund reserve held: INR ${item['reserve']} (target INR 1,000 per owner)'),
            Text('Next payout eligible: INR ${item['payoutEligible']}'),
            Text('Owner debt to platform: INR ${item['ownerDebt']}'),
          ])),
          const SizedBox(height: 12),
          const Text('5% commission on paid rent only. No commission on advance or deposit. Owner-recorded cash is not platform money. Advance remains held until owner-recorded check-in. Refunds reduce your balance; shortfalls become owner debt and reduce later settlements.'),
          const SizedBox(height: 20),
          const Text('Weekly test statements', style: TextStyle(fontWeight: FontWeight.w800)),
          for (final batch in item['settlements'] as List<dynamic>)
            ListTile(title: Text('${batch['weekStart']} - INR ${batch['amount']}'),
              subtitle: Text('${batch['status']} - no bank transfer')),
          const Divider(),
          const Text('Recent ledger entries', style: TextStyle(fontWeight: FontWeight.w800)),
          for (final entry in item['entries'] as List<dynamic>)
            ListTile(title: Text('${entry['kind']} - INR ${entry['amount']}'),
              subtitle: Text('${entry['createdAt']}\n${entry['eligibleAt'] == null ? 'Held until check-in' : 'Eligible'}')),
        ]))));
}

class WalkInBookingScreen extends ConsumerStatefulWidget {
  const WalkInBookingScreen({super.key, required this.propertyId, required this.room, required this.bed});
  final String propertyId;
  final Json room, bed;
  @override
  ConsumerState<WalkInBookingScreen> createState() => _WalkInBookingScreenState();
}
class _WalkInBookingScreenState extends ConsumerState<WalkInBookingScreen> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController(), phone = TextEditingController(), reference = TextEditingController();
  late final paid = TextEditingController(text: '${widget.room['advanceAmount'] ?? 0}');
  final registrationId = newRegistrationId();
  DateTime date = DateUtils.dateOnly(DateTime.now());
  bool food = false, busy = false;
  String method = 'CASH';
  String? error;
  @override
  void dispose() { name.dispose(); phone.dispose(); reference.dispose(); paid.dispose(); super.dispose(); }
  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() { busy = true; error = null; });
    try {
      await ref.read(apiClientProvider).dio.post<Json>('/owner/walk-in-bookings', data: {
        'registrationId': registrationId, 'bedId': widget.bed['bedId'], 'withFood': food,
        'pricingVersion': widget.room['pricingVersion'], 'moveInDate': date.toIso8601String().split('T').first,
        'residentName': name.text.trim(), 'residentPhone': phone.text.trim(),
        'paymentMethod': method, 'amountPaid': paid.text.trim(), 'paymentReference': reference.text.trim(),
      });
      ref.invalidate(ownerBookingsProvider); ref.invalidate(dashboardProvider);
      ref.invalidate(inventoryProvider(widget.propertyId));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      ref.invalidate(ownerBookingsProvider);
      if (mounted) setState(() => error = '${apiError(e)} Check owner bookings before retrying.');
    } finally { if (mounted) setState(() => busy = false); }
  }
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Register walk-in')),
    body: Form(key: form, child: ListView(padding: const EdgeInsets.all(20), children: [
      Text('${widget.room['name']} - ${widget.bed['bedLabel']}', style: const TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 12),
      const Text('Internet required. This uses the same inventory as online bookings. Payment is recorded by the owner, not verified by a gateway. No customer account is linked using this phone number.'),
      const SizedBox(height: 16),
      TextFormField(controller: name, decoration: const InputDecoration(labelText: 'Resident name'),
        validator: (v) => requiredText(v, 150)),
      TextFormField(controller: phone, decoration: const InputDecoration(labelText: 'Resident mobile number'),
        keyboardType: TextInputType.phone, validator: (v) =>
          RegExp(r'^\+?[0-9]{10,15}$').hasMatch(v?.trim() ?? '') ? null : 'Enter 10 to 15 digits, optionally starting with +.'),
      OutlinedButton(onPressed: busy ? null : () async {
        final today = DateUtils.dateOnly(DateTime.now());
        final selected = await showDatePicker(context: context, initialDate: date,
          firstDate: today, lastDate: today.add(const Duration(days: 7)));
        if (selected != null && mounted) setState(() => date = selected);
      }, child: Text('Move-in: ${date.toIso8601String().split('T').first}')),
      if (widget.room['monthlyRentWithFood'] != null)
        SwitchListTile(title: const Text('With food'), value: food, onChanged: busy ? null : (v) => setState(() => food = v)),
      PricingSummary(pricing: widget.room, roomPricing: true, withFood: food),
      DropdownButtonFormField<String>(initialValue: method, decoration: const InputDecoration(labelText: 'Advance payment method'),
        items: ['CASH', 'UPI', 'BANK'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
        onChanged: busy ? null : (v) { if (v != null) setState(() => method = v); }),
      TextFormField(controller: paid, keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'Advance received (INR)'), validator: validNonNegativeAmount),
      TextFormField(controller: reference, decoration: const InputDecoration(labelText: 'Receipt / UPI / bank reference'),
        validator: (v) => method != 'CASH' && (num.tryParse(paid.text) ?? 0) > 0 ? requiredText(v, 150) :
          (v?.length ?? 0) > 150 ? 'Maximum 150 characters.' : null),
      const SizedBox(height: 16),
      if (error != null) Text(error!, style: const TextStyle(color: Colors.red)),
      FilledButton(onPressed: busy ? null : save, child: Text(busy ? 'Registering...' : 'Register walk-in and allocate bed')),
    ])));
}

class OwnerRefundScreen extends ConsumerStatefulWidget {
  const OwnerRefundScreen({super.key, required this.checkoutId});
  final String checkoutId;
  @override
  ConsumerState<OwnerRefundScreen> createState() => _OwnerRefundScreenState();
}
class _OwnerRefundScreenState extends ConsumerState<OwnerRefundScreen> {
  final form = GlobalKey<FormState>();
  final amount = TextEditingController(), reason = TextEditingController();
  late Future<Json> details = load();
  bool busy = false;
  String? error;
  Future<Json> load() async {
    final result = await ref.read(apiClientProvider).dio.get<Json>('/owner/checkouts/${widget.checkoutId}');
    if (result.data == null) throw const FormatException('Missing payment details.');
    return result.data!;
  }
  @override
  void dispose() { amount.dispose(); reason.dispose(); super.dispose(); }
  Future<void> refund() async {
    if (!form.currentState!.validate()) return;
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Request test refund?'),
      content: Text('Return INR ${amount.text} to the customer? This reduces your settlement balance. Shortfalls become owner debt. This does not release the bed; complete the booking separately when the resident leaves.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep payment')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Request refund')),
      ]));
    if (confirmed != true || !mounted) return;
    setState(() { busy = true; error = null; });
    try {
      await ref.read(apiClientProvider).dio.post<void>('/owner/checkouts/${widget.checkoutId}/refund',
        data: {'amount': amount.text.trim(), 'reason': reason.text.trim()});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Refund requested. Check its processing status below.')));
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = apiError(e));
      }
    } finally {
      ref.invalidate(settlementStatementProvider);
      if (mounted) setState(() { busy = false; details = load(); });
    }
  }
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Payment and refund')),
    body: FutureBuilder<Json>(future: details, builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) {
        return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(apiError(snapshot.error!)), TextButton(onPressed: () => setState(() { details = load(); }), child: const Text('Retry')),
        ]));
      }
      final item = snapshot.requireData;
      return Form(key: form, child: ListView(padding: const EdgeInsets.all(20), children: [
        const Text('TEST MODE. Refunds are not instant. No live bank transfers.'),
        Text('Captured amount: INR ${item['amount']} - ${item['status']}'),
        for (final refund in item['refunds'] as List<dynamic>)
          ListTile(title: Text('Refund INR ${refund['amount']} - ${refund['status']}'), subtitle: Text('${refund['reason']}')),
        TextFormField(controller: amount, decoration: const InputDecoration(labelText: 'Amount to refund (INR)'),
          keyboardType: const TextInputType.numberWithOptions(decimal: true), validator: validAmount),
        TextFormField(controller: reason, decoration: const InputDecoration(labelText: 'Reason / agreed refund terms'),
          maxLines: 3, validator: (v) => requiredText(v, 1000)),
        if (error != null) Text(error!, style: const TextStyle(color: Colors.red)),
        FilledButton(onPressed: busy || item['status'] != 'PAID' ? null : refund, child: const Text('Request test refund')),
        OutlinedButton(onPressed: busy ? null : () => setState(() { details = load(); }), child: const Text('Refresh status')),
      ]));
    }));
}
