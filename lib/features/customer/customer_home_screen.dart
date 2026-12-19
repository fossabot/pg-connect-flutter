import 'dart:async';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/api_client.dart';
import '../../core/api/data_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/async_view.dart';
import '../../shared/widgets/design_widgets.dart';
import '../owner/owner_inventory_screen.dart' show validAmount;

class CustomerHomeScreen extends ConsumerStatefulWidget {
  const CustomerHomeScreen({super.key});
  @override
  ConsumerState<CustomerHomeScreen> createState() => _CustomerHomeScreenState();
}

class _CustomerHomeScreenState extends ConsumerState<CustomerHomeScreen> {
  final query = TextEditingController();
  String? appliedPath;
  final maxRent = TextEditingController();
  bool availableOnly = false;
  Timer? searchDebounce;
  final selectedAmenities = <String>{};
  final moreProperties = <Json>[];
  bool loadingMore = false;
  bool morePageFull = true;
  int searchGeneration = 0;

  @override
  void dispose() { searchDebounce?.cancel(); query.dispose(); maxRent.dispose(); super.dispose(); }

  void applyFilters() {
    searchDebounce?.cancel();
    final rent = maxRent.text.trim();
    if (rent.isNotEmpty && validAmount(rent) != null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a valid maximum monthly rent.')));
      return;
    }
    final params = <String, dynamic>{
      if (query.text.trim().isNotEmpty) 'query': query.text.trim(),
      if (rent.isNotEmpty) 'maxRent': rent,
      if (availableOnly) 'availableOnly': 'true',
      if (selectedAmenities.isNotEmpty) 'amenity': selectedAmenities.toList(),
    };
    final path = Uri(path: '/properties', queryParameters: params).toString();
    if (path == appliedPath) ref.invalidate(searchPropertiesProvider(path));
    setState(() {
      appliedPath = path;
      moreProperties.clear();
      morePageFull = true;
      loadingMore = false;
      searchGeneration++;
    });
  }

  Future<void> showFilters() async {
    var draftRent = maxRent.text;
    var rentFieldVersion = 0;
    var draftAvailable = availableOnly;
    final draftAmenities = {...selectedAmenities};
    String? error;
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, useSafeArea: true,
      backgroundColor: AppTheme.background,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (context) => StatefulBuilder(builder: (context, update) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .85),
          child: SingleChildScrollView(padding: const EdgeInsets.all(20), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                const Expanded(child: Text('Filter stays', style: TextStyle(fontFamily: 'serif', fontSize: 24))),
                IconButton(onPressed: () => Navigator.pop(context), tooltip: 'Close filters',
                  icon: const Icon(Icons.close)),
              ]),
              const SizedBox(height: 16),
              TextFormField(key: ValueKey(rentFieldVersion), initialValue: draftRent,
                onChanged: (value) => draftRent = value,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: 'Maximum monthly rent (INR)', errorText: error)),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Available beds only'), value: draftAvailable,
                onChanged: (value) => update(() => draftAvailable = value == true)),
              const Text('Amenities', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Consumer(builder: (context, ref, _) => ref.watch(amenitiesProvider).when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, stack) => TextButton(
                  onPressed: () => ref.invalidate(amenitiesProvider), child: const Text('Unable to load amenities. Retry')),
                data: (items) => LayoutBuilder(builder: (context, constraints) =>
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final item in items) SizedBox(
                      width: (constraints.maxWidth - 8) / 2,
                      child: CheckboxListTile(
                        contentPadding: EdgeInsets.zero, dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(item['name'] as String, style: const TextStyle(fontSize: 14)),
                        value: draftAmenities.contains(item['code']),
                        onChanged: (value) => update(() {
                          if (value == true) { draftAmenities.add(item['code'] as String); }
                          else { draftAmenities.remove(item['code']); }
                        }),
                      ),
                    ),
                  ])),
              )),
              const SizedBox(height: 16),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                TextButton(onPressed: () => update(() {
                  draftRent = ''; rentFieldVersion++; draftAvailable = false; draftAmenities.clear(); error = null;
                }), child: const Text('Clear filters')),
                FilledButton(onPressed: () {
                  final rent = draftRent.trim();
                  if (rent.isNotEmpty && validAmount(rent) != null) {
                    update(() => error = 'Enter a valid maximum monthly rent.');
                    return;
                  }
                  setState(() {
                    maxRent.text = rent;
                    availableOnly = draftAvailable;
                    selectedAmenities
                      ..clear()
                      ..addAll(draftAmenities);
                  });
                  Navigator.pop(context);
                  applyFilters();
                }, child: const Text('Apply filters')),
              ]),
            ]),
          ),
        ),
      )),
    );
  }

  Future<void> loadMore(int offset) async {
    final generation = searchGeneration;
    final uri = Uri.parse(appliedPath ?? '/properties');
    final params = Map<String, List<String>>.from(uri.queryParametersAll);
    params['offset'] = ['$offset'];
    setState(() => loadingMore = true);
    try {
      final response = await ref.read(apiClientProvider).dio.get<List<dynamic>>(
        uri.replace(queryParameters: params).toString());
      if (response.data == null) throw const FormatException('Missing property response.');
      final page = response.data!.map((item) => Map<String, dynamic>.from(item as Map)).toList();
      if (mounted && generation == searchGeneration) {
        setState(() {
          moreProperties.addAll(page);
          morePageFull = page.length == 50;
        });
      }
    } catch (e) {
      if (mounted && generation == searchGeneration) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiError(e))));
      }
    } finally {
      if (mounted && generation == searchGeneration) setState(() => loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const BrandHeader(),
    body: RefreshIndicator(
          onRefresh: () async {
            setState(() {
              moreProperties.clear();
              morePageFull = true;
              loadingMore = false;
              searchGeneration++;
            });
            if (appliedPath == null) { ref.invalidate(propertiesProvider); await ref.read(propertiesProvider.future); }
            else { ref.invalidate(searchPropertiesProvider(appliedPath!)); await ref.read(searchPropertiesProvider(appliedPath!).future); }
          },
          child: ListView(padding: const EdgeInsets.all(16), children: [
            const EditorialHero(
              eyebrow: 'The co-living edit',
              title: Text.rich(TextSpan(children: [
                TextSpan(text: 'Find your\n'),
                TextSpan(text: 'kind of home.', style: TextStyle(color: Color(0xFFC9DCBE), fontStyle: FontStyle.italic)),
              ])),
              subtitle: 'Explore paying guest stays that feel like home.',
            ),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: TextField(
                controller: query,
                onSubmitted: (_) => applyFilters(),
                onChanged: (_) {
                  searchDebounce?.cancel();
                  searchDebounce = Timer(const Duration(milliseconds: 350), applyFilters);
                },
                decoration: const InputDecoration(
                  hintText: 'Search area, city or property', prefixIcon: Icon(Icons.search),
                ),
              )),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: showFilters,
                icon: const Icon(Icons.tune), label: const Text('Filters'),
              ),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              FilterChip(label: const Text('Available beds'), avatar: const Icon(Icons.bed_outlined, size: 18),
                selected: availableOnly,
                onSelected: (value) { setState(() => availableOnly = value); applyFilters(); }),
              for (final item in ref.watch(amenitiesProvider).valueOrNull ?? <Json>[])
                if (item['code'] == 'wifi' || item['code'] == 'meals')
                  FilterChip(label: Text(item['name'] as String),
                    selected: selectedAmenities.contains(item['code']),
                    onSelected: (value) {
                      setState(() {
                        if (value) { selectedAmenities.add(item['code'] as String); }
                        else { selectedAmenities.remove(item['code']); }
                      });
                      applyFilters();
                    }),
            ]),
            const SizedBox(height: 20),
            AsyncView<List<Json>>(
              value: appliedPath == null ? ref.watch(propertiesProvider) : ref.watch(searchPropertiesProvider(appliedPath!)),
              retry: () { if (appliedPath == null) { ref.invalidate(propertiesProvider); } else { ref.invalidate(searchPropertiesProvider(appliedPath!)); } },
              builder: (properties) {
                final results = [...properties, ...moreProperties];
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 8, runSpacing: 8, children: [
                const EditorialHeading('Places to call home', eyebrow: 'Discover your stay', fontSize: 29),
                Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(
                  '${results.length} ${results.length == 1 ? 'stay' : 'stays'} found',
                  style: const TextStyle(color: AppTheme.muted, fontSize: 14))),
              ]),
            const SizedBox(height: 14),
            if (results.isEmpty)
              DesignPanel(color: AppTheme.paleGreen, child: Text(
                appliedPath == null ? 'No properties available yet.' : 'No places match your search.',
              )),
            for (final item in results) Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: CustomerPropertyCard(item: item),
            ),
            if (properties.length == 50 && morePageFull && results.length <= 10000)
              TextButton(
                onPressed: loadingMore ? null : () => loadMore(results.length),
                child: Text(loadingMore ? 'Loading...' : 'Load more'),
              ),
                ]);
              },
            ),
          ]),
    ),
  );
}

class CustomerPropertyCard extends StatelessWidget {
  const CustomerPropertyCard({super.key, required this.item});
  final Json item;

  @override
  Widget build(BuildContext context) => Card(clipBehavior: Clip.antiAlias, child: InkWell(
    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PropertyDetails(id: item['id'] as String))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Stack(children: [
        PropertyPhoto(path: item['coverPhotoId'] == null ? null :
          '/properties/${item['id']}/photos/${item['coverPhotoId']}', height: 164),
        Positioned(top: 12, right: 12, child: SavePropertyButton(propertyId: item['id'] as String)),
      ]),
      Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 16), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(item['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
          const SizedBox(height: 4),
          Row(children: [
            const Icon(Icons.location_on_outlined, size: 15, color: AppTheme.muted),
            const SizedBox(width: 6),
            Expanded(child: Text('${item['area']}, ${item['city']}',
              style: const TextStyle(color: AppTheme.muted, fontSize: 14))),
          ]),
          if (item.containsKey('availableBeds')) ...[
            const SizedBox(height: 14),
            const Divider(height: 1, color: AppTheme.border),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(item['startingRent'] == null ? 'Rent not listed' : '₹${item['startingRent']} / month',
                  style: const TextStyle(color: AppTheme.forest, fontWeight: FontWeight.w700, fontSize: 16)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: item['availableBeds'] == 0 ? const Color(0xFFF0F2EF) : AppTheme.paleGreen,
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Text(item['availableBeds'] == 0 ? 'No beds open' :
                    '${item['availableBeds']} ${item['availableBeds'] == 1 ? 'bed' : 'beds'} open',
                    style: TextStyle(color: item['availableBeds'] == 0 ? AppTheme.muted : AppTheme.green,
                      fontSize: 12, fontWeight: FontWeight.w700)),
                ),
              ]),
          ],
        ])),
    ]),
  ));
}

class PropertyDetails extends ConsumerStatefulWidget {
  const PropertyDetails({super.key, required this.id});
  final String id;
  @override
  ConsumerState<PropertyDetails> createState() => _PropertyDetailsState();
}

class _PropertyDetailsState extends ConsumerState<PropertyDetails> {
  late Future<Json> details;
  bool busy = false;
  final photoController = PageController();
  int photoIndex = 0;
  final requestedBedIds = <String>{};
  @override
  void initState() { super.initState(); details = load(); }
  @override
  void dispose() { photoController.dispose(); super.dispose(); }
  Future<Json> load() async {
    final response = await ref.read(apiClientProvider).dio.get<Json>('/properties/${widget.id}');
    if (response.data == null) throw const FormatException('Missing property response.');
    return response.data!;
  }
  Future<void> book(String id) async {
    setState(() => busy = true);
    try {
      await ref.read(apiClientProvider).dio.post<Json>('/customer/bookings', data: {'bedId': id});
      ref.invalidate(bookingsProvider);
      if (mounted) {
        setState(() => requestedBedIds.add(id));
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Booking requested; awaiting owner approval.')));
      }
    } catch (e) {
      if (mounted) {
        final conflict = e is DioException && e.response?.statusCode == 409 &&
          e.response?.data is Map && e.response?.data['code'] == 'ACTIVE_BOOKING_EXISTS';
        if (conflict) setState(() { details = load(); });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(conflict
          ? 'You already have an active request or booking at this property.'
          : apiError(e))));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  @override
  Widget build(BuildContext context) => Scaffold(appBar: const BrandHeader(showBack: true),
    body: FutureBuilder<Json>(future: details, builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) {
        return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(apiError(snapshot.error!)),
          TextButton(onPressed: () => setState(() { details = load(); }), child: const Text('Retry')),
        ]));
      }
      final item = snapshot.requireData;
      final beds = (item['availableBeds'] as List<dynamic>).cast<Map<String, dynamic>>();
      final rooms = (item['rooms'] as List<dynamic>).cast<Map<String, dynamic>>();
      final photos = (item['photos'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
      final amenities = (item['amenities'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
      final pendingBeds = (item['requestedBedIds'] as List<dynamic>? ?? []).cast<String>().toSet()
        ..addAll(requestedBedIds);
      final activeBookings = (item['activeBookings'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
      final hasActiveBooking = activeBookings.isNotEmpty || pendingBeds.isNotEmpty;
      final hasApprovedBooking = activeBookings.any((booking) => booking['status'] == 'APPROVED');
      return ListView(padding: const EdgeInsets.all(16), children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: EditorialHeading(item['name'] as String,
            subtitle: '${item['address']}, ${item['area']}, ${item['city']}')),
          const SizedBox(width: 12),
          SavePropertyButton(propertyId: widget.id),
        ]),
        const SizedBox(height: 24),
        if (photos.isEmpty)
          ClipRRect(borderRadius: BorderRadius.circular(20), child: const PropertyIllustration(height: 220))
        else
          AspectRatio(aspectRatio: 16 / 10, child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: PageView.builder(
            controller: photoController,
            onPageChanged: (index) => setState(() => photoIndex = index),
            itemCount: photos.length,
            itemBuilder: (_, index) =>
              PropertyPhoto(path: '/properties/${widget.id}/photos/${photos[index]['id']}', height: 220),
            ),
          )),
        if (photos.length > 1)
          Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (var index = 0; index < photos.length; index++)
              Semantics(
                button: true, selected: photoIndex == index, label: 'Show photo ${index + 1}',
                onTap: () => photoController.animateToPage(index,
                  duration: const Duration(milliseconds: 200), curve: Curves.easeInOut),
                child: Tooltip(message: 'Show photo ${index + 1}', child: InkWell(
                  excludeFromSemantics: true,
                  onTap: () => photoController.animateToPage(index,
                    duration: const Duration(milliseconds: 200), curve: Curves.easeInOut),
                  child: Container(width: 64, height: 48, clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: photoIndex == index ? AppTheme.forest : Colors.transparent, width: 2)),
                    child: PropertyPhoto(path: '/properties/${widget.id}/photos/${photos[index]['id']}', height: 44)),
                )),
              ),
          ])),
        const SizedBox(height: 24),
        const EditorialHeading('About this home', fontSize: 24),
        const SizedBox(height: 8), Text(item['description'] as String),
        if (amenities.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text('Amenities', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          Wrap(spacing: 8, children: [for (final amenity in amenities) Chip(label: Text(amenity['name'] as String))]),
        ],
        const SizedBox(height: 24),
        if (hasActiveBooking) ...[
          DesignPanel(color: AppTheme.paleGreen, padding: const EdgeInsets.all(16),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.info_outline, color: AppTheme.forest, size: 20),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('One bed per property', style: TextStyle(color: AppTheme.forest, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(hasApprovedBooking
                  ? 'You already have an approved booking here. Another bed cannot be requested while it is active.'
                  : 'You already have an active request or booking here. Cancel a pending request before choosing another bed.',
                  style: const TextStyle(color: AppTheme.forest, fontSize: 14)),
                for (final booking in activeBookings) ...[
                  const SizedBox(height: 6),
                  Text('${booking['roomName']} · ${booking['bedLabel']} · ${booking['status'] == 'APPROVED' ? 'Approved' : 'Requested'}',
                    style: const TextStyle(color: AppTheme.forest, fontSize: 13, fontWeight: FontWeight.w600)),
                ],
              ])),
            ])),
          const SizedBox(height: 14),
        ],
        const EditorialHeading('Rooms & beds', subtitle: 'Choose an available bed to request a stay.', fontSize: 24),
        const SizedBox(height: 14),
        if (rooms.isEmpty) const Text('No rooms available.'),
        for (final room in rooms) Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DesignPanel(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.bed_outlined, color: AppTheme.green),
                const SizedBox(width: 8),
                Expanded(child: Text(room['name'] as String,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17))),
                if (room['monthlyRent'] != null)
                  Text('₹${room['monthlyRent']} / month', style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
              const Divider(height: 24),
              if (!beds.any((bed) => bed['roomId'] == room['id']))
                const Text('No beds available.', style: TextStyle(color: AppTheme.muted)),
              for (final bed in beds.where((bed) => bed['roomId'] == room['id']))
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: pendingBeds.contains(bed['id']) ? AppTheme.paleGreen : AppTheme.background,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center,
                    runSpacing: 8, spacing: 12, children: [
                      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(bed['label'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 3),
                        Text(pendingBeds.contains(bed['id']) ? 'Awaiting owner approval' :
                          hasActiveBooking ? 'One active bed per property' : 'Available',
                          style: const TextStyle(color: AppTheme.muted, fontSize: 12)),
                      ]),
                      if (pendingBeds.contains(bed['id']))
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFD9EBDD),
                            border: Border.all(color: const Color(0xFFBAD4BF)),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.access_time, size: 17, color: AppTheme.forest),
                            SizedBox(width: 8),
                            Text('Requested', style: TextStyle(color: AppTheme.forest, fontWeight: FontWeight.w700)),
                          ]),
                        )
                      else if (hasActiveBooking)
                        const Tooltip(
                          message: 'You already have an active request or booking at this property.',
                          child: FilledButton(onPressed: null, child: Text('Request')),
                        )
                      else
                        FilledButton(onPressed: busy ? null : () => book(bed['id'] as String),
                          child: const Text('Request')),
                    ]),
                ),
            ]),
          ),
        ),
      ]);
    }));
}
