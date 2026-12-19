import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/data_providers.dart';
import '../../shared/widgets/async_view.dart';
import '../../shared/widgets/design_widgets.dart';
import 'customer_home_screen.dart';

class SavedPropertiesScreen extends ConsumerWidget {
  const SavedPropertiesScreen({super.key, this.embedded = false});
  final bool embedded;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: embedded ? const BrandHeader() : AppBar(title: const Text('Saved PGs')),
    body: AsyncView<List<Json>>(value: ref.watch(savedPropertiesProvider),
      retry: () => ref.invalidate(savedPropertiesProvider),
      builder: (properties) => ListView(padding: const EdgeInsets.all(16), children: [
          const EditorialHeading('Saved PGs', subtitle: 'Keep the places you like close at hand.'),
          const SizedBox(height: 24),
          if (properties.isEmpty)
            const EmptyPanel(icon: Icons.favorite_border, title: 'Nothing saved yet',
              message: 'Tap the heart on a stay to find it here later.'),
          for (final item in properties) Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: CustomerPropertyCard(item: item),
          ),
        ])));
}
