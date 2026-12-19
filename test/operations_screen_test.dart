import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pg_connect/core/api/api_client.dart';
import 'package:pg_connect/core/auth/token_storage.dart';
import 'package:pg_connect/features/operations/operations_screens.dart';
import 'dart:convert';
import 'dart:typed_data';

void main() {
  ApiClient api(Object? Function(RequestOptions) response) {
    FlutterSecureStorage.setMockInitialValues({});
    final client = ApiClient(TokenStorage());
    client.dio.interceptors.add(InterceptorsWrapper(
        onRequest: (request, handler) => handler.resolve(Response(
            requestOptions: request,
            statusCode: 200,
            data: response(request)))));
    return client;
  }

  Widget app(ApiClient api, Widget screen) => ProviderScope(overrides: [
        apiClientProvider.overrideWithValue(api),
      ], child: MaterialApp(home: screen));

  testWidgets('inbox marks all read and explicitly reports unconfigured push',
      (tester) async {
    var read = false;
    final client = api((request) {
      if (request.path == '/notifications/read-all') {
        read = true;
        return null;
      }
      return {
        'items': [
          {
            'id': 'notice-1',
            'kind': 'BOOKING',
            'title': 'Booking update',
            'body': 'Booking confirmed',
            'readAt': read ? '2026-12-19' : null,
            'createdAt': '2026-12-19'
          },
        ],
        'unreadCount': read ? 0 : 1,
        'pushConfigured': false
      };
    });
    await tester.pumpWidget(app(client, const InboxScreen()));
    await tester.pumpAndSettle();
    expect(find.text('1 unread updates'), findsOneWidget);
    await tester.tap(find.text('Mark all read'));
    await tester.pumpAndSettle();
    expect(read, isTrue);
    expect(find.text('0 unread updates'), findsOneWidget);
    await tester.tap(find.text('Enable device notifications'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Device push is not configured on the backend'),
        findsOneWidget);
  });

  testWidgets(
      'support ticket sends validated fields and opens real conversation',
      (tester) async {
    Map? submitted;
    final client = api((request) {
      if (request.method == 'POST') {
        submitted = request.data as Map;
        return {'id': 'ticket-1'};
      }
      return {
        'subject': 'Refund help',
        'category': 'BOOKING',
        'status': 'OPEN',
        'messages': []
      };
    });
    await tester.pumpWidget(app(client, const NewTicketScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open ticket'));
    await tester.pumpAndSettle();
    expect(submitted, isNull);
    expect(find.text('Enter a subject'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(0), 'Refund help');
    await tester.enterText(
        find.byType(TextFormField).at(1), 'Please check my refund');
    await tester.ensureVisible(find.text('Open ticket'));
    await tester.tap(find.text('Open ticket'));
    await tester.pumpAndSettle();
    expect(submitted?['subject'], 'Refund help');
    expect(submitted?['message'], 'Please check my refund');
    expect(find.text('Support conversation'), findsOneWidget);
  });

  testWidgets(
      'deletion remains pending and communicates retained financial records',
      (tester) async {
    final client = api((request) => {
          'requests': [
            {'status': 'PENDING', 'reviewNote': null}
          ],
          'blockers': {'activeBookings': 1},
          'policy':
              'Personal data is anonymized; required financial records are retained.',
        });
    await tester.pumpWidget(app(client, const AccountDeletionScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Awaiting admin review'), findsOneWidget);
    expect(
        find.textContaining('financial records are retained'), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Request deletion'))
            .onPressed,
        isNull);
  });

  testWidgets(
      'receipt detail is fetched from scoped server endpoint and labelled test',
      (tester) async {
    String? path;
    final client = api((request) {
      path = request.path;
      return {
        'id': 'receipt-1',
        'kind': 'PAYMENT',
        'currency': 'INR',
        'amount': 15000,
        'reference': 'pay_verified',
        'status': 'VERIFIED',
        'testMode': true,
        'recordedAt': '2026-12-19',
        'description': 'Marina Garden PG'
      };
    });
    await tester.pumpWidget(
        app(client, const ReceiptScreen(kind: 'PAYMENT', id: 'receipt-1')));
    await tester.pumpAndSettle();
    expect(path, '/receipts/PAYMENT/receipt-1');
    expect(find.text('TEST MODE'), findsOneWidget);
    expect(find.textContaining('Not a GST tax invoice'), findsOneWidget);
    expect(find.text('Share / save PDF'), findsOneWidget);
    Map? exported;
    const printing = MethodChannel('net.nfet.printing');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(printing,
        (call) async {
      if (call.method == 'sharePdf') {
        exported = call.arguments as Map;
        return 1;
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(printing, null));
    await tester.ensureVisible(find.text('Share / save PDF'));
    await tester.tap(find.text('Share / save PDF'));
    await tester.pumpAndSettle();
    expect(exported?['name'], 'pg-connect-PAYMENT-receipt-1.pdf');
    final bytes = exported?['doc'] as Uint8List;
    expect(ascii.decode(bytes.take(4).toList()), '%PDF');
  });
}
