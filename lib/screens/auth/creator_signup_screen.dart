import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/api/art_crew_api.dart';
import '../../data/api/mappers.dart';
import '../../data/kyc.dart';
import '../../data/mock_data.dart' show shootTypes;
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/auth_widgets.dart';
import '../../widgets/common.dart';
import '../../widgets/package_widgets.dart';
import '../vendor/kyc_screen.dart';
import '../vendor/packages_screen.dart' show categoryChoices, showAddOnEditor;
import '../vendor/portfolio_albums_screen.dart';
import '../vendor/vendor_shell.dart';

enum _Step { account, contact, kyc, studio, work, packages, pricing, availability, review }

/// Partner onboarding against the API.
///
/// About you → contact (creates the account: POST /auth/register with a
/// partner type) → KYC (Phase 4 upload, can be done later) → [studio details] → work & portfolio
/// (image uploads) → [packages] → pricing & add-ons → availability → review
/// (POST /partners/me/submit).
///
/// Every step saves to PATCH /partners/me (or the catalogue / schedule
/// endpoints) when you tap Continue, so a partner can stop and resume.
/// Signed-in partners open this screen to finish or edit their profile; the
/// contact step is skipped for them.
class CreatorSignupScreen extends StatefulWidget {
  final VendorType type;

  /// Jump straight to a step when editing (e.g. 'work' for Portfolio).
  final String? startAt;
  const CreatorSignupScreen({super.key, this.type = VendorType.photographer, this.startAt});

  @override
  State<CreatorSignupScreen> createState() => _CreatorSignupScreenState();
}

class _CreatorSignupScreenState extends State<CreatorSignupScreen> {
  final _pages = PageController();
  int _index = 0;

  late final AppState _app = context.read<AppState>();

  /// True when a partner account already exists (signed in, or registered in this flow).
  late bool _signedIn = _app.role == Role.vendor;
  late final bool _editing = _app.role == Role.vendor && _app.partnerStatus != PartnerStatus.draft;

  // Account
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _area = TextEditingController();
  final _owner = TextEditingController();
  final _handle = TextEditingController();
  final _followers = TextEditingController();
  late final VendorType _type = _signedIn ? _app.partnerType : widget.type;

  // Phone OTP (only when the server requires it)
  final _otp = TextEditingController();
  int _otpState = 0; // 0 not sent · 1 sending · 2 sent · 3 verified
  String? _verificationToken;

  // Studio details
  final _address = TextEditingController();
  int _sizeSqft = 1200;
  int _sets = 1;
  int _capacity = 8;
  final Set<String> _studioKind = {};
  final Set<String> _amenities = {};
  final Set<String> _equipment = {};
  int _minHours = 2;
  static const _studioKinds = ['Cyclorama', 'Natural light', 'Green screen', 'Podcast room', 'Themed sets', 'Product table'];
  static const _amenityOptions = ['Makeup room', 'Changing room', 'AC', 'Wi-Fi', 'Parking', 'Washroom', 'Lounge', 'Pantry', 'Lift access', 'Power backup'];
  static const _equipmentOptions = ['Strobes', 'LED panels', 'Softboxes', 'C-stands', 'Backdrops', 'Fog machine', 'Props', 'Tethering station'];

  // Work
  final List<String> _portfolio = [];
  int _uploading = 0;
  final Set<String> _specialties = {};
  static const _niches = ['Food', 'Fashion', 'Beauty', 'Lifestyle', 'Travel', 'Fitness', 'Tech', 'Comedy', 'Events', 'Local guides'];
  int _experience = 3;
  final _bio = TextEditingController();
  final _tagline = TextEditingController();

  // Pricing
  final _dayRate = TextEditingController();
  final _hourlyRate = TextEditingController();

  // Availability
  final Set<int> _days = {1, 2, 3, 4, 5, 6};
  int _openHour = 9;
  int _closeHour = 20;

  bool _agree = false;
  bool _saving = false;
  bool _submitting = false;
  bool _done = false;
  PartnerStatus? _result;

  /// Field → message from the last failed save, shown under the input.
  Map<String, String> _fieldErrors = {};

  /// The step list is fixed once the flow starts, so registering mid-flow
  /// doesn't shift the pages under the user.
  late final List<_Step> _steps = [
    _Step.account,
    if (!_signedIn) _Step.contact,
    if (!_isCreator) _Step.kyc,
    if (_type == VendorType.studio) _Step.studio,
    _Step.work,
    if (!_isStudio) _Step.packages,
    _Step.pricing,
    _Step.availability,
    _Step.review,
  ];
  _Step get _step => _steps[_index];

  static String _title(_Step s) => switch (s) {
        _Step.account => tr('About you'),
        _Step.contact => tr('Contact'),
        _Step.kyc => 'KYC',
        _Step.studio => tr('Studio details'),
        _Step.work => tr('Your work'),
        _Step.packages => tr('Packages'),
        _Step.pricing => tr('Pricing'),
        _Step.availability => tr('Availability'),
        _Step.review => tr('Review'),
      };

  @override
  void initState() {
    super.initState();
    _app.refreshAuthConfig();
    _app.loadCategories();
    if (_signedIn) _prefill();
    final start = _Step.values.where((s) => s.name == widget.startAt).firstOrNull;
    if (start != null && _steps.contains(start)) {
      _index = _steps.indexOf(start);
      WidgetsBinding.instance.addPostFrameCallback((_) => _pages.jumpToPage(_index));
    }
  }

  /// Fills the form from GET /partners/me so a partner can resume or edit.
  void _prefill() {
    final v = _app.myVendor;
    final u = _app.user;
    _email.text = u?.email ?? '';
    _phone.text = (u?.phone ?? '').replaceFirst('+91', '');
    if (v == null) {
      _name.text = u?.name ?? '';
      return;
    }
    _name.text = v.name;
    _area.text = v.area == 'Ludhiana' ? '' : v.area;
    _owner.text = v.ownerName ?? '';
    _handle.text = v.handle ?? '';
    _followers.text = v.followers ?? '';
    _address.text = v.address ?? '';
    if (v.sizeSqft != null) _sizeSqft = v.sizeSqft!;
    if (v.sets != null) _sets = v.sets!;
    if (v.capacity != null) _capacity = v.capacity!;
    _studioKind.addAll(v.studioTypes);
    _amenities.addAll(v.amenities);
    _equipment.addAll(v.equipment);
    _minHours = v.minHours < 1 ? 1 : v.minHours;
    _portfolio.addAll(v.portfolio);
    _specialties.addAll(v.specialties);
    _experience = v.experienceYears;
    _bio.text = v.bio;
    _tagline.text = v.tagline;
    if (v.dayRate > 0) _dayRate.text = '${v.dayRate}';
    if (v.hourlyRate > 0) _hourlyRate.text = '${v.hourlyRate}';
    if (v.workDays.isNotEmpty) {
      _days
        ..clear()
        ..addAll(v.workDays);
    }
    _openHour = v.openHour;
    _closeHour = v.closeHour > v.openHour ? v.closeHour : v.openHour + 1;
  }

  @override
  void dispose() {
    for (final c in [_handle, _followers, _name, _email, _phone, _password, _otp, _area, _owner, _address, _bio, _tagline, _dayRate, _hourlyRate]) {
      c.dispose();
    }
    _pages.dispose();
    super.dispose();
  }

  // ───────────────────────── validation ─────────────────────────
  bool get _emailOk => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim());
  String get _phoneDigits => _phone.text.replaceAll(RegExp(r'\D'), '');
  bool get _phoneOk => _phoneDigits.isNotEmpty;
  bool get _isStudio => _type == VendorType.studio;
  bool get _isCreator => _type == VendorType.creator;
  bool get _hasAlbums => _app.myVendor?.albums.isNotEmpty ?? false;
  bool get _otpRequired => _app.authConfig.otpRequired;

  bool _valid(_Step s) => switch (s) {
        _Step.account => _name.text.trim().length >= 2 &&
            (!_isStudio || _owner.text.trim().length >= 2) &&
            (!_isCreator || _handle.text.replaceAll('@', '').trim().length >= 2) &&
            _area.text.trim().length >= 2,
        _Step.contact => _emailOk && _phoneOk && (!_otpRequired || _otpState == 3) && _password.text.isNotEmpty,
        _Step.kyc => true,
        _Step.studio => _address.text.trim().length >= 8 && _studioKind.isNotEmpty && _amenities.isNotEmpty,
        _Step.work => _portfolio.length >= 3 && _specialties.isNotEmpty && _uploading == 0,
        _Step.packages => context.read<AppState>().myPackages.isNotEmpty,
        _Step.pricing => (int.tryParse(_dayRate.text) ?? 0) > 0 && (!_isStudio || (int.tryParse(_hourlyRate.text) ?? 0) > 0),
        _Step.availability => _days.isNotEmpty && _closeHour > _openHour,
        _Step.review => _agree || _editing,
      };

  void _go(int i) {
    FocusScope.of(context).unfocus();
    setState(() {
      _index = i;
      _fieldErrors = {};
    });
    _pages.animateToPage(i, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
  }

  // ───────────────────────── API actions ─────────────────────────

  /// Fields for PATCH /partners/me from a step. Type-only fields are sent only
  /// for that type (the server rejects them otherwise).
  Map<String, dynamic> _fieldsFor(_Step s) => switch (s) {
        _Step.account => {
            'display_name': _name.text.trim(),
            'area': _area.text.trim(),
            if (_isStudio) 'owner_name': _owner.text.trim(),
            if (_isCreator) 'handle': _handle.text.trim().replaceAll('@', ''),
            if (_isCreator && followersValue(_followers.text) != null) 'followers': followersValue(_followers.text),
          },
        _Step.studio => {
            'address': _address.text.trim(),
            'size_sqft': _sizeSqft,
            'sets': _sets,
            'capacity': _capacity,
            'studio_types': _studioKind.toList(),
            'amenities': _amenities.toList(),
            'equipment': _equipment.toList(),
          },
        _Step.work => {
            // The flat list would wipe the albums; those are saved on their own screen.
            if (!_hasAlbums) ...{
              'portfolio': _portfolio,
              if (_portfolio.isNotEmpty) 'cover_url': _portfolio.first,
              if (_portfolio.isNotEmpty) 'avatar_url': _portfolio.first,
            },
            if (_isCreator) 'niches': _specialties.toList() else 'specialties': _specialties.toList(),
            'experience_years': _experience,
            'bio': _bio.text.trim().isEmpty ? null : _bio.text.trim(),
            'tagline': _tagline.text.trim().isNotEmpty
                ? _tagline.text.trim()
                : _isStudio
                    ? '${money(_sizeSqft).substring(1)} sq ft · $_sets set${_sets > 1 ? 's' : ''} studio'
                    : _specialties.take(2).join(' & '),
          },
        _Step.pricing => {
            'day_rate': int.parse(_dayRate.text),
            if (_isStudio) 'hourly_rate': int.parse(_hourlyRate.text),
            if (_isStudio) 'min_hours': _minHours,
          },
        _ => const {},
      };

  /// Saves the current step, then moves on. Errors stay on this step.
  Future<void> _continue() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _fieldErrors = {};
    });
    try {
      switch (_step) {
        case _Step.contact:
          await _register();
        case _Step.availability:
          await _app.saveSchedule(_days, _openHour, _closeHour);
        case _Step.account:
          if (_signedIn) await _app.savePartner(_fieldsFor(_Step.account));
        default:
          await _app.savePartner(_fieldsFor(_step));
      }
      if (!mounted) return;
      setState(() => _saving = false);
      _go(_index + 1);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _fieldErrors = {for (final f in e.errors) f.field: f.message};
      });
      if (e.code == 'HANDLE_TAKEN') {
        _fieldErrors['handle'] = e.message;
        _go(_steps.indexOf(_Step.account));
        setState(() => _fieldErrors = {'handle': e.message});
      }
      showError(context, e);
    }
  }

  /// Contact step: create the partner account, then save "About you".
  Future<void> _register() async {
    if (!_signedIn) {
      try {
        await _app.registerPartner(
          type: _type,
          name: _isStudio ? _owner.text.trim() : _name.text.trim(),
          email: _email.text.trim(),
          phone: _phoneDigits,
          password: _password.text,
          verificationToken: _verificationToken,
        );
      } on ApiException catch (e) {
        if (e.code == 'PHONE_NOT_VERIFIED' || e.code == 'INVALID_VERIFICATION_TOKEN') {
          await _app.refreshAuthConfig();
          setState(() {
            _otpState = 0;
            _verificationToken = null;
          });
        }
        rethrow;
      }
      _signedIn = true;
    }
    await _app.savePartner(_fieldsFor(_Step.account));
  }

  Future<void> _sendOtp() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _otpState = 1;
      _fieldErrors = {};
    });
    try {
      final r = await ArtCrewApi.sendOtp(_phoneDigits);
      if (!mounted) return;
      setState(() {
        _otpState = 2;
        _otp.text = r.devOtp ?? '';
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'SMS_NOT_CONFIGURED') {
        await _app.refreshAuthConfig();
        if (mounted) setState(() => _otpState = 0);
        return;
      }
      setState(() {
        _otpState = 0;
        _fieldErrors = {'phone': e.code == 'PHONE_TAKEN' ? tr('This number already has an account. Log in instead.') : e.userMessage};
      });
    }
  }

  Future<void> _verifyOtp() async {
    try {
      final token = await ArtCrewApi.verifyOtp(_phoneDigits, _otp.text);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _verificationToken = token;
        _otpState = 3;
        _fieldErrors = {};
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _otp.clear();
        _fieldErrors = {'otp': e.userMessage};
      });
    }
  }

  Future<void> _editAlbums() async {
    await Navigator.of(context).push(fadeRoute(const PortfolioAlbumsScreen()));
    if (!mounted) return;
    setState(() => _portfolio
      ..clear()
      ..addAll(_app.myVendor?.portfolio ?? const []));
  }

  /// Picks photos from the gallery and uploads each through POST /uploads.
  Future<void> _pickPhotos() async {
    final left = 30 - _portfolio.length;
    if (left <= 0) return showToast(context, tr('You can add up to 30 photos'), icon: Icons.info_outline_rounded);
    final picked = await ImagePicker().pickMultiImage(imageQuality: 85, maxWidth: 2400, limit: left);
    if (picked.isEmpty || !mounted) return;
    setState(() => _uploading += picked.length);
    var failed = 0;
    for (final x in picked.take(left)) {
      try {
        final url = await _app.uploadPartnerImage(File(x.path));
        if (!mounted) return;
        setState(() => _portfolio.add(url));
      } catch (e) {
        failed++;
        if (mounted && failed == 1) showError(context, e);
      } finally {
        if (mounted) setState(() => _uploading--);
      }
    }
  }

  Future<void> _savePackage(Package p) async {
    try {
      await _app.savePackage(p);
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _submit() async {
    if (_editing) {
      showToast(context, tr('Profile saved'));
      Navigator.pop(context);
      return;
    }
    setState(() => _submitting = true);
    try {
      final status = await _app.submitPartner();
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      setState(() {
        _result = status;
        _done = true;
      });
      await Future.delayed(const Duration(milliseconds: 2200));
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(fadeRoute(const VendorShell()), (_) => false);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      if (e.code == 'ALREADY_SUBMITTED') {
        Navigator.of(context).pushAndRemoveUntil(fadeRoute(const VendorShell()), (_) => false);
        return;
      }
      if (e.code == 'PROFILE_INCOMPLETE' && e.errors.isNotEmpty) {
        _showMissing(e.errors);
        return;
      }
      showError(context, e);
    }
  }

  /// Lists what the server says is missing, each linked to its step.
  void _showMissing(List<FieldError> errors) {
    _Step? stepFor(String field) => switch (field) {
          'display_name' || 'area' || 'owner_name' || 'handle' => _Step.account,
          'address' || 'studio_types' || 'amenities' || 'size_sqft' => _Step.studio,
          'portfolio' || 'specialties' || 'niches' => _Step.work,
          'packages' => _Step.packages,
          'day_rate' || 'hourly_rate' || 'min_hours' => _Step.pricing,
          'schedule' || 'work_days' => _Step.availability,
          _ => null,
        };
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SheetContainer(
        child: Material(
          type: MaterialType.transparency,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Almost there'), style: Txt.h1),
          const SizedBox(height: 4),
          Text(tr('Finish these before submitting:'), style: Txt.bodyMuted),
          const SizedBox(height: 10),
          for (final e in errors)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.radio_button_unchecked_rounded, color: AppColors.muted, size: 20),
              title: Text(e.message, style: Txt.body),
              trailing: stepFor(e.field) != null && _steps.contains(stepFor(e.field))
                  ? Icon(Icons.chevron_right_rounded, color: AppColors.muted)
                  : null,
              onTap: () {
                final s = stepFor(e.field);
                Navigator.pop(ctx);
                if (s != null && _steps.contains(s)) _go(_steps.indexOf(s));
              },
            ),
          ]),
        ),
      ),
    );
  }

  // ───────────────────────── build ─────────────────────────
  @override
  Widget build(BuildContext context) {
    final steps = _steps;
    return PopScope(
      canPop: _index == 0 && !_submitting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_submitting && _index > 0) _go(_index - 1);
      },
      child: Scaffold(
        body: Stack(children: [
          SafeArea(
            bottom: false,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Row(children: [
                  RoundBack(onTap: () => _index == 0 ? Navigator.pop(context) : _go(_index - 1)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      tr('{0}  ·  {1} of {2}', [_title(_step), _index + 1, steps.length]),
                      style: Txt.small,
                    ),
                  ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: (_index + 1) / steps.length),
                    duration: const Duration(milliseconds: 400),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, _) => LinearProgressIndicator(
                      value: v,
                      minHeight: 3,
                      backgroundColor: AppColors.border,
                      color: AppColors.text,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: PageView(
                  controller: _pages,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [for (final s in steps) _page(s)],
                ),
              ),
            ]),
          ),
          Positioned(left: 0, right: 0, bottom: 0, child: _bottomBar()),
          if (_submitting) _SubmitOverlay(done: _done, status: _result, kycSent: _app.kyc.status != KycState.notSubmitted, name: _isStudio ? _name.text.trim() : _name.text.trim().split(' ').first),
        ]),
      ),
    );
  }

  Widget _page(_Step s) {
    final children = switch (s) {
      _Step.account => _account(),
      _Step.contact => _contact(),
      _Step.kyc => _kyc(),
      _Step.studio => _studio(),
      _Step.work => _work(),
      _Step.packages => _packagesStep(),
      _Step.pricing => _pricing(),
      _Step.availability => _availability(),
      _Step.review => _review(),
    };
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 26, 24, 140),
      children: children,
    );
  }

  Widget _heading(String title, String sub) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: Txt.display).animate().fadeIn().slideY(begin: 0.15),
        const SizedBox(height: 8),
        Text(sub, style: Txt.bodyMuted),
        const SizedBox(height: 14),
      ]);

  Widget _label(String t, {String? trailing}) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Row(children: [
          Expanded(child: Text(t, style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600))),
          if (trailing != null) Text(trailing, style: Txt.small),
        ]),
      );

  Widget _chip(String label, bool sel, VoidCallback onTap, {IconData? icon}) => Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            gradient: sel ? AppColors.gradient : null,
            color: sel ? null : AppColors.surface,
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: sel ? Colors.transparent : AppColors.border),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[
              Icon(icon, size: 15, color: sel ? AppColors.onPrimary : AppColors.accent),
              const SizedBox(width: 6),
            ],
            Text(tr(label), style: Txt.small.copyWith(color: sel ? AppColors.onPrimary : AppColors.text, fontWeight: FontWeight.w500)),
          ]),
        ),
      );

  // ───────────────────────── Step: account ─────────────────────────
  // ───────────────────────── Step: account ─────────────────────────
  List<Widget> _account() => [
        _heading(_isStudio ? tr('About your studio') : _isCreator ? tr('About you') : tr('Let\'s set up your profile'),
            _isStudio ? tr('Clients see the studio name. Owner details, email and phone stay private.') : _isCreator ? tr('Brands see your name and handle. Email and phone stay private.') : tr('Clients will see your name. Email and phone stay private.')),
        _label(_isStudio ? tr('Studio name') : tr('Full name')),
        TextField(
          controller: _name,
          onChanged: (_) => setState(() {}),
          style: Txt.body,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            hintText: _isStudio ? tr('e.g. Northlight Studios') : tr('Your name'),
            prefixIcon: Icon(_isStudio ? Icons.storefront_outlined : Icons.person_outline_rounded, color: AppColors.muted),
          ),
        ),
        if (_isStudio) ...[
          _label(tr('Owner name')),
          TextField(
            controller: _owner,
            onChanged: (_) => setState(() {}),
            style: Txt.body,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(hintText: tr('As on your ID'), prefixIcon: Icon(Icons.person_outline_rounded, color: AppColors.muted)),
          ),
        ],
        if (_isCreator) ...[
          _label(tr('Instagram handle')),
          TextField(
            controller: _handle,
            onChanged: (_) => setState(() {}),
            style: Txt.body,
            decoration: InputDecoration(
              hintText: '@yourhandle',
              prefixIcon: Icon(Icons.alternate_email_rounded, color: AppColors.muted),
              errorText: _fieldErrors['handle'],
            ),
          ),
          _label(tr('Followers'), trailing: tr('Optional')),
          TextField(
            controller: _followers,
            style: Txt.body,
            keyboardType: TextInputType.text,
            decoration: InputDecoration(hintText: 'e.g. 48K', prefixIcon: Icon(Icons.groups_rounded, color: AppColors.muted)),
          ),
        ],
        _label(_type == VendorType.studio ? tr('Studio area') : tr('Based in')),
        TextField(
          controller: _area,
          onChanged: (_) => setState(() {}),
          style: Txt.body,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(hintText: tr('e.g. Sarabha Nagar, Ludhiana'), prefixIcon: Icon(Icons.location_on_outlined, color: AppColors.muted)),
        ),
      ];

  // ───────────────────────── Step: contact ─────────────────────────
  List<Widget> _contact() => [
        _heading(tr('How can we reach you?'), tr('Only Art Crew sees these. You\'ll log in with your email or phone and this password.')),
        _label(tr('Email')),
        TextField(
          controller: _email,
          onChanged: (_) => setState(() => _fieldErrors.remove('email')),
          style: Txt.body,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          decoration: InputDecoration(
            hintText: 'you@example.com',
            prefixIcon: Icon(Icons.mail_outline_rounded, color: AppColors.muted),
            errorText: _fieldErrors['email'],
          ),
        ),
        _label(tr('Phone number')),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: PhoneField(
              controller: _phone,
              enabled: _otpState == 0,
              onChanged: (_) => setState(() => _fieldErrors.remove('phone')),
              errorText: _fieldErrors['phone'],
            ),
          ),
          if (_otpRequired) ...[
            const SizedBox(width: 10),
            SizedBox(
              width: 108,
              child: _otpState == 3
                  ? Container(
                      height: 50,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.success.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.verified_rounded, size: 16, color: AppColors.success),
                        const SizedBox(width: 5),
                        Text(tr('Verified'), style: Txt.small.copyWith(color: AppColors.success, fontWeight: FontWeight.w700)),
                      ]),
                    ).animate().scale(begin: const Offset(0.7, 0.7), end: const Offset(1, 1), duration: 300.ms, curve: Curves.easeOutBack)
                  : GradientButton(
                      label: _otpState == 2 ? tr('Resend') : tr('Send OTP'),
                      height: 50,
                      loading: _otpState == 1,
                      gradient: AppColors.violetGradient,
                      onTap: _phoneOk && _otpState != 1 ? _sendOtp : null,
                    ),
            ),
          ],
        ]),
        if (_otpRequired && _otpState == 2) ...[
          const SizedBox(height: 14),
          Text(tr('Enter the 6-digit code sent to +91 {0}', [_phone.text]), style: Txt.small),
          const SizedBox(height: 10),
          OtpInput(
            controller: _otp,
            onChanged: (_) => setState(() => _fieldErrors.remove('otp')),
            onCompleted: (_) => _verifyOtp(),
            errorText: _fieldErrors['otp'],
          ),
        ],
        _label(tr('Password')),
        PasswordField(
          controller: _password,
          hint: tr('8+ characters, a letter and a number'),
          onChanged: (_) => setState(() => _fieldErrors.remove('password')),
          errorText: _fieldErrors['password'],
        ),
      ];

  // ───────────────────────── Step: KYC ─────────────────────────
  /// The account exists by now, so documents can be uploaded here (Phase 4).
  /// It can also be done later from the dashboard; the profile goes live
  /// only once KYC is approved.
  List<Widget> _kyc() {
    final kyc = context.watch<AppState>().kyc;
    final open = kyc.canSubmit && !_app.kycUnavailable;
    return [
      _heading(tr('Verify your identity'), tr('Upload your Aadhaar and PAN and add where we should send payouts. You go live once Art Crew approves it.')),
      const KycStatusCard(),
      if (open) ...[
        const SizedBox(height: 14),
        GradientButton(
          label: kyc.status == KycState.rejected ? tr('Submit again') : tr('Verify now'),
          height: 48,
          onTap: () => Navigator.of(context).push(fadeRoute(const KycFormScreen())),
        ),
        const SizedBox(height: 10),
        Text(tr('You can also do this later from your dashboard.'), style: Txt.small),
      ],
    ];
  }

  // ───────────────────────── Step: studio details ─────────────────────────
  // ───────────────────────── Step: studio details ─────────────────────────
  Widget _counterRow(IconData icon, String label, int value, ValueChanged<int> onChanged,
          {int step = 1, int min = 1, int max = 99, String Function(int)? format}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(icon, size: 19, color: AppColors.accent),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: Txt.body)),
          CountStepper(value: value, step: step, min: min, max: max, format: format, onChanged: onChanged),
        ]),
      );

  Widget _multiChips(List<String> options, Set<String> into) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final o in options)
          _chip(o, into.contains(o), () => setState(() => into.contains(o) ? into.remove(o) : into.add(o)),
              icon: into.contains(o) ? Icons.check_rounded : null),
      ]);

  List<Widget> _studio() => [
        _heading(tr('Add address'), tr('Where is your studio? Then tell us about the space.')),
        _label(tr('Full address')),
        TextField(
          controller: _address,
          onChanged: (_) => setState(() {}),
          maxLines: 2,
          style: Txt.body,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: tr('Unit, building, street, area'),
            prefixIcon: Icon(Icons.location_on_outlined, color: AppColors.muted),
          ),
        ),
        const SizedBox(height: 6),
        Text(tr('Shared with clients only after they book.'), style: Txt.small),
        _label(tr('The space')),
        Card2(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(children: [
            _counterRow(Icons.square_foot_rounded, tr('Floor area'), _sizeSqft, (v) => setState(() => _sizeSqft = v),
                step: 100, min: 200, max: 20000, format: (v) => tr('{0} ft²', [money(v).substring(1)])),
            Divider(height: 1, color: AppColors.border),
            _counterRow(Icons.view_quilt_rounded, tr('Shooting sets'), _sets, (v) => setState(() => _sets = v), max: 12),
            Divider(height: 1, color: AppColors.border),
            _counterRow(Icons.groups_rounded, tr('Max people'), _capacity, (v) => setState(() => _capacity = v), max: 100),
          ]),
        ),
        _label(tr('Studio type'), trailing: tr('{0} selected', [_studioKind.length])),
        _multiChips(_studioKinds, _studioKind),
        _label(tr('Amenities'), trailing: tr('{0} selected', [_amenities.length])),
        _multiChips(_amenityOptions, _amenities),
        _label(tr('Equipment included'), trailing: tr('Optional')),
        _multiChips(_equipmentOptions, _equipment),
      ];

  // ───────────────────────── Step: work ─────────────────────────
  List<Widget> _work() => [
        _heading(_isStudio ? tr('Show the studio') : tr('Show off your work'),
            _isStudio ? tr('Add at least 3 photos of your sets and space. The first one is your cover.') : tr('Add at least 3 of your best shots. These become your portfolio.')),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          children: [
            for (final (i, p) in _portfolio.indexed)
              Stack(fit: StackFit.expand, children: [
                NetImg(p, radius: BorderRadius.circular(14)),
                if (i == 0)
                  Positioned(
                    left: 6,
                    bottom: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                      child: Text(tr('COVER'), style: Txt.tiny.copyWith(color: Colors.white, fontSize: 9)),
                    ),
                  ),
                if (!_hasAlbums) Positioned(
                  top: 4,
                  right: 4,
                  child: GestureDetector(
                    onTap: () => setState(() => _portfolio.removeAt(i)),
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                      child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
                    ),
                  ),
                ),
              ]).animate().fadeIn(duration: 300.ms).scale(begin: const Offset(0.85, 0.85)),
            for (var u = 0; u < _uploading; u++)
              Container(
                decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(14)),
                child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent))),
              ),
            if (!_hasAlbums && _portfolio.length + _uploading < 30)
              Pressable(
                onTap: _pickPhotos,
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.accent.withValues(alpha: 0.5), width: 1.4),
                  ),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Icon(Icons.add_photo_alternate_rounded, color: AppColors.accent),
                          const SizedBox(height: 4),
                          Text(tr('Add photos'), style: Txt.small.copyWith(color: AppColors.accent, fontWeight: FontWeight.w600)),
                        ]),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(tr('{0} added{1}', [_portfolio.length, _portfolio.length < 3 ? tr(' · {0} more needed', [3 - _portfolio.length]) : '']), style: Txt.small),
        if (_hasAlbums) ...[
          const SizedBox(height: 10),
          OutlineBtn(label: tr('Edit albums'), icon: Icons.photo_library_outlined, onTap: _editAlbums),
        ],
        _label(_isStudio ? tr('Best suited for') : _isCreator ? tr('Your niches') : tr('What do you shoot?'), trailing: tr('{0} selected', [_specialties.length])),
        Wrap(spacing: 8, runSpacing: 8, children: [
          // The categories clients browse by, so partners are found under them.
          // Creators also keep finer niches that aren't categories.
          for (final (t, label) in context.watch<AppState>().categoryTags(
                type: _type,
                fallback: _isStudio
                    ? const ['Fashion', 'Product', 'Portrait', 'Reels', 'Video', 'Podcast', 'Maternity', 'Event']
                    : _isCreator
                        ? _niches
                        : shootTypes,
                keep: [if (_isCreator) ..._niches, ...?_app.myVendor?.specialties, ..._specialties],
              ))
            _chip(label, _specialties.contains(t), () => setState(() => _specialties.contains(t) ? _specialties.remove(t) : _specialties.add(t))),
        ]),
        _label(tr('Experience')),
        Card2(
          child: Row(children: [
            Icon(Icons.workspace_premium_rounded, color: AppColors.accent, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(_isStudio ? tr('Years operating') : _isCreator ? tr('Years creating') : tr('Years shooting'), style: Txt.body)),
            CountStepper(value: _experience, min: 0, max: 40, format: (v) => tr('{0} yrs', [v]), onChanged: (v) => setState(() => _experience = v)),
          ]),
        ),
        _label(tr('Tagline'), trailing: tr('Optional')),
        TextField(
          controller: _tagline,
          maxLength: 160,
          style: Txt.body,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(hintText: _isStudio ? tr('e.g. Daylight studio with a white cyc') : tr('e.g. Candid weddings across Punjab'), counterText: ''),
        ),
        _label(tr('About you'), trailing: tr('Optional')),
        TextField(
          controller: _bio,
          maxLines: 3,
          style: Txt.body,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(hintText: tr('Your style, what clients can expect, gear…')),
        ),
      ];

  // ───────────────────────── Step: packages ─────────────────────────
  List<Widget> _packagesStep() {
    final packages = context.watch<AppState>().myPackages;
    return [
      _isCreator
          ? _heading(tr('Create your collab packages'), tr('e.g. Café reel: 1 reel + 3 stories. Brands book these by date.'))
          : _heading(tr('Create your packages'), tr('Bundle a shoot for an occasion — e.g. Birthday: 10 reels, 5 posts, celebrations coverage. Clients book these by date.')),
      if (packages.isEmpty)
        Card2(
          child: Row(children: [
            Icon(Icons.inventory_2_outlined, color: AppColors.muted),
            const SizedBox(width: 12),
            Expanded(child: Text(tr('No packages yet. Start from a template or build your own.'), style: Txt.bodyMuted)),
          ]),
        ),
      for (final p in packages)
        Padding(
          key: ValueKey(p.id),
          padding: const EdgeInsets.only(bottom: 10),
          child: PackageCard(
            p,
            trailing: PopupMenuButton<String>(
              icon: Icon(Icons.more_vert_rounded, size: 20, color: AppColors.muted),
              onSelected: (k) async {
                if (k == 'edit') {
                  final e = await showPackageEditor(context, existing: p, groups: _app.myGroups, categories: categoryChoices(_app));
                  if (e != null) await _savePackage(e);
                } else {
                  try {
                    await _app.removePackage(p.id);
                  } catch (e) {
                    if (mounted) showError(context, e);
                  }
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'edit', child: Text(tr('Edit'))),
                PopupMenuItem(value: 'delete', child: Text(tr('Remove'))),
              ],
            ),
          ).animate().fadeIn(duration: 300.ms).slideY(begin: 0.08),
        ),
      const SizedBox(height: 6),
      OutlineBtn(
        label: packages.isEmpty ? tr('Create your first package') : tr('Add another package'),
        icon: Icons.add_rounded,
        onTap: () async {
          final p = await showPackageEditor(context, groups: _app.myGroups, categories: categoryChoices(_app));
          if (p != null) await _savePackage(p);
        },
      ),
    ];
  }

  // ───────────────────────── Step: pricing ─────────────────────────
  Widget _rupeeField(TextEditingController c, String hint) => TextField(
        controller: c,
        onChanged: (_) => setState(() {}),
        style: Txt.body,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(7)],
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: const Padding(
            padding: EdgeInsets.only(left: 14, right: 6),
            child: Text('₹', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        ),
      );

  List<Widget> _pricing() {
    final addOns = context.watch<AppState>().myAddOns;
    return [
      _heading(tr('Pricing & add-ons'),
          !_isStudio ? tr('Set your full-day rate. Add-ons are offered to clients in the booking details step.') : tr('Set your hourly and full-day rates, plus optional add-ons.')),
      if (_isStudio) ...[
        _label(tr('Hourly rate'), trailing: tr('Required')),
        _rupeeField(_hourlyRate, tr('Per hour, e.g. 1500')),
        _label(tr('Minimum booking')),
        Card2(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: _counterRow(Icons.timelapse_rounded, tr('Minimum hours'), _minHours, (v) => setState(() => _minHours = v),
              max: 12, format: (v) => tr('{0} hr{1}', [v, v > 1 ? 's' : ''])),
        ),
      ],
      _label(tr('Full-day rate'), trailing: tr('Required')),
      _rupeeField(_dayRate, tr('Whole-day coverage, e.g. 16000')),
      _label(tr('Add-ons'), trailing: addOns.isEmpty ? tr('Optional') : tr('{0} added', [addOns.length])),
      for (final a in addOns)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Card2(
            onTap: () => showAddOnEditor(context, existing: a),
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(children: [
              Icon(a.icon, size: 19, color: AppColors.accent),
              const SizedBox(width: 10),
              Expanded(child: Text(a.name, style: Txt.h3)),
              Text('+${money(a.price)}', style: Txt.h3),
              IconButton(
                tooltip: tr('Remove'),
                icon: Icon(Icons.close_rounded, size: 18, color: AppColors.muted),
                onPressed: () async {
                  try {
                    await _app.removeAddOn(a.id);
                  } catch (e) {
                    if (mounted) showError(context, e);
                  }
                },
              ),
            ]),
          ),
        ),
      OutlineBtn(
        label: tr('Add an add-on'),
        icon: Icons.add_rounded,
        onTap: () => showAddOnEditor(context),
      ),
    ];
  }

  // ───────────────────────── Step: availability ─────────────────────────
  List<Widget> _availability() {
    final names = [tr('Mon'), tr('Tue'), tr('Wed'), tr('Thu'), tr('Fri'), tr('Sat'), tr('Sun')];
    return [
      _heading(tr('When are you available?'), tr('Clients can only pick dates on your working days.')),
      _label(tr('Working days'), trailing: tr('{0} days', [_days.length])),
      Row(children: [
        for (var d = 1; d <= 7; d++) ...[
          if (d > 1) const SizedBox(width: 6),
          Expanded(
            child: Pressable(
              onTap: () => setState(() => _days.contains(d) ? _days.remove(d) : _days.add(d)),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: _days.contains(d) ? AppColors.gradient : null,
                  color: _days.contains(d) ? null : AppColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _days.contains(d) ? Colors.transparent : AppColors.border),
                ),
                child: Text(names[d - 1],
                    style: Txt.small.copyWith(color: _days.contains(d) ? AppColors.onPrimary : AppColors.text, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ],
      ]),
      _label(tr('Working hours')),
      Card2(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Icon(Icons.wb_twilight_rounded, size: 19, color: AppColors.accent),
              const SizedBox(width: 10),
              Expanded(child: Text(tr('Starts'), style: Txt.body)),
              CountStepper(value: _openHour, min: 5, max: _closeHour - 1, format: (h) => hourLabel(h).replaceAll(':00', ''), onChanged: (h) => setState(() => _openHour = h)),
            ]),
          ),
          Divider(height: 1, color: AppColors.border),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Icon(Icons.nights_stay_rounded, size: 19, color: AppColors.accent),
              const SizedBox(width: 10),
              Expanded(child: Text(tr('Ends'), style: Txt.body)),
              CountStepper(value: _closeHour, min: _openHour + 1, max: 24, format: (h) => hourLabel(h).replaceAll(':00', ''), onChanged: (h) => setState(() => _closeHour = h)),
            ]),
          ),
        ]),
      ),
    ];
  }

  // ───────────────────────── Step: review ─────────────────────────
  // ───────────────────────── Step: review ─────────────────────────
  List<Widget> _review() {
    final names = [tr('Mon'), tr('Tue'), tr('Wed'), tr('Thu'), tr('Fri'), tr('Sat'), tr('Sun')];
    final days = (_days.toList()..sort()).map((d) => names[d - 1]).join(', ');
    Widget row(IconData i, String k, String v, _Step edit) => InkWell(
          onTap: () => _go(_steps.indexOf(edit)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(i, size: 17, color: AppColors.muted),
              const SizedBox(width: 10),
              SizedBox(width: 88, child: Text(k, style: Txt.small)),
              Expanded(child: Text(v, style: Txt.body.copyWith(fontSize: 13), textAlign: TextAlign.right)),
              const SizedBox(width: 6),
              Icon(Icons.edit_rounded, size: 14, color: AppColors.accent),
            ]),
          ),
        );
    return [
      _heading(_editing ? tr('Your profile') : tr('Ready to submit?'), _editing ? tr('Everything is saved. Tap any row to edit.') : tr('Check your details. Tap any row to edit.')),
      Card2(
        child: Row(children: [
          if (_portfolio.isNotEmpty) NetImg(_portfolio.first, width: 58, height: 58, radius: BorderRadius.circular(16)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(_name.text, style: Txt.h2, overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 6),
                if (_app.myVendor?.verified ?? false) Icon(Icons.verified_rounded, color: AppColors.info, size: 18),
              ]),
              Text('${_type.label}${_isCreator ? ' · ${_handle.text}' : ''} · ${_area.text}', style: Txt.small),
              Text(_specialties.map(tr).join(' · '), style: Txt.small, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      Card2(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        child: Column(children: [
          row(Icons.mail_outline_rounded, tr('Email'), _email.text, _steps.contains(_Step.contact) ? _Step.contact : _Step.account),
          Divider(height: 1, color: AppColors.border),
          row(Icons.phone_iphone_rounded, tr('Phone'), '+91 ${_phone.text}${_otpState == 3 || (_app.user?.phoneVerified ?? false) ? ' ✓' : ''}', _steps.contains(_Step.contact) ? _Step.contact : _Step.account),
          if (_isStudio) ...[
            Divider(height: 1, color: AppColors.border),
            row(Icons.person_outline_rounded, tr('Owner'), _owner.text, _Step.account),
          ],
          Divider(height: 1, color: AppColors.border),
          if (!_isCreator) row(Icons.verified_user_outlined, 'KYC', switch (context.watch<AppState>().kyc.status) {
            KycState.notSubmitted => tr('Not submitted yet. Needed to go live'),
            KycState.pending => tr('Submitted · under review'),
            KycState.approved => tr('Verified'),
            KycState.rejected => tr('Needs changes'),
          }, _Step.kyc),
          if (_isStudio) ...[
            Divider(height: 1, color: AppColors.border),
            row(Icons.square_foot_rounded, tr('Space'), tr('{0} ft² · {1} set{2} · up to {3} people', [money(_sizeSqft).substring(1), _sets, _sets > 1 ? 's' : '', _capacity]), _Step.studio),
            Divider(height: 1, color: AppColors.border),
            row(Icons.check_circle_outline_rounded, tr('Amenities'), [..._studioKind, ..._amenities].map(tr).join(', '), _Step.studio),
          ],
          Divider(height: 1, color: AppColors.border),
          row(Icons.photo_library_outlined, tr('Portfolio'), tr('{0} photos · {1} yrs exp', [_portfolio.length, _experience]), _Step.work),
          if (!_isStudio) ...[
            Divider(height: 1, color: AppColors.border),
            row(Icons.inventory_2_outlined, tr('Packages'), context.watch<AppState>().myPackages.map((p) => p.name).join(', '), _Step.packages),
          ],
          Divider(height: 1, color: AppColors.border),
          row(Icons.sell_outlined, tr('Pricing'),
              '${_isStudio ? tr('{0}/hr (min {1}) · ', [money(int.tryParse(_hourlyRate.text) ?? 0), _minHours]) : ''}${money(int.tryParse(_dayRate.text) ?? 0)}/day', _Step.pricing),
          Divider(height: 1, color: AppColors.border),
          row(Icons.add_circle_outline_rounded, tr('Add-ons'), _app.myAddOns.isEmpty ? tr('None') : _app.myAddOns.map((a) => a.name).join(', '), _Step.pricing),
          Divider(height: 1, color: AppColors.border),
          row(Icons.schedule_rounded, tr('Available'), '$days\n${hourLabel(_openHour)} – ${hourLabel(_closeHour)}', _Step.availability),
        ]),
      ),
      const SizedBox(height: 16),
      if (!_editing) Pressable(
        onTap: () => setState(() => _agree = !_agree),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(7),
              gradient: _agree ? AppColors.gradient : null,
              border: Border.all(color: _agree ? Colors.transparent : AppColors.muted, width: 1.5),
            ),
            child: _agree ? Icon(Icons.check_rounded, size: 14, color: AppColors.onPrimary) : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(tr('I agree to the Art Crew Partner Terms, commission (10%) and cancellation policy.'),
                style: Txt.small.copyWith(color: AppColors.text)),
          ),
        ]),
      ),
    ];
  }

  // ───────────────────────── Bottom bar ─────────────────────────
  Widget _bottomBar() {
    final last = _index == _steps.length - 1;
    final ok = _valid(_step);
    final hint = switch (_step) {
      _Step.contact => _otpRequired && _otpState != 3 && _emailOk ? tr('Verify your phone to continue') : null,
      _Step.work => _uploading > 0
          ? tr('Uploading {0} photo{1}…', [_uploading, _uploading == 1 ? '' : 's'])
          : _portfolio.length < 3
              ? tr('Add at least 3 photos')
              : (_specialties.isEmpty ? (_isStudio ? tr('Pick what your studio suits') : _isCreator ? tr('Pick your niches') : tr('Pick what you shoot')) : null),
      _Step.packages => tr('Add at least one package'),
      _Step.pricing => _isStudio && (int.tryParse(_hourlyRate.text) ?? 0) <= 0
          ? tr('Enter your hourly rate to continue')
          : tr('Enter your full-day rate to continue'),
      _Step.review => _editing ? null : tr('Tick the box to agree to the partner terms'),
      _ => null,
    };
    final label = last
        ? (_editing ? tr('Done') : _isCreator ? tr('Submit & go live') : tr('Submit for review'))
        : tr('Continue');
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          padding: EdgeInsets.fromLTRB(20, 12, 20, 14 + MediaQuery.of(context).padding.bottom),
          decoration: BoxDecoration(color: AppColors.bg),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (!ok && hint != null) ...[
              Text(hint, style: Txt.small),
              const SizedBox(height: 8),
            ],
            GradientButton(
              label: label,
              height: 52,
              loading: _saving,
              gradient: AppColors.violetGradient,
              onTap: ok && !_saving ? () => last ? _submit() : _continue() : null,
            ),
          ]),
        ),
      ),
    );
  }
}

class _SubmitOverlay extends StatelessWidget {
  final bool done;
  final String name;
  final PartnerStatus? status;
  final bool kycSent;
  const _SubmitOverlay({required this.done, required this.name, this.status, this.kycSent = false});

  @override
  Widget build(BuildContext context) {
    final live = status == PartnerStatus.live;
    return Positioned.fill(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          color: AppColors.bg.withValues(alpha: 0.85),
          alignment: Alignment.center,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 400),
            transitionBuilder: (c, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: a, child: c)),
            child: done
                ? Padding(
                    key: const ValueKey('done'),
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Container(
                        width: 92,
                        height: 92,
                        decoration: BoxDecoration(gradient: AppColors.violetGradient, shape: BoxShape.circle),
                        child: Icon(live ? Icons.check_rounded : Icons.hourglass_top_rounded, color: AppColors.onPrimary, size: 44),
                      ).animate().scale(begin: const Offset(0.5, 0.5), end: const Offset(1, 1), duration: 600.ms, curve: Curves.elasticOut),
                      const SizedBox(height: 22),
                      Text(live ? tr('You\'re live, {0}!', [name]) : tr('Submitted, {0}!', [name]), style: Txt.h1, textAlign: TextAlign.center),
                      const SizedBox(height: 6),
                      Text(
                        live
                            ? tr('Clients can now find and book you.')
                            : kycSent
                                ? tr('Our team will review your verification. You\'ll go live once it\'s approved.')
                                : tr('Verify your identity from your dashboard. You\'ll go live once it\'s approved.'),
                        style: Txt.bodyMuted,
                        textAlign: TextAlign.center,
                      ),
                    ]),
                  )
                : Column(key: const ValueKey('busy'), mainAxisSize: MainAxisSize.min, children: [
                    SizedBox(width: 64, height: 64, child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.violet)),
                    const SizedBox(height: 22),
                    Text(tr('Submitting your profile'), style: Txt.h3),
                    const SizedBox(height: 6),
                    Text(tr('Checking everything is in place…'), style: Txt.small),
                  ]),
          ),
        ),
      ),
    );
  }
}
