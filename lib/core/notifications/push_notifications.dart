import 'dart:async';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../api/api_client.dart';
import '../auth/auth_controller.dart';

const devicePushEnabled =
    bool.fromEnvironment('FIREBASE_PUSH_ENABLED', defaultValue: false);
final pushNotificationsProvider = Provider<PushNotifications>((ref) {
  final service = PushNotifications(ref.read(apiClientProvider),
      () => ref.read(authControllerProvider).userId);
  ref.onDispose(service.dispose);
  return service;
});

class PushUpdate {
  const PushUpdate({this.openInbox = false, this.error});
  final bool openInbox;
  final String? error;
}

class PushNotifications {
  PushNotifications(this.api, this.userId);
  final ApiClient api;
  final String? Function() userId;
  final storage = const FlutterSecureStorage();
  final updates = StreamController<PushUpdate>.broadcast();
  StreamSubscription<RemoteMessage>? foreground, opened;
  StreamSubscription<String>? refreshed;
  String? activeUser;

  void listen() {
    if (!devicePushEnabled || foreground != null) return;
    foreground = FirebaseMessaging.onMessage
        .listen((_) => updates.add(const PushUpdate()));
    opened = FirebaseMessaging.onMessageOpenedApp
        .listen((_) => updates.add(const PushUpdate(openInbox: true)));
    // The backend sends to FCM tokens; onRegistered supplies installation IDs.
    // ignore: deprecated_member_use
    refreshed = FirebaseMessaging.instance.onTokenRefresh.listen((token) async {
      final user = userId();
      if (user == null || user != activeUser) return;
      try {
        await register(token, user);
      } catch (e) {
        updates.add(PushUpdate(error: apiError(e)));
      }
    },
        onError: (Object error) =>
            updates.add(PushUpdate(error: apiError(error))));
  }

  Future<void> restore(String user) async {
    if (!devicePushEnabled) return;
    activeUser = null;
    try {
      if (await storage.read(key: 'push-enabled-$user') != 'true' ||
          userId() != user) {
        return;
      }
      final settings =
          await FirebaseMessaging.instance.getNotificationSettings();
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        return;
      }
      await activate(user);
      if (await FirebaseMessaging.instance.getInitialMessage() != null) {
        updates.add(const PushUpdate(openInbox: true));
      }
    } catch (e) {
      updates.add(PushUpdate(error: apiError(e)));
    }
  }

  Future<void> enable() async {
    if (!devicePushEnabled) {
      throw StateError('This build has no Firebase push configuration.');
    }
    final user = userId();
    if (user == null) {
      throw StateError('Sign in before enabling notifications.');
    }
    final settings = await FirebaseMessaging.instance.requestPermission();
    if (settings.authorizationStatus != AuthorizationStatus.authorized &&
        settings.authorizationStatus != AuthorizationStatus.provisional) {
      throw StateError(
          'Notification permission was not granted. Enable it in device settings or continue using the inbox.');
    }
    await activate(user);
    await storage.write(key: 'push-enabled-$user', value: 'true');
  }

  Future<void> activate(String user) async {
    await FirebaseMessaging.instance.setAutoInitEnabled(true);
    // ignore: deprecated_member_use
    final token = await FirebaseMessaging.instance.getToken();
    if (token == null || token.isEmpty) {
      throw StateError(
          'The device did not return a push token. Check Firebase/APNs configuration and retry.');
    }
    await register(token, user);
    activeUser = user;
  }

  Future<void> register(String token, String user) async {
    if (userId() != user) {
      throw StateError(
          'Account changed during push setup. Retry after signing in.');
    }
    await api.dio.post<void>('/push-devices', data: {'token': token});
  }

  Future<void> disable() async {
    if (!devicePushEnabled) {
      throw StateError('This build has no device push integration enabled.');
    }
    final user = userId();
    activeUser = null;
    if (user != null) await storage.delete(key: 'push-enabled-$user');
    // ignore: deprecated_member_use
    final token = await FirebaseMessaging.instance.getToken();
    if (token != null) {
      await api.dio.delete<void>('/push-devices', data: {'token': token});
    }
    await FirebaseMessaging.instance.setAutoInitEnabled(false);
    // ignore: deprecated_member_use
    await FirebaseMessaging.instance.deleteToken();
  }

  void dispose() {
    foreground?.cancel();
    opened?.cancel();
    refreshed?.cancel();
    updates.close();
  }
}
