import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/data_providers.dart';
import '../../shared/widgets/async_view.dart';
import '../../shared/widgets/design_widgets.dart';
import '../customer/customer_shell.dart';
import 'owner_booking_card.dart';
import 'owner_dashboard_screen.dart';
import 'owner_inventory_screen.dart';
import 'owner_invoices.dart';
import 'property_amenities_screen.dart';
import 'property_photos_screen.dart';
import 'marketplace_tools.dart';

class OwnerShell extends StatefulWidget {
  const OwnerShell({super.key});
  @override
  State<OwnerShell> createState() => _OwnerShellState();
}
class _OwnerShellState extends State<OwnerShell> {
  int index = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: [OwnerDashboardScreen(onNavigate: (value) => setState(() => index = value)), const OwnerProperties(), const OwnerBookings(),
      const OwnerInvoices(embedded: true), const AccountScreen()][index],
    bottomNavigationBar: NavigationBar(selectedIndex: index, onDestinationSelected: (value) => setState(() => index = value),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.dashboard_outlined), label: 'Overview'),
        NavigationDestination(icon: Icon(Icons.apartment), label: 'My PGs'),
        NavigationDestination(icon: Icon(Icons.groups_outlined), label: 'Bookings'),
        NavigationDestination(icon: Icon(Icons.receipt_long_outlined), label: 'Invoices'),
        NavigationDestination(icon: Icon(Icons.person_outline), label: 'Account'),
      ]));
}

class OwnerProperties extends ConsumerWidget {
  const OwnerProperties({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(appBar: const BrandHeader(owner: true),
    body: AsyncView<List<Json>>(value: ref.watch(ownerPropertiesProvider), retry: () => ref.invalidate(ownerPropertiesProvider),
      builder: (items) => ListView(padding: const EdgeInsets.all(16), children: [
          const EditorialHeading('My PGs',
            subtitle: 'Manage listings and what guests can book.'),
          const SizedBox(height: 16),
          Align(alignment: Alignment.centerLeft, child: FilledButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => const PropertyForm())),
            icon: const Icon(Icons.add, size: 18), label: const Text('Add property'))),
          const SizedBox(height: 24),
          if (items.isEmpty)
            const EmptyPanel(icon: Icons.home_work_outlined, title: 'No properties yet', message: 'Add a property to get started.'),
          for (final item in items) Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Card(clipBehavior: Clip.antiAlias, child: InkWell(
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => InventoryScreen(property: item))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                PropertyPhoto(path: item['coverPhotoId'] == null ? null :
                  '/owner/properties/${item['id']}/photos/${item['coverPhotoId']}', height: 152),
                ListTile(title: Row(children: [
                    Expanded(child: Text(item['name'] as String, style: const TextStyle(fontWeight: FontWeight.w800))),
                    StatusBadge(item['active'] == true ? 'ACTIVE' : 'INACTIVE'),
                  ]),
                  subtitle: Text('${item['area']}, ${item['city']}'),
                  trailing: const Icon(Icons.chevron_right)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Wrap(spacing: 4, children: [
                    OutlinedButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute<bool>(
                      builder: (_) => PropertyForm(property: item))), child: const Text('Edit')),
                    OutlinedButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => InventoryScreen(property: item))), child: const Text('Inventory')),
                    OutlinedButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => PropertyPhotosScreen(propertyId: item['id'] as String))), child: const Text('Photos')),
                    OutlinedButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute<bool>(
                      builder: (_) => PropertyAmenitiesScreen(propertyId: item['id'] as String))), child: const Text('Amenities')),
                  ]),
                ),
              ]),
            )),
          ),
        ])));
}

class OwnerBookings extends ConsumerWidget {
  const OwnerBookings({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(appBar: const BrandHeader(owner: true),
    body: AsyncView<List<Json>>(value: ref.watch(ownerBookingsProvider), retry: () => ref.invalidate(ownerBookingsProvider),
      builder: (items) => ListView(padding: const EdgeInsets.all(16), children: [
          const EditorialHeading('Bookings and requests',
            subtitle: 'Manage instant bookings, walk-ins and older approval requests.'),
          Wrap(spacing: 8, children: [
            OutlinedButton(onPressed: () => Navigator.push(context, MaterialPageRoute<void>(
              builder: (_) => const OwnerSettlementScreen())), child: const Text('Weekly settlements')),
            OutlinedButton(onPressed: () => Navigator.push(context, MaterialPageRoute<void>(
              builder: (_) => const BookingEnquiriesScreen(owner: true))), child: const Text('Future enquiries')),
          ]),
          const SizedBox(height: 24),
          if (items.isEmpty)
            const EmptyPanel(icon: Icons.calendar_today_outlined, title: 'No booking requests', message: 'Customer requests will show up here.'),
          for (final item in items) Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: OwnerBookingCard(key: ValueKey(item['id']), item: item),
          ),
        ])));
}
