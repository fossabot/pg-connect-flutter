import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/api_client.dart';
import '../../core/api/data_providers.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/async_view.dart';
import '../../shared/widgets/design_widgets.dart';
import '../../shared/widgets/pricing_summary.dart';
import 'customer_home_screen.dart';
import 'saved_properties_screen.dart';
import '../payments/rent_payment_screen.dart';
import '../payments/razorpay_checkout_screen.dart';
import '../owner/marketplace_tools.dart' show BookingEnquiriesScreen;
import '../operations/operations_screens.dart';

class CustomerShell extends StatefulWidget {
  const CustomerShell({super.key});
  @override
  State<CustomerShell> createState() => _CustomerShellState();
}
class _CustomerShellState extends State<CustomerShell> {
  int index = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: [const CustomerHomeScreen(), const SavedPropertiesScreen(embedded: true),
      const CustomerBookings(), const CustomerInvoices(), const AccountScreen()][index],
    bottomNavigationBar: NavigationBar(selectedIndex: index, onDestinationSelected: (value) => setState(() => index = value),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.search), label: 'Explore'),
        NavigationDestination(icon: Icon(Icons.favorite_border), label: 'Saved'),
        NavigationDestination(icon: Icon(Icons.calendar_today_outlined), label: 'Bookings'),
        NavigationDestination(icon: Icon(Icons.receipt_long_outlined), label: 'Invoices'),
        NavigationDestination(icon: Icon(Icons.person_outline), label: 'Profile'),
      ]),
  );
}

class CustomerBookings extends ConsumerWidget {
  const CustomerBookings({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(appBar: const BrandHeader(),
    body: AsyncView<List<Json>>(value: ref.watch(bookingsProvider), retry: () => ref.invalidate(bookingsProvider),
      builder: (items) => ListView(padding: const EdgeInsets.all(16), children: [
          const EditorialHeading('Your bookings',
            subtitle: 'Track confirmed stays, payments and existing requests.'),
          TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute<void>(
            builder: (_) => const BookingEnquiriesScreen())), child: const Text('Future move-in enquiries')),
          const SizedBox(height: 24),
          if (items.isEmpty)
            const EmptyPanel(icon: Icons.calendar_today_outlined, title: 'No bookings yet',
              message: 'Request an available bed to start a booking.'),
          for (final item in items) Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: DesignPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(item['propertyName'] as String, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                StatusBadge(item['status'] == 'APPROVED' && item['bookingSource'] == 'ONLINE' ? 'CONFIRMED' : item['status'] as String),
              ]),
              const SizedBox(height: 8),
              Text('Room ${item['roomName']} · Bed ${item['bedLabel']}', style: const TextStyle(color: AppTheme.muted)),
              const SizedBox(height: 12),
              PricingSummary(pricing: item),
              if (item['moveInDate'] != null) Text('Move-in: ${item['moveInDate']}'),
              if (item['checkoutId'] is String)
                OutlinedButton(onPressed: () => Navigator.push(context, MaterialPageRoute<void>(
                  builder: (_) => RazorpayCheckoutScreen(checkoutId: item['checkoutId'] as String))),
                  child: Text(item['status'] == 'PAYMENT_PENDING' ? 'Resume payment / release hold' : 'Payment and refund status')),
              if (item['createdAt'] != null) ...[
                const SizedBox(height: 12),
                Text('${item['createdAt']}'.split('T').first,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 14)),
              ],
              if (item['status'] == 'PENDING') _CancelRequestButton(item: item),
            ])),
          ),
        ])));
}

class _CancelRequestButton extends ConsumerStatefulWidget {
  const _CancelRequestButton({required this.item});
  final Json item;

  @override
  ConsumerState<_CancelRequestButton> createState() => _CancelRequestButtonState();
}

class _CancelRequestButtonState extends ConsumerState<_CancelRequestButton> {
  bool busy = false;

  Future<void> cancel() async {
    setState(() => busy = true);
    try {
      final item = widget.item;
      final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('Cancel request?'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${item['propertyName']} · ${item['roomName']} · ${item['bedLabel']}',
            style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          const Text('Are you sure you want to cancel this request? You can request another bed at this property once no active bookings remain.'),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep request')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Cancel request')),
        ],
      ));
      if (confirmed != true || !mounted) return;
      await ref.read(apiClientProvider).dio.post<void>('/customer/bookings/${item['id']}/cancel');
      if (mounted) ref.invalidate(bookingsProvider);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiError(e))));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: busy ? null : cancel, child: const Text('Cancel request'));
}

class CustomerInvoices extends ConsumerWidget {
  const CustomerInvoices({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(appBar: const BrandHeader(),
    body: AsyncView<List<Json>>(value: ref.watch(invoicesProvider), retry: () => ref.invalidate(invoicesProvider),
      builder: (items) => ListView(padding: const EdgeInsets.all(16), children: [
          const EditorialHeading('Your invoices',
            subtitle: 'Stay on top of the little things.'),
          const SizedBox(height: 8),
          const Text(stripeTestCheckout ? 'Stripe test checkout requires local test configuration.' :
            'Razorpay test payments only. Live payments are disabled.', style: TextStyle(color: AppTheme.muted, fontSize: 12)),
          const SizedBox(height: 16),
          if (items.isEmpty)
            const EmptyPanel(icon: Icons.receipt_long_outlined, title: 'No invoices yet',
              message: 'Invoices for approved bookings will appear here.'),
          for (final item in items) Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(children: [InvoiceCard(
              invoice: item,
              onCheckout: item['status'] == 'UNPAID' || item['status'] == 'PARTIALLY_PAID'
              ? () async {
                  if (!stripeTestCheckout) {
                    await Navigator.of(context).push<void>(MaterialPageRoute(
                      builder: (_) => RazorpayCheckoutScreen(checkoutId: item['checkoutId'] as String?, invoiceId: item['id'] as String)));
                    return;
                  }
                  final updated = await Navigator.of(context).push<bool>(MaterialPageRoute(
                    builder: (_) => RentPaymentScreen(invoiceId: item['id'] as String, outstandingBalance: item['balance'] as num)));
                  if (updated == true && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Payment status refreshed.')));
                  }
                } : null),
              if (item['paymentCheckoutId'] is String)
                TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute<void>(
                  builder: (_) => RazorpayCheckoutScreen(checkoutId: item['paymentCheckoutId'] as String))),
                  child: const Text('Rent payment and refund status')),
            ]),
          ),
        ])));
}

class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key});
  @override
  ConsumerState<AccountScreen> createState() => _AccountScreenState();
}
class _AccountScreenState extends ConsumerState<AccountScreen> {
  bool busy = false;
  Future<void> run(Future<void> Function() action) async {
    setState(() => busy = true);
    try { await action(); } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiError(e))));
    } finally { if (mounted) setState(() => busy = false); }
  }
  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final controller = ref.read(authControllerProvider.notifier);
    return Scaffold(appBar: BrandHeader(owner: auth.role == UserRole.owner), body: ListView(padding: const EdgeInsets.all(16), children: [
      EditorialHeading(auth.role == UserRole.owner ? 'Owner account' : 'Your profile',
        subtitle: 'Your details and account settings.'),
      const SizedBox(height: 20),
      for (final entry in <(String, IconData, Widget)>[
        ('Notifications', Icons.notifications_none, const InboxScreen()),
        ('Payments and receipts', Icons.receipt_long_outlined, const ReceiptsScreen()),
        ('Help and support', Icons.support_agent, const SupportScreen()),
        ('Account deletion', Icons.person_remove_outlined, const AccountDeletionScreen()),
        if (auth.isAdmin) ('Admin workspace', Icons.admin_panel_settings_outlined, const AdminScreen()),
      ]) ListTile(leading: Icon(entry.$2, color: AppTheme.forest), title: Text(entry.$1),
        trailing: const Icon(Icons.chevron_right), onTap: () => openOperations(context, entry.$3)),
      const SizedBox(height: 20),
      DesignPanel(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CircleAvatar(backgroundColor: AppTheme.paleGreen, foregroundColor: AppTheme.forest,
            radius: 24, child: Text(auth.displayName.isEmpty ? '?' : auth.displayName.characters.first.toUpperCase())),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(auth.displayName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(auth.role == UserRole.owner ? 'Owner' : 'Resident', style: const TextStyle(color: AppTheme.muted)),
          ])),
        ]),
        const SizedBox(height: 16),
        if (auth.ownerApplicationStatus != null) ...[
          Text('Owner application: ${auth.ownerApplicationStatus}'),
          const SizedBox(height: 12),
        ],
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (auth.ownerId == null && auth.ownerApplicationStatus != 'PENDING')
            OutlinedButton(onPressed: busy ? null : () => run(() async {
              await ref.read(apiClientProvider).dio.post<Json>('/owner-applications', data: {'displayName': auth.displayName});
              await controller.refreshProfile();
            }), child: const Text('Apply for owner access')),
          OutlinedButton(onPressed: busy ? null : () => run(controller.refreshProfile), child: const Text('Refresh account status')),
          OutlinedButton(onPressed: busy ? null : () => run(controller.signOut),
            child: const Text(firebaseAuthEnabled ? 'Sign out on all devices' : 'Sign out')),
        ]),
        if (auth.ownerId != null) ...[
          const SizedBox(height: 16),
          FilledButton.icon(onPressed: busy ? null : () => controller.switchRole(auth.role == UserRole.owner ? UserRole.customer : UserRole.owner),
            label: Text(auth.role == UserRole.owner ? 'Switch to customer' : 'Switch to owner'),
            icon: const Icon(Icons.arrow_forward, size: 17), iconAlignment: IconAlignment.end),
        ],
      ])),
    ]));
  }
}
