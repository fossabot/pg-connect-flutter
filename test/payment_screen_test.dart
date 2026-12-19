import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pg_connect/core/api/api_client.dart';
import 'package:pg_connect/core/auth/token_storage.dart';
import 'package:pg_connect/features/payments/rent_payment_screen.dart';
import 'package:pg_connect/features/payments/razorpay_checkout_screen.dart';
import 'package:pg_connect/core/api/data_providers.dart';
import 'package:pg_connect/features/owner/marketplace_tools.dart';

void main() {
  Json checkout({String status = 'OPEN', String bookingStatus = 'PAYMENT_PENDING'}) => {
    'id': 'checkout-1', 'bookingId': 'booking-1', 'status': status, 'bookingStatus': bookingStatus,
    'amount': 15000, 'gatewayOrderId': 'order_test', 'keyId': 'rzp_test_mock', 'testMode': true,
    'testCheckoutEnabled': true, 'expiresAt': DateTime.now().add(const Duration(minutes: 10)).toIso8601String(),
    'refunds': <dynamic>[],
  };
  testWidgets('Razorpay callback never confirms a bed without server verification', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = ApiClient(TokenStorage());
    var verified = false, launched = false;
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) =>
      handler.resolve(Response(requestOptions: request, statusCode: 200,
        data: checkout(status: verified ? 'PAID' : 'OPEN', bookingStatus: verified ? 'APPROVED' : 'PAYMENT_PENDING')))));
    await tester.pumpWidget(ProviderScope(overrides: [
      apiClientProvider.overrideWithValue(api),
      razorpayLauncherProvider.overrideWithValue((options) async {
        launched = true; expect(options['amount'], 1500000); expect(options['order_id'], 'order_test');
      }),
    ], child: const MaterialApp(home: RazorpayCheckoutScreen(checkoutId: 'checkout-1'))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Pay in Razorpay test mode'));
    await tester.tap(find.text('Pay in Razorpay test mode'));
    await tester.pumpAndSettle();
    expect(launched, isTrue);
    expect(find.textContaining('Payment not yet verified'), findsOneWidget);
    expect(find.textContaining('Bed confirmed'), findsNothing);
    verified = true;
    await tester.ensureVisible(find.text('Check payment / refund status'));
    await tester.tap(find.text('Check payment / refund status'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Bed confirmed; no owner approval needed'), findsOneWidget);
  });
  testWidgets('uncertain order creation retries the same persistent checkout key', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = ApiClient(TokenStorage());
    final keys = <String>[];
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      keys.add(request.data['idempotencyKey'] as String);
      if (keys.length == 1) {
        handler.reject(DioException(requestOptions: request, type: DioExceptionType.connectionTimeout));
      } else {
        handler.resolve(Response(requestOptions: request, statusCode: 200, data: checkout()));
      }
    }));
    await tester.pumpWidget(ProviderScope(overrides: [apiClientProvider.overrideWithValue(api)],
      child: const MaterialApp(home: RazorpayCheckoutScreen(booking: {
        'bedId': 'bed-1', 'withFood': false, 'pricingVersion': 1, 'moveInDate': '2026-12-20',
      }))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry checkout'));
    await tester.pumpAndSettle();
    expect(keys, hasLength(2)); expect(keys[0], keys[1]);
    expect(find.textContaining('Payment not yet verified'), findsOneWidget);
  });
  testWidgets('expired payment hold cannot launch checkout and displays pending refund', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = ApiClient(TokenStorage());
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      final data = checkout(status: 'PAID', bookingStatus: 'CANCELLED')
        ..['expiresAt'] = DateTime.now().subtract(const Duration(minutes: 1)).toIso8601String()
        ..['refunds'] = [{'amount': 15000, 'status': 'PENDING', 'reason': 'Late payment'}];
      handler.resolve(Response(requestOptions: request, statusCode: 200, data: data));
    }));
    await tester.pumpWidget(ProviderScope(overrides: [apiClientProvider.overrideWithValue(api)],
      child: const MaterialApp(home: RazorpayCheckoutScreen(checkoutId: 'checkout-1'))));
    await tester.pumpAndSettle();
    expect(find.text('Pay in Razorpay test mode'), findsNothing);
    expect(find.textContaining('This bed is not reserved'), findsOneWidget);
    expect(find.textContaining('PENDING'), findsOneWidget);
  });
  testWidgets('owner walk-in form reports a concurrent hold without claiming success', (tester) async {
    tester.view.physicalSize = const Size(360, 800); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize); addTearDown(tester.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues({});
    final api = ApiClient(TokenStorage());
    Json? submitted;
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      submitted = Map<String, dynamic>.from(request.data as Map);
      handler.reject(DioException(requestOptions: request, response: Response(requestOptions: request,
        statusCode: 409, data: {'detail': 'This bed is temporarily held for checkout'})));
    }));
    await tester.pumpWidget(ProviderScope(overrides: [
      apiClientProvider.overrideWithValue(api), ownerBookingsProvider.overrideWith((ref) async => []),
    ], child: const MaterialApp(home: WalkInBookingScreen(propertyId: 'property-1',
      room: {'name': '101', 'monthlyRent': 8000, 'advanceAmount': 1000, 'refundableAdvance': 1000, 'pricingVersion': 2},
      bed: {'bedId': 'bed-1', 'bedLabel': 'A'}))));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Resident name'), 'Walk-in resident');
    await tester.enterText(find.widgetWithText(TextFormField, 'Resident mobile number'), '+919123456789');
    await tester.scrollUntilVisible(find.text('Register walk-in and allocate bed'), 250,
      scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Register walk-in and allocate bed'));
    await tester.tap(find.text('Register walk-in and allocate bed'));
    await tester.pumpAndSettle();
    expect(submitted?['amountPaid'], '1000'); expect(submitted?['pricingVersion'], 2);
    expect(submitted?['residentPhone'], '+919123456789');
    expect(find.textContaining('temporarily held for checkout'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('resumes an open order, checks server status and can cancel', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'pg_connect_access_token': 'token'});
    final api=ApiClient(TokenStorage());
    bool cancelled=false;
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      expect(request.headers['Authorization'], 'Bearer token');
      if (request.path == '/customer/rent/payments/active') {
        expect(request.queryParameters['invoiceId'], 'invoice-id');
        handler.resolve(Response(requestOptions: request,statusCode: 200,data: {
          'paymentOrderId': 'order-id','amount': 1000,'status': 'ACTIVE','paymentSessionId': 'test-secret',
        }));
      } else if (request.path == '/customer/rent/payments/order-id/reconcile') {
        handler.resolve(Response(requestOptions: request,statusCode: 200,data: {'status': 'ACTIVE'}));
      } else if (request.path == '/customer/rent/payments/order-id/cancel') {
        cancelled=true;
        handler.resolve(Response<void>(requestOptions: request,statusCode: 200));
      } else {
        handler.reject(DioException(requestOptions: request));
      }
    }));
    await tester.pumpWidget(ProviderScope(overrides: [apiClientProvider.overrideWithValue(api)],
      child: const MaterialApp(home: RentPaymentScreen(invoiceId: 'invoice-id',outstandingBalance: 2000))));
    await tester.pumpAndSettle();
    expect(find.text('Resume checkout'), findsOneWidget);
    await tester.tap(find.text('Check payment status'));
    await tester.pumpAndSettle();
    expect(find.text('Payment is not confirmed yet. Check status again later.'), findsOneWidget);
    await tester.tap(find.text('Cancel open payment'));
    await tester.pumpAndSettle();
    expect(cancelled, isTrue);
    expect(find.text('Payment cancelled.'), findsOneWidget);
    expect(find.text('Continue to Stripe'), findsOneWidget);
  }, skip: !stripeTestCheckout || !stripePublishableKey.startsWith('pk_test_'));
}
