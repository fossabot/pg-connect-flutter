import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pg_connect/core/api/api_client.dart';
import 'package:pg_connect/core/api/data_providers.dart';
import 'package:pg_connect/core/auth/token_storage.dart';
import 'package:pg_connect/core/theme/app_theme.dart';
import 'package:pg_connect/core/location/location_providers.dart';
import 'package:pg_connect/features/customer/customer_home_screen.dart';
import 'package:pg_connect/features/customer/customer_shell.dart';

void main() {
  testWidgets('future enquiry works without available beds or payment configuration', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = ApiClient(TokenStorage());
    Json? submitted;
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      if (request.path == '/customer/booking-enquiries') {
        submitted = Map<String, dynamic>.from(request.data as Map);
        handler.resolve(Response(requestOptions: request, statusCode: 200, data: {'id': 'enquiry-1'}));
      } else {
        expect(request.path, '/properties/property-1');
        handler.resolve(Response(requestOptions: request, statusCode: 200, data: {
          'name': 'Test PG', 'address': '12 Road', 'area': 'OMR', 'city': 'Chennai', 'description': 'A room',
          'instantBookingEnabled': true, 'testCheckoutEnabled': false, 'availableBeds': <dynamic>[],
          'rooms': [{'id': 'room-1', 'name': 'Shared', 'monthlyRent': 8000, 'advanceAmount': 0, 'refundableAdvance': 0}],
        }));
      }
    }));
    await tester.pumpWidget(ProviderScope(overrides: [
      apiClientProvider.overrideWithValue(api), savedPropertiesProvider.overrideWith((ref) async => []),
    ], child: const MaterialApp(home: PropertyDetails(id: 'property-1'))));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Enquire for a future move-in'), 300,
      scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Enquire for a future move-in'));
    await tester.pumpAndSettle();
    expect(find.text('Future enquiry only. No payment, reservation or guaranteed bed.'), findsOneWidget);
    await tester.tap(find.text('Send enquiry - no payment'));
    await tester.pumpAndSettle();
    expect(submitted?['roomId'], 'room-1');
    expect(DateTime.parse(submitted!['moveInDate'] as String),
      DateUtils.dateOnly(DateTime.now()).add(const Duration(days: 8)));
    expect(submitted?.containsKey('bedId'), isFalse);
    expect(find.text('Enquiry sent. No payment taken and no bed reserved.'), findsOneWidget);
  });
  testWidgets('detected city priority survives search and pagination', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = ApiClient(TokenStorage());
    String? nextPage;
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      nextPage = request.path;
      handler.resolve(Response(requestOptions: request, statusCode: 200, data: <dynamic>[]));
    }));
    String? search;
    await tester.pumpWidget(ProviderScope(overrides: [
      apiClientProvider.overrideWithValue(api),
      cityLocationProvider.overrideWith((ref) async => 'Chennai'),
      propertiesProvider.overrideWith((ref) async => []),
      amenitiesProvider.overrideWith((ref) async => []),
      savedPropertiesProvider.overrideWith((ref) async => []),
      searchPropertiesProvider.overrideWith((ref, path) async {
        search = path;
        return List.generate(50, (index) => {
          'id': '$index', 'name': 'Stay $index', 'area': 'Area', 'city': 'Chennai', 'availableBeds': 1,
        });
      }),
    ], child: const MaterialApp(home: CustomerHomeScreen())));
    await tester.pumpAndSettle();
    expect(find.text('Chennai PGs shown first'), findsOneWidget);
    expect(Uri.parse(search!).queryParameters['priorityCity'], 'Chennai');
    await tester.enterText(find.byType(TextField), 'OMR');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(Uri.parse(search!).queryParameters['query'], 'OMR');
    expect(Uri.parse(search!).queryParameters['priorityCity'], 'Chennai');
    await tester.scrollUntilVisible(find.text('Load more'), 1000, maxScrolls: 30,
      scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Load more'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(Uri.parse(nextPage!).queryParameters['priorityCity'], 'Chennai');
    expect(Uri.parse(nextPage!).queryParameters['offset'], '50');
  });

  testWidgets('location denial leaves discovery available', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      cityLocationProvider.overrideWith((ref) async => throw const LocationFailure('Location permission is off.')),
      propertiesProvider.overrideWith((ref) async => []),
      amenitiesProvider.overrideWith((ref) async => []),
    ], child: const MaterialApp(home: CustomerHomeScreen())));
    await tester.pumpAndSettle();
    expect(find.text('Location permission is off.'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('property address opens Maps with its full address', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = ApiClient(TokenStorage());
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      handler.resolve(Response(requestOptions: request, statusCode: 200, data: {
        'name': 'Test PG', 'address': '12 Road & Lane', 'area': 'OMR', 'city': 'Chennai',
        'description': 'A room', 'rooms': <dynamic>[], 'availableBeds': <dynamic>[],
      }));
    }));
    Uri? opened;
    await tester.pumpWidget(ProviderScope(overrides: [
      apiClientProvider.overrideWithValue(api),
      savedPropertiesProvider.overrideWith((ref) async => []),
      openMapsProvider.overrideWithValue((uri) async { opened = uri; return false; }),
    ], child: const MaterialApp(home: PropertyDetails(id: 'property-1'))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('12 Road & Lane, OMR, Chennai'));
    await tester.pumpAndSettle();
    expect(opened!.host, 'www.google.com');
    expect(opened!.queryParameters['query'], '12 Road & Lane, OMR, Chennai');
    expect(find.text('Unable to open Maps on this device.'), findsOneWidget);
  });

  testWidgets('cancelling a pending request requires confirmation', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = ApiClient(TokenStorage());
    var cancelled = false;
    var calls = 0;
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      expect(request.path, '/customer/bookings/booking-1/cancel');
      calls++;
      cancelled = true;
      handler.resolve(Response(requestOptions: request, statusCode: 200));
    }));
    await tester.pumpWidget(ProviderScope(overrides: [
      apiClientProvider.overrideWithValue(api),
      bookingsProvider.overrideWith((ref) async => cancelled ? [] : [
        {'id': 'booking-1', 'status': 'PENDING', 'propertyName': 'Test PG', 'roomName': 'Shared', 'bedLabel': 'Bed A'},
      ]),
    ], child: const MaterialApp(home: CustomerBookings())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel request'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel request?'), findsOneWidget);
    expect(find.text('Test PG · Shared · Bed A'), findsOneWidget);
    await tester.tap(find.text('Keep request'));
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.text('Test PG'), findsOneWidget);
    await tester.tap(find.text('Cancel request'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.text('Cancel request?'), findsNothing);
    await tester.tap(find.text('Cancel request'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel request'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('No bookings yet'), findsOneWidget);
  });

  testWidgets('shows an error when confirmed cancellation fails', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = ApiClient(TokenStorage());
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      handler.reject(DioException(requestOptions: request,
        response: Response(requestOptions: request, statusCode: 409),
        type: DioExceptionType.badResponse));
    }));
    await tester.pumpWidget(ProviderScope(overrides: [
      apiClientProvider.overrideWithValue(api),
      bookingsProvider.overrideWith((ref) async => [
        {'id': 'booking-1', 'status': 'PENDING', 'propertyName': 'Test PG', 'roomName': 'Shared', 'bedLabel': 'Bed A'},
      ]),
    ], child: const MaterialApp(home: CustomerBookings())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel request'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel request'));
    await tester.pumpAndSettle();
    expect(find.text('This request conflicts with existing data.'), findsOneWidget);
    expect(find.text('Test PG'), findsOneWidget);
  });

  testWidgets('property gallery selects photos by thumbnail and swipe', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues({});
    final api = ApiClient(TokenStorage());
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      handler.resolve(Response(requestOptions: request, statusCode: 200, data: {
        'name': 'Test PG', 'address': 'Road', 'area': 'Area', 'city': 'City',
        'description': 'A room', 'rooms': <Map<String, dynamic>>[], 'availableBeds': <Map<String, dynamic>>[],
        'photos': [{'id': 'first'}, {'id': 'second'}, {'id': 'third'}],
      }));
    }));
    final image = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLttAAAAABJRU5ErkJggg==');
    await tester.pumpWidget(ProviderScope(overrides: [
      apiClientProvider.overrideWithValue(api),
      savedPropertiesProvider.overrideWith((ref) async => []),
      photoBytesProvider.overrideWith((ref, path) async => image),
    ], child: const MaterialApp(home: PropertyDetails(id: 'property-1'))));
    await tester.pumpAndSettle();
    Semantics thumbnail(int index) => tester.widget<Semantics>(find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == 'Show photo $index'));
    expect(thumbnail(1).properties.selected, isTrue);
    await tester.ensureVisible(find.byTooltip('Show photo 3'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Show photo 3'));
    await tester.pumpAndSettle();
    expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, 2);
    expect(thumbnail(3).properties.selected, isTrue);
    await tester.drag(find.byType(PageView), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, 1);
    expect(thumbnail(2).properties.selected, isTrue);
  });

  testWidgets('customer tabs keep saved stays and bookings accessible on a narrow device', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(overrides: [
      propertiesProvider.overrideWith((ref) async => []),
      amenitiesProvider.overrideWith((ref) async => []),
      savedPropertiesProvider.overrideWith((ref) async => []),
      bookingsProvider.overrideWith((ref) async => []),
    ], child: MaterialApp(theme: AppTheme.light, home: const CustomerShell())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Saved'));
    await tester.pumpAndSettle();
    expect(find.text('Saved PGs'), findsOneWidget);
    await tester.tap(find.text('Bookings'));
    await tester.pumpAndSettle();
    expect(find.text('Your bookings'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('quick availability filter submits the selected filter', (tester) async {
    String? requestedPath;
    await tester.pumpWidget(ProviderScope(overrides: [
      propertiesProvider.overrideWith((ref) async => []),
      amenitiesProvider.overrideWith((ref) async => []),
      searchPropertiesProvider.overrideWith((ref, path) async {
        requestedPath = path;
        return [];
      }),
    ], child: const MaterialApp(home: CustomerHomeScreen())));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Available beds'), 150, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Available beds'));
    await tester.pumpAndSettle();
    expect(Uri.parse(requestedPath!).queryParameters['availableOnly'], 'true');
  });

  testWidgets('searches after typing and discards unapplied filter changes', (tester) async {
    String? requestedPath;
    await tester.pumpWidget(ProviderScope(overrides: [
      propertiesProvider.overrideWith((ref) async => []),
      amenitiesProvider.overrideWith((ref) async => []),
      searchPropertiesProvider.overrideWith((ref, path) async {
        requestedPath = path;
        return [];
      }),
    ], child: const MaterialApp(home: CustomerHomeScreen())));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Chennai');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(Uri.parse(requestedPath!).queryParameters['query'], 'Chennai');
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Available beds only'));
    await tester.tap(find.byTooltip('Close filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, 'Available beds only')).value, isFalse);
    await tester.tap(find.text('Apply filters'));
    await tester.pumpAndSettle();
    expect(Uri.parse(requestedPath!).queryParameters.containsKey('availableOnly'), isFalse);
  });

  testWidgets('keeps the search field available while results are loading', (tester) async {
    final results = Completer<List<Json>>();
    await tester.pumpWidget(ProviderScope(overrides: [
      propertiesProvider.overrideWith((ref) async => []),
      amenitiesProvider.overrideWith((ref) async => []),
      searchPropertiesProvider.overrideWith((ref, path) => results.future),
    ], child: const MaterialApp(home: CustomerHomeScreen())));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Chennai');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Chennai'), findsOneWidget);
    results.complete([]);
    await tester.pumpAndSettle();
  });

  testWidgets('invoice cards offer checkout only for outstanding invoices', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      invoicesProvider.overrideWith((ref) async => [
        {'id': 'unpaid', 'invoiceNumber': 'INV-1', 'status': 'UNPAID', 'balance': 500, 'totalAmount': 500, 'dueDate': '2026-01-01'},
        {'id': 'paid', 'invoiceNumber': 'INV-2', 'status': 'PAID', 'balance': 0, 'totalAmount': 900, 'dueDate': '2026-01-02'},
      ]),
    ], child: const MaterialApp(home: CustomerInvoices())));
    await tester.pumpAndSettle();
    expect(find.text('INV-1'), findsOneWidget);
    expect(find.text('₹500'), findsOneWidget);
    expect(find.text('₹900'), findsOneWidget);
    expect(find.text('Test checkout'), findsOneWidget);
  });

  testWidgets('sends location, rent, availability and amenity filters to the server', (tester) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? requestedPath;
    await tester.pumpWidget(ProviderScope(overrides: [
      propertiesProvider.overrideWith((ref) async => []),
      amenitiesProvider.overrideWith((ref) async => [
        {'code': 'wifi', 'name': 'Wi-Fi'}, {'code': 'parking', 'name': 'Parking'},
      ]),
      searchPropertiesProvider.overrideWith((ref, path) async {
        requestedPath = path;
        return [];
      }),
    ], child: const MaterialApp(home: CustomerHomeScreen())));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Search area, city or property'), 'Chennai');
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Maximum monthly rent (INR)'), '6000');
    await tester.tap(find.text('Available beds only'));
    final wifi = find.descendant(of: find.byType(CheckboxListTile), matching: find.text('Wi-Fi'));
    final parking = find.descendant(of: find.byType(CheckboxListTile), matching: find.text('Parking'));
    await tester.tap(wifi);
    await tester.tap(parking);
    await tester.ensureVisible(find.text('Apply filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply filters'));
    await tester.pumpAndSettle();
    final params = Uri.parse(requestedPath!).queryParameters;
    expect(params['query'], 'Chennai');
    expect(params['maxRent'], '6000');
    expect(params['availableOnly'], 'true');
    expect(Uri.parse(requestedPath!).queryParametersAll['amenity'], containsAll(['wifi', 'parking']));
  });

  testWidgets('loads another page using the active search filters', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = ApiClient(TokenStorage());
    Uri? pageUri;
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      pageUri = request.uri;
      handler.resolve(Response(requestOptions: request, statusCode: 200, data: [
        {'id': 'last', 'name': 'Last PG', 'area': 'OMR', 'city': 'Chennai', 'availableBeds': 1},
      ]));
    }));
    await tester.pumpWidget(ProviderScope(overrides: [
      apiClientProvider.overrideWithValue(api),
      amenitiesProvider.overrideWith((ref) async => []),
      savedPropertiesProvider.overrideWith((ref) async => []),
      propertiesProvider.overrideWith((ref) async => []),
      searchPropertiesProvider.overrideWith((ref, path) async => [
        for (var i = 0; i < 50; i++)
          {'id': '$i', 'name': 'PG $i', 'area': 'OMR', 'city': 'Chennai', 'availableBeds': 1},
      ]),
    ], child: const MaterialApp(home: CustomerHomeScreen())));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Chennai');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Load more'), 500,
      scrollable: find.byType(Scrollable).first, maxScrolls: 100);
    await tester.ensureVisible(find.text('Load more'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(pageUri!.queryParameters['query'], 'Chennai');
    expect(pageUri!.queryParameters['offset'], '50');
    expect(find.text('Last PG'), findsOneWidget);
    expect(find.text('Load more'), findsNothing);
  });

  testWidgets('saves and removes a property for the current user', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'pg_connect_access_token': 'token'});
    final api = ApiClient(TokenStorage());
    bool saved = false;
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      if (request.path == '/properties/property-1') {
        handler.resolve(Response(requestOptions: request,statusCode: 200,data: {
          'name': 'Test PG', 'address': 'Test Road', 'area': 'OMR', 'city': 'Chennai',
          'description': 'A room', 'rooms': [], 'availableBeds': [],
        }));
      } else if (request.path == '/customer/saved-properties/property-1') {
        expect(request.headers['Authorization'], 'Bearer token');
        saved = request.method == 'POST';
        handler.resolve(Response(requestOptions: request,statusCode: 200));
      } else {
        handler.reject(DioException(requestOptions: request));
      }
    }));
    await tester.pumpWidget(ProviderScope(overrides: [
      apiClientProvider.overrideWithValue(api),
      savedPropertiesProvider.overrideWith((ref) async => saved ? [{'id':'property-1'}] : []),
    ], child: const MaterialApp(home: PropertyDetails(id: 'property-1'))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Save PG'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Save PG'));
    await tester.pumpAndSettle();
    expect(saved, isTrue);
    await tester.ensureVisible(find.byTooltip('Remove from saved'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove from saved'));
    await tester.pumpAndSettle();
    expect(saved, isFalse);
  });

  testWidgets('saves a property directly from its discovery card', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'pg_connect_access_token': 'token'});
    final api = ApiClient(TokenStorage());
    var saved = false;
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      if (request.path == '/customer/saved-properties/property-1') {
        expect(request.method, saved ? 'DELETE' : 'POST');
        saved = !saved;
        handler.resolve(Response(requestOptions: request, statusCode: 200));
      } else {
        handler.reject(DioException(requestOptions: request));
      }
    }));
    await tester.pumpWidget(ProviderScope(overrides: [
      apiClientProvider.overrideWithValue(api),
      amenitiesProvider.overrideWith((ref) async => []),
      savedPropertiesProvider.overrideWith((ref) async => saved ? [{'id': 'property-1'}] : []),
      propertiesProvider.overrideWith((ref) async => [
        {'id': 'property-1', 'name': 'Test PG', 'area': 'OMR', 'city': 'Chennai',
          'startingRent': 8000, 'availableBeds': 1},
      ]),
    ], child: const MaterialApp(home: CustomerHomeScreen())));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byTooltip('Save PG'), 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byTooltip('Save PG'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Save PG'));
    await tester.pumpAndSettle();
    expect(saved, isTrue);
    await tester.tap(find.byTooltip('Remove from saved'));
    await tester.pumpAndSettle();
    expect(saved, isFalse);
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('discovery remains usable on a narrow $platform viewport', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(ProviderScope(overrides: [
        amenitiesProvider.overrideWith((ref) async => []),
        savedPropertiesProvider.overrideWith((ref) async => []),
        propertiesProvider.overrideWith((ref) async => [
          {'id': 'one', 'name': 'First PG', 'area': 'OMR', 'city': 'Chennai', 'startingRent': 8000, 'availableBeds': 1},
        ]),
        searchPropertiesProvider.overrideWith((ref, path) async => [
          {'id': 'one', 'name': 'First PG', 'area': 'OMR', 'city': 'Chennai', 'startingRent': 8000, 'availableBeds': 1},
        ]),
      ], child: MaterialApp(theme: AppTheme.light.copyWith(platform: platform), home: const CustomerHomeScreen())));
      await tester.pumpAndSettle();
      expect(find.text('Find your\nkind of home.', findRichText: true), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Chennai');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('First PG'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('First PG'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('applies and clears search against the server', (tester) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final first = {'id': 'one', 'name': 'First PG', 'area': 'OMR', 'city': 'Chennai', 'startingRent': 8000, 'availableBeds': 1};
    final second = {'id': 'two', 'name': 'Second PG', 'area': 'Whitefield', 'city': 'Bengaluru', 'startingRent': 9000, 'availableBeds': 2};
    await tester.pumpWidget(ProviderScope(overrides: [
      amenitiesProvider.overrideWith((ref) async => []),
      savedPropertiesProvider.overrideWith((ref) async => []),
      propertiesProvider.overrideWith((ref) async => [first, second]),
      searchPropertiesProvider.overrideWith((ref, path) async {
        final term = Uri.parse(path).queryParameters['query'];
        return term == 'whitefield' ? [second] : term == 'not found' ? [] : [first, second];
      }),
    ], child: const MaterialApp(home: CustomerHomeScreen())));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'whitefield');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('First PG'), findsNothing);
    expect(find.text('Second PG'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'not found');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('No places match your search.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('First PG'), findsOneWidget);
  });

  testWidgets('reviews food pricing and refund terms before submitting a request', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    FlutterSecureStorage.setMockInitialValues({'pg_connect_access_token': 'token'});
    final api = ApiClient(TokenStorage());
    var requests = 0;
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      if (request.path == '/properties/property-1') {
        handler.resolve(Response(requestOptions: request, statusCode: 200, data: {
          'name': 'Test PG', 'address': 'Test Road', 'area': 'OMR', 'city': 'Chennai',
          'description': 'A room', 'rooms': [{
            'id': 'room-1', 'name': '101', 'monthlyRent': 8000, 'monthlyRentWithFood': 10000,
            'advanceAmount': 15000, 'refundableAdvance': 12000, 'nonRefundableReason': 'Administration fee',
            'refundTerms': 'Refund within 14 days after checkout, subject to damage deductions.', 'pricingVersion': 4,
          }],
          'availableBeds': [{'id': 'bed-1', 'roomId': 'room-1', 'label': 'A'}],
        }));
      } else if (request.path == '/customer/bookings') {
        expect(request.headers['Authorization'], 'Bearer token');
        requests++;
        expect(request.data, {'bedId': 'bed-1', 'withFood': true, 'pricingVersion': 4});
        handler.resolve(Response(requestOptions: request, statusCode: 200, data: {'id': 'booking-1', 'status': 'PENDING'}));
      } else {
        handler.reject(DioException(requestOptions: request));
      }
    }));
    await tester.pumpWidget(ProviderScope(overrides: [
      apiClientProvider.overrideWithValue(api),
      savedPropertiesProvider.overrideWith((ref) async => []),
      amenitiesProvider.overrideWith((ref) async => []),
      propertiesProvider.overrideWith((ref) async => [
        {'id': 'property-1', 'name': 'Test PG', 'area': 'OMR', 'city': 'Chennai',
          'startingRent': 8000, 'availableBeds': 1},
      ]),
    ], child: const MaterialApp(home: CustomerHomeScreen())));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Test PG'), 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Test PG'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test PG'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Request'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('101'), findsOneWidget);
    expect(find.text('A'), findsOneWidget);
    await tester.ensureVisible(find.text('Request'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Request'));
    await tester.pumpAndSettle();
    expect(find.text('Review your request'), findsOneWidget);
    expect(requests, 0);
    expect(find.text('₹12000.00'), findsWidgets);
    expect(find.text('₹3000.00'), findsWidgets);
    await tester.ensureVisible(find.text('Keep browsing'));
    await tester.tap(find.text('Keep browsing'));
    await tester.pumpAndSettle();
    expect(requests, 0);
    await tester.tap(find.text('Request'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(SegmentedButton<bool>), matching: find.text('With food')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(BottomSheet), matching: find.text('₹10000.00 / month')), findsOneWidget);
    await tester.ensureVisible(find.text('Confirm request'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm request'));
    await tester.pumpAndSettle();
    expect(find.text('Booking requested; awaiting owner approval.'), findsOneWidget);
    expect(find.text('Requested'), findsOneWidget);
    expect(find.text('Awaiting owner approval'), findsOneWidget);
    expect(find.text('Request'), findsNothing);
    expect(requests, 1);
  });

  testWidgets('booking details show saved food choice and advance breakdown', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      bookingsProvider.overrideWith((ref) async => [{
        'id': 'booking-1', 'propertyName': 'Test PG', 'roomName': 'Shared', 'bedLabel': 'A', 'status': 'APPROVED',
        'withFood': true, 'monthlyRent': 10000, 'advanceAmount': 15000, 'refundableAdvance': 12000,
        'nonRefundableReason': 'Administration fee', 'refundTerms': 'Refund within 14 days after checkout.',
      }]),
    ], child: const MaterialApp(home: CustomerBookings())));
    await tester.pumpAndSettle();
    expect(find.text('With food'), findsOneWidget);
    expect(find.text('₹10000.00 / month'), findsOneWidget);
    expect(find.text('₹15000.00'), findsOneWidget);
    expect(find.text('₹12000.00'), findsOneWidget);
    expect(find.text('₹3000.00'), findsOneWidget);
    expect(find.text('Refund within 14 days after checkout.'), findsOneWidget);
  });

  testWidgets('changed pricing refreshes details and requires a new confirmation', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = ApiClient(TokenStorage());
    var requests = 0;
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      if (request.path.startsWith('/properties/')) {
        handler.resolve(Response(requestOptions: request, statusCode: 200, data: {
          'name': 'Test PG', 'address': 'Road', 'area': 'OMR', 'city': 'Chennai', 'description': '',
          'rooms': [{'id': 'room', 'name': 'Shared', 'monthlyRent': requests == 0 ? 8000 : 9000,
            'pricingVersion': requests}],
          'availableBeds': [{'id': 'bed', 'roomId': 'room', 'label': 'A'}],
        }));
      } else {
        requests++;
        handler.reject(DioException(requestOptions: request, type: DioExceptionType.badResponse,
          response: Response(requestOptions: request, statusCode: 409, data: {'code': 'PRICING_CHANGED'})));
      }
    }));
    await tester.pumpWidget(ProviderScope(overrides: [
      apiClientProvider.overrideWithValue(api),
      savedPropertiesProvider.overrideWith((ref) async => []),
    ], child: const MaterialApp(home: PropertyDetails(id: 'property'))));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Request'), 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Request'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Request'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm request'));
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(find.text('Pricing changed. Review the refreshed property details before requesting again.'), findsOneWidget);
    expect(find.text('Requested'), findsNothing);
    expect(find.text('₹9000.00 / month'), findsOneWidget);
  });

  testWidgets('restores pending state on reopening and leaves failed requests available', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'pg_connect_access_token': 'token'});
    final api = ApiClient(TokenStorage());
    var pending = true;
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      if (request.path == '/properties/property-1') {
        handler.resolve(Response(requestOptions: request, statusCode: 200, data: {
          'name': 'Test PG', 'address': 'Test Road', 'area': 'OMR', 'city': 'Chennai',
          'description': 'A room', 'rooms': [{'id': 'room-1', 'name': 'Shared Room', 'monthlyRent': 8000, 'pricingVersion': 0}],
          'availableBeds': [{'id': 'bed-1', 'roomId': 'room-1', 'label': 'Bed 1'}],
          'requestedBedIds': pending ? ['bed-1'] : <String>[],
        }));
      } else if (request.path == '/customer/bookings') {
        handler.reject(DioException(requestOptions: request,
          response: Response(requestOptions: request, statusCode: 409),
          type: DioExceptionType.badResponse));
      } else {
        handler.reject(DioException(requestOptions: request));
      }
    }));
    Widget screen(Key key) => ProviderScope(overrides: [
      apiClientProvider.overrideWithValue(api),
      savedPropertiesProvider.overrideWith((ref) async => []),
    ], child: MaterialApp(home: PropertyDetails(key: key, id: 'property-1')));

    await tester.pumpWidget(screen(const ValueKey('first')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Requested'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Shared Room'), findsOneWidget);
    expect(find.text('Bed 1'), findsOneWidget);
    expect(find.text('Request'), findsNothing);

    pending = false;
    await tester.pumpWidget(screen(const ValueKey('reopened')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Request'), 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Request'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Request'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm request'));
    await tester.pumpAndSettle();
    expect(find.text('Request'), findsOneWidget);
    expect(find.text('Requested'), findsNothing);
    expect(find.text('This request conflicts with existing data.'), findsOneWidget);
  });

  testWidgets('blocks other beds immediately and after reopening a pending request', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'pg_connect_access_token': 'token'});
    final api = ApiClient(TokenStorage());
    var pending = false;
    var requests = 0;
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      if (request.path == '/properties/property-1') {
        handler.resolve(Response(requestOptions: request, statusCode: 200, data: {
          'name': 'Test PG', 'address': 'Road', 'area': 'OMR', 'city': 'Chennai',
          'description': 'A room', 'rooms': [{'id': 'room-1', 'name': 'Shared', 'monthlyRent': 8000, 'pricingVersion': 0}],
          'availableBeds': [
            {'id': 'bed-1', 'roomId': 'room-1', 'label': 'Bed 1'},
            {'id': 'bed-2', 'roomId': 'room-1', 'label': 'Bed 2'},
          ],
          'requestedBedIds': pending ? ['bed-1'] : <String>[],
          'activeBookings': pending ? [
            {'id': 'booking', 'status': 'PENDING', 'bedId': 'bed-1', 'bedLabel': 'Bed 1', 'roomName': 'Shared'},
          ] : <Map<String, dynamic>>[],
        }));
      } else if (request.path == '/customer/bookings') {
        pending = true;
        requests++;
        handler.resolve(Response(requestOptions: request, statusCode: 200, data: {'id': 'booking'}));
      } else {
        handler.reject(DioException(requestOptions: request));
      }
    }));
    Widget screen(Key key) => ProviderScope(overrides: [
      apiClientProvider.overrideWithValue(api),
      savedPropertiesProvider.overrideWith((ref) async => []),
    ], child: MaterialApp(home: PropertyDetails(key: key, id: 'property-1')));

    await tester.pumpWidget(screen(const ValueKey('first')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Request').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Request').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm request'));
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(find.text('Requested'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Request')).onPressed, isNull);
    expect(find.text('One bed per property'), findsOneWidget);

    await tester.pumpWidget(screen(const ValueKey('reopened')));
    await tester.pumpAndSettle();
    expect(find.text('Shared · Bed 1 · Requested'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Request'), 150, scrollable: find.byType(Scrollable).first);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Request')).onPressed, isNull);
    pending = false;
    await tester.pumpWidget(screen(const ValueKey('cancelled')));
    await tester.pumpAndSettle();
    expect(find.text('One bed per property'), findsNothing);
    await tester.scrollUntilVisible(find.text('Request').first, 150, scrollable: find.byType(Scrollable).first);
    expect(find.text('Request'), findsNWidgets(2));
  });

  testWidgets('an approved booking blocks available beds at that property', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = ApiClient(TokenStorage());
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      handler.resolve(Response(requestOptions: request, statusCode: 200, data: {
        'name': 'Test PG', 'address': 'Road', 'area': 'OMR', 'city': 'Chennai', 'description': 'A room',
        'rooms': [{'id': 'room-1', 'name': 'Shared', 'monthlyRent': 8000, 'pricingVersion': 0}],
        'availableBeds': [{'id': 'bed-2', 'roomId': 'room-1', 'label': 'Bed 2'}],
        'requestedBedIds': <String>[],
        'activeBookings': [{'id': 'booking', 'status': 'APPROVED', 'bedId': 'bed-1', 'bedLabel': 'Bed 1', 'roomName': 'Shared'}],
      }));
    }));
    await tester.pumpWidget(ProviderScope(overrides: [
      apiClientProvider.overrideWithValue(api),
      savedPropertiesProvider.overrideWith((ref) async => []),
    ], child: const MaterialApp(home: PropertyDetails(id: 'property-1'))));
    await tester.pumpAndSettle();
    expect(find.text('Shared · Bed 1 · Approved'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Request'), 150, scrollable: find.byType(Scrollable).first);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Request')).onPressed, isNull);
  });

  testWidgets('refreshes property state after a concurrent booking conflict', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = ApiClient(TokenStorage());
    var pending = false;
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      if (request.path == '/properties/property-1') {
        handler.resolve(Response(requestOptions: request, statusCode: 200, data: {
          'name': 'Test PG', 'address': 'Road', 'area': 'OMR', 'city': 'Chennai', 'description': 'A room',
          'rooms': [{'id': 'room-1', 'name': 'Shared', 'monthlyRent': 8000, 'pricingVersion': 0}],
          'availableBeds': [
            {'id': 'bed-1', 'roomId': 'room-1', 'label': 'Bed 1'},
            {'id': 'bed-2', 'roomId': 'room-1', 'label': 'Bed 2'},
          ],
          'requestedBedIds': pending ? ['bed-1'] : <String>[],
          'activeBookings': pending ? [
            {'id': 'booking', 'status': 'PENDING', 'bedId': 'bed-1', 'bedLabel': 'Bed 1', 'roomName': 'Shared'},
          ] : <Map<String, dynamic>>[],
        }));
      } else {
        pending = true;
        handler.reject(DioException(requestOptions: request,
          response: Response(requestOptions: request, statusCode: 409, data: {'code': 'ACTIVE_BOOKING_EXISTS'}),
          type: DioExceptionType.badResponse));
      }
    }));
    await tester.pumpWidget(ProviderScope(overrides: [
      apiClientProvider.overrideWithValue(api),
      savedPropertiesProvider.overrideWith((ref) async => []),
    ], child: const MaterialApp(home: PropertyDetails(id: 'property-1'))));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Request').first, 150, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Request').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Request').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm request'));
    await tester.pumpAndSettle();
    expect(find.text('One bed per property'), findsOneWidget);
    expect(find.text('Shared · Bed 1 · Requested'), findsOneWidget);
  });
}
