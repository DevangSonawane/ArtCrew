import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/api/art_crew_api.dart';
import '../../data/mock_data.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/auth_widgets.dart';
import '../../widgets/common.dart';
import '../customer/customer_shell.dart';
import '../galleries/shared_gallery_screen.dart';
import '../admin/admin_kyc_screens.dart';
import '../vendor/vendor_shell.dart';
import 'creator_signup_screen.dart';

// ───────────────────────── Welcome ─────────────────────────
/// The app's front door: a photo moodboard, the wordmark and two calm actions.
class AuthScreen extends StatelessWidget {
  const AuthScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final photos = [
      mockVendors[1].portfolio[0],
      mockVendors[6].cover,
      mockVendors[11].portfolio[3],
      mockVendors[0].portfolio[1],
      mockVendors[11].portfolio[0],
      mockVendors[3].portfolio[2],
    ];
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
          child: Column(children: [
            const Align(alignment: Alignment.centerRight, child: ThemeToggleButton()),
            Expanded(flex: 11, child: Moodboard(images: photos)),
            const SizedBox(height: 12),
            const ArtCrewWordmark(size: 36).animate().fadeIn(delay: 300.ms, duration: 500.ms),
            const SizedBox(height: 10),
            Text(
              'Book studios, freelancers and\ncreators across Ludhiana.',
              textAlign: TextAlign.center,
              style: Txt.bodyMuted.copyWith(fontSize: 14),
            ).animate().fadeIn(delay: 420.ms, duration: 500.ms),
            const Spacer(flex: 2),
            GradientButton(
              label: 'Create account',
              height: 52,
              onTap: () => Navigator.of(context).push(fadeRoute(const UserSignupFlow())),
            ),
            const SizedBox(height: 10),
            OutlineBtn(
              label: 'Log in',
              height: 52,
              onTap: () => Navigator.of(context).push(fadeRoute(const LoginScreen(role: Role.customer))),
            ),
            const SizedBox(height: 4),
            InlineLink(
              lead: 'Are you a creator?  ',
              action: 'Join as a partner',
              onTap: () => Navigator.of(context).push(fadeRoute(const PartnerAuthScreen())),
            ),
            InlineLink(lead: 'Got a gallery link?  ', action: 'Open it', onTap: () => openPastedLink(context)),
          ]),
        ),
      ),
    );
  }
}

// ───────────────────────── Log in ─────────────────────────
/// One login for everyone: email or phone + password. The server's
/// `user.role` decides whether the client or the partner app opens.
class LoginScreen extends StatefulWidget {
  final Role role;
  final VendorType partner;
  const LoginScreen({super.key, required this.role, this.partner = VendorType.photographer});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _id = TextEditingController();
  final _pw = TextEditingController();
  bool _loading = false;
  bool _google = false;
  String? _error;

  bool get _ok => _id.text.trim().length >= 3 && _pw.text.isNotEmpty;

  @override
  void dispose() {
    _id.dispose();
    _pw.dispose();
    super.dispose();
  }

  void _open(Landing l) => Navigator.of(context).pushAndRemoveUntil(
        fadeRoute(switch (l) {
          Landing.partner => const VendorShell(),
          Landing.admin => const AdminShell(),
          _ => const CustomerShell(),
        }),
        (_) => false,
      );

  Future<void> _login() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final landing = await context.read<AppState>().login(_id.text.trim(), _pw.text);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      _open(landing);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.code == 'RATE_LIMITED' && e.retryAfter != null
            ? 'Too many attempts. Try again in ${e.retryAfter} s.'
            : e.userMessage;
      });
    }
  }

  Future<void> _withGoogle() async {
    setState(() => _google = true);
    try {
      final landing = await context.read<AppState>().signInWithGoogle(
            partnerType: widget.role == Role.vendor ? widget.partner : null,
          );
      if (!mounted) return;
      if (landing == null) return setState(() => _google = false);
      _open(landing);
    } catch (e) {
      if (!mounted) return;
      setState(() => _google = false);
      showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final partner = widget.role == Role.vendor;
    final google = context.select<AppState, bool>((s) => s.googleEnabled);
    return AuthFrame(
      title: 'Welcome back',
      subtitle: partner
          ? 'Log in to your ${widget.partner.label.toLowerCase()} account.'
          : 'Log in with your email or mobile number.',
      body: AutofillGroup(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: _id,
            onChanged: (_) => setState(() => _error = null),
            style: Txt.body,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email, AutofillHints.telephoneNumber],
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(hintText: 'Email or mobile number'),
          ),
          const SizedBox(height: 12),
          PasswordField(controller: _pw, onChanged: (_) => setState(() => _error = null), errorText: _error),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => Navigator.of(context).push(fadeRoute(ForgotPasswordScreen(identifier: _id.text.trim()))),
              child: Text('Forgot password?', style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600)),
            ),
          ),
        ]),
      ),
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        GradientButton(label: 'Log in', height: 52, loading: _loading, onTap: _ok && !_google ? _login : null),
        if (google) ...[
          const SizedBox(height: 10),
          OutlineBtn(
            label: _google ? 'Opening Google…' : 'Continue with Google',
            icon: Icons.g_mobiledata_rounded,
            height: 52,
            onTap: _loading || _google ? null : _withGoogle,
          ),
        ],
        InlineLink(
          lead: partner ? 'Not listed yet?  ' : 'New to Art Crew?  ',
          action: partner ? 'Join as a partner' : 'Create account',
          onTap: () => Navigator.of(context).pushReplacement(
            fadeRoute(partner ? CreatorSignupScreen(type: widget.partner) : const UserSignupFlow()),
          ),
        ),
      ]),
    );
  }
}

// ───────────────────────── Forgot password ─────────────────────────
/// Email or phone → 6-digit code → new password. Then back to login.
class ForgotPasswordScreen extends StatefulWidget {
  final String identifier;
  const ForgotPasswordScreen({super.key, this.identifier = ''});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late final _id = TextEditingController(text: widget.identifier);
  final _code = TextEditingController();
  final _pw = TextEditingController();
  bool _sent = false;
  bool _busy = false;
  String? _error;
  int _cooldown = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _id.dispose();
    _code.dispose();
    _pw.dispose();
    super.dispose();
  }

  void _startCooldown(int seconds) {
    _timer?.cancel();
    setState(() => _cooldown = seconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _cooldown <= 1) {
        t.cancel();
        if (mounted) setState(() => _cooldown = 0);
        return;
      }
      setState(() => _cooldown--);
    });
  }

  Future<void> _send() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final dev = await ArtCrewApi.forgotPassword(_id.text.trim());
      if (!mounted) return;
      setState(() {
        _sent = true;
        _busy = false;
        if (dev != null) _code.text = dev; // development servers only
      });
      _startCooldown(60);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.userMessage;
      });
      if (e.retryAfter != null) _startCooldown(e.retryAfter!);
    }
  }

  Future<void> _reset() async {
    FocusScope.of(context).unfocus();
    final problem = passwordProblem(_pw.text);
    if (problem != null) return setState(() => _error = problem);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ArtCrewApi.resetPassword(_id.text.trim(), _code.text, _pw.text);
      if (!mounted) return;
      showToast(context, 'Password changed. Log in with your new password.');
      Navigator.pop(context);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.userMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthFrame(
      title: _sent ? 'Check your inbox' : 'Reset your password',
      subtitle: _sent
          ? 'If an account exists for ${_id.text.trim()}, we sent it a 6-digit code. It works for 10 minutes.'
          : 'Enter the email or mobile number on your account.',
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!_sent)
          TextField(
            controller: _id,
            autofocus: _id.text.isEmpty,
            onChanged: (_) => setState(() => _error = null),
            style: Txt.body,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(hintText: 'Email or mobile number', errorText: _error),
          )
        else ...[
          const FieldLabel('Code'),
          OtpInput(controller: _code, onChanged: (_) => setState(() => _error = null)),
          const FieldLabel('New password'),
          PasswordField(
            controller: _pw,
            hint: 'At least 8 characters',
            onChanged: (_) => setState(() => _error = null),
            errorText: _error,
          ),
        ],
      ]),
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        GradientButton(
          label: _sent ? 'Set new password' : 'Send code',
          height: 52,
          loading: _busy,
          onTap: _sent
              ? (_code.text.length == 6 && _pw.text.isNotEmpty ? _reset : null)
              : (_id.text.trim().length >= 3 && _cooldown == 0 ? _send : null),
        ),
        if (_sent)
          InlineLink(
            lead: 'Didn\'t get it?  ',
            action: _cooldown > 0 ? 'Resend in ${_cooldown}s' : 'Resend code',
            onTap: _cooldown > 0 || _busy ? () {} : _send,
          ),
      ]),
    );
  }
}

// ───────────────────────── Client sign-up: one question per screen ─────────────────────────
enum _SignupStep { name, email, phone, code, password }

class UserSignupFlow extends StatefulWidget {
  const UserSignupFlow({super.key});

  @override
  State<UserSignupFlow> createState() => _UserSignupFlowState();
}

class _UserSignupFlowState extends State<UserSignupFlow> {
  int _index = 0;
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _pw = TextEditingController();
  final _code = TextEditingController();
  String? _verificationToken;
  bool _busy = false;
  String? _error;
  int _cooldown = 0;
  Timer? _timer;

  /// The OTP step appears only when the server requires it (GET /auth/config).
  bool get _otp => context.read<AppState>().authConfig.otpRequired;

  List<_SignupStep> get _steps => [
        _SignupStep.name,
        _SignupStep.email,
        _SignupStep.phone,
        if (_otp) _SignupStep.code,
        _SignupStep.password,
      ];
  _SignupStep get _step => _steps[_index.clamp(0, _steps.length - 1)];

  @override
  void initState() {
    super.initState();
    context.read<AppState>().refreshAuthConfig();
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in [_name, _email, _phone, _pw, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _emailOk => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim());
  bool get _canContinue => switch (_step) {
        _SignupStep.name => _name.text.trim().length >= 2,
        _SignupStep.email => _emailOk,
        _SignupStep.phone => _phone.text.length == 10,
        _SignupStep.code => _code.text.length == 6,
        _SignupStep.password => _pw.text.isNotEmpty,
      };

  void _goTo(_SignupStep s, [String? error]) => setState(() {
        _index = _steps.indexOf(s).clamp(0, _steps.length - 1);
        _error = error;
      });

  void _back() {
    if (_index == 0) return Navigator.pop(context);
    setState(() {
      if (_step == _SignupStep.code) _code.clear();
      _error = null;
      _index--;
    });
  }

  void _startCooldown(int seconds) {
    _timer?.cancel();
    setState(() => _cooldown = seconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _cooldown <= 1) {
        t.cancel();
        if (mounted) setState(() => _cooldown = 0);
        return;
      }
      setState(() => _cooldown--);
    });
  }

  Future<void> _sendCode({bool resend = false}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await ArtCrewApi.sendOtp(_phone.text);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _code.text = r.devOtp ?? ''; // development servers only
        _verificationToken = null;
        if (!resend) _index = _steps.indexOf(_SignupStep.code);
      });
      _startCooldown(r.resendAfter);
      if (resend) showToast(context, 'Code sent again');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (e.code == 'PHONE_TAKEN') {
        _goTo(_SignupStep.phone, 'This number already has an account. Log in instead.');
      } else if (e.code == 'SMS_NOT_CONFIGURED') {
        // The server can't send SMS yet: continue without OTP.
        await context.read<AppState>().refreshAuthConfig();
        if (mounted) _goTo(_SignupStep.password);
      } else {
        setState(() => _error = e.retryAfter != null ? 'Please wait ${e.retryAfter} s before asking again.' : e.userMessage);
        if (e.retryAfter != null) _startCooldown(e.retryAfter!);
      }
    }
  }

  Future<void> _verifyCode() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      _verificationToken = await ArtCrewApi.verifyOtp(_phone.text, _code.text);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _busy = false;
        _index = _steps.indexOf(_SignupStep.password);
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _code.clear();
        _error = e.userMessage;
      });
    }
  }

  Future<void> _next() async {
    switch (_step) {
      case _SignupStep.phone:
        if (_otp) return _sendCode();
      case _SignupStep.code:
        return _verifyCode();
      case _SignupStep.password:
        return _create();
      default:
    }
    setState(() {
      _error = null;
      _index++;
    });
  }

  Future<void> _create() async {
    FocusScope.of(context).unfocus();
    final problem = passwordProblem(_pw.text);
    if (problem != null) return setState(() => _error = problem);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<AppState>().registerCustomer(
            name: _name.text.trim(),
            email: _email.text.trim(),
            phone: _phone.text,
            password: _pw.text,
            verificationToken: _verificationToken,
          );
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      Navigator.of(context).pushAndRemoveUntil(fadeRoute(const CustomerShell()), (_) => false);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      switch (e.code) {
        case 'EMAIL_TAKEN':
          _goTo(_SignupStep.email, e.message);
        case 'PHONE_TAKEN':
          _goTo(_SignupStep.phone, e.message);
        case 'PHONE_NOT_VERIFIED' || 'INVALID_VERIFICATION_TOKEN':
          await context.read<AppState>().refreshAuthConfig();
          if (mounted) _goTo(_SignupStep.phone, 'Please verify your number again.');
        case 'VALIDATION_ERROR':
          final f = e.errors.isEmpty ? '' : e.errors.first.field;
          final step = switch (f) {
            'name' => _SignupStep.name,
            'email' => _SignupStep.email,
            'phone' => _SignupStep.phone,
            _ => _SignupStep.password,
          };
          _goTo(step, e.userMessage);
        default:
          setState(() => _error = e.userMessage);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final first = _name.text.trim().split(' ').first;
    void changed(_) => setState(() => _error = null);
    final (title, subtitle, Widget field) = switch (_step) {
      _SignupStep.name => (
          'What\'s your name?',
          'Freelancers and studios will see this on your bookings.',
          TextField(
            key: const ValueKey('name'),
            controller: _name,
            autofocus: true,
            onChanged: changed,
            textCapitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.name],
            style: Txt.body.copyWith(fontSize: 16),
            decoration: InputDecoration(hintText: 'Full name', errorText: _error),
          ),
        ),
      _SignupStep.email => (
          'Nice to meet you, $first',
          'Where should we send booking receipts?',
          TextField(
            key: const ValueKey('email'),
            controller: _email,
            autofocus: true,
            onChanged: changed,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            style: Txt.body.copyWith(fontSize: 16),
            decoration: InputDecoration(hintText: 'name@example.com', errorText: _error),
          ),
        ),
      _SignupStep.phone => (
          'Your mobile number',
          _otp ? 'We\'ll text you a 6-digit code to verify it.' : 'Partners can reach you about your bookings.',
          PhoneField(key: const ValueKey('phone'), controller: _phone, autofocus: true, onChanged: changed, errorText: _error),
        ),
      _SignupStep.code => (
          'Enter the code',
          'Sent to +91 ${_phone.text}.',
          OtpInput(
            key: const ValueKey('code'),
            controller: _code,
            onChanged: changed,
            onCompleted: (_) => _busy ? null : _verifyCode(),
            errorText: _error,
          ),
        ),
      _SignupStep.password => (
          'Create a password',
          'At least 8 characters, with a letter and a number.',
          PasswordField(
            key: const ValueKey('pw'),
            controller: _pw,
            autofocus: true,
            hint: 'Password',
            onChanged: changed,
            errorText: _error,
          ),
        ),
    };

    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: AuthFrame(
        key: ValueKey('step$_step'),
        title: title,
        subtitle: subtitle,
        progress: (_index + 1) / _steps.length,
        stepLabel: '${_index + 1} of ${_steps.length}',
        onBack: _back,
        body: field,
        bottom: Column(mainAxisSize: MainAxisSize.min, children: [
          GradientButton(
            label: _step == _SignupStep.password ? 'Create account' : (_step == _SignupStep.code ? 'Verify' : 'Continue'),
            height: 52,
            loading: _busy,
            onTap: _canContinue && !_busy ? _next : null,
          ),
          if (_step == _SignupStep.code)
            InlineLink(
              lead: 'Didn\'t get it?  ',
              action: _cooldown > 0 ? 'Resend in ${_cooldown}s' : 'Resend code',
              onTap: _cooldown > 0 || _busy ? () {} : () => _sendCode(resend: true),
            )
          else if (_step == _SignupStep.phone && _error != null && _error!.contains('Log in'))
            InlineLink(
              lead: 'Already with us?  ',
              action: 'Log in',
              onTap: () => Navigator.of(context).pushReplacement(fadeRoute(const LoginScreen(role: Role.customer))),
            ),
        ]),
      ),
    );
  }
}

// ───────────────────────── Partner chooser ─────────────────────────
/// "Join as a partner": pick photographer, studio or content creator, then
/// start that registration or log in.
class PartnerAuthScreen extends StatefulWidget {
  const PartnerAuthScreen({super.key});

  @override
  State<PartnerAuthScreen> createState() => _PartnerAuthScreenState();
}

class _PartnerAuthScreenState extends State<PartnerAuthScreen> {
  VendorType? _type;

  static const _blurb = {
    VendorType.photographer: 'Photo & video for weddings, events, portraits',
    VendorType.studio: 'Rent out your space by the hour',
    VendorType.creator: 'Paid collabs with local brands',
  };

  @override
  Widget build(BuildContext context) {
    return AuthFrame(
      title: 'Join Art Crew',
      subtitle: 'What best describes you?',
      body: Column(children: [
        for (final (i, t) in VendorType.values.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          _TypeOption(
            type: t,
            blurb: _blurb[t]!,
            selected: _type == t,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _type = t);
            },
          ).animate().fadeIn(delay: (60 * i).ms, duration: 300.ms).slideY(begin: 0.1),
        ],
      ]),
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        GradientButton(
          label: 'Continue',
          height: 52,
          onTap: _type == null ? null : () => Navigator.of(context).push(fadeRoute(CreatorSignupScreen(type: _type!))),
        ),
        InlineLink(
          lead: 'Already a partner?  ',
          action: 'Log in',
          onTap: () => Navigator.of(context).push(
            fadeRoute(LoginScreen(role: Role.vendor, partner: _type ?? VendorType.photographer)),
          ),
        ),
      ]),
    );
  }
}

class _TypeOption extends StatelessWidget {
  final VendorType type;
  final String blurb;
  final bool selected;
  final VoidCallback onTap;
  const _TypeOption({required this.type, required this.blurb, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? AppColors.text : AppColors.border, width: selected ? 1.4 : 1),
          ),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(12)),
              child: Icon(type.icon, size: 21, color: AppColors.text),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(type.label, style: Txt.h2.copyWith(fontSize: 15)),
                const SizedBox(height: 2),
                Text(blurb, style: Txt.small),
              ]),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? AppColors.text : Colors.transparent,
                border: Border.all(color: selected ? AppColors.text : AppColors.border, width: 1.5),
              ),
              child: selected ? Icon(Icons.check_rounded, size: 14, color: AppColors.bg) : null,
            ),
          ]),
        ),
      ),
    );
  }
}
