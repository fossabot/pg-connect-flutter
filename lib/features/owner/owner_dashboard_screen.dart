import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/data_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/async_view.dart';
import '../../shared/widgets/design_widgets.dart';
import 'owner_booking_card.dart';

String _boundedCount(int count, int loaded) => loaded >= 100 ? '≥$count' : '$count';

class OwnerDashboardScreen extends ConsumerWidget {
  const OwnerDashboardScreen({super.key, required this.onNavigate});
  final ValueChanged<int> onNavigate;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final properties = ref.watch(ownerPropertiesProvider);
    final bookings = ref.watch(ownerBookingsProvider);
    return Scaffold(
    appBar: const BrandHeader(owner: true),
    body: AsyncView<Json>(value: ref.watch(dashboardProvider), retry: () => ref.invalidate(dashboardProvider),
      builder: (data) => ListView(padding: const EdgeInsets.all(20), children: [
        const EditorialHero(
          eyebrow: 'Owner workspace',
          title: Text('Your PG at a glance'),
          subtitle: 'Manage your homes, beds, and resident requests.',
        ),
        const SizedBox(height: 24),
        LayoutBuilder(builder: (context, constraints) => Wrap(spacing: 12, runSpacing: 12, children: [
          for (final entry in [
            (label: 'Properties', value: properties.when(
              data: (items) => _boundedCount(items.length, items.length),
              loading: () => '—', error: (_, __) => 'Unavailable'),
              icon: Icons.apartment, tab: 1, retry: properties.hasError ? () => ref.invalidate(ownerPropertiesProvider) : null),
            (label: 'Occupied beds', value: '${data['occupied']}', icon: Icons.people_outline, tab: 1, retry: null),
            (label: 'Vacant beds', value: '${data['vacantBeds']}', icon: Icons.meeting_room_outlined, tab: 1, retry: null),
            (label: 'Rent due', value: '₹${data['rentDue']}', icon: Icons.receipt_long_outlined, tab: 3, retry: null),
            (label: 'Pending requests', value: bookings.when(
              data: (items) => _boundedCount(items.where((item) => item['status'] == 'PENDING').length, items.length),
              loading: () => '—', error: (_, __) => 'Unavailable'),
              icon: Icons.pending_actions_outlined, tab: 2, retry: bookings.hasError ? () => ref.invalidate(ownerBookingsProvider) : null),
          ]) SizedBox(
            width: (constraints.maxWidth - 12) / 2,
            child: InkWell(onTap: () => onNavigate(entry.tab), borderRadius: BorderRadius.circular(20),
              child: DesignPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(entry.icon, color: AppTheme.green),
              const SizedBox(height: 14),
              Text(entry.value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 22)),
              const SizedBox(height: 5),
              Text(entry.label, style: const TextStyle(color: AppTheme.muted)),
              if (entry.retry != null)
                TextButton(onPressed: entry.retry, child: const Text('Retry')),
            ]))),
          ),
        ])),
        if (properties.valueOrNull?.length == 100)
          const Padding(padding: EdgeInsets.only(top: 8),
            child: Text('Properties count includes at least the 100 most recent properties.')),
        const SizedBox(height: 24),
        const EditorialHeading('Needs your attention'),
        const SizedBox(height: 16),
        AsyncView<List<Json>>(value: bookings, retry: () => ref.invalidate(ownerBookingsProvider),
          builder: (items) {
            final pending = items.where((item) => item['status'] == 'PENDING').toList();
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (items.length == 100)
                const Padding(padding: EdgeInsets.only(bottom: 12),
                  child: Text('Showing pending requests among the 100 most recent bookings.')),
              if (pending.isEmpty)
                EmptyPanel(icon: Icons.groups_outlined, title: 'No pending requests.',
                  message: items.length == 100 ? 'None among the 100 most recent bookings.' : 'New requests will appear here.'),
              for (final item in pending)
                Padding(padding: const EdgeInsets.only(bottom: 12),
                  child: OwnerBookingCard(key: ValueKey(item['id']), item: item)),
            ]);
          }),
      ])));
  }
}
