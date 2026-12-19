import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/api_client.dart';
import '../../core/api/data_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../features/operations/operations_screens.dart' show InboxButton;

class BrandHeader extends StatelessWidget implements PreferredSizeWidget {
  const BrandHeader({super.key, this.owner = false, this.showBack = false});
  final bool owner;
  final bool showBack;

  @override
  Size get preferredSize => const Size.fromHeight(68);

  @override
  Widget build(BuildContext context) => AppBar(
    toolbarHeight: 68,
    backgroundColor: const Color(0xFFFCFDF9),
    automaticallyImplyLeading: showBack,
    actions: const [InboxButton()],
    titleSpacing: showBack ? 0 : 20,
    title: Row(children: [
      Container(
        width: 38, height: 38,
        decoration: BoxDecoration(color: AppTheme.forest, borderRadius: BorderRadius.circular(12)),
        child: const Icon(Icons.home_outlined, color: Colors.white, size: 23),
      ),
      const SizedBox(width: 10),
      const Expanded(child: Text('PG Connect', style: TextStyle(
        fontFamily: 'serif', fontSize: 22, fontWeight: FontWeight.w700, color: AppTheme.forest))),
      if (owner) Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(color: AppTheme.paleGreen, borderRadius: BorderRadius.circular(24)),
        child: const Text('Owner', style: TextStyle(fontSize: 12, color: AppTheme.forest, fontWeight: FontWeight.w700)),
      ),
    ]),
  );
}

class EditorialHeading extends StatelessWidget {
  const EditorialHeading(this.title, {super.key, this.eyebrow, this.subtitle, this.fontSize = 34});
  final String title;
  final String? eyebrow;
  final String? subtitle;
  final double fontSize;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    if (eyebrow != null) ...[
      Text(eyebrow!.toUpperCase(), style: const TextStyle(
        color: AppTheme.green, fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 1.5)),
      const SizedBox(height: 8),
    ],
    Text(title, style: TextStyle(fontFamily: 'serif', color: AppTheme.ink, fontSize: fontSize, height: 1.25, letterSpacing: -0.7)),
    if (subtitle != null) ...[
      const SizedBox(height: 8),
      Text(subtitle!, style: const TextStyle(color: AppTheme.muted, height: 1.4)),
    ],
  ]);
}

class EditorialHero extends StatelessWidget {
  const EditorialHero({super.key, required this.eyebrow, required this.title, required this.subtitle});
  final String eyebrow;
  final Widget title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    decoration: BoxDecoration(color: AppTheme.forest, borderRadius: BorderRadius.circular(22)),
    child: Stack(children: [
      const Positioned(right: 0, bottom: 0, child: IgnorePointer(
        child: Icon(Icons.home_work_outlined, size: 96, color: Color(0x263EA17F)),
      )),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: const Color(0xFF285248),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFF68877B)),
          ),
          child: Text(eyebrow.toUpperCase(), style: const TextStyle(
            color: Color(0xFFD8E9DB), fontSize: 10, letterSpacing: 1.2, fontWeight: FontWeight.w800)),
        ),
        const SizedBox(height: 12),
        DefaultTextStyle(
          style: const TextStyle(color: Colors.white, fontFamily: 'serif', fontSize: 39, height: 1.02, letterSpacing: -1.95),
          child: title,
        ),
        const SizedBox(height: 12),
        Text(subtitle, style: const TextStyle(color: Color(0xFFEBF1E8), fontSize: 14, height: 1.5)),
      ]),
    ]),
  );
}

class DesignPanel extends StatelessWidget {
  const DesignPanel({super.key, required this.child, this.padding = const EdgeInsets.all(18), this.color = Colors.white});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: color, borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppTheme.border),
    ),
    child: child,
  );
}

class SavePropertyButton extends ConsumerStatefulWidget {
  const SavePropertyButton({super.key, required this.propertyId});
  final String propertyId;

  @override
  ConsumerState<SavePropertyButton> createState() => _SavePropertyButtonState();
}

class _SavePropertyButtonState extends ConsumerState<SavePropertyButton> {
  bool busy = false;

  Future<void> toggle(bool isSaved) async {
    setState(() => busy = true);
    try {
      final dio = ref.read(apiClientProvider).dio;
      if (isSaved) {
        await dio.delete<void>('/customer/saved-properties/${widget.propertyId}');
      } else {
        await dio.post<void>('/customer/saved-properties/${widget.propertyId}');
      }
      ref.invalidate(savedPropertiesProvider);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiError(error))));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ref.watch(savedPropertiesProvider).when(
    loading: () => const CircleAvatar(backgroundColor: Colors.white,
      child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
    error: (error, stack) => CircleAvatar(backgroundColor: Colors.white,
      child: IconButton(tooltip: 'Retry saved PGs', icon: const Icon(Icons.refresh),
        onPressed: () => ref.invalidate(savedPropertiesProvider))),
    data: (saved) {
      final isSaved = saved.any((property) => property['id'] == widget.propertyId);
      return CircleAvatar(backgroundColor: Colors.white, child: IconButton(
        tooltip: isSaved ? 'Remove from saved' : 'Save PG',
        icon: Icon(isSaved ? Icons.favorite : Icons.favorite_border, color: AppTheme.forest),
        onPressed: busy ? null : () => toggle(isSaved)));
    },
  );
}

class StatusBadge extends StatelessWidget {
  const StatusBadge(this.status, {super.key});
  final String status;
  @override
  Widget build(BuildContext context) {
    final positive = status == 'PAID' || status == 'APPROVED' || status == 'ACTIVE' || status == 'Requested';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: positive ? AppTheme.paleGreen : const Color(0xFFFFF1E5),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Text(status.replaceAll('_', ' '), style: TextStyle(
        color: positive ? AppTheme.green : const Color(0xFF95633D),
        fontSize: 10, fontWeight: FontWeight.w800,
      )),
    );
  }
}

class InvoiceCard extends StatelessWidget {
  const InvoiceCard({super.key, required this.invoice, this.onCheckout});
  final Json invoice;
  final VoidCallback? onCheckout;

  @override
  Widget build(BuildContext context) => DesignPanel(
    padding: const EdgeInsets.all(16),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(invoice['invoiceNumber'] as String,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          const SizedBox(height: 4),
          Text('Due ${invoice['dueDate']}',
            style: const TextStyle(color: AppTheme.muted, fontSize: 14)),
        ])),
        const SizedBox(width: 8),
        StatusBadge(invoice['status'] as String),
      ]),
      const SizedBox(height: 12),
      Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12, runSpacing: 8, children: [
          Text('₹${invoice['status'] == 'PAID' ? invoice['totalAmount'] : invoice['balance']}',
            style: const TextStyle(color: AppTheme.forest, fontSize: 20, fontWeight: FontWeight.w700)),
          if (onCheckout != null)
            OutlinedButton.icon(onPressed: onCheckout, label: const Text('Test checkout'),
              icon: const Icon(Icons.arrow_forward, size: 17), iconAlignment: IconAlignment.end),
        ]),
    ]),
  );
}

class EmptyPanel extends StatelessWidget {
  const EmptyPanel({super.key, required this.icon, required this.title, required this.message});
  final IconData icon;
  final String title;
  final String message;
  @override
  Widget build(BuildContext context) => DesignPanel(
    padding: const EdgeInsets.all(32),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 48, height: 48,
        decoration: BoxDecoration(color: AppTheme.paleGreen, borderRadius: BorderRadius.circular(16)),
        child: Icon(icon, size: 22, color: AppTheme.forest),
      ),
      const SizedBox(height: 12),
      Text(title, textAlign: TextAlign.center,
        style: const TextStyle(fontFamily: 'serif', fontSize: 24, color: AppTheme.ink)),
      const SizedBox(height: 12),
      Text(message, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.muted, fontSize: 14)),
    ]),
  );
}

class PropertyIllustration extends StatelessWidget {
  const PropertyIllustration({super.key, this.height = 140});
  final double height;
  @override
  Widget build(BuildContext context) => Container(
    height: height,
    decoration: const BoxDecoration(
      color: AppTheme.paleGreen,
      borderRadius: BorderRadius.vertical(top: Radius.circular(19)),
    ),
    child: const Center(child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.image_outlined, size: 20, color: AppTheme.forest),
      SizedBox(width: 8),
      Text('Photo unavailable', style: TextStyle(color: AppTheme.forest, fontSize: 14)),
    ])),
  );
}

class PropertyPhoto extends ConsumerWidget {
  const PropertyPhoto({super.key, required this.path, this.height = 140});
  final String? path;
  final double height;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (path == null) return PropertyIllustration(height: height);
    final photo = ref.watch(photoBytesProvider(path!));
    return SizedBox(height: height, width: double.infinity, child: photo.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stack) => const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.broken_image_outlined), Text('Photo unavailable'),
      ])),
      data: (bytes) => Image.memory(bytes, fit: BoxFit.cover,
        errorBuilder: (context, error, stack) => const Center(child: Text('Photo unavailable'))),
    ));
  }
}
