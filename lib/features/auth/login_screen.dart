import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/design_widgets.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final phone = TextEditingController();
  final name = TextEditingController();
  final code = TextEditingController();
  String? requestedPhone;
  String? devCode;
  String? verificationId;
  int? resendToken;
  String? error;
  bool busy = false;
  bool phoneConsent = false;
  bool completing = false;
  bool showPhone = false;
  int requestGeneration = 0;

  @override
  void dispose() {
    requestGeneration++;
    phone.dispose();
    name.dispose();
    code.dispose();
    super.dispose();
  }

  Future<void> request() async {
    final number = phone.text.trim();
    if (!RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(number)) {
      setState(() => error = 'Enter a phone number with country code, e.g. +919876543210.');
      return;
    }
    if (firebaseAuthEnabled) {
      if (name.text.trim().isEmpty || name.text.trim().length > 150) {
        setState(() => error = 'Enter your full name (up to 150 characters).');
        return;
      }
      if (!phoneConsent) {
        setState(() => error = 'Please consent to phone verification.');
        return;
      }
      final generation = ++requestGeneration;
      setState(() { busy = true; error = null; });
      try {
        await FirebaseAuth.instance.verifyPhoneNumber(
          phoneNumber: number,
          forceResendingToken: resendToken,
          verificationCompleted: (credential) async {
            if (!mounted || generation != requestGeneration || completing) return;
            await completeFirebase(credential);
          },
          verificationFailed: (failure) {
            if (!mounted || generation != requestGeneration || completing) return;
            setState(() { error = firebaseError(failure); busy = false; });
          },
          codeSent: (id, token) {
            if (!mounted || generation != requestGeneration || completing) return;
            setState(() {
              requestedPhone = number;
              verificationId = id;
              resendToken = token;
              busy = false;
            });
          },
          codeAutoRetrievalTimeout: (id) {
            if (!mounted || generation != requestGeneration || completing) return;
            setState(() { verificationId = id; requestedPhone = number; busy = false; });
          },
        );
      } on FirebaseAuthException catch (failure) {
        if (mounted && generation == requestGeneration) setState(() { error = firebaseError(failure); busy = false; });
      } catch (failure) {
        if (mounted && generation == requestGeneration) setState(() { error = apiError(failure); busy = false; });
      }
      return;
    }
    setState(() { busy = true; error = null; });
    try {
      final result = await ref.read(authControllerProvider.notifier).requestOtp(number);
      if (mounted) setState(() { requestedPhone = number; devCode = result; });
    } catch (e) {
      if (mounted) setState(() => error = apiError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> verify() async {
    if (name.text.trim().isEmpty || !RegExp(r'^\d{6}$').hasMatch(code.text.trim())) {
      setState(() => error = 'Enter your name and the six-digit code.');
      return;
    }
    if (firebaseAuthEnabled) {
      final id = verificationId;
      if (id == null) {
        setState(() => error = 'Request a new verification code.');
        return;
      }
      await completeFirebase(PhoneAuthProvider.credential(verificationId: id, smsCode: code.text.trim()));
      return;
    }
    setState(() { busy = true; error = null; });
    try {
      await ref.read(authControllerProvider.notifier).verifyOtp(requestedPhone!, code.text.trim(), name.text.trim());
    } catch (e) {
      if (mounted) setState(() => error = apiError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> completeFirebase(PhoneAuthCredential credential) async {
    if (completing) return;
    setState(() { completing = true; busy = true; error = null; });
    try {
      await ref.read(authControllerProvider.notifier).completeFirebaseSignIn(credential, name.text.trim());
      requestGeneration++;
    } on FirebaseAuthException catch (failure) {
      if (mounted) setState(() => error = firebaseError(failure));
    } catch (failure) {
      if (mounted) setState(() => error = apiError(failure));
    } finally {
      if (mounted) setState(() { completing = false; busy = false; });
    }
  }

  String firebaseError(FirebaseAuthException failure) {
    switch (failure.code) {
      case 'invalid-verification-code': return 'That code is incorrect. Try again.';
      case 'session-expired': return 'The code expired. Request a new code.';
      case 'too-many-requests': return 'Too many attempts. Please wait before trying again.';
      case 'invalid-phone-number': return 'That phone number is invalid.';
      case 'network-request-failed': return 'Cannot reach the verification service. Check your connection.';
      default: return 'Phone verification failed (${failure.code}). Please try again.';
    }
  }

  void back() {
    setState(() {
      if (requestedPhone != null) {
        requestGeneration++;
        requestedPhone = null;
        verificationId = null;
        resendToken = null;
        devCode = null;
        code.clear();
      } else {
        showPhone = false;
      }
      error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    if (auth.loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final configured = firebaseAuthEnabled || (kDebugMode && developmentOtp);
    final enteringCode = requestedPhone != null;
    return PopScope(
      canPop: !showPhone,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && showPhone && !busy) back();
      },
      child: Scaffold(
      appBar: const BrandHeader(),
      body: SafeArea(child: Align(alignment: Alignment.topCenter, child: SingleChildScrollView(
      key: ValueKey(!showPhone ? 'welcome' : enteringCode ? 'code' : 'phone'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 512), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (showPhone) ...[
            TextButton.icon(onPressed: busy ? null : back, icon: const Icon(Icons.arrow_back, size: 18),
              label: const Text('Back')),
            const SizedBox(height: 8),
          ],
          EditorialHeading(
            !showPhone ? 'Welcome to PG Connect' : enteringCode ? 'Enter the verification code' : 'Phone sign-in',
            subtitle: !showPhone ? null : enteringCode
              ? (firebaseAuthEnabled ? 'Code sent to $requestedPhone.' : 'No SMS was sent. Use the development code below.')
              : 'Enter your phone number with country code.',
          ),
          const SizedBox(height: 24),
          if (auth.error != null) ...[
            Text(auth.error!, style: const TextStyle(color: Colors.red)),
            TextButton(onPressed: () => ref.read(authControllerProvider.notifier).restore(), child: const Text('Retry session')),
          ],
          if (!showPhone)
            _WelcomePanel(
              development: !firebaseAuthEnabled && configured,
              onContinue: configured ? () => setState(() => showPhone = true) : null,
            )
          else
            DesignPanel(padding: const EdgeInsets.all(20), child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (!enteringCode) ...[
                  if (firebaseAuthEnabled) ...[
                    const Text('Your phone number is sent to Google for verification and abuse prevention. SMS charges may apply.'),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: phoneConsent,
                      onChanged: busy ? null : (value) => setState(() => phoneConsent = value == true),
                      title: const Text('I agree to phone verification.'),
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                    const _FieldLabel('Full name'),
                    TextField(controller: name, enabled: !busy, maxLength: 150,
                      decoration: const InputDecoration(hintText: 'Full name')),
                    const SizedBox(height: 16),
                  ],
                  const _FieldLabel('Phone with country code'),
                  TextField(controller: phone, enabled: !busy, keyboardType: TextInputType.phone,
                    autofillHints: const [AutofillHints.telephoneNumber],
                    decoration: const InputDecoration(hintText: '+919876543210')),
                ] else ...[
                  if (!firebaseAuthEnabled) ...[
                    Text('Development code: $devCode', style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 16),
                    const _FieldLabel('Full name'),
                    TextField(controller: name, enabled: !busy, maxLength: 150,
                      decoration: const InputDecoration(hintText: 'Full name')),
                    const SizedBox(height: 16),
                  ],
                  const _FieldLabel('Six-digit code'),
                  TextField(controller: code, enabled: !busy, keyboardType: TextInputType.number,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    decoration: const InputDecoration(hintText: 'Six-digit code')),
                ],
                if (error != null) Padding(padding: const EdgeInsets.only(top: 12),
                  child: Text(error!, style: const TextStyle(color: Colors.red))),
                const SizedBox(height: 16),
                SizedBox(width: double.infinity, child: FilledButton(
                  onPressed: busy ? null : (enteringCode ? verify : request),
                  child: Text(busy ? 'Please wait...' : enteringCode ? 'Sign in' : 'Request code'))),
                if (enteringCode && firebaseAuthEnabled)
                  TextButton(onPressed: busy ? null : request, child: const Text('Request a new code')),
              ],
            )),
          if (!configured) const Padding(padding: EdgeInsets.only(top: 16),
            child: Text('Production sign-in is not configured. Enable DEVELOPMENT_OTP only for local development.')),
        ])),
    )))));
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
  );
}

class _WelcomePanel extends StatelessWidget {
  const _WelcomePanel({required this.development, required this.onContinue});
  final bool development;
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(color: AppTheme.forest, borderRadius: BorderRadius.circular(20)),
    child: Stack(children: [
      const Positioned.fill(child: Align(alignment: Alignment.bottomRight,
        child: FractionallySizedBox(widthFactor: .66, child: SizedBox(height: 180,
          child: CustomPaint(painter: _HomeIllustration()))))),
      Padding(padding: const EdgeInsets.all(24), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: AppTheme.paleGreen, borderRadius: BorderRadius.circular(30)),
            child: Text(development ? 'Development access' : 'Phone sign-in',
              style: const TextStyle(color: AppTheme.forest, fontSize: 12, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 16),
          const SizedBox(width: 250, child: Text('A place to feel at home.',
            style: TextStyle(color: Colors.white, fontFamily: 'serif', fontSize: 36, height: 1.15))),
          const SizedBox(height: 12),
          SizedBox(width: 260, child: Text(
            development ? 'Use a phone number and a development code. No SMS is sent.' : 'Sign in with your phone number to continue.',
            style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.5))),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: onContinue,
            style: OutlinedButton.styleFrom(backgroundColor: Colors.white, foregroundColor: AppTheme.forest,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12)),
            iconAlignment: IconAlignment.end,
            icon: const Icon(Icons.arrow_forward, size: 18),
            label: const Text('Continue with phone'),
          ),
        ],
      )),
    ]),
  );
}

class _HomeIllustration extends CustomPainter {
  const _HomeIllustration();

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 560;
    canvas.save();
    canvas.translate(0, size.height - 300 * scale);
    canvas.scale(scale);
    final fill = Paint();
    final line = Paint()..color = const Color(0xFFA5BFA2).withValues(alpha: .55)
      ..style = PaintingStyle.stroke..strokeWidth = 1.4;
    canvas.drawCircle(const Offset(373, 153), 128, fill..color = const Color(0xFF214B3E));
    canvas.drawCircle(const Offset(452, 69), 24, fill..color = AppTheme.coral.withValues(alpha: .65));
    void shape(List<Offset> points, Color color) {
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (final point in points.skip(1)) { path.lineTo(point.dx, point.dy); }
      path.close();
      canvas.drawPath(path, fill..color = color);
      canvas.drawPath(path, line);
    }
    shape([const Offset(205, 155), const Offset(362, 155), const Offset(362, 253), const Offset(205, 253)], const Color(0xFF315949));
    shape([const Offset(350, 144), const Offset(474, 144), const Offset(474, 253), const Offset(350, 253)], const Color(0xFF244C3E));
    shape([const Offset(187, 157), const Offset(281, 80), const Offset(371, 157)], const Color(0xFF406650));
    shape([const Offset(332, 146), const Offset(410, 82), const Offset(490, 146)], const Color(0xFF53755E));
    for (final rect in [
      const Rect.fromLTWH(225, 179, 22, 29), const Rect.fromLTWH(314, 179, 22, 29),
      const Rect.fromLTWH(375, 171, 28, 29), const Rect.fromLTWH(424, 171, 28, 29),
    ]) {
      canvas.drawRect(rect, fill..color = const Color(0xFFA4BD91).withValues(alpha: .65));
    }
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(260, 184, 42, 69), const Radius.circular(21)),
      fill..color = AppTheme.forest);
    canvas.drawLine(const Offset(101, 253), const Offset(534, 253), line);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
