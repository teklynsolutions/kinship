import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/net/api.dart';
import '../../core/theme/tokens.dart';
import '../../state/providers.dart';
import '../../ui/brand.dart';
import '../../ui/components.dart';

// ------------------------------------------------------------------ welcome

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: KColors.background.resolveFrom(context),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.xl),
          child: Column(
            children: [
              const Spacer(),
              const KinshipMark(size: 88),
              const SizedBox(height: KSpace.xl),
              Text('Kinship', style: KText.largeTitle, textAlign: TextAlign.center),
              const SizedBox(height: KSpace.xs),
              Text(
                'Know your people are safe.\nShare locations privately with the ones you love.',
                style: KText.body.secondaryIn(context),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: KSpace.xxl),
              const _Feature(icon: CupertinoIcons.location_fill, color: CupertinoColors.systemBlue, title: 'Live location', text: 'See your circle on one private map.'),
              const _Feature(icon: CupertinoIcons.house_fill, color: CupertinoColors.systemGreen, title: 'Arrival alerts', text: 'Know when they get home, to school or work.'),
              const _Feature(icon: CupertinoIcons.exclamationmark_shield_fill, color: CupertinoColors.systemRed, title: 'Help when it matters', text: 'One tap SOS alerts your circle and contacts.'),
              const Spacer(flex: 2),
              KButton('Get Started', onPressed: () => context.push('/sign-up')),
              const SizedBox(height: KSpace.sm),
              KButton('I already have an account', style: KButtonStyle.plain, onPressed: () => context.push('/sign-in')),
              const SizedBox(height: KSpace.md),
            ],
          ),
        ),
      ),
    );
  }
}

class _Feature extends StatelessWidget {
  const _Feature({required this.icon, required this.color, required this.title, required this.text});
  final IconData icon;
  final Color color;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: KSpace.xs),
        child: Row(children: [
          Icon(icon, color: CupertinoDynamicColor.resolve(color, context), size: 28),
          const SizedBox(width: KSpace.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: KText.headline),
              Text(text, style: KText.subhead.secondaryIn(context)),
            ]),
          ),
        ]),
      );
}

// ------------------------------------------------------------------ shared form scaffold

class _FormPage extends StatelessWidget {
  const _FormPage({required this.title, required this.subtitle, required this.children, required this.action});
  final String title;
  final String subtitle;
  final List<Widget> children;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: KColors.background.resolveFrom(context),
      navigationBar: CupertinoNavigationBar(border: null, backgroundColor: KColors.background.resolveFrom(context)),
      child: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.md, KSpace.lg, KSpace.lg),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                Text(title, style: KText.title1),
                const SizedBox(height: KSpace.xs),
                Text(subtitle, style: KText.body.secondaryIn(context)),
                const SizedBox(height: KSpace.xl),
                ...children,
              ],
            ),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.md), child: action),
        ]),
      ),
    );
  }
}

const _gap = SizedBox(height: KSpace.sm);

// ------------------------------------------------------------------ sign up

class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key});
  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> {
  final _first = TextEditingController();
  final _last = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  String? _error;

  @override
  void dispose() {
    for (final c in [_first, _last, _email, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    final email = _email.text.trim().toLowerCase();
    if (_first.text.trim().isEmpty || !email.contains('@')) {
      setState(() => _error = 'Enter your first name and a valid email.');
      return;
    }
    if (_password.text.length < 10) {
      setState(() => _error = 'Use at least 10 characters for your password.');
      return;
    }
    try {
      await ref.read(repoProvider).register(email: email, password: _password.text, firstName: _first.text.trim(), lastName: _last.text.trim());
      if (mounted) context.push('/verify?email=${Uri.encodeComponent(email)}');
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _FormPage(
      title: 'Create your account',
      subtitle: 'Your circles will see your first name and photo color.',
      action: KButton('Continue', onPressed: _submit),
      children: [
        AutofillGroup(
          child: Column(children: [
            KTextField(controller: _first, placeholder: 'First name', autofillHints: const [AutofillHints.givenName], capitalization: TextCapitalization.words, textInputAction: TextInputAction.next, autofocus: true),
            _gap,
            KTextField(controller: _last, placeholder: 'Last name (optional)', autofillHints: const [AutofillHints.familyName], capitalization: TextCapitalization.words, textInputAction: TextInputAction.next),
            _gap,
            KTextField(controller: _email, placeholder: 'Email', keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email], textInputAction: TextInputAction.next),
            _gap,
            KTextField(controller: _password, placeholder: 'Password (10+ characters)', obscure: true, autofillHints: const [AutofillHints.newPassword], textInputAction: TextInputAction.done, onSubmitted: (_) => _submit()),
          ]),
        ),
        if (_error != null) _ErrorText(_error!),
        const SizedBox(height: KSpace.lg),
        Text(
          'By continuing you agree to the Terms of Service and Privacy Policy. Your location is encrypted and only shared with circles you join.',
          style: KText.footnote.secondaryIn(context),
        ),
      ],
    );
  }
}

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: KSpace.sm),
        child: Semantics(liveRegion: true, child: Text(text, style: KText.footnote.copyWith(color: CupertinoColors.systemRed.resolveFrom(context)))),
      );
}

// ------------------------------------------------------------------ verify email

class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({super.key, required this.email});
  final String email;
  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  final _code = TextEditingController();
  String? _error;
  bool _busy = false;

  Future<void> _verify(String code) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final device = await deviceDescriptor(ref);
      final tokens = await ref.read(repoProvider).verifyEmail(widget.email, code, device);
      await ref.read(authProvider.notifier).completeSignIn(tokens);
      if (mounted) context.go('/onboarding');
    } on ApiException catch (e) {
      _code.clear();
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _FormPage(
      title: 'Check your email',
      subtitle: 'Enter the 6-digit code we sent to ${widget.email}.',
      action: KButton('Resend code', style: KButtonStyle.plain, onPressed: () => runK(context, () => ref.read(repoProvider).resendCode(widget.email), success: 'Code sent')),
      children: [
        KCodeInput(controller: _code, onCompleted: _verify),
        if (_busy) const Padding(padding: EdgeInsets.only(top: KSpace.lg), child: KLoading()),
        if (_error != null) _ErrorText(_error!),
      ],
    );
  }
}

// ------------------------------------------------------------------ sign in

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});
  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    final email = _email.text.trim().toLowerCase();
    try {
      final tokens = await ref.read(repoProvider).login(email, _password.text, await deviceDescriptor(ref));
      await ref.read(authProvider.notifier).completeSignIn(tokens);
      if (mounted) context.go('/');
    } on ApiException catch (e) {
      if (e.code == 'email_unverified' && mounted) {
        context.push('/verify?email=${Uri.encodeComponent(email)}');
        return;
      }
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _FormPage(
      title: 'Welcome back',
      subtitle: 'Sign in to see your circles.',
      action: KButton('Sign In', onPressed: _submit),
      children: [
        AutofillGroup(
          child: Column(children: [
            KTextField(controller: _email, placeholder: 'Email', keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email], textInputAction: TextInputAction.next, autofocus: true),
            _gap,
            KTextField(controller: _password, placeholder: 'Password', obscure: true, autofillHints: const [AutofillHints.password], textInputAction: TextInputAction.done, onSubmitted: (_) => _submit()),
          ]),
        ),
        if (_error != null) _ErrorText(_error!),
        Align(
          alignment: Alignment.centerLeft,
          child: CupertinoButton(padding: const EdgeInsets.only(top: KSpace.sm), onPressed: () => context.push('/forgot'), child: const Text('Forgot password?')),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ forgot password

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});
  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _sent = false;
  String? _error;

  Future<void> _submit() async {
    setState(() => _error = null);
    final repo = ref.read(repoProvider);
    final email = _email.text.trim().toLowerCase();
    try {
      if (!_sent) {
        await repo.forgotPassword(email);
        setState(() => _sent = true);
      } else {
        await repo.resetPassword(email, _code.text.trim(), _password.text);
        if (!mounted) return;
        await showKAlert(context, title: 'Password changed', message: 'You have been signed out everywhere. Sign in with your new password.');
        if (mounted) context.go('/sign-in');
      }
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _FormPage(
      title: 'Reset password',
      subtitle: _sent ? 'If an account exists for that email, we sent a 6-digit code.' : 'We will email you a code to reset your password.',
      action: KButton(_sent ? 'Change Password' : 'Send Code', onPressed: _submit),
      children: [
        KTextField(controller: _email, placeholder: 'Email', keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email], autofocus: !_sent),
        if (_sent) ...[
          _gap,
          KTextField(controller: _code, placeholder: '6-digit code', keyboardType: TextInputType.number, autofillHints: const [AutofillHints.oneTimeCode], maxLength: 6),
          _gap,
          KTextField(controller: _password, placeholder: 'New password (10+ characters)', obscure: true, autofillHints: const [AutofillHints.newPassword]),
        ],
        if (_error != null) _ErrorText(_error!),
      ],
    );
  }
}
