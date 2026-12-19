import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/api_client.dart';
import '../../core/api/data_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/design_widgets.dart';
import '../../shared/widgets/pricing_summary.dart';
import 'owner_invoices.dart';
import 'marketplace_tools.dart';

class OwnerBookingCard extends ConsumerStatefulWidget {
  const OwnerBookingCard({super.key, required this.item});
  final Json item;

  @override
  ConsumerState<OwnerBookingCard> createState() => _OwnerBookingCardState();
}

class _OwnerBookingCardState extends ConsumerState<OwnerBookingCard> {
  bool busy = false;

  Future<void> change(String action) async {
    setState(() => busy = true);
    try {
      await ref.read(apiClientProvider).dio.post<void>('/owner/bookings/${widget.item['id']}/$action');
      ref.invalidate(ownerBookingsProvider);
      ref.invalidate(dashboardProvider);
      ref.invalidate(settlementStatementProvider);
    } catch (e) {
      if (mounted) {
        final conflict = e is DioException && e.response?.statusCode == 409 &&
          e.response?.data is Map && e.response?.data['code'] == 'ACTIVE_BOOKING_EXISTS';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(conflict
          ? 'This customer has another active request or booking at this property. Resolve the duplicate before approving.'
          : apiError(e))));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> complete() async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Complete booking?'),
      content: const Text('This frees the bed for new bookings. Existing invoices will not change.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Complete booking')),
      ],
    ));
    if (confirmed == true && mounted) await change('complete');
  }
  Future<void> checkIn() async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Resident has moved in?'),
      content: const Text('Only mark check-in after the resident actually joins. This makes collected advance eligible for weekly settlements.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Not yet')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirm check-in')),
      ]));
    if (confirmed == true && mounted) await change('check-in');
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return DesignPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(item['tenantName'] as String,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
        StatusBadge(item['status'] as String),
      ]),
      const SizedBox(height: 8),
      Text('${item['propertyName']} · ${item['roomName']} · ${item['bedLabel']}',
        style: const TextStyle(color: AppTheme.muted)),
      const SizedBox(height: 12),
      PricingSummary(pricing: item),
      if (item['moveInDate'] != null) Text('Move-in: ${item['moveInDate']}'),
      if (item['bookingSource'] == 'ONLINE') Text(item['status'] == 'PAYMENT_PENDING'
        ? 'Checkout hold - payment not yet verified.' : 'Online instant booking - see payment and refund status.'),
      if (item['bookingSource'] == 'WALK_IN')
        Text('Walk-in - recorded by owner, not gateway-verified.\nAdvance received: INR ${item['offlineAmountPaid']} via ${item['offlinePaymentMethod']}\n${item['offlinePaymentReference'] ?? ''}'),
      if (item['checkoutId'] is String)
        TextButton(onPressed: busy ? null : () => Navigator.push(context, MaterialPageRoute<void>(
          builder: (_) => OwnerRefundScreen(checkoutId: item['checkoutId'] as String))),
          child: const Text('Payment and refund')),
      if (item['status'] == 'PENDING') ...[
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton(onPressed: busy ? null : () => change('approve'), child: const Text('Approve')),
          OutlinedButton(onPressed: busy ? null : () => change('reject'), child: const Text('Reject')),
        ]),
      ],
      if (item['status'] == 'APPROVED') ...[
        if (item['moveInDate'] != null && item['checkedInAt'] == null)
          OutlinedButton(onPressed: busy ? null : checkIn, child: const Text('Record resident check-in')),
        if (item['bookingSource'] != 'WALK_IN') TextButton.icon(icon: const Icon(Icons.add_card), label: const Text('Create invoice'),
          onPressed: busy ? null : () => Navigator.of(context).push(MaterialPageRoute<bool>(
            builder: (_) => CreateInvoice(booking: item)))),
        OutlinedButton(onPressed: busy || (item['bookingSource'] == 'ONLINE' && item['checkedInAt'] == null)
          ? null : complete, child: const Text('Mark completed')),
      ],
    ]));
  }
}
