import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/api/api_client.dart';
import '../../core/api/data_providers.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/notifications/push_notifications.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/async_view.dart';
import '../../shared/widgets/design_widgets.dart';
import '../customer/customer_shell.dart'
    show CustomerBookings, CustomerInvoices;
import '../owner/owner_shell.dart' show OwnerBookings;

final operationsDataProvider =
    FutureProvider.autoDispose.family<Json, String>((ref, path) async {
  final response = await ref.read(apiClientProvider).dio.get<Json>(path);
  if (response.data == null) {
    throw const FormatException('Missing operations response.');
  }
  return response.data!;
});

Future<void> openOperations(BuildContext context, Widget screen) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => screen));

Future<bool> confirmAction(
        BuildContext context, String title, String message) async =>
    await showDialog<bool>(
        context: context,
        builder: (context) =>
            AlertDialog(title: Text(title), content: Text(message), actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Confirm')),
            ])) ==
    true;

class InboxButton extends ConsumerWidget {
  const InboxButton({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    if (!auth.isAuthenticated || auth.userId == null) {
      return const SizedBox.shrink();
    }
    final data = ref.watch(operationsDataProvider('/notifications'));
    final count = (data.valueOrNull?['unreadCount'] as num?)?.toInt() ?? 0;
    return IconButton(
        tooltip: data.hasError
            ? 'Inbox unavailable - tap to retry'
            : 'Notifications',
        onPressed: () => openOperations(context, const InboxScreen()),
        icon: Badge(
            isLabelVisible: count > 0,
            label: Text(count > 99 ? '99+' : '$count'),
            child: const Icon(Icons.notifications_none)));
  }
}

class InboxScreen extends ConsumerStatefulWidget {
  const InboxScreen({super.key});
  @override
  ConsumerState<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends ConsumerState<InboxScreen> {
  bool busy = false;
  int revision = 0;
  Future<void> action(Future<void> Function() run) async {
    setState(() => busy = true);
    try {
      await run();
      ref.invalidate(operationsDataProvider('/notifications'));
      if (mounted) setState(() => revision++);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(apiError(e))));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(operationsDataProvider('/notifications'));
    return OperationsListScreen(
        key: ValueKey(revision),
        title: 'Your inbox',
        path: '/notifications',
        itemsKey: 'items',
        subtitle: 'Booking updates, refunds and rent reminders in one place.',
        header:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${data.valueOrNull?['unreadCount'] ?? '—'} unread updates'),
          Wrap(spacing: 8, children: [
            TextButton(
                onPressed: busy
                    ? null
                    : () => action(() => ref
                        .read(apiClientProvider)
                        .dio
                        .post<void>('/notifications/read-all')),
                child: const Text('Mark all read')),
            OutlinedButton.icon(
                icon: const Icon(Icons.phone_android),
                onPressed: busy
                    ? null
                    : () => action(() async {
                          if (data.valueOrNull?['pushConfigured'] != true) {
                            throw StateError(
                                'Device push is not configured on the backend. Your inbox still works.');
                          }
                          await ref.read(pushNotificationsProvider).enable();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content:
                                        Text('Device notifications enabled.')));
                          }
                        }),
                label: const Text('Enable device notifications')),
            TextButton(
                onPressed: busy
                    ? null
                    : () => action(
                        () => ref.read(pushNotificationsProvider).disable()),
                child: const Text('Disable on this device')),
          ]),
          if (data.valueOrNull?['pushConfigured'] == false)
            const Text(
                'Device push is awaiting Firebase configuration. In-app updates remain available.',
                style: TextStyle(color: AppTheme.muted)),
        ]),
        tile: (context, item, reload) => ListTile(
            leading: Icon(
                item['readAt'] == null
                    ? Icons.mark_email_unread_outlined
                    : Icons.drafts_outlined,
                color: AppTheme.forest),
            title: Text('${item['title']}'),
            subtitle: Text('${item['body']}\n${item['createdAt']}'),
            isThreeLine: true,
            onTap: () async {
              await action(() => ref
                  .read(apiClientProvider)
                  .dio
                  .post<void>('/notifications/${item['id']}/read'));
              reload();
              if (!context.mounted) return;
              switch (item['kind']) {
                case 'BOOKING':
                  await openOperations(
                      context,
                      ref.read(authControllerProvider).role == UserRole.owner
                          ? const OwnerBookings()
                          : const CustomerBookings());
                case 'RENT':
                  await openOperations(context, const CustomerInvoices());
                case 'SUPPORT':
                  await openOperations(
                      context, TicketScreen(id: item['resourceId'] as String));
                case 'PAYMENT':
                case 'REFUND':
                  await openOperations(context, const ReceiptsScreen());
                case 'ACCOUNT':
                  await openOperations(context, const AccountDeletionScreen());
                default:
                  await showDialog<void>(
                      context: context,
                      builder: (context) => AlertDialog(
                              title: Text('${item['title']}'),
                              content: Text('${item['body']}'),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.pop(context),
                                    child: const Text('Close'))
                              ]));
              }
            }));
  }
}

typedef OperationsTile = Widget Function(BuildContext, Json, VoidCallback);

class OperationsListScreen extends ConsumerStatefulWidget {
  const OperationsListScreen(
      {super.key,
      required this.title,
      required this.path,
      required this.tile,
      this.subtitle,
      this.header,
      this.itemsKey,
      this.action});
  final String title, path;
  final String? subtitle, itemsKey;
  final Widget? header, action;
  final OperationsTile tile;
  @override
  ConsumerState<OperationsListScreen> createState() =>
      _OperationsListScreenState();
}

class _OperationsListScreenState extends ConsumerState<OperationsListScreen> {
  final items = <Json>[];
  bool loading = true, more = true;
  String? error;
  int page = 0;
  @override
  void initState() {
    super.initState();
    load(reset: true);
  }

  Future<void> load({bool reset = false}) async {
    if (reset) {
      items.clear();
      page = 0;
      more = true;
    }
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final response = await ref
          .read(apiClientProvider)
          .dio
          .get<Object>(widget.path, queryParameters: {'page': page});
      final body = response.data;
      final raw = widget.itemsKey == null
          ? body
          : (body is Map ? body[widget.itemsKey] : null);
      if (raw is! List) {
        throw const FormatException('Invalid operations list response.');
      }
      final fetched =
          raw.map((item) => Map<String, dynamic>.from(item as Map)).toList();
      if (mounted) {
        setState(() {
          items.addAll(fetched);
          more = fetched.length == 50;
          page++;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = apiError(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(widget.title), actions: [
        if (widget.action != null) widget.action!,
        IconButton(
            tooltip: 'Refresh',
            onPressed: loading ? null : () => load(reset: true),
            icon: const Icon(Icons.refresh)),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        EditorialHeading(widget.title, subtitle: widget.subtitle),
        const SizedBox(height: 20),
        if (widget.header != null) ...[
          widget.header!,
          const SizedBox(height: 16)
        ],
        if (error != null)
          DesignPanel(
              child: Column(children: [
            Text(error!),
            TextButton(onPressed: () => load(), child: const Text('Retry')),
          ])),
        if (!loading && error == null && items.isEmpty)
          const EmptyPanel(
              icon: Icons.inbox_outlined,
              title: 'Nothing here yet',
              message: 'New activity will appear here.'),
        for (final item in items)
          Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: DesignPanel(
                  padding: EdgeInsets.zero,
                  child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(20),
                      clipBehavior: Clip.antiAlias,
                      child: widget.tile(
                          context, item, () => load(reset: true))))),
        if (loading) const Center(child: CircularProgressIndicator()),
        if (!loading && more && error == null)
          TextButton(onPressed: () => load(), child: const Text('Load more')),
      ]));
}

class SupportScreen extends ConsumerStatefulWidget {
  const SupportScreen({super.key});
  @override
  ConsumerState<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends ConsumerState<SupportScreen> {
  int revision = 0;
  @override
  Widget build(BuildContext context) => OperationsListScreen(
      key: ValueKey(revision),
      title: 'Help and support',
      path: '/support/tickets',
      subtitle: 'A clear conversation, from question to resolution.',
      header: AsyncView<Json>(
          value: ref.watch(operationsDataProvider('/support/contact')),
          retry: () =>
              ref.invalidate(operationsDataProvider('/support/contact')),
          builder: (contact) => DesignPanel(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text('${contact['message']}'),
                    Wrap(spacing: 8, children: [
                      if ((contact['phone'] as String).isNotEmpty)
                        TextButton.icon(
                            onPressed: () => _contact(
                                context,
                                Uri(
                                    scheme: 'tel',
                                    path: contact['phone'] as String)),
                            icon: const Icon(Icons.call_outlined),
                            label: Text(contact['phone'] as String)),
                      if ((contact['email'] as String).isNotEmpty)
                        TextButton.icon(
                            onPressed: () => _contact(
                                context,
                                Uri(
                                    scheme: 'mailto',
                                    path: contact['email'] as String)),
                            icon: const Icon(Icons.mail_outline),
                            label: Text(contact['email'] as String)),
                    ]),
                  ]))),
      action: IconButton(
          tooltip: 'New support ticket',
          icon: const Icon(Icons.add),
          onPressed: () async {
            await openOperations(context, const NewTicketScreen());
            if (mounted) setState(() => revision++);
          }),
      tile: (context, item, reload) => ListTile(
          title: Text('${item['subject']}'),
          subtitle: Text('${item['category']} · ${item['status']}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            await openOperations(
                context, TicketScreen(id: item['id'] as String));
            reload();
          }));
  Future<void> _contact(BuildContext context, Uri uri) async {
    try {
      if (!await launchUrl(uri)) {
        throw StateError(
            'No application is available to open this contact method.');
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(apiError(e))));
      }
    }
  }
}

class NewTicketScreen extends ConsumerStatefulWidget {
  const NewTicketScreen({super.key});
  @override
  ConsumerState<NewTicketScreen> createState() => _NewTicketScreenState();
}

class _NewTicketScreenState extends ConsumerState<NewTicketScreen> {
  final form = GlobalKey<FormState>();
  final subject = TextEditingController(), message = TextEditingController();
  String category = 'BOOKING';
  bool busy = false;
  @override
  void dispose() {
    subject.dispose();
    message.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      final response = await ref
          .read(apiClientProvider)
          .dio
          .post<Json>('/support/tickets', data: {
        'subject': subject.text.trim(),
        'category': category,
        'message': message.text.trim()
      });
      final id = response.data?['id'];
      if (id is! String) {
        throw const FormatException('Missing support ticket ID.');
      }
      if (mounted) {
        Navigator.of(context).pushReplacement(
            MaterialPageRoute<void>(builder: (_) => TicketScreen(id: id)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(apiError(e))));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('New support ticket')),
      body: Form(
          key: form,
          child: ListView(padding: const EdgeInsets.all(20), children: [
            const EditorialHeading('How can we help?',
                subtitle: 'Do not include OTPs, card details or passwords.'),
            const SizedBox(height: 20),
            TextFormField(
                controller: subject,
                maxLength: 150,
                decoration: const InputDecoration(labelText: 'Subject'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter a subject'
                    : null),
            DropdownButtonFormField<String>(
                initialValue: category,
                decoration: const InputDecoration(labelText: 'Category'),
                items: ['BOOKING', 'PAYMENT', 'REFUND', 'ACCOUNT', 'OTHER']
                    .map((value) =>
                        DropdownMenuItem(value: value, child: Text(value)))
                    .toList(),
                onChanged: (value) => setState(() => category = value!)),
            const SizedBox(height: 16),
            TextFormField(
                controller: message,
                maxLines: 5,
                maxLength: 3000,
                decoration:
                    const InputDecoration(labelText: 'Tell us what happened'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter a message'
                    : null),
            FilledButton(
                onPressed: busy ? null : submit,
                child: const Text('Open ticket')),
          ])));
}

class TicketScreen extends ConsumerStatefulWidget {
  const TicketScreen({super.key, required this.id, this.admin = false});
  final String id;
  final bool admin;
  @override
  ConsumerState<TicketScreen> createState() => _TicketScreenState();
}

class _TicketScreenState extends ConsumerState<TicketScreen> {
  final message = TextEditingController();
  bool busy = false;
  int page = 0;
  String get path =>
      '/${widget.admin ? 'admin/' : ''}support/tickets/${widget.id}';
  @override
  void dispose() {
    message.dispose();
    super.dispose();
  }

  Future<void> send({String? status}) async {
    if (status == null && message.text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Enter a reply.')));
      return;
    }
    setState(() => busy = true);
    try {
      await ref.read(apiClientProvider).dio.post<void>(
          '$path/${status == null ? 'messages' : 'status'}',
          data: status == null
              ? {'message': message.text.trim()}
              : {'status': status});
      if (status == null) message.clear();
      ref.invalidate(operationsDataProvider('$path?page=$page'));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(apiError(e))));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Support conversation')),
      body: AsyncView<Json>(
          value: ref.watch(operationsDataProvider('$path?page=$page')),
          retry: () =>
              ref.invalidate(operationsDataProvider('$path?page=$page')),
          builder: (ticket) {
            final messages = (ticket['messages'] as List).cast<Map>();
            return ListView(padding: const EdgeInsets.all(20), children: [
              EditorialHeading('${ticket['subject']}',
                  subtitle: '${ticket['category']} · ${ticket['status']}'),
              const SizedBox(height: 20),
              for (final item in messages)
                Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: DesignPanel(
                        color: item['fromAdmin'] == true
                            ? AppTheme.paleGreen
                            : Colors.white,
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  item['fromAdmin'] == true
                                      ? 'PG Connect support'
                                      : 'Customer / owner',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700)),
                              const SizedBox(height: 8),
                              Text('${item['body']}'),
                              Text('${item['createdAt']}',
                                  style: const TextStyle(
                                      fontSize: 12, color: AppTheme.muted)),
                            ]))),
              Row(children: [
                if (page > 0)
                  TextButton(
                      onPressed: () => setState(() => page--),
                      child: const Text('Previous messages')),
                if (messages.length == 50)
                  TextButton(
                      onPressed: () => setState(() => page++),
                      child: const Text('Next messages')),
              ]),
              if (ticket['status'] != 'RESOLVED') ...[
                TextField(
                    controller: message,
                    maxLength: 3000,
                    maxLines: 4,
                    decoration: const InputDecoration(labelText: 'Your reply')),
                FilledButton(
                    onPressed: busy ? null : () => send(),
                    child: const Text('Send reply')),
              ] else
                const Text(
                    'This conversation is resolved. Support can reopen it if needed.'),
              if (widget.admin)
                Wrap(spacing: 8, children: [
                  for (final status in ['OPEN', 'IN_PROGRESS', 'RESOLVED'])
                    OutlinedButton(
                        onPressed: busy || ticket['status'] == status
                            ? null
                            : () => send(status: status),
                        child: Text(status)),
                ]),
            ]);
          }));
}

class ReceiptsScreen extends StatelessWidget {
  const ReceiptsScreen({super.key});
  @override
  Widget build(BuildContext context) => OperationsListScreen(
      title: 'Payments and receipts',
      path: '/receipts',
      subtitle:
          'Server-verified acknowledgements. Test records are clearly labelled; these are not tax invoices.',
      tile: (context, item, reload) => ListTile(
          leading: const Icon(Icons.receipt_long_outlined),
          title:
              Text('${item['currency']} ${item['amount']} · ${item['kind']}'),
          subtitle:
              Text('${item['description']}\nTEST MODE · ${item['status']}'),
          isThreeLine: true,
          onTap: () => openOperations(
              context,
              ReceiptScreen(
                  kind: item['kind'] as String, id: item['id'] as String))));
}

class ReceiptScreen extends ConsumerStatefulWidget {
  const ReceiptScreen({super.key, required this.kind, required this.id});
  final String kind, id;
  @override
  ConsumerState<ReceiptScreen> createState() => _ReceiptScreenState();
}

class _ReceiptScreenState extends ConsumerState<ReceiptScreen> {
  bool busy = false;
  Future<void> share(Json receipt) async {
    setState(() => busy = true);
    try {
      final document = pw.Document();
      document.addPage(pw.MultiPage(
          build: (_) => [
                pw.Text('PG Connect',
                    style: const pw.TextStyle(
                        fontSize: 24, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 16),
                pw.Text('TEST MODE - ${receipt['kind']} acknowledgement'),
                pw.SizedBox(height: 16),
                for (final entry in receipt.entries)
                  pw.Padding(
                      padding: const pw.EdgeInsets.only(bottom: 8),
                      child: pw.Text('${entry.key}: ${entry.value}')),
                pw.SizedBox(height: 20),
                pw.Text(
                    'Not a GST tax invoice. Test-mode acknowledgement only. Refunds are separate records.'),
              ]));
      if (!await Printing.sharePdf(
          bytes: await document.save(),
          filename: 'pg-connect-${widget.kind}-${widget.id}.pdf')) {
        throw StateError('Receipt sharing was not completed.');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(apiError(e))));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final path = '/receipts/${widget.kind}/${widget.id}';
    return Scaffold(
        appBar: AppBar(title: const Text('Payment acknowledgement')),
        body: AsyncView<Json>(
            value: ref.watch(operationsDataProvider(path)),
            retry: () => ref.invalidate(operationsDataProvider(path)),
            builder: (receipt) =>
                ListView(padding: const EdgeInsets.all(20), children: [
                  EditorialHeading(
                      '${receipt['currency']} ${receipt['amount']}',
                      eyebrow: 'Test mode',
                      subtitle:
                          '${receipt['kind']} acknowledgement · ${receipt['status']}'),
                  const SizedBox(height: 20),
                  DesignPanel(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text('${receipt['description']}'),
                        const SizedBox(height: 12),
                        SelectableText(
                            'Record: ${receipt['id']}\nGateway reference: ${receipt['reference']}\nRecord created: ${receipt['recordedAt']}'),
                      ])),
                  const SizedBox(height: 20),
                  const Text(
                      'Not a GST tax invoice. Test-mode payment/refund acknowledgements only.'),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                      onPressed: busy ? null : () => share(receipt),
                      icon: const Icon(Icons.ios_share),
                      label: const Text('Share / save PDF')),
                ])));
  }
}

class AccountDeletionScreen extends ConsumerWidget {
  const AccountDeletionScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
      appBar: AppBar(title: const Text('Account deletion')),
      body: AsyncView<Json>(
          value: ref.watch(operationsDataProvider('/account/deletion')),
          retry: () =>
              ref.invalidate(operationsDataProvider('/account/deletion')),
          builder: (data) {
            final requests = (data['requests'] as List).cast<Map>();
            return ListView(padding: const EdgeInsets.all(20), children: [
              const EditorialHeading('Your data, your choice',
                  subtitle:
                      'A reviewed process that protects your stay and money.'),
              const SizedBox(height: 20),
              Text('${data['policy']}'),
              const SizedBox(height: 20),
              _Blockers(data['blockers'] as Map),
              const SizedBox(height: 20),
              for (final request in requests)
                ListTile(
                    title: Text('${request['status']}'),
                    subtitle: Text(
                        '${request['reviewNote'] ?? 'Awaiting admin review'}')),
              FilledButton(
                  onPressed: requests.any((r) => r['status'] == 'PENDING')
                      ? null
                      : () async {
                          await openOperations(
                              context,
                              const ReviewFormScreen(
                                  title: 'Request account deletion',
                                  path: '/account/deletion',
                                  description:
                                      'Your account is not deleted immediately. An administrator must resolve obligations, then anonymize personal data and revoke access.',
                                  request: true));
                          ref.invalidate(
                              operationsDataProvider('/account/deletion'));
                        },
                  child: const Text('Request deletion')),
            ]);
          }));
}

class _Blockers extends StatelessWidget {
  const _Blockers(this.values);
  final Map values;
  @override
  Widget build(BuildContext context) => DesignPanel(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Outstanding obligations',
            style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        for (final entry in values.entries)
          Text('${entry.key}: ${entry.value}'),
        const SizedBox(height: 8),
        const Text(
            'These must be resolved before deletion. Financial and booking history is retained.',
            style: TextStyle(color: AppTheme.muted)),
      ]));
}

class AdminScreen extends ConsumerWidget {
  const AdminScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
      appBar: AppBar(title: const Text('Admin workspace')),
      body: AsyncView<Json>(
          value: ref.watch(operationsDataProvider('/admin/operations')),
          retry: () =>
              ref.invalidate(operationsDataProvider('/admin/operations')),
          builder: (data) =>
              ListView(padding: const EdgeInsets.all(20), children: [
                const EditorialHeading('Keep every stay on track',
                    eyebrow: 'Administration',
                    subtitle:
                        'Approvals, support and account reviews. Payments and payouts are read-only.'),
                const SizedBox(height: 20),
                DesignPanel(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      for (final entry in data.entries)
                        Text('${entry.key}: ${entry.value}')
                    ])),
                const SizedBox(height: 20),
                _adminLink(
                    context, 'Owner applications', '/admin/owner-applications'),
                _adminLink(context, 'Support queue', '/admin/support/tickets'),
                _adminLink(context, 'Account deletion reviews',
                    '/admin/account-deletions'),
                for (final kind in [
                  'bookings',
                  'payments',
                  'refunds',
                  'settlements',
                  'audit'
                ])
                  _adminLink(context, kind[0].toUpperCase() + kind.substring(1),
                      '/admin/operations/$kind'),
              ])));
  Widget _adminLink(BuildContext context, String title, String path) =>
      ListTile(
          title: Text(title),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => openOperations(
              context,
              OperationsListScreen(
                  title: title,
                  path: path,
                  tile: (context, item, reload) {
                    if (path.endsWith('owner-applications')) {
                      return ListTile(
                          title: Text('${item['displayName']}'),
                          subtitle:
                              Text('${item['fullName']} · ${item['status']}'),
                          onTap: () async {
                            await openOperations(context,
                                OwnerApplicationReviewScreen(item: item));
                            reload();
                          });
                    }
                    if (path.endsWith('support/tickets')) {
                      return ListTile(
                          title: Text('${item['subject']}'),
                          subtitle:
                              Text('${item['fullName']} · ${item['status']}'),
                          onTap: () async {
                            await openOperations(
                                context,
                                TicketScreen(
                                    id: item['id'] as String, admin: true));
                            reload();
                          });
                    }
                    if (path.endsWith('account-deletions')) {
                      return ListTile(
                          title: Text('${item['fullName']}'),
                          subtitle:
                              Text('${item['status']} · ${item['reason']}'),
                          onTap: () async {
                            await openOperations(context,
                                DeletionReviewScreen(id: item['id'] as String));
                            reload();
                          });
                    }
                    return ListTile(
                        title: Text('${item['title']}'),
                        subtitle: SelectableText(
                            '${item['id']}\n${item['status'] ?? item['note'] ?? ''} ${item['amount'] ?? ''}\n${item['details'] ?? ''}\n${item['date'] ?? ''}'));
                  })));
}

class OwnerApplicationReviewScreen extends ConsumerStatefulWidget {
  const OwnerApplicationReviewScreen({super.key, required this.item});
  final Json item;
  @override
  ConsumerState<OwnerApplicationReviewScreen> createState() =>
      _OwnerApplicationReviewScreenState();
}

class _OwnerApplicationReviewScreenState
    extends ConsumerState<OwnerApplicationReviewScreen> {
  bool busy = false;
  Future<void> review(String decision) async {
    if (!await confirmAction(context, '$decision owner application?',
        'This changes server-controlled owner access.')) {
      return;
    }
    if (!mounted) return;
    setState(() => busy = true);
    try {
      await ref.read(apiClientProvider).dio.post<void>(
          '/admin/owner-applications/${widget.item['id']}/$decision');
      ref.invalidate(operationsDataProvider('/admin/operations'));
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(apiError(e))));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Owner application')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        EditorialHeading('${widget.item['displayName']}',
            subtitle: '${widget.item['fullName']}\n${widget.item['phone']}'),
        const SizedBox(height: 20),
        FilledButton(
            onPressed: busy ? null : () => review('approve'),
            child: const Text('Approve owner')),
        OutlinedButton(
            onPressed: busy ? null : () => review('reject'),
            child: const Text('Reject application')),
      ]));
}

class DeletionReviewScreen extends ConsumerWidget {
  const DeletionReviewScreen({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = '/admin/account-deletions/$id';
    return Scaffold(
        appBar: AppBar(title: const Text('Deletion review')),
        body: AsyncView<Json>(
            value: ref.watch(operationsDataProvider(path)),
            retry: () => ref.invalidate(operationsDataProvider(path)),
            builder: (data) =>
                ListView(padding: const EdgeInsets.all(20), children: [
                  EditorialHeading('Account review',
                      subtitle: '${data['status']}\n${data['reason']}'),
                  const SizedBox(height: 20),
                  _Blockers(data['blockers'] as Map),
                  if (data['status'] == 'PENDING')
                    FilledButton(
                        onPressed: () async {
                          await openOperations(
                              context,
                              ReviewFormScreen(
                                  title: 'Review deletion',
                                  path: '$path/review',
                                  description:
                                      'Approval anonymizes personal data and revokes all access. Required financial records remain. Server checks outstanding obligations again.'));
                          ref.invalidate(operationsDataProvider(path));
                          ref.invalidate(
                              operationsDataProvider('/admin/operations'));
                        },
                        child: const Text('Review request')),
                ])));
  }
}

class ReviewFormScreen extends ConsumerStatefulWidget {
  const ReviewFormScreen(
      {super.key,
      required this.title,
      required this.path,
      required this.description,
      this.request = false});
  final String title, path, description;
  final bool request;
  @override
  ConsumerState<ReviewFormScreen> createState() => _ReviewFormScreenState();
}

class _ReviewFormScreenState extends ConsumerState<ReviewFormScreen> {
  final note = TextEditingController();
  final form = GlobalKey<FormState>();
  String decision = 'REJECT';
  bool busy = false;
  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    if (!await confirmAction(
        context,
        widget.request ? 'Submit deletion request?' : 'Confirm review?',
        widget.request
            ? 'Your account remains active until approval.'
            : widget.description)) {
      return;
    }
    if (!mounted) return;
    setState(() => busy = true);
    try {
      await ref.read(apiClientProvider).dio.post<void>(widget.path,
          data: widget.request
              ? {'reason': note.text.trim()}
              : {'decision': decision, 'note': note.text.trim()});
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(apiError(e))));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Form(
          key: form,
          child: ListView(padding: const EdgeInsets.all(20), children: [
            Text(widget.description),
            const SizedBox(height: 20),
            if (!widget.request)
              DropdownButtonFormField<String>(
                  initialValue: decision,
                  items: const [
                    DropdownMenuItem(
                        value: 'REJECT',
                        child: Text('Reject / needs resolution')),
                    DropdownMenuItem(
                        value: 'APPROVE', child: Text('Approve anonymization'))
                  ],
                  onChanged: (value) => setState(() => decision = value!)),
            TextFormField(
                controller: note,
                maxLength: 1000,
                maxLines: 4,
                decoration: InputDecoration(
                    labelText: widget.request
                        ? 'Reason'
                        : 'Review note (no sensitive data)'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter a reason or review note'
                    : null),
            FilledButton(
                onPressed: busy ? null : submit, child: const Text('Submit')),
          ])));
}
