import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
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
import 'welcome_widgets.dart';

// ───────────────────────── Welcome ─────────────────────────
/// The app's front door: a dark photo hero, then two actions on a paper
/// sheet. Log in is one door for everyone (the server knows each account's
/// role); only "Create account" asks who you are.
class AuthScreen extends StatelessWidget {
  const AuthScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final heroH = (size.height - 330).clamp(220.0, 560.0);
    final photos = [
      mockVendors[1].portfolio[0],
      mockVendors[6].cover,
      mockVendors[11].portfolio[3],
      mockVendors[0].portfolio[1],
      mockVendors[11].portfolio[0],
      mockVendors[3].portfolio[2],
    ];
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: AppColors.chrome,
        body: SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: Column(children: [
            SizedBox(
              height: heroH,
              child: Stack(children: [
                Positioned(
                  left: 22,
                  right: 22,
                  top: pad.top + 60,
                  bottom: 30,
                  child: Moodboard(images: photos),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  top: pad.top + 8,
                  child: Row(children: [
                    HeroPill(
                      icon: Icons.link_rounded,
                      semantics: tr('Open a shared gallery link'),
                      onTap: () => openPastedLink(context),
                    ),
                    const Spacer(),
                    ArtCrewWordmark(size: 24, color: AppColors.onChrome).animate().fadeIn(duration: 500.ms),
                    const Spacer(),
                    HeroPill(
                      icon: state.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                      semantics: state.dark ? tr('Switch to light theme') : tr('Switch to dark theme'),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        state.toggleTheme();
                      },
                    ),
                  ]),
                ),
              ]),
            ),
            ClipPath(
              clipper: const ArcClipper(),
              child: Container(
                color: AppColors.bg,
                constraints: BoxConstraints(minHeight: size.height - heroH),
                padding: EdgeInsets.fromLTRB(24, 42, 24, math.max(pad.bottom, 12) + 8),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text.rich(
                          TextSpan(children: [
                            TextSpan(text: tr('Every shoot needs '), style: Txt.display.copyWith(fontWeight: FontWeight.w400)),
                            TextSpan(
                              text: tr('a crew.'),
                              style: Txt.display.copyWith(fontStyle: FontStyle.italic, color: AppColors.accent),
                            ),
                          ]),
                          maxLines: 1,
                        ),
                      ).animate().fadeIn(delay: 200.ms, duration: 450.ms).slideY(begin: 0.2),
                      const SizedBox(height: 6),
                      Text(
                        tr('Book studios, freelancers and creators across Ludhiana.'),
                        textAlign: TextAlign.center,
                        style: Txt.bodyMuted,
                      ).animate().fadeIn(delay: 280.ms, duration: 450.ms),
                      const SizedBox(height: 24),
                      GradientButton(
                        label: tr('Create account'),
                        height: 52,
                        onTap: () => Navigator.of(context).push(fadeRoute(const SignupRoleScreen())),
                      ).animate().fadeIn(delay: 340.ms, duration: 400.ms).slideY(begin: 0.2),
                      const SizedBox(height: 10),
                      OutlineBtn(
                        label: tr('Log in'),
                        height: 52,
                        onTap: () => Navigator.of(context).push(fadeRoute(const LoginScreen(role: Role.customer))),
                      ).animate().fadeIn(delay: 400.ms, duration: 400.ms).slideY(begin: 0.2),
                    ]),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

// ───────────────────────── Create account: who are you ─────────────────────────
/// Two doors (book a shoot, or get booked); getting booked then asks which
/// kind of partner. Only sign-up needs this: logging in never does.
class SignupRoleScreen extends StatefulWidget {
  /// Open with "Join as a partner" already picked (from partner entry points).
  final bool partner;
  const SignupRoleScreen({super.key, this.partner = false});

  @override
  State<SignupRoleScreen> createState() => _SignupRoleScreenState();
}

class _SignupRoleScreenState extends State<SignupRoleScreen> {
  late bool? _partner = widget.partner ? true : null;
  Joiner? _type;

  Joiner? get _joiner => switch (_partner) {
        false => Joiner.client,
        true => _type,
        null => null,
      };

  @override
  Widget build(BuildContext context) {
    return AuthFrame(
      title: tr('What brings you\nto Art Crew?'),
      subtitle: tr('You can add a business profile later too.'),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: DoorCard(
                art: const GlyphBadge(Joiner.client, size: 60),
                title: tr('Book a shoot'),
                caption: tr('Hire freelancers, studios and creators'),
                selected: _partner == false,
                onTap: () => setState(() => _partner = false),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DoorCard(
                art: const PartnerStack(size: 38),
                title: tr('Join as a partner'),
                caption: tr('Offer your work or your space'),
                selected: _partner == true,
                onTap: () => setState(() => _partner = true),
              ),
            ),
          ]),
        ).animate().fadeIn(delay: 120.ms, duration: 350.ms).slideY(begin: 0.1),
        AnimatedSize(
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _partner != true
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 22),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('I\'m a…', style: Txt.h3),
                    const SizedBox(height: 10),
                    Row(children: [
                      for (final (i, j) in const [Joiner.freelancer, Joiner.studio, Joiner.creator].indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: TypeTile(
                            joiner: j,
                            selected: _type == j,
                            onTap: () => setState(() => _type = j),
                          ).animate().fadeIn(delay: (50 * i).ms, duration: 280.ms).slideY(begin: 0.15),
                        ),
                      ],
                    ]),
                  ]),
                ),
        ),
      ]),
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        GradientButton(
          label: tr('Continue'),
          icon: Icons.arrow_forward_rounded,
          height: 52,
          onTap: _joiner == null
              ? null
              : () => Navigator.of(context).push(fadeRoute(SignupMethodScreen(joiner: _joiner!))),
        ),
        InlineLink(
          lead: tr('Already have an account?  '),
          action: tr('Log in'),
          onTap: () => Navigator.of(context).push(fadeRoute(const LoginScreen(role: Role.customer))),
        ),
      ]),
    );
  }
}

// ───────────────────────── Create account: how ─────────────────────────
/// Google, Apple, or email/mobile for the role picked on [SignupRoleScreen].
class SignupMethodScreen extends StatefulWidget {
  final Joiner joiner;
  const SignupMethodScreen({super.key, required this.joiner});

  @override
  State<SignupMethodScreen> createState() => _SignupMethodScreenState();
}

class _SignupMethodScreenState extends State<SignupMethodScreen> {
  bool _socialBusy = false;

  @override
  void initState() {
    super.initState();
    context.read<AppState>().refreshAuthConfig();
  }

  @override
  Widget build(BuildContext context) {
    final j = widget.joiner;
    final partner = j.partner;
    return AuthFrame(
      title: switch (j) {
        Joiner.client => tr('Create your account'),
        Joiner.freelancer => tr('Join as a freelancer'),
        Joiner.studio => tr('List your studio'),
        Joiner.creator => tr('Join as a creator'),
      },
      subtitle: switch (j) {
        Joiner.client => tr('Book studios, freelancers and creators across Ludhiana.'),
        Joiner.freelancer => tr('Set up your profile and start taking bookings.'),
        Joiner.studio => tr('Rent out your space by the hour.'),
        Joiner.creator => tr('Get paid collaborations from brands near you.'),
      },
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // What they picked, with a way back.
        Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(children: [
            GlyphBadge(j, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Signing up as'), style: Txt.small.copyWith(fontSize: 11)),
                Text(j == Joiner.client ? tr('Client') : j.title, style: Txt.h3),
              ]),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text(tr('Change'), style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w700)),
            ),
          ]),
        ),
        const SizedBox(height: 24),
        _SocialAuthButtons(
          alwaysShow: true,
          partnerType: partner,
          onBusyChanged: (b) => setState(() => _socialBusy = b),
        ),
        const SizedBox(height: 18),
        const OrDivider(),
        const SizedBox(height: 18),
        SoftButton(
          icon: Icons.mail_outline_rounded,
          label: tr('Continue with email or mobile'),
          onTap: _socialBusy
              ? null
              : () => Navigator.of(context).push(
                    fadeRoute(partner == null ? const UserSignupFlow() : CreatorSignupScreen(type: partner)),
                  ),
        ),
      ]),
      bottom: InlineLink(
        lead: tr('Already have an account?  '),
        action: tr('Log in'),
        onTap: () => Navigator.of(context).push(
          fadeRoute(partner == null
              ? const LoginScreen(role: Role.customer)
              : LoginScreen(role: Role.vendor, partner: partner)),
        ),
      ),
    );
  }
}

void _openAuthLanding(BuildContext context, Landing l) => Navigator.of(context).pushAndRemoveUntil(
      fadeRoute(switch (l) {
        Landing.partner => const VendorShell(),
        Landing.admin => const AdminShell(),
        _ => const CustomerShell(),
      }),
      (_) => false,
    );

/// Runs Google or Apple sign-in and opens the right home. Returns true when it
/// navigated away; false when cancelled or failed (an error toast is shown).
Future<bool> _socialSignIn(BuildContext context, String provider, VendorType? partnerType) async {
  final state = context.read<AppState>();
  try {
    final landing = provider == 'apple'
        ? await state.signInWithApple(partnerType: partnerType)
        : await state.signInWithGoogle(partnerType: partnerType);
    if (!context.mounted || landing == null) return false;
    _openAuthLanding(context, landing);
    return true;
  } on ApiException catch (e) {
    if (!context.mounted) return false;
    if (e.code == 'APPLE_NOT_CONFIGURED' || e.code == 'GOOGLE_NOT_CONFIGURED') {
      unawaited(state.refreshAuthConfig());
    }
    if (provider == 'apple') {
      final msg = switch (e.code) {
        'APPLE_EMAIL_REQUIRED' => tr('Apple didn\'t share your email. Please try again and share your email.'),
        'INVALID_APPLE_TOKEN' => tr('Apple sign-in expired or couldn\'t be verified. Please try again.'),
        _ => e.userMessage,
      };
      showToast(context, msg, icon: Icons.error_outline_rounded);
    } else {
      showError(context, e);
    }
    return false;
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
}

/// Google and Apple sign-in buttons. By default they show only when enabled
/// in auth config; with [alwaysShow] both show, branded, and one that isn't
/// connected yet says so in a snackbar.
class _SocialAuthButtons extends StatefulWidget {
  final bool disabled;
  final bool alwaysShow;
  final VendorType? partnerType;
  final VoidCallback? onBlockedTap;
  final ValueChanged<bool>? onBusyChanged;

  const _SocialAuthButtons({
    this.disabled = false,
    this.alwaysShow = false,
    this.partnerType,
    this.onBlockedTap,
    this.onBusyChanged,
  });

  @override
  State<_SocialAuthButtons> createState() => _SocialAuthButtonsState();
}

class _SocialAuthButtonsState extends State<_SocialAuthButtons> {
  String? _busyProvider;

  void _setBusy(String? provider) {
    setState(() => _busyProvider = provider);
    widget.onBusyChanged?.call(provider != null);
  }

  Future<void> _signIn(String provider) async {
    if (widget.onBlockedTap != null) {
      widget.onBlockedTap!();
      return;
    }
    _setBusy(provider);
    final done = await _socialSignIn(context, provider, widget.partnerType);
    if (mounted && !done) _setBusy(null);
  }

  @override
  Widget build(BuildContext context) {
    final google = context.select<AppState, bool>((s) => s.googleEnabled);
    final apple = context.select<AppState, bool>((s) => s.appleEnabled);
    final blocked = widget.disabled || _busyProvider != null;
    if (widget.alwaysShow) {
      void tap(String provider, bool connected) {
        HapticFeedback.selectionClick();
        if (connected) {
          _signIn(provider);
        } else {
          showToast(
            context,
            tr('{0} sign-in isn\'t connected yet. Use email or mobile for now.', [provider == 'apple' ? 'Apple' : 'Google']),
            icon: Icons.info_outline_rounded,
          );
        }
      }

      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ProviderButton(
          label: tr('Continue with Google'),
          logo: const GoogleMark(size: 20),
          busy: _busyProvider == 'google',
          onTap: blocked ? null : () => tap('google', google),
        ),
        const SizedBox(height: 10),
        ProviderButton(
          label: tr('Continue with Apple'),
          logo: Icon(Icons.apple_rounded, size: 22, color: AppColors.onPrimary),
          dark: true,
          busy: _busyProvider == 'apple',
          onTap: blocked ? null : () => tap('apple', apple),
        ),
      ]);
    }
    if (!google && !apple) return const SizedBox.shrink();
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (google) ...[
        const SizedBox(height: 10),
        OutlineBtn(
          label: _busyProvider == 'google' ? tr('Opening Google…') : tr('Continue with Google'),
          icon: Icons.g_mobiledata_rounded,
          height: 52,
          onTap: blocked ? null : () => _signIn('google'),
        ),
      ],
      if (apple) ...[
        const SizedBox(height: 10),
        OutlineBtn(
          label: _busyProvider == 'apple' ? tr('Opening Apple…') : tr('Continue with Apple'),
          icon: Icons.apple_rounded,
          height: 52,
          onTap: blocked ? null : () => _signIn('apple'),
        ),
      ],
    ]);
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
  bool _socialBusy = false;
  String? _error;

  bool get _ok => _id.text.trim().length >= 3 && _pw.text.isNotEmpty;

  @override
  void dispose() {
    _id.dispose();
    _pw.dispose();
    super.dispose();
  }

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
      _openAuthLanding(context, landing);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.code == 'RATE_LIMITED' && e.retryAfter != null
            ? tr('Too many attempts. Try again in {0} s.', [e.retryAfter])
            : e.userMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final partner = widget.role == Role.vendor;
    return AuthFrame(
      title: tr('Welcome back'),
      subtitle: partner
          ? tr('Log in to your {0} account.', [widget.partner.label.toLowerCase()])
          : tr('One login for clients, freelancers, studios and creators.'),
      body: AutofillGroup(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: _id,
            onChanged: (_) => setState(() => _error = null),
            style: Txt.body,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email, AutofillHints.telephoneNumber],
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(hintText: tr('Email or mobile number')),
          ),
          const SizedBox(height: 12),
          PasswordField(controller: _pw, onChanged: (_) => setState(() => _error = null), errorText: _error),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => Navigator.of(context).push(fadeRoute(ForgotPasswordScreen(identifier: _id.text.trim()))),
              child: Text(tr('Forgot password?'), style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600)),
            ),
          ),
          const SizedBox(height: 8),
          const OrDivider(),
          const SizedBox(height: 18),
          _SocialAuthButtons(
            alwaysShow: true,
            disabled: _loading,
            partnerType: partner ? widget.partner : null,
            onBusyChanged: (b) => setState(() => _socialBusy = b),
          ),
        ]),
      ),
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        GradientButton(label: tr('Log in'), height: 52, loading: _loading, onTap: _ok && !_socialBusy ? _login : null),
        InlineLink(
          lead: partner ? tr('Not listed yet?  ') : tr('New to Art Crew?  '),
          action: partner ? tr('Join as a partner') : tr('Create account'),
          onTap: () => Navigator.of(context).pushReplacement(
            fadeRoute(partner ? CreatorSignupScreen(type: widget.partner) : const SignupRoleScreen()),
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
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ArtCrewApi.resetPassword(_id.text.trim(), _code.text, _pw.text);
      if (!mounted) return;
      showToast(context, tr('Password changed. Log in with your new password.'));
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
      title: _sent ? tr('Check your inbox') : tr('Reset your password'),
      subtitle: _sent
          ? tr('If an account exists for {0}, we sent it a 6-digit code. It works for 10 minutes.', [_id.text.trim()])
          : tr('Enter the email or mobile number on your account.'),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!_sent)
          TextField(
            controller: _id,
            autofocus: _id.text.isEmpty,
            onChanged: (_) => setState(() => _error = null),
            style: Txt.body,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(hintText: tr('Email or mobile number'), errorText: _error),
          )
        else ...[
          FieldLabel(tr('Code')),
          OtpInput(controller: _code, onChanged: (_) => setState(() => _error = null)),
          FieldLabel(tr('New password')),
          PasswordField(
            controller: _pw,
            hint: tr('8+ characters, a letter and a number'),
            onChanged: (_) => setState(() => _error = null),
            errorText: _error,
          ),
        ],
      ]),
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        GradientButton(
          label: _sent ? tr('Set new password') : tr('Send code'),
          height: 52,
          loading: _busy,
          onTap: _sent
              ? (_code.text.length == 6 && _pw.text.isNotEmpty ? _reset : null)
              : (_id.text.trim().length >= 3 && _cooldown == 0 ? _send : null),
        ),
        if (_sent)
          InlineLink(
            lead: tr('Didn\'t get it?  '),
            action: _cooldown > 0 ? tr('Resend in {0}s', [_cooldown]) : tr('Resend code'),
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
  bool _socialBusy = false;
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
        _SignupStep.phone => _phone.text.isNotEmpty,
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
      if (resend) showToast(context, tr('Code sent again'));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (e.code == 'PHONE_TAKEN') {
        _goTo(_SignupStep.phone, tr('This number already has an account. Log in instead.'));
      } else if (e.code == 'SMS_NOT_CONFIGURED') {
        // The server can't send SMS yet: continue without OTP.
        await context.read<AppState>().refreshAuthConfig();
        if (mounted) _goTo(_SignupStep.password);
      } else {
        setState(() => _error = e.retryAfter != null ? tr('Please wait {0} s before asking again.', [e.retryAfter]) : e.userMessage);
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
          if (mounted) _goTo(_SignupStep.phone, tr('Please verify your number again.'));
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
          tr('What\'s your name?'),
          tr('Freelancers and studios will see this on your bookings.'),
          TextField(
            key: const ValueKey('name'),
            controller: _name,
            autofocus: true,
            onChanged: changed,
            textCapitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.name],
            style: Txt.body.copyWith(fontSize: 16),
            decoration: InputDecoration(hintText: tr('Full name'), errorText: _error),
          ),
        ),
      _SignupStep.email => (
          tr('Nice to meet you, {0}', [first]),
          tr('Where should we send booking receipts?'),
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
          tr('Your mobile number'),
          _otp ? tr('We\'ll text you a 6-digit code to verify it.') : tr('Partners can reach you about your bookings.'),
          PhoneField(key: const ValueKey('phone'), controller: _phone, autofocus: true, onChanged: changed, errorText: _error),
        ),
      _SignupStep.code => (
          tr('Enter the code'),
          tr('Sent to +91 {0}.', [_phone.text]),
          OtpInput(
            key: const ValueKey('code'),
            controller: _code,
            onChanged: changed,
            onCompleted: (_) => _busy ? null : _verifyCode(),
            errorText: _error,
          ),
        ),
      _SignupStep.password => (
          tr('Create a password'),
          tr('At least 8 characters, with a letter and a number.'),
          PasswordField(
            key: const ValueKey('pw'),
            controller: _pw,
            autofocus: true,
            hint: tr('Password'),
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
        stepLabel: tr('{0} of {1}', [_index + 1, _steps.length]),
        onBack: _back,
        body: field,
        bottom: Column(mainAxisSize: MainAxisSize.min, children: [
          GradientButton(
            label: _step == _SignupStep.password ? tr('Create account') : (_step == _SignupStep.code ? tr('Verify') : tr('Continue')),
            height: 52,
            loading: _busy,
            onTap: _canContinue && !_busy && !_socialBusy ? _next : null,
          ),
          if (_step == _SignupStep.name)
            _SocialAuthButtons(
              disabled: _busy,
              onBusyChanged: (b) => setState(() => _socialBusy = b),
            ),
          if (_step == _SignupStep.code)
            InlineLink(
              lead: tr('Didn\'t get it?  '),
              action: _cooldown > 0 ? tr('Resend in {0}s', [_cooldown]) : tr('Resend code'),
              onTap: _cooldown > 0 || _busy ? () {} : () => _sendCode(resend: true),
            )
          else if (_step == _SignupStep.phone && _error != null && _error!.contains(tr('Log in instead.')))
            InlineLink(
              lead: tr('Already with us?  '),
              action: tr('Log in'),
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
  bool _socialBusy = false;

  @override
  void initState() {
    super.initState();
    context.read<AppState>().refreshAuthConfig();
  }

  static const _blurb = {
    VendorType.photographer: 'Photo & video for weddings, events, portraits',
    VendorType.studio: 'Rent out your space by the hour',
    VendorType.creator: 'Paid collabs with local brands',
  };

  @override
  Widget build(BuildContext context) {
    return AuthFrame(
      title: tr('Join Art Crew'),
      subtitle: tr('What best describes you?'),
      body: Column(children: [
        for (final (i, t) in VendorType.values.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          _TypeOption(
            type: t,
            blurb: tr(_blurb[t]!),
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
          label: tr('Continue'),
          height: 52,
          onTap: _type == null || _socialBusy
              ? null
              : () => Navigator.of(context).push(fadeRoute(CreatorSignupScreen(type: _type!))),
        ),
        _SocialAuthButtons(
          partnerType: _type,
          onBlockedTap: _type == null
              ? () => showToast(context, tr('Choose what best describes you first.'), icon: Icons.info_outline_rounded)
              : null,
          onBusyChanged: (b) => setState(() => _socialBusy = b),
        ),
        InlineLink(
          lead: tr('Already a partner?  '),
          action: tr('Log in'),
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
