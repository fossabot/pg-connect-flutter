import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/api/api_client.dart';
import '../../core/api/data_providers.dart';
import '../../shared/widgets/async_view.dart';
import '../../shared/widgets/design_widgets.dart';
import 'owner_inventory_screen.dart';
import 'marketplace_tools.dart' show OwnerRefundScreen;

class OwnerInvoices extends ConsumerWidget {
  const OwnerInvoices({super.key, this.embedded = false});
  final bool embedded;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: embedded ? const BrandHeader(owner: true) : AppBar(title: const Text('Rent invoices')),
    body: AsyncView<List<Json>>(value: ref.watch(ownerInvoicesProvider),
      retry: () => ref.invalidate(ownerInvoicesProvider),
      builder: (items) => ListView(padding: const EdgeInsets.all(16), children: [
          const EditorialHeading('Manage invoices',
            subtitle: 'Review invoices across your properties.'),
          const SizedBox(height: 16),
          Align(alignment: Alignment.centerLeft, child: FilledButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<bool>(
              builder: (_) => const CreateInvoice())),
            icon: const Icon(Icons.add, size: 18), label: const Text('Create invoice'))),
          const SizedBox(height: 24),
          if (items.isEmpty)
            const EmptyPanel(icon: Icons.receipt_long_outlined, title: 'No invoices yet',
              message: 'Invoices for approved bookings will appear here.'),
          for (final item in items) Padding(padding: const EdgeInsets.only(bottom: 12),
            child: Column(children: [
              InvoiceCard(invoice: item),
              if (item['paymentCheckoutId'] is String)
                TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute<void>(
                  builder: (_) => OwnerRefundScreen(checkoutId: item['paymentCheckoutId'] as String))),
                  child: const Text('Rent payment and refund')),
            ])),
        ])));
}

class CreateInvoice extends ConsumerStatefulWidget {
  const CreateInvoice({super.key, this.booking});
  final Json? booking;
  @override
  ConsumerState<CreateInvoice> createState() => _CreateInvoiceState();
}

class _CreateInvoiceState extends ConsumerState<CreateInvoice> {
  final form = GlobalKey<FormState>();
  final amount = TextEditingController();
  DateTime? dueDate;
  String? selectedBookingId;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    selectedBookingId = widget.booking?['id'] as String?;
  }

  @override
  void dispose() { amount.dispose(); super.dispose(); }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    if (selectedBookingId == null) {
      setState(() => error = 'Select an approved booking.');
      return;
    }
    if (dueDate == null) {
      setState(() => error = 'Select a due date.');
      return;
    }
    setState(() { busy = true; error = null; });
    try {
      await ref.read(apiClientProvider).dio.post<Json>('/owner/invoices', data: {
        'bookingId': selectedBookingId,
        'amount': amount.text.trim(),
        'dueDate': DateFormat('yyyy-MM-dd').format(dueDate!),
      });
      ref.invalidate(ownerInvoicesProvider);
      ref.invalidate(dashboardProvider);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => error = '${apiError(e)} Check the invoice list before retrying to avoid duplicates.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Create rent invoice')),
    body: widget.booking != null ? invoiceForm([widget.booking!]) :
      AsyncView<List<Json>>(value: ref.watch(ownerBookingsProvider),
        retry: () => ref.invalidate(ownerBookingsProvider),
        builder: (items) => invoiceForm(items.where((item) => item['status'] == 'APPROVED' && item['bookingSource'] != 'WALK_IN').toList())),
  );

  Widget invoiceForm(List<Json> bookings) => Form(key: form, child: ListView(padding: const EdgeInsets.all(16), children: [
      const EditorialHeading('Create invoice',
        subtitle: 'Create a rent invoice for an approved booking.'),
      const SizedBox(height: 24),
      if (bookings.isEmpty)
        const EmptyPanel(icon: Icons.receipt_long_outlined, title: 'No approved bookings',
          message: 'Approve a booking before creating an invoice.')
      else DesignPanel(padding: const EdgeInsets.all(20), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (widget.booking != null)
        Text('${widget.booking!['tenantName']} · ${widget.booking!['propertyName']}')
      else DropdownButtonFormField<String>(
        initialValue: selectedBookingId,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Approved booking'),
        items: [
          for (final booking in bookings)
            DropdownMenuItem(value: booking['id'] as String,
              child: Text('${booking['tenantName']} · ${booking['propertyName']}',
                overflow: TextOverflow.ellipsis)),
        ],
        validator: (value) => value == null ? 'Select an approved booking.' : null,
        onChanged: busy ? null : (value) => setState(() => selectedBookingId = value),
      ),
      const SizedBox(height: 16),
      TextFormField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'Amount (INR)'), validator: validAmount),
      const SizedBox(height: 12),
      OutlinedButton(onPressed: busy ? null : () async {
        final today = DateTime.now();
        final date = await showDatePicker(context: context, initialDate: dueDate ?? today,
          firstDate: DateTime(today.year - 1), lastDate: DateTime(today.year + 10));
        if (date != null) setState(() { dueDate = date; error = null; });
      }, child: Text(dueDate == null ? 'Select due date' : 'Due ${DateFormat('yyyy-MM-dd').format(dueDate!)}')),
      if (error != null) Text(error!, style: const TextStyle(color: Colors.red)),
      const SizedBox(height: 12),
      FilledButton(onPressed: busy ? null : save, child: Text(busy ? 'Creating...' : 'Create invoice')),
    ])),
    ]));
}
