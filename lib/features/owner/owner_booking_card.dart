import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/api_client.dart';
import '../../core/api/data_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/design_widgets.dart';
import 'owner_invoices.dart';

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
      if (item['status'] == 'PENDING') ...[
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton(onPressed: busy ? null : () => change('approve'), child: const Text('Approve')),
          OutlinedButton(onPressed: busy ? null : () => change('reject'), child: const Text('Reject')),
        ]),
      ],
      if (item['status'] == 'APPROVED') ...[
        TextButton.icon(icon: const Icon(Icons.add_card), label: const Text('Create invoice'),
          onPressed: busy ? null : () => Navigator.of(context).push(MaterialPageRoute<bool>(
            builder: (_) => CreateInvoice(booking: item)))),
        OutlinedButton(onPressed: busy ? null : complete, child: const Text('Mark completed')),
      ],
    ]));
  }
}
