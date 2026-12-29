import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/api/art_crew_api.dart';
import '../../data/mock_data.dart' show shootTypes;
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/auth_widgets.dart';
import '../../widgets/cards.dart';
import '../../widgets/common.dart';
import '../auth/auth_screen.dart';

/// Shared frame for the account pages: back button, title, scrolling body,
/// optional pinned button.
class _Page extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final Widget? bottom;
  final Future<void> Function()? onRefresh;
  const _Page({required this.title, required this.children, this.bottom, this.onRefresh});

  @override
  Widget build(BuildContext context) {
    Widget list = ListView(
      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: children,
    );
    if (onRefresh != null) list = RefreshIndicator(color: AppColors.text, onRefresh: onRefresh!, child: list);
    return Scaffold(
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 20, 0),
              child: Row(children: [
                const BackBtn(),
                const SizedBox(width: 4),
                Expanded(child: Text(title, style: Txt.h3)),
              ]),
            ),
            Expanded(child: list),
            if (bottom != null) Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 16), child: bottom),
          ]),
        ),
      ),
    );
  }
}

// ───────────────────────── Edit profile ─────────────────────────
/// PATCH /me: name, email, area, profile photo. Phone changes go through OTP.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  late final AppUser _u = context.read<AppState>().user!;
  late final _name = TextEditingController(text: _u.name);
  late final _email = TextEditingController(text: _u.email);
  late final _area = TextEditingController(text: _u.area);
  bool _saving = false;
  bool _photo = false;
  Map<String, String> _errors = {};

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _area.dispose();
    super.dispose();
  }

  bool get _changed =>
      _name.text.trim() != _u.name || _email.text.trim() != _u.email || _area.text.trim() != _u.area;

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _errors = {};
    });
    try {
      await context.read<AppState>().updateProfile(
            name: _name.text.trim() != _u.name ? _name.text.trim() : null,
            email: _email.text.trim() != _u.email ? _email.text.trim() : null,
            area: _area.text.trim() != _u.area ? _area.text.trim() : null,
          );
      if (!mounted) return;
      showToast(context, tr('Profile saved'));
      Navigator.pop(context);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errors = {for (final f in e.errors) f.field: f.message};
        if (e.code == 'EMAIL_TAKEN') _errors['email'] = e.message;
      });
      if (_errors.isEmpty) showError(context, e);
    }
  }

  Future<void> _changePhoto() async {
    final state = context.read<AppState>();
    final hasPhoto = state.userAvatar != null && state.userAvatar!.isNotEmpty;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SheetContainer(
        child: Material(
          type: MaterialType.transparency,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(tr('Choose from gallery')),
            onTap: () => Navigator.pop(ctx, 'gallery'),
          ),
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: Text(tr('Take a photo')),
            onTap: () => Navigator.pop(ctx, 'camera'),
          ),
          if (hasPhoto)
            ListTile(
              leading: Icon(Icons.delete_outline_rounded, color: AppColors.danger),
              title: Text(tr('Remove photo'), style: TextStyle(color: AppColors.danger)),
              onTap: () => Navigator.pop(ctx, 'remove'),
            ),
          ]),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'remove') {
      setState(() => _photo = true);
      await runAction(context, state.removeProfilePhoto, done: tr('Photo removed'));
      if (mounted) setState(() => _photo = false);
      return;
    }
    final x = await ImagePicker().pickImage(
      source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1200,
      imageQuality: 85,
    );
    if (x == null || !mounted) return;
    setState(() => _photo = true);
    await runAction(context, () => state.uploadProfilePhoto(File(x.path)), done: tr('Photo updated'));
    if (mounted) setState(() => _photo = false);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final user = state.user;
    if (user == null) return const SizedBox.shrink();
    return _Page(
      title: tr('Edit profile'),
      bottom: GradientButton(
        label: tr('Save'),
        height: 52,
        loading: _saving,
        onTap: _changed && _name.text.trim().length >= 2 && !_saving ? _save : null,
      ),
      children: [
        Center(
          child: Pressable(
            onTap: _photo ? null : _changePhoto,
            child: Stack(children: [
              Avatar(url: state.userAvatar, name: user.name, size: 92, ring: true),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(color: AppColors.primary, shape: BoxShape.circle, border: Border.all(color: AppColors.bg, width: 2)),
                  child: _photo
                      ? Padding(
                          padding: const EdgeInsets.all(7),
                          child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.onPrimary),
                        )
                      : Icon(Icons.photo_camera_rounded, size: 15, color: AppColors.onPrimary),
                ),
              ),
            ]),
          ),
        ),
        FieldLabel(tr('Name')),
        TextField(
          controller: _name,
          onChanged: (_) => setState(() => _errors.remove('name')),
          textCapitalization: TextCapitalization.words,
          style: Txt.body,
          decoration: InputDecoration(hintText: tr('Full name'), errorText: _errors['name']),
        ),
        FieldLabel(tr('Email')),
        TextField(
          controller: _email,
          onChanged: (_) => setState(() => _errors.remove('email')),
          keyboardType: TextInputType.emailAddress,
          style: Txt.body,
          decoration: InputDecoration(hintText: 'name@example.com', errorText: _errors['email']),
        ),
        FieldLabel(tr('Locality')),
        TextField(
          controller: _area,
          onChanged: (_) => setState(() => _errors.remove('area')),
          textCapitalization: TextCapitalization.words,
          style: Txt.body,
          decoration: InputDecoration(hintText: tr('e.g. Sarabha Nagar'), errorText: _errors['area']),
        ),
        FieldLabel(tr('Mobile number')),
        Card2(
          onTap: () => Navigator.of(context).push(fadeRoute(const ChangePhoneScreen())),
          child: Row(children: [
            Expanded(child: Text((user.phone ?? '').isEmpty ? tr('Add a number') : _prettyPhone(user.phone!), style: Txt.body)),
            if (user.phoneVerified) ...[
              Icon(Icons.verified_rounded, size: 16, color: AppColors.success),
              const SizedBox(width: 8),
            ],
            Text(tr('Change'), style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600)),
          ]),
        ),
      ],
    );
  }
}

// ───────────────────────── Change phone ─────────────────────────
/// New number → OTP → POST /me/phone. Needs SMS on the server.
class ChangePhoneScreen extends StatefulWidget {
  const ChangePhoneScreen({super.key});

  @override
  State<ChangePhoneScreen> createState() => _ChangePhoneScreenState();
}

class _ChangePhoneScreenState extends State<ChangePhoneScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  bool _sent = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    context.read<AppState>().refreshAuthConfig();
  }

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await ArtCrewApi.sendOtp(_phone.text);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _sent = true;
        _code.text = r.devOtp ?? '';
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.code == 'PHONE_TAKEN' ? tr('This number belongs to another account.') : e.userMessage;
      });
    }
  }

  Future<void> _verify() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final token = await ArtCrewApi.verifyOtp(_phone.text, _code.text);
      if (!mounted) return;
      await context.read<AppState>().setPhone(_phone.text, token);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      showToast(context, tr('Number updated'));
      Navigator.pop(context);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _code.clear();
        _error = e.userMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final available = context.select<AppState, bool>((s) => s.authConfig.otpAvailable);
    if (!available) {
      return ComingSoonView(
        icon: Icons.sms_outlined,
        title: tr('Changing your number opens soon'),
        subtitle: tr('We\'ll verify your new number by SMS once text messages are switched on.'),
        showBack: true,
      );
    }
    return _Page(
      title: tr('Change number'),
      bottom: GradientButton(
        label: _sent ? tr('Verify') : tr('Send code'),
        height: 52,
        loading: _busy,
        onTap: _busy ? null : (_sent ? (_code.text.length == 6 ? _verify : null) : (_phone.text.isNotEmpty ? _send : null)),
      ),
      children: [
        Text(_sent ? tr('Enter the code sent to +91 {0}.', [_phone.text]) : tr('We\'ll text a 6-digit code to your new number.'), style: Txt.bodyMuted),
        const SizedBox(height: 18),
        if (!_sent)
          PhoneField(controller: _phone, autofocus: true, onChanged: (_) => setState(() => _error = null), errorText: _error)
        else
          OtpInput(
            controller: _code,
            onChanged: (_) => setState(() => _error = null),
            onCompleted: (_) => _busy ? null : _verify(),
            errorText: _error,
          ),
      ],
    );
  }
}

// ───────────────────────── Password & security ─────────────────────────
/// Change password, signed-in devices, sign out everywhere, delete account.
class SecurityScreen extends StatefulWidget {
  const SecurityScreen({super.key});

  @override
  State<SecurityScreen> createState() => _SecurityScreenState();
}

class _SecurityScreenState extends State<SecurityScreen> {
  late Future<List<DeviceSession>> _sessions = context.read<AppState>().sessions();

  Future<void> _reload() async {
    final f = context.read<AppState>().sessions();
    setState(() => _sessions = f);
    await f.catchError((_) => <DeviceSession>[]);
  }

  Future<void> _signOutEverywhere() async {
    final ok = await _confirm(
      context,
      title: tr('Sign out of all devices?'),
      body: tr('You\'ll need to log in again on every phone, including this one.'),
      action: tr('Sign out everywhere'),
    );
    if (!ok || !mounted) return;
    final state = context.read<AppState>();
    Navigator.of(context).pushAndRemoveUntil(fadeRoute(const AuthScreen()), (_) => false);
    await state.logout(allDevices: true);
  }

  Future<void> _delete() async {
    final reason = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SheetContainer(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr('Delete your account?'), style: Txt.h1),
            const SizedBox(height: 6),
            Text(
              tr('Your profile, saved partners and addresses will be removed and you\'ll be signed out. This can\'t be undone.'),
              style: Txt.bodyMuted,
            ),
            const SizedBox(height: 14),
            TextField(
              controller: reason,
              maxLength: 300,
              maxLines: 2,
              style: Txt.body,
              decoration: InputDecoration(hintText: tr('Why are you leaving? (optional)'), counterText: ''),
            ),
            const SizedBox(height: 14),
            GradientButton(label: tr('Delete my account'), height: 50, onTap: () => Navigator.pop(ctx, true)),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Keep my account'))),
          ]),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final state = context.read<AppState>();
    final r = reason.text.trim();
    try {
      await state.deleteAccount(reason: r.isEmpty ? null : r);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(fadeRoute(const AuthScreen()), (_) => false);
      showToast(context, tr('Your account was deleted'));
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _Page(
      title: tr('Password & security'),
      onRefresh: _reload,
      children: [
        Card2(
          onTap: () => Navigator.of(context).push(fadeRoute(const ChangePasswordScreen())),
          child: Row(children: [
            Icon(Icons.lock_outline_rounded, size: 21, color: AppColors.text),
            const SizedBox(width: 14),
            Expanded(child: Text(tr('Change password'), style: Txt.body)),
            Icon(Icons.chevron_right_rounded, color: AppColors.muted),
          ]),
        ),
        const SizedBox(height: 24),
        Text(tr('SIGNED-IN DEVICES'), style: Txt.tiny),
        const SizedBox(height: 10),
        FutureBuilder<List<DeviceSession>>(
          future: _sessions,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const ShimmerBox(height: 120, radius: 18);
            if (snap.hasError) {
              return ErrorRetry(message: snap.error is ApiException ? (snap.error as ApiException).userMessage : tr('Couldn\'t load devices.'), onRetry: _reload);
            }
            final list = snap.data!;
            if (list.isEmpty) return Text(tr('No other devices.'), style: Txt.bodyMuted);
            return Card2(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(children: [
                for (final (i, d) in list.indexed) ...[
                  if (i > 0) Divider(height: 1, indent: 56, color: AppColors.border),
                  ListTile(
                    dense: true,
                    leading: Icon(
                      d.platform == 'web' ? Icons.laptop_rounded : Icons.phone_iphone_rounded,
                      color: AppColors.text,
                    ),
                    title: Text(d.deviceName ?? d.app, style: Txt.body),
                    subtitle: Text(
                      [
                        if (d.isCurrent) tr('This device'),
                        if (!d.isCurrent && d.lastUsed != null) tr('Last used {0}', [relativeDay(d.lastUsed!)]),
                        ?d.ip,
                      ].join(' · '),
                      style: Txt.small,
                    ),
                  ),
                ],
              ]),
            );
          },
        ),
        const SizedBox(height: 12),
        OutlineBtn(label: tr('Sign out of all devices'), icon: Icons.devices_other_rounded, onTap: _signOutEverywhere),
        const SizedBox(height: 32),
        Center(
          child: TextButton(
            onPressed: _delete,
            child: Text(tr('Delete account'), style: Txt.small.copyWith(color: AppColors.danger, fontWeight: FontWeight.w600)),
          ),
        ),
      ],
    );
  }
}

Future<bool> _confirm(BuildContext context, {required String title, required String body, required String action}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
      ],
    ),
  );
  return ok == true;
}

// ───────────────────────── Change password ─────────────────────────
class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirmC = TextEditingController();
  bool _busy = false;
  Map<String, String> _errors = {};

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirmC.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (_next.text != _confirmC.text) return setState(() => _errors = {'confirm_password': tr('Passwords don\'t match')});
    setState(() {
      _busy = true;
      _errors = {};
    });
    try {
      await context.read<AppState>().changePassword(_current.text, _next.text);
      if (!mounted) return;
      showToast(context, tr('Password changed'));
      Navigator.pop(context);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errors = {for (final f in e.errors) f.field: f.message};
        if (e.code == 'INVALID_CREDENTIALS' || e.code == 'WRONG_PASSWORD') _errors['current_password'] = e.message;
      });
      if (_errors.isEmpty) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    void changed(_) => setState(() => _errors = {});
    return _Page(
      title: tr('Change password'),
      bottom: GradientButton(
        label: tr('Change password'),
        height: 52,
        loading: _busy,
        onTap: _current.text.isNotEmpty && _next.text.isNotEmpty && _confirmC.text.isNotEmpty && !_busy ? _save : null,
      ),
      children: [
        FieldLabel(tr('Current password')),
        PasswordField(controller: _current, hint: tr('Current password'), onChanged: changed, errorText: _errors['current_password']),
        FieldLabel(tr('New password')),
        PasswordField(controller: _next, hint: tr('8+ characters, a letter and a number'), onChanged: changed, errorText: _errors['new_password']),
        FieldLabel(tr('Confirm new password')),
        PasswordField(controller: _confirmC, hint: tr('Type it again'), onChanged: changed, errorText: _errors['confirm_password']),
      ],
    );
  }
}

// ───────────────────────── Addresses ─────────────────────────
class AddressesScreen extends StatefulWidget {
  const AddressesScreen({super.key});

  @override
  State<AddressesScreen> createState() => _AddressesScreenState();
}

class _AddressesScreenState extends State<AddressesScreen> {
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      await context.read<AppState>().loadAddresses();
    } on ApiException catch (e) {
      _error = e.userMessage;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _edit([Address? a]) async {
    final saved = await showModalBottomSheet<Address>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AddressSheet(existing: a),
    );
    if (saved == null || !mounted) return;
    await runAction(context, () => context.read<AppState>().saveAddress(saved), done: tr('Address saved'));
  }

  @override
  Widget build(BuildContext context) {
    final list = context.watch<AppState>().addresses;
    return _Page(
      title: tr('Saved addresses'),
      onRefresh: _load,
      bottom: OutlineBtn(label: tr('Add an address'), icon: Icons.add_rounded, height: 50, onTap: () => _edit()),
      children: [
        if (_loading)
          const ShimmerBox(height: 90, radius: 18)
        else if (_error != null)
          ErrorRetry(message: _error!, onRetry: _load)
        else if (list.isEmpty)
          EmptyState(
            icon: Icons.location_on_outlined,
            title: tr('No addresses yet'),
            subtitle: tr('Save your home or venue so partners know where to come.'),
          )
        else
          for (final a in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card2(
                onTap: () => _edit(a),
                padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                child: Row(children: [
                  Icon(a.label.toLowerCase() == 'work' ? Icons.work_outline_rounded : Icons.home_outlined, color: AppColors.text),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Text(trIn('address', a.label), style: Txt.h3),
                        if (a.isDefault) ...[
                          const SizedBox(width: 8),
                          Text(tr('DEFAULT'), style: Txt.tiny.copyWith(color: AppColors.accent)),
                        ],
                      ]),
                      const SizedBox(height: 2),
                      Text(a.oneLine, style: Txt.small, maxLines: 2, overflow: TextOverflow.ellipsis),
                    ]),
                  ),
                  IconButton(
                    tooltip: tr('Delete'),
                    icon: Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.muted),
                    onPressed: () async {
                      final ok = await _confirm(context, title: tr('Delete this address?'), body: a.oneLine, action: tr('Delete'));
                      if (ok && context.mounted) {
                        await runAction(context, () => context.read<AppState>().deleteAddress(a.id), done: tr('Address deleted'));
                      }
                    },
                  ),
                ]),
              ),
            ),
      ],
    );
  }
}

class _AddressSheet extends StatefulWidget {
  final Address? existing;
  const _AddressSheet({this.existing});

  @override
  State<_AddressSheet> createState() => _AddressSheetState();
}

class _AddressSheetState extends State<_AddressSheet> {
  late String _label = widget.existing?.label ?? 'Home';
  late final _line1 = TextEditingController(text: widget.existing?.line1);
  late final _line2 = TextEditingController(text: widget.existing?.line2);
  late final _landmark = TextEditingController(text: widget.existing?.landmark);
  late final _area = TextEditingController(text: widget.existing?.area);
  late final _pincode = TextEditingController(text: widget.existing?.pincode);
  late bool _default = widget.existing?.isDefault ?? false;

  @override
  void dispose() {
    for (final c in [_line1, _line2, _landmark, _area, _pincode]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  @override
  Widget build(BuildContext context) {
    final ok = _line1.text.trim().length >= 3 && (_pincode.text.isEmpty || _pincode.text.length == 6);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SheetContainer(
        // Flexible, so it scrolls when the keyboard leaves little room.
        child: Flexible(
          child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.existing == null ? tr('New address') : tr('Edit address'), style: Txt.h1),
            const SizedBox(height: 14),
            Wrap(spacing: 8, children: [
              for (final l in const ['Home', 'Work', 'Venue', 'Other'])
                ChoiceChip(label: Text(trIn('address', l)), selected: _label == l, onSelected: (_) => setState(() => _label = l)),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: _line1,
              onChanged: (_) => setState(() {}),
              style: Txt.body,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(hintText: tr('House / flat, street')),
            ),
            const SizedBox(height: 10),
            TextField(controller: _line2, style: Txt.body, decoration: InputDecoration(hintText: tr('Building, colony (optional)'))),
            const SizedBox(height: 10),
            TextField(controller: _landmark, style: Txt.body, decoration: InputDecoration(hintText: tr('Landmark (optional)'))),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _area,
                  style: Txt.body,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(hintText: tr('Locality')),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 120,
                child: TextField(
                  controller: _pincode,
                  onChanged: (_) => setState(() {}),
                  style: Txt.body,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                  decoration: InputDecoration(hintText: tr('PIN code')),
                ),
              ),
            ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _default,
              activeTrackColor: AppColors.text,
              title: Text(tr('Use as default'), style: Txt.body),
              onChanged: (v) => setState(() => _default = v),
            ),
            GradientButton(
              label: tr('Save address'),
              height: 50,
              onTap: ok
                  ? () => Navigator.pop(
                        context,
                        Address(
                          id: widget.existing?.id ?? '',
                          label: _label,
                          line1: _line1.text.trim(),
                          line2: _opt(_line2),
                          landmark: _opt(_landmark),
                          area: _opt(_area),
                          city: 'Ludhiana',
                          state: 'Punjab',
                          pincode: _opt(_pincode),
                          isDefault: _default,
                        ),
                      )
                  : null,
            ),
          ]),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── Preferences ─────────────────────────
/// GET/PATCH /me/preferences: shoot types, budget and notification channels.
class PreferencesScreen extends StatefulWidget {
  const PreferencesScreen({super.key});

  @override
  State<PreferencesScreen> createState() => _PreferencesScreenState();
}

class _PreferencesScreenState extends State<PreferencesScreen> {
  bool _loading = true;
  bool _saving = false;
  String? _error;
  final Set<String> _cats = {};

  /// Saved earlier; stays on offer even if it is no longer a category.
  List<String> _initialCats = const [];
  RangeValues _budget = const RangeValues(5000, 50000);
  bool _budgetSet = false;
  Map<String, bool> _channels = const {'push': true, 'sms': true, 'email': true, 'whatsapp': false};

  static const _maxBudget = 200000.0;
  static const _channelNames = {'push': 'Push notifications', 'email': 'Email', 'sms': 'SMS', 'whatsapp': 'WhatsApp'};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final state = context.read<AppState>();
    try {
      await Future.wait([state.loadPreferences(), state.loadCategories()]);
      final p = state.preferences;
      if (p != null) {
        _cats
          ..clear()
          ..addAll(p.categories);
        _initialCats = p.categories;
        if (p.budgetMin != null || p.budgetMax != null) {
          _budgetSet = true;
          _budget = RangeValues(
            (p.budgetMin ?? 0).toDouble().clamp(0, _maxBudget),
            (p.budgetMax ?? _maxBudget).toDouble().clamp(0, _maxBudget),
          );
        }
        _channels = {..._channels, ...p.channels};
      }
    } on ApiException catch (e) {
      _error = e.userMessage;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => context.read<AppState>().savePreferences(
            categories: _cats.toList(),
            budgetMin: _budgetSet ? _budget.start.round() : null,
            budgetMax: _budgetSet ? _budget.end.round() : null,
            channels: _channels,
          ),
      done: tr('Preferences saved'),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return _Page(
      title: tr('Preferences'),
      bottom: _loading || _error != null ? null : GradientButton(label: tr('Save'), height: 52, loading: _saving, onTap: _saving ? null : _save),
      children: [
        if (_loading)
          const ShimmerBox(height: 240, radius: 18)
        else if (_error != null)
          ErrorRetry(message: _error!, onRetry: _load)
        else ...[
          Text(tr('WHAT YOU SHOOT'), style: Txt.tiny),
          const SizedBox(height: 4),
          Text(tr('We\'ll show these first.'), style: Txt.small),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (tag, label) in context.watch<AppState>().categoryTags(fallback: shootTypes, keep: _initialCats))
              FilterChip(
                label: Text(tr(label)),
                selected: _cats.contains(tag),
                onSelected: (v) => setState(() => v ? _cats.add(tag) : _cats.remove(tag)),
              ),
          ]),
          const SizedBox(height: 26),
          Row(children: [
            Expanded(child: Text(tr('BUDGET'), style: Txt.tiny)),
            Text(_budgetSet ? '${money(_budget.start.round())} – ${money(_budget.end.round())}' : tr('Any'), style: Txt.small),
          ]),
          RangeSlider(
            values: _budget,
            min: 0,
            max: _maxBudget,
            divisions: 40,
            activeColor: AppColors.text,
            onChanged: (v) => setState(() {
              _budget = v;
              _budgetSet = true;
            }),
          ),
          if (_budgetSet)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => setState(() => _budgetSet = false), child: Text(tr('Any budget'))),
            ),
          const SizedBox(height: 18),
          Text(tr('NOTIFY ME BY'), style: Txt.tiny),
          const SizedBox(height: 6),
          Card2(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(children: [
              for (final e in _channelNames.entries)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _channels[e.key] ?? false,
                  activeTrackColor: AppColors.text,
                  title: Text(tr(e.value), style: Txt.body),
                  onChanged: (v) => setState(() => _channels = {..._channels, e.key: v}),
                ),
            ]),
          ),
        ],
      ],
    );
  }
}

// ───────────────────────── Saved partners ─────────────────────────
/// GET /me/favourites.
class SavedPartnersScreen extends StatefulWidget {
  const SavedPartnersScreen({super.key});

  @override
  State<SavedPartnersScreen> createState() => _SavedPartnersScreenState();
}

class _SavedPartnersScreenState extends State<SavedPartnersScreen> {
  @override
  void initState() {
    super.initState();
    unawaited(context.read<AppState>().loadFavourites());
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final list = state.favouriteVendors.where((v) => state.favourites.contains(v.id)).toList();
    return _Page(
      title: tr('Saved'),
      onRefresh: state.loadFavourites,
      children: [
        if (list.isEmpty)
          EmptyState(
            icon: Icons.favorite_border_rounded,
            title: tr('Nothing saved yet'),
            subtitle: tr('Tap the heart on any studio, photographer or creator to keep them here.'),
          )
        else
          for (final v in list)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: VendorListCard(v)),
      ],
    );
  }
}

/// "+919876543210" → "+91 98765 43210".
String _prettyPhone(String p) {
  final m = RegExp(r'^\+91(\d{5})(\d{5})$').firstMatch(p);
  return m == null ? p : '+91 ${m[1]} ${m[2]}';
}
