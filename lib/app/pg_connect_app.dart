import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:async';
import '../core/auth/auth_controller.dart';
import '../core/theme/app_theme.dart';
import 'router.dart';
import '../core/notifications/push_notifications.dart';
import '../features/operations/operations_screens.dart';

class PgConnectApp extends ConsumerStatefulWidget {
  const PgConnectApp({super.key});
  @override
  ConsumerState<PgConnectApp> createState() => _PgConnectAppState();
}
class _PgConnectAppState extends ConsumerState<PgConnectApp> {
  final messenger = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<PushUpdate>? updates;
  Timer? inboxRefresh;
  @override
  void initState() {
    super.initState();
    final push = ref.read(pushNotificationsProvider);
    push.listen();
    updates = push.updates.stream.listen((event) {
      if (!mounted || !ref.read(authControllerProvider).isAuthenticated) return;
      ref.invalidate(operationsDataProvider('/notifications'));
      if (event.openInbox) {
        final context = rootNavigatorKey.currentContext;
        if (context != null && context.mounted) openOperations(context, const InboxScreen());
      } else {
        messenger.currentState?.showSnackBar(SnackBar(content: Text(event.error ?? 'You have a new PG Connect update.'),
          action: event.error == null ? SnackBarAction(label: 'View', onPressed: () {
            final context = rootNavigatorKey.currentContext;
            if (context != null && context.mounted) openOperations(context, const InboxScreen());
          }) : null));
      }
    });
    inboxRefresh = Timer.periodic(const Duration(seconds: 30), (_) {
      if (ref.read(authControllerProvider).isAuthenticated) ref.invalidate(operationsDataProvider('/notifications'));
    });
  }
  @override
  void dispose() { updates?.cancel(); inboxRefresh?.cancel(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    ref.listen(authControllerProvider, (previous, next) {
      if (next.userId != null && previous?.userId != next.userId) {
        ref.read(pushNotificationsProvider).restore(next.userId!);
        ref.invalidate(operationsDataProvider);
      }
    });
    final auth = ref.watch(authControllerProvider);
    return MaterialApp.router(
      scaffoldMessengerKey: messenger,
      title: 'PG Connect',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      routerConfig: createRouter(auth),
    );
  }
}
