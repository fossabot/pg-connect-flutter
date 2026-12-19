import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/api_client.dart';
import '../../core/api/data_providers.dart';
import '../../shared/widgets/async_view.dart';
import '../../shared/widgets/design_widgets.dart';
import '../../shared/widgets/pricing_summary.dart';
import 'property_photos_screen.dart';
import 'property_amenities_screen.dart';
import 'marketplace_tools.dart' show WalkInBookingScreen;

String? requiredText(String? value, int maxLength) {
  if (value == null || value.trim().isEmpty) return 'This field is required.';
  if (value.trim().length > maxLength) return 'Maximum $maxLength characters.';
  return null;
}

String? validAmount(String? value) {
  final text = value?.trim() ?? '';
  if (!RegExp(r'^\d{1,12}(\.\d{1,2})?$').hasMatch(text) ||
      (double.tryParse(text) ?? 0) <= 0) {
    return 'Enter a positive amount with up to 2 decimal places.';
  }
  return null;
}

int? amountInPaise(String? value) {
  final text = value?.trim() ?? '';
  if (!RegExp(r'^\d{1,12}(\.\d{1,2})?$').hasMatch(text)) return null;
  final parts = text.split('.');
  return int.parse(parts.first) * 100 + (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
}

String? validNonNegativeAmount(String? value) => amountInPaise(value) == null
  ? 'Enter zero or a positive amount with up to 2 decimal places.' : null;

class PropertyForm extends ConsumerStatefulWidget {
  const PropertyForm({super.key, this.property});
  final Json? property;
  @override
  ConsumerState<PropertyForm> createState() => _PropertyFormState();
}

class _PropertyFormState extends ConsumerState<PropertyForm> {
  final form = GlobalKey<FormState>();
  late final TextEditingController name, description, address, area, city;
  late bool active;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    final p = widget.property;
    name = TextEditingController(text: p?['name'] as String?);
    description = TextEditingController(text: p?['description'] as String?);
    address = TextEditingController(text: p?['address'] as String?);
    area = TextEditingController(text: p?['area'] as String?);
    city = TextEditingController(text: p?['city'] as String?);
    active = p?['active'] as bool? ?? true;
  }

  @override
  void dispose() {
    for (final controller in [name, description, address, area, city]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() { busy = true; error = null; });
    final body = {'name': name.text.trim(), 'description': description.text.trim(),
      'address': address.text.trim(), 'area': area.text.trim(), 'city': city.text.trim(), 'active': active};
    try {
      final dio = ref.read(apiClientProvider).dio;
      if (widget.property == null) {
        await dio.post<Json>('/owner/properties', data: body);
      } else {
        await dio.put<void>('/owner/properties/${widget.property!['id']}', data: body);
      }
      ref.invalidate(ownerPropertiesProvider);
      ref.invalidate(propertiesProvider);
      ref.invalidate(dashboardProvider);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => error = '${apiError(e)} Check your properties before retrying.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.property == null ? 'Add property' : 'Edit property')),
    body: Form(key: form, child: ListView(padding: const EdgeInsets.all(16), children: [
      EditorialHeading(widget.property == null ? 'Add property' : 'Edit property',
        subtitle: 'Tell residents about your property.'),
      const SizedBox(height: 24),
      DesignPanel(padding: const EdgeInsets.all(20), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextFormField(controller: name, decoration: const InputDecoration(labelText: 'Property name'),
        validator: (v) => requiredText(v, 150)),
      const SizedBox(height: 12),
      TextFormField(controller: address, decoration: const InputDecoration(labelText: 'Address'),
        validator: (v) => requiredText(v, 1000)),
      const SizedBox(height: 12),
      TextFormField(controller: area, decoration: const InputDecoration(labelText: 'Area'),
        validator: (v) => requiredText(v, 150)),
      const SizedBox(height: 12),
      TextFormField(controller: city, decoration: const InputDecoration(labelText: 'City'),
        validator: (v) => requiredText(v, 150)),
      const SizedBox(height: 12),
      TextFormField(controller: description, decoration: const InputDecoration(labelText: 'Description'),
        maxLength: 5000, maxLines: 3),
      Material(type: MaterialType.transparency, child: SwitchListTile(title: const Text('Visible to customers'), value: active,
        onChanged: busy ? null : (value) => setState(() => active = value))),
      if (error != null) Text(error!, style: const TextStyle(color: Colors.red)),
      FilledButton(onPressed: busy ? null : save, child: Text(busy ? 'Saving...' : 'Save property')),
      ])),
    ])));
}

class InventoryScreen extends ConsumerWidget {
  const InventoryScreen({super.key, required this.property});
  final Json property;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = property['id'] as String;
    final inventory = ref.watch(inventoryProvider(id));
    return Scaffold(
      appBar: AppBar(title: Text(property['name'] as String), actions: [
        IconButton(icon: const Icon(Icons.checklist), tooltip: 'Manage amenities', onPressed: () =>
          Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => PropertyAmenitiesScreen(propertyId: id)))),
        IconButton(icon: const Icon(Icons.photo_library_outlined), tooltip: 'Manage photos', onPressed: () =>
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PropertyPhotosScreen(propertyId: id)))),
        IconButton(icon: const Icon(Icons.edit), tooltip: 'Edit property', onPressed: () async {
          final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
            builder: (_) => PropertyForm(property: property)));
          if (changed == true && context.mounted) Navigator.of(context).pop();
        }),
      ]),
      body: AsyncView<List<Json>>(value: inventory, retry: () => ref.invalidate(inventoryProvider(id)),
        builder: (rows) {
          final rooms = <String, List<Json>>{};
          for (final row in rows) {
            rooms.putIfAbsent(row['id'] as String, () => []).add(row);
          }
          return ListView(padding: const EdgeInsets.all(16), children: [
            EditorialHeading('Room inventory', subtitle: property['name'] as String),
            const SizedBox(height: 16),
            Align(alignment: Alignment.centerLeft, child: FilledButton.icon(
              onPressed: () => showDialog<void>(context: context,
                builder: (_) => InventoryForm(propertyId: id)),
              icon: const Icon(Icons.add, size: 18), label: const Text('Add room'))),
            const SizedBox(height: 24),
            if (rooms.isEmpty) const EmptyPanel(icon: Icons.bed_outlined, title: 'No rooms yet',
              message: 'Add a room to set its rent and create beds.'),
            for (final room in rooms.values) Padding(padding: const EdgeInsets.only(bottom: 16),
              child: DesignPanel(padding: const EdgeInsets.all(16), child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Room ${room.first['name']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  const SizedBox(height: 4),
                  PricingSummary(pricing: room.first, roomPricing: true),
                ])),
                StatusBadge(room.first['active'] == true ? 'ACTIVE' : 'INACTIVE'),
              ]),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton(onPressed: () => showDialog<void>(context: context,
                    builder: (_) => InventoryForm(propertyId: id, room: room.first)), child: const Text('Edit room')),
                OutlinedButton.icon(icon: const Icon(Icons.add, size: 17), label: const Text('Add bed'),
                  onPressed: () => showDialog<void>(context: context,
                    builder: (_) => InventoryForm(propertyId: id, room: room.first, addingBed: true))),
              ]),
              for (final bed in room.where((row) => row['bedId'] != null))
                Padding(padding: const EdgeInsets.only(top: 8), child: Container(
                  decoration: BoxDecoration(color: const Color(0xFFF7F8F3), borderRadius: BorderRadius.circular(12)),
                  child: Material(type: MaterialType.transparency, child: ListTile(title: Text('Bed ${bed['bedLabel']}'),
                  subtitle: Text(bed['bedActive'] == true ? 'Active' : 'Inactive'),
                  trailing: TextButton(child: const Text('Edit bed'),
                    onPressed: () => showDialog<void>(context: context,
                      builder: (_) => InventoryForm(propertyId: id, room: room.first, bed: bed))),
                  onTap: bed['bedActive'] != true || room.first['active'] != true ? null : () =>
                    Navigator.push(context, MaterialPageRoute<bool>(builder: (_) =>
                      WalkInBookingScreen(propertyId: id, room: room.first, bed: bed))))))),
              if (room.any((row) => row['bedId'] != null))
                const Text('Tap an active bed to register a walk-in; checkout holds and occupancy are checked by the server.'),
              if (!room.any((row) => row['bedId'] != null))
                const Padding(padding: EdgeInsets.only(top: 12), child: Text('No beds added yet.')),
            ]))),
          ]);
        }),
    );
  }
}

class InventoryForm extends ConsumerStatefulWidget {
  const InventoryForm({super.key, required this.propertyId, this.room, this.bed, this.addingBed = false});
  final String propertyId;
  final Json? room;
  final Json? bed;
  final bool addingBed;
  @override
  ConsumerState<InventoryForm> createState() => _InventoryFormState();
}

class _InventoryFormState extends ConsumerState<InventoryForm> {
  final form = GlobalKey<FormState>();
  late final TextEditingController name, amount, foodAmount, advance, refundable, reason, terms;
  late bool foodAvailable;
  late bool active;
  bool busy = false;
  String? error;
  bool get isBed => widget.addingBed || widget.bed != null;
  bool get editing => isBed ? widget.bed != null : widget.room != null;
  @override
  void initState() {
    super.initState();
    name = TextEditingController(text: (isBed ? (widget.bed?['bedLabel']) : (widget.room?['name'])) as String?);
    amount = TextEditingController(text: widget.room?['monthlyRent']?.toString());
    foodAmount = TextEditingController(text: widget.room?['monthlyRentWithFood']?.toString());
    advance = TextEditingController(text: widget.room?['advanceAmount']?.toString() ?? '0');
    refundable = TextEditingController(text: widget.room?['refundableAdvance']?.toString() ?? '0');
    reason = TextEditingController(text: widget.room?['nonRefundableReason'] as String?);
    terms = TextEditingController(text: widget.room?['refundTerms'] as String?);
    foodAvailable = widget.room?['monthlyRentWithFood'] != null;
    active = (isBed ? (widget.bed?['bedActive']) : (widget.room?['active'])) as bool? ?? true;
  }
  @override
  void dispose() {
    for (final controller in [name, amount, foodAmount, advance, refundable, reason, terms]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() { busy = true; error = null; });
    final dio = ref.read(apiClientProvider).dio;
    final roomBody = {
      'name': name.text.trim(), 'monthlyRent': amount.text.trim(),
      'monthlyRentWithFood': foodAvailable ? foodAmount.text.trim() : null,
      'advanceAmount': advance.text.trim(), 'refundableAdvance': refundable.text.trim(),
      'nonRefundableReason': reason.text.trim(), 'refundTerms': terms.text.trim(),
    };
    try {
      if (isBed) {
        if (editing) {
          await dio.put<void>('/owner/beds/${widget.bed!['bedId']}', data: {'label': name.text.trim(), 'active': active});
        } else {
          await dio.post<Json>('/owner/rooms/${widget.room!['id']}/beds', data: {'label': name.text.trim()});
        }
      } else if (editing) {
        await dio.put<void>('/owner/rooms/${widget.room!['id']}',
          data: {...roomBody, 'active': active});
      } else {
        await dio.post<Json>('/owner/properties/${widget.propertyId}/rooms',
          data: roomBody);
      }
      ref.invalidate(inventoryProvider(widget.propertyId));
      ref.invalidate(propertiesProvider);
      ref.invalidate(dashboardProvider);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => error = '${apiError(e)} Check the inventory before retrying.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('${editing ? 'Edit' : 'Add'} ${isBed ? 'bed' : 'room'}'),
    content: Form(key: form, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextFormField(controller: name, decoration: InputDecoration(labelText: isBed ? 'Bed label' : 'Room name'),
        validator: (value) => requiredText(value, 100)),
      if (!isBed) ...[
        TextFormField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Without food / month (INR)'), validator: validAmount),
        SwitchListTile(title: const Text('Food available'), value: foodAvailable,
          onChanged: busy ? null : (value) => setState(() => foodAvailable = value)),
        if (foodAvailable) TextFormField(controller: foodAmount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'With food / month (INR)', helperText: 'Total rent including food.'),
          validator: (value) {
            final error = validAmount(value);
            if (error != null) return error;
            final base = amountInPaise(amount.text);
            if (base != null && amountInPaise(value)! < base) return 'Must be at least the without-food rent.';
            return null;
          }),
        TextFormField(controller: advance, keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Total advance (INR)'), validator: validNonNegativeAmount),
        TextFormField(controller: refundable, keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Refundable portion (INR)', helperText: 'The remainder is non-refundable.'),
          validator: (value) {
            final error = validNonNegativeAmount(value);
            if (error != null) return error;
            final total = amountInPaise(advance.text);
            if (total != null && amountInPaise(value)! > total) return 'Cannot exceed the total advance.';
            return null;
          }),
        TextFormField(controller: reason, maxLength: 500,
          decoration: const InputDecoration(labelText: 'Non-refundable reason'),
          validator: (value) => (amountInPaise(advance.text) ?? 0) > (amountInPaise(refundable.text) ?? 0)
            ? requiredText(value, 500) : null),
        TextFormField(controller: terms, maxLength: 2000, maxLines: 3,
          decoration: const InputDecoration(labelText: 'Payment & refund terms',
            helperText: 'Payable after approval. Include notice, deductions and refund timeline.'),
          validator: (value) => (amountInPaise(advance.text) ?? 0) > 0 ? requiredText(value, 2000) : null),
      ],
      if (editing) SwitchListTile(title: const Text('Active'), value: active,
        onChanged: busy ? null : (value) => setState(() => active = value)),
      if (error != null) Text(error!, style: const TextStyle(color: Colors.red)),
    ]))),
    actions: [
      TextButton(onPressed: busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: busy ? null : save, child: Text(busy ? 'Saving...' : 'Save')),
    ]);
}
