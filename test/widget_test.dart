import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pg_connect/app/pg_connect_app.dart';
import 'package:pg_connect/core/api/api_client.dart';
import 'package:pg_connect/core/auth/token_storage.dart';
import 'package:pg_connect/features/auth/login_screen.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

void main() {
  testWidgets('shows the PG Connect login screen', (WidgetTester tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const ProviderScope(child: PgConnectApp()));
    await tester.pumpAndSettle();

    expect(find.text('Welcome to PG Connect'), findsOneWidget);
  });

  testWidgets('development sign-in follows welcome, phone and code screens', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues({});
    final api = ApiClient(TokenStorage());
    final calls = <String>[];
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      calls.add(request.path);
      switch (request.path) {
        case '/auth/dev/otp':
          expect(request.data, {'phone': '+919876543210'});
          handler.resolve(Response(requestOptions: request, statusCode: 200, data: {'code': '654321'}));
        case '/auth/dev/verify':
          expect(request.data, {'phone': '+919876543210', 'code': '654321', 'fullName': 'User'});
          handler.resolve(Response(requestOptions: request, statusCode: 200, data: {'accessToken': 'token'}));
        case '/me':
          handler.resolve(Response(requestOptions: request, statusCode: 200, data: {'fullName': 'User'}));
        default:
          handler.reject(DioException(requestOptions: request));
      }
    }));
    await tester.pumpWidget(ProviderScope(overrides: [apiClientProvider.overrideWithValue(api)],
      child: const MaterialApp(home: LoginScreen())));
    await tester.pumpAndSettle();
    expect(find.text('A place to feel at home.'), findsOneWidget);
    await tester.ensureVisible(find.text('Continue with phone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with phone'));
    await tester.pumpAndSettle();
    expect(find.text('Phone sign-in'), findsOneWidget);
    await tester.tap(find.text('Request code'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Enter a phone number with country code'), findsOneWidget);
    expect(calls, isEmpty);
    await tester.enterText(find.byType(TextField), '+919876543210');
    await tester.tap(find.text('Request code'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the verification code'), findsOneWidget);
    expect(find.text('Development code: 654321'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(0), 'User');
    await tester.enterText(find.byType(TextField).at(1), '654321');
    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(calls, ['/auth/dev/otp', '/auth/dev/verify', '/me']);
  });

  testWidgets('back from code entry permits changing the phone number', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = ApiClient(TokenStorage());
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      handler.resolve(Response(requestOptions: request, statusCode: 200, data: {'code': '654321'}));
    }));
    await tester.pumpWidget(ProviderScope(overrides: [apiClientProvider.overrideWithValue(api)],
      child: const MaterialApp(home: LoginScreen())));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Continue with phone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with phone'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '+919876543210');
    await tester.tap(find.text('Request code'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Phone sign-in'), findsOneWidget);
    expect(find.text('Development code: 654321'), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
  });
}
