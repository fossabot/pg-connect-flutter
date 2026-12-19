import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pg_connect/core/api/api_client.dart';
import 'package:pg_connect/core/api/data_providers.dart';
import 'package:pg_connect/core/auth/token_storage.dart';
import 'package:pg_connect/features/owner/owner_dashboard_screen.dart';
import 'package:pg_connect/features/owner/owner_booking_card.dart';
import 'package:pg_connect/features/owner/owner_shell.dart';

void main() {
  testWidgets('completes an approved booking only after confirmation', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'pg_connect_access_token': 'token'});
    final api = ApiClient(TokenStorage());
    var calls = 0;
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      expect(request.path, '/owner/bookings/booking/complete');
      calls++;
      handler.resolve(Response(requestOptions: request, statusCode: 200));
    }));
    await tester.pumpWidget(ProviderScope(overrides: [apiClientProvider.overrideWithValue(api)],
      child: const MaterialApp(home: Scaffold(body: OwnerBookingCard(item: {
        'id': 'booking', 'status': 'APPROVED', 'tenantName': 'Resident',
        'propertyName': 'Home', 'roomName': '101', 'bedLabel': 'A',
      })))));
    await tester.tap(find.text('Mark completed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls, 0);
    await tester.tap(find.text('Mark completed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Complete booking'));
    await tester.pumpAndSettle();
    expect(calls, 1);
  });

  testWidgets('shows real metrics and approves pending requests', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'pg_connect_access_token': 'token'});
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = ApiClient(TokenStorage());
    var status = 'PENDING';
    final navigated = <int>[];
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      expect(request.path, '/owner/bookings/booking/approve');
      status = 'APPROVED';
      handler.resolve(Response(requestOptions: request, statusCode: 200));
    }));
    await tester.pumpWidget(ProviderScope(overrides: [
      apiClientProvider.overrideWithValue(api),
      dashboardProvider.overrideWith((ref) async => {
        'occupied': status == 'APPROVED' ? 3 : 2, 'vacantBeds': 4, 'rentDue': 2500,
      }),
      ownerPropertiesProvider.overrideWith((ref) async => [{'id': 'property'}]),
      ownerBookingsProvider.overrideWith((ref) async => [{
        'id': 'booking', 'status': status, 'tenantName': 'Resident',
        'propertyName': 'Home', 'roomName': '101', 'bedLabel': 'A',
      }]),
    ], child: MaterialApp(home: OwnerDashboardScreen(onNavigate: navigated.add))));
    await tester.pumpAndSettle();

    expect(find.text('Properties'), findsOneWidget);
    expect(find.text('Occupied beds'), findsOneWidget);
    expect(find.text('Vacant beds'), findsOneWidget);
    expect(find.text('Rent due'), findsOneWidget);
    expect(find.text('Pending requests'), findsOneWidget);
    expect(find.text('₹2500'), findsOneWidget);
    await tester.tap(find.text('Properties'));
    expect(navigated, [1]);
    await tester.ensureVisible(find.text('Pending requests'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pending requests'));
    expect(navigated, [1, 2]);
    await tester.scrollUntilVisible(find.text('Approve'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Needs your attention'), findsOneWidget);
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(status, 'APPROVED');
    expect(find.text('No pending requests.'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Occupied beds'), -200, scrollable: find.byType(Scrollable).first);
    expect(find.text('3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('labels capped counts and does not imply older bookings are clear', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      dashboardProvider.overrideWith((ref) async => {'occupied': 0, 'vacantBeds': 0, 'rentDue': 0}),
      ownerPropertiesProvider.overrideWith((ref) async => List.generate(100, (i) => {'id': '$i'})),
      ownerBookingsProvider.overrideWith((ref) async =>
        List.generate(100, (i) => {'id': '$i', 'status': 'APPROVED'})),
    ], child: MaterialApp(home: OwnerDashboardScreen(onNavigate: (_) {}))));
    await tester.pumpAndSettle();
    expect(find.text('≥100'), findsOneWidget);
    expect(find.text('≥0'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('None among the 100 most recent bookings.'), 200,
      scrollable: find.byType(Scrollable).first);
    expect(find.text('None among the 100 most recent bookings.'), findsOneWidget);
  });

  testWidgets('keeps dashboard data visible when property or booking requests fail', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      dashboardProvider.overrideWith((ref) async => {'occupied': 2, 'vacantBeds': 3, 'rentDue': 50}),
      ownerPropertiesProvider.overrideWith((ref) async => throw Exception('properties failed')),
      ownerBookingsProvider.overrideWith((ref) async => throw Exception('bookings failed')),
    ], child: MaterialApp(home: OwnerDashboardScreen(onNavigate: (_) {}))));
    await tester.pumpAndSettle();
    expect(find.text('Unavailable'), findsNWidgets(2));
    expect(find.text('₹50'), findsOneWidget);
    expect(find.text('No pending requests.'), findsNothing);
  });

  testWidgets('shows connected property status, location and management actions', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides: [
      ownerPropertiesProvider.overrideWith((ref) async => [{
        'id': 'property', 'name': 'Home', 'active': true, 'area': 'Adyar', 'city': 'Chennai',
      }]),
    ], child: const MaterialApp(home: OwnerProperties())));
    await tester.pumpAndSettle();
    expect(find.text('Manage listings and what guests can book.'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('ACTIVE'), findsOneWidget);
    expect(find.text('Adyar, Chennai'), findsOneWidget);
    for (final label in ['Edit', 'Inventory', 'Photos', 'Amenities']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });
}
