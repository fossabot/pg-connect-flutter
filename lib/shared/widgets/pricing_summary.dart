import 'package:material_ui/material_ui.dart';
import '../../core/api/data_providers.dart';
import '../../core/theme/app_theme.dart';

class PricingSummary extends StatelessWidget {
  const PricingSummary({super.key, required this.pricing, this.roomPricing = false, this.withFood});
  final Json pricing;
  final bool roomPricing;
  final bool? withFood;

  @override
  Widget build(BuildContext context) {
    if (pricing['monthlyRent'] == null) {
      return Text(roomPricing ? 'Rent not listed.' : 'Pricing was not recorded for this older booking.',
        style: const TextStyle(color: AppTheme.muted));
    }
    final selection = withFood ?? pricing['withFood'] as bool?;
    final advance = pricing['advanceAmount'] as num? ?? 0;
    final refundable = pricing['refundableAdvance'] as num? ?? 0;
    final nonRefundable = advance - refundable;
    final reason = pricing['nonRefundableReason'] as String? ?? '';
    final terms = pricing['refundTerms'] as String? ?? '';
    Widget line(String label, Object amount, {bool monthly = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Flexible(child: Text(amount is num
          ? '₹${amount.toStringAsFixed(2)}${monthly ? ' / month' : ''}' : amount.toString(),
          textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700))),
      ]));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (roomPricing && selection == null) ...[
        line('Without food', pricing['monthlyRent'] as num, monthly: true),
        line('With food', pricing['monthlyRentWithFood'] ?? 'Not available',
          monthly: pricing['monthlyRentWithFood'] != null),
      ] else
        line(selection == true ? 'With food' : 'Without food',
          (roomPricing && selection == true ? pricing['monthlyRentWithFood'] : pricing['monthlyRent']) as num,
          monthly: true),
      const Divider(height: 20),
      line('Total advance (one-time)', advance),
      line('Refundable portion', refundable),
      line('Non-refundable portion', nonRefundable),
      if (advance > 0) ...[
        const SizedBox(height: 8),
        const Text('Refundable portion is subject to the stated conditions.',
          style: TextStyle(color: AppTheme.muted, fontSize: 12)),
        if (nonRefundable > 0 && reason.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Non-refundable reason: $reason'),
        ],
        if (terms.isNotEmpty) ...[
          const SizedBox(height: 8),
          const Text('Payment & refund terms', style: TextStyle(fontWeight: FontWeight.w700)),
          Text(terms),
        ],
      ],
    ]);
  }
}
