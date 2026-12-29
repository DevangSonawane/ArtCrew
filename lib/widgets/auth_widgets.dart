import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import 'common.dart';

/// "Art Crew" wordmark in Fraunces; "Crew" set in italics.
class ArtCrewWordmark extends StatelessWidget {
  final double size;
  /// Override for "Art" (e.g. light ink on a dark hero).
  final Color? color;
  const ArtCrewWordmark({super.key, this.size = 30, this.color});

  @override
  Widget build(BuildContext context) {
    final base = GoogleFonts.fraunces(
        fontSize: size, fontWeight: FontWeight.w500, color: color ?? AppColors.text, height: 1, letterSpacing: -0.6);
    return Text.rich(TextSpan(children: [
      TextSpan(text: 'Art ', style: base),
      TextSpan(text: 'Crew', style: base.copyWith(fontStyle: FontStyle.italic, color: AppColors.accent)),
    ]));
  }
}

/// Loose moodboard of photos pinned at slight angles — the welcome screen's hero.
class Moodboard extends StatelessWidget {
  final List<String> images;
  const Moodboard({super.key, required this.images});

  // (left, top, width, height, angle) as fractions of the box.
  static const _slots = [
    (0.04, 0.10, 0.30, 0.36, -0.06),
    (0.38, 0.00, 0.26, 0.30, 0.04),
    (0.68, 0.12, 0.28, 0.34, 0.07),
    (0.10, 0.52, 0.26, 0.32, 0.05),
    (0.40, 0.36, 0.30, 0.42, -0.03),
    (0.73, 0.54, 0.23, 0.28, -0.06),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      return Stack(children: [
        for (final (i, s) in _slots.indexed)
          if (i < images.length)
            Positioned(
              left: c.maxWidth * s.$1,
              top: c.maxHeight * s.$2,
              width: c.maxWidth * s.$3,
              height: c.maxHeight * s.$4,
              child: Transform.rotate(
                angle: s.$5,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: AppColors.softShadow,
                  ),
                  child: NetImg(images[i], radius: BorderRadius.circular(7)),
                ),
              ).animate().fadeIn(delay: (90 * i).ms, duration: 600.ms).scale(
                    begin: const Offset(0.92, 0.92),
                    curve: Curves.easeOutCubic,
                    duration: 600.ms,
                  ),
            ),
      ]);
    });
  }
}

/// Small round sun / moon button that flips the theme.
class ThemeToggleButton extends StatelessWidget {
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Semantics(
      button: true,
      label: state.dark ? tr('Switch to light theme') : tr('Switch to dark theme'),
      child: Pressable(
        onTap: () {
          HapticFeedback.selectionClick();
          state.toggleTheme();
        },
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.surface,
            border: Border.all(color: AppColors.border),
          ),
          child: Icon(state.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, size: 18, color: AppColors.text),
        ),
      ),
    );
  }
}

/// Plain round back button.
class RoundBack extends StatelessWidget {
  final VoidCallback? onTap;
  const RoundBack({super.key, this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: tr('Back'),
        child: Pressable(
          onTap: onTap ?? () => Navigator.maybePop(context),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.surface,
              border: Border.all(color: AppColors.border),
            ),
            child: Icon(Icons.arrow_back_rounded, size: 18, color: AppColors.text),
          ),
        ),
      );
}

/// Shared frame for every auth screen: top bar, title + subtitle, body, and a
/// primary button pinned to the bottom (it rides above the keyboard).
class AuthFrame extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget body;
  final Widget? topTrailing;
  final VoidCallback? onBack;
  /// 0…1 progress for multi-step flows; null hides the bar.
  final double? progress;
  final String? stepLabel;
  final Widget bottom;

  const AuthFrame({
    super.key,
    required this.title,
    this.subtitle,
    required this.body,
    required this.bottom,
    this.topTrailing,
    this.onBack,
    this.progress,
    this.stepLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Row(children: [
                RoundBack(onTap: onBack),
                const Spacer(),
                if (stepLabel != null) Text(stepLabel!, style: Txt.small),
                if (topTrailing != null) ...[const SizedBox(width: 10), topTrailing!],
              ]),
            ),
            if (progress != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: progress),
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
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 16),
                physics: const ClampingScrollPhysics(),
                children: [
                  Text(title, style: Txt.display).animate().fadeIn(duration: 300.ms).slideY(begin: 0.15),
                  if (subtitle != null) ...[
                    const SizedBox(height: 8),
                    Text(subtitle!, style: Txt.bodyMuted).animate().fadeIn(delay: 60.ms, duration: 300.ms),
                  ],
                  const SizedBox(height: 28),
                  body,
                ],
              ),
            ),
            Padding(padding: const EdgeInsets.fromLTRB(24, 8, 24, 16), child: bottom),
          ]),
        ),
      ),
    );
  }
}

/// Small label above a field.
class FieldLabel extends StatelessWidget {
  final String text;
  final String? trailing;
  const FieldLabel(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 7),
        child: Row(children: [
          Expanded(child: Text(text, style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600))),
          if (trailing != null) Text(trailing!, style: Txt.small),
        ]),
      );
}

/// Keeps the 10-digit number, dropping a pasted or autofilled +91 / 0 prefix.
class PhoneFormatter extends TextInputFormatter {
  const PhoneFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final raw = newValue.text;
    var d = raw.replaceAll(RegExp(r'\D'), '');
    if (raw.trimLeft().startsWith('+91') || (d.length == 12 && d.startsWith('91'))) {
      d = d.substring(2);
    } else if (d.length == 11 && d.startsWith('0')) {
      d = d.substring(1);
    }
    if (d.length > 10) d = d.substring(0, 10);
    if (d == raw) return newValue;
    // Keep the cursor the same number of digits from the end.
    final end = newValue.selection.end;
    final after = end < 0 ? 0 : raw.substring(end).replaceAll(RegExp(r'\D'), '').length;
    return TextEditingValue(text: d, selection: TextSelection.collapsed(offset: (d.length - after).clamp(0, d.length)));
  }
}

/// Phone number field with a fixed +91 prefix.
class PhoneField extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  final String? errorText;
  final bool enabled;
  const PhoneField({super.key, required this.controller, this.onChanged, this.autofocus = false, this.errorText, this.enabled = true});

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        autofocus: autofocus,
        onChanged: onChanged,
        enabled: enabled,
        style: Txt.body.copyWith(fontSize: 16, letterSpacing: 0.5),
        keyboardType: TextInputType.phone,
        inputFormatters: const [PhoneFormatter()],
        decoration: InputDecoration(
          hintText: '98XXXXXXXX',
          errorText: errorText,
          prefixIcon: Padding(
            padding: const EdgeInsets.only(left: 16, right: 12),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text('+91', style: Txt.body.copyWith(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(width: 12),
              Container(width: 1, height: 20, color: AppColors.border),
            ]),
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        ),
      );
}

/// Six OTP boxes that fill themselves in (mock SMS auto-read).
class OtpBoxes extends StatelessWidget {
  final String code;
  final bool verified;
  const OtpBoxes({super.key, required this.code, this.verified = false});

  @override
  Widget build(BuildContext context) => Row(children: [
        for (var i = 0; i < 6; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              height: 54,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: verified ? AppColors.success : (i == code.length ? AppColors.text : AppColors.border),
                  width: i == code.length || verified ? 1.4 : 1,
                ),
              ),
              child: Text(i < code.length ? code[i] : '', style: Txt.h1),
            ),
          ),
        ],
      ]);
}

/// Password field with a show/hide eye.
class PasswordField extends StatefulWidget {
  final TextEditingController controller;
  final String hint;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final String? errorText;
  const PasswordField({super.key, required this.controller, this.hint = 'Password', this.onChanged, this.autofocus = false, this.errorText});

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;
  @override
  Widget build(BuildContext context) => TextField(
        controller: widget.controller,
        autofocus: widget.autofocus,
        obscureText: _hidden,
        onChanged: widget.onChanged,
        style: Txt.body,
        decoration: InputDecoration(
          hintText: tr(widget.hint),
          errorText: widget.errorText,
          suffixIcon: IconButton(
            tooltip: _hidden ? tr('Show password') : tr('Hide password'),
            icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20),
            onPressed: () => setState(() => _hidden = !_hidden),
          ),
        ),
      );
}

/// One-line text link: muted lead-in + bold action.
class InlineLink extends StatelessWidget {
  final String lead;
  final String action;
  final VoidCallback onTap;
  const InlineLink({super.key, required this.lead, required this.action, required this.onTap});

  @override
  Widget build(BuildContext context) => Center(
        child: TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(minimumSize: const Size(48, 44)),
          child: Text.rich(textAlign: TextAlign.center, TextSpan(style: Txt.small.copyWith(fontSize: 13), children: [
            TextSpan(text: lead),
            TextSpan(
              text: action,
              style: Txt.small.copyWith(fontSize: 13, color: AppColors.text, fontWeight: FontWeight.w700),
            ),
          ])),
        ),
      );
}

/// Six boxes you can type a code into (Android also offers SMS autofill).
class OtpInput extends StatefulWidget {
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onCompleted;
  final bool verified;
  final String? errorText;
  final TextEditingController? controller;
  const OtpInput({super.key, required this.onChanged, this.onCompleted, this.verified = false, this.errorText, this.controller});

  @override
  State<OtpInput> createState() => _OtpInputState();
}

class _OtpInputState extends State<OtpInput> {
  late final _c = widget.controller ?? TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    if (widget.controller == null) _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(
          onTap: () => _focus.requestFocus(),
          child: Stack(children: [
            ValueListenableBuilder(
              valueListenable: _c,
              builder: (_, v, _) => OtpBoxes(code: v.text, verified: widget.verified),
            ),
            Positioned.fill(
              child: Opacity(
                opacity: 0,
                child: TextField(
                  controller: _c,
                  focusNode: _focus,
                  autofocus: true,
                  enabled: !widget.verified,
                  keyboardType: TextInputType.number,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                  showCursor: false,
                  onChanged: (v) {
                    widget.onChanged(v);
                    if (v.length == 6) widget.onCompleted?.call(v);
                  },
                ),
              ),
            ),
          ]),
        ),
        if (widget.errorText != null) ...[
          const SizedBox(height: 8),
          Text(widget.errorText!, style: Txt.small.copyWith(color: AppColors.danger)),
        ],
      ]);
}
