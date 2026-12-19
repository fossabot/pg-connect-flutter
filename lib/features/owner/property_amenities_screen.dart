import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/api_client.dart';
import '../../core/api/data_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/design_widgets.dart';

class PropertyAmenitiesScreen extends ConsumerStatefulWidget {
  const PropertyAmenitiesScreen({super.key, required this.propertyId});
  final String propertyId;
  @override
  ConsumerState<PropertyAmenitiesScreen> createState() => _PropertyAmenitiesScreenState();
}

class _PropertyAmenitiesScreenState extends ConsumerState<PropertyAmenitiesScreen> {
  List<Json> amenities = [];
  Set<String> selected = {};
  bool loading = true;
  bool busy = false;
  String? error;

  @override
  void initState() { super.initState(); load(); }

  Future<void> load() async {
    setState(() { loading = true; error = null; });
    try {
      final dio = ref.read(apiClientProvider).dio;
      final responses = await Future.wait([
        dio.get<List<dynamic>>('/amenities'),
        dio.get<List<dynamic>>('/owner/properties/${widget.propertyId}/amenities'),
      ]);
      if (responses.any((response) => response.data == null)) throw const FormatException('Missing amenities.');
      if (mounted) {
        setState(() {
          amenities = responses[0].data!.map((item) => Map<String, dynamic>.from(item as Map)).toList();
          selected = responses[1].data!.cast<String>().toSet();
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = apiError(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> save() async {
    setState(() { busy = true; error = null; });
    try {
      await ref.read(apiClientProvider).dio.put<void>(
        '/owner/properties/${widget.propertyId}/amenities', data: {'codes': selected.toList()});
      ref.invalidate(propertiesProvider);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = apiError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Property amenities')),
    body: loading ? const Center(child: CircularProgressIndicator()) :
      error != null && amenities.isEmpty ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(error!), TextButton(onPressed: load, child: const Text('Retry')),
      ])) : ListView(padding: const EdgeInsets.all(16), children: [
        const EditorialHeading('Property amenities',
          subtitle: 'Select the amenities available at this property.'),
        const SizedBox(height: 24),
        DesignPanel(padding: const EdgeInsets.all(20), child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            LayoutBuilder(builder: (context, constraints) => Wrap(spacing: 8, runSpacing: 8, children: [
              for (final item in amenities) SizedBox(
                width: (constraints.maxWidth - 8) / 2,
                child: Container(
                  decoration: BoxDecoration(
                    color: selected.contains(item['code']) ? AppTheme.paleGreen : Colors.white,
                    border: Border.all(color: selected.contains(item['code']) ? AppTheme.green : AppTheme.border),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Material(type: MaterialType.transparency, child: CheckboxListTile(
                    dense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(item['name'] as String, style: const TextStyle(fontSize: 14)),
                    value: selected.contains(item['code']),
                    onChanged: busy ? null : (value) => setState(() {
                      if (value == true) { selected.add(item['code'] as String); }
                      else { selected.remove(item['code']); }
                    }),
                  )),
                ),
              ),
            ])),
            if (error != null) Padding(padding: const EdgeInsets.only(top: 12),
              child: Text(error!, style: const TextStyle(color: Colors.red))),
            const SizedBox(height: 16),
            FilledButton(onPressed: busy ? null : save, child: Text(busy ? 'Saving...' : 'Save amenities')),
          ])),
      ]),
  );
}
