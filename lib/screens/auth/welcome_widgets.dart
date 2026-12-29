import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../widgets/common.dart';

/// Who someone is signing up as: a client, or one of the three partner types.
enum Joiner {
  client,
  freelancer,
  studio,
  creator;

  /// The partner type for a partner joiner, null for a client.
  VendorType? get partner => switch (this) {
        Joiner.client => null,
        Joiner.freelancer => VendorType.photographer,
        Joiner.studio => VendorType.studio,
        Joiner.creator => VendorType.creator,
      };

  static Joiner of(VendorType? t) => switch (t) {
        null => Joiner.client,
        VendorType.photographer => Joiner.freelancer,
        VendorType.studio => Joiner.studio,
        VendorType.creator => Joiner.creator,
      };

  String get title => switch (this) {
        Joiner.client => tr('Client'),
        Joiner.freelancer => tr('Freelancer'),
        Joiner.studio => tr('Studio'),
        Joiner.creator => tr('Creator'),
      };

  String get caption => switch (this) {
        Joiner.client => tr('Book a shoot'),
        Joiner.freelancer => tr('Photo & video'),
        Joiner.studio => tr('Rent your space'),
        Joiner.creator => tr('Brand collabs'),
      };
}

// ───────────────────────── Custom glyphs ─────────────────────────

/// Art Crew's own line icons for each joiner: a calendar with a spark
/// (client), a camera (freelancer), a softbox on a stand (studio) and a
/// phone playing a reel (creator). Ink strokes with one tan accent.
class JoinerGlyph extends StatelessWidget {
  final Joiner joiner;
  final double size;
  final Color? color;
  final Color? accent;
  const JoinerGlyph(this.joiner, {super.key, this.size = 32, this.color, this.accent});

  @override
  Widget build(BuildContext context) => Semantics(
        label: joiner.title,
        child: CustomPaint(
          size: Size.square(size),
          painter: _GlyphPainter(joiner, color ?? AppColors.text, accent ?? AppColors.accent),
        ),
      );
}

class _GlyphPainter extends CustomPainter {
  final Joiner joiner;
  final Color ink;
  final Color accent;
  _GlyphPainter(this.joiner, this.ink, this.accent);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 48;
    canvas.scale(s);
    final line = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = accent;
    final soft = Paint()..color = accent.withValues(alpha: 0.22);
    final dot = Paint()..color = ink;

    switch (joiner) {
      case Joiner.client:
        canvas.drawRRect(RRect.fromLTRBR(8, 11, 40, 41, const Radius.circular(6)), line);
        canvas.drawLine(const Offset(17, 7), const Offset(17, 14), line);
        canvas.drawLine(const Offset(31, 7), const Offset(31, 14), line);
        canvas.drawLine(const Offset(8, 19), const Offset(40, 19), line);
        canvas.drawPath(_spark(const Offset(24, 30), 7.5), fill);
      case Joiner.freelancer:
        canvas.drawPath(
          Path()
            ..moveTo(16, 16)
            ..lineTo(19.5, 10.5)
            ..lineTo(28.5, 10.5)
            ..lineTo(32, 16),
          line,
        );
        canvas.drawRRect(RRect.fromLTRBR(6, 16, 42, 39, const Radius.circular(6)), line);
        canvas.drawCircle(const Offset(24, 27.5), 7.5, line);
        canvas.drawCircle(const Offset(24, 27.5), 3.4, fill);
        canvas.drawCircle(const Offset(36, 21.5), 1.5, dot);
      case Joiner.studio:
        final box = Path()
          ..moveTo(9, 7)
          ..lineTo(39, 7)
          ..lineTo(33, 21)
          ..lineTo(15, 21)
          ..close();
        canvas.drawPath(box, soft);
        canvas.drawPath(box, line);
        canvas.drawLine(const Offset(13, 13), const Offset(35, 13), line..strokeWidth = 1.6);
        line.strokeWidth = 2.4;
        canvas.drawLine(const Offset(24, 21), const Offset(24, 38), line);
        canvas.drawLine(const Offset(24, 38), const Offset(15, 43), line);
        canvas.drawLine(const Offset(24, 38), const Offset(33, 43), line);
        final ray = Paint()
          ..color = accent
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(const Offset(11, 25), const Offset(7.5, 28.5), ray);
        canvas.drawLine(const Offset(37, 25), const Offset(40.5, 28.5), ray);
      case Joiner.creator:
        canvas.drawRRect(RRect.fromLTRBR(13, 6, 33, 42, const Radius.circular(6)), line);
        canvas.drawLine(const Offset(20.5, 10.5), const Offset(25.5, 10.5), line);
        canvas.drawPath(
          Path()
            ..moveTo(20, 18.5)
            ..lineTo(20, 31.5)
            ..lineTo(30, 25)
            ..close(),
          fill,
        );
        canvas.drawPath(_spark(const Offset(40, 11), 5), fill);
        canvas.drawCircle(const Offset(7.5, 33), 1.8, fill);
    }
  }

  /// A soft four-point star.
  static Path _spark(Offset c, double r) {
    final k = r * 0.26;
    return Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx + k, c.dy - k, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx + k, c.dy + k, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx - k, c.dy + k, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx - k, c.dy - k, c.dx, c.dy - r)
      ..close();
  }

  @override
  bool shouldRepaint(_GlyphPainter old) => old.joiner != joiner || old.ink != ink || old.accent != accent;
}

/// The four-colour Google "G", painted so no image asset is needed.
class GoogleMark extends StatelessWidget {
  final double size;
  const GoogleMark({super.key, this.size = 20});

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _GooglePainter());
}

class _GooglePainter extends CustomPainter {
  static double _rad(double deg) => deg * math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width * 0.19;
    final r = size.width / 2 - w / 2;
    final c = size.center(Offset.zero);
    final rect = Rect.fromCircle(center: c, radius: r);
    Paint arc(int color) => Paint()
      ..color = Color(color)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w;
    canvas.drawArc(rect, _rad(-145), _rad(105), false, arc(0xFFEA4335));
    canvas.drawArc(rect, _rad(145), _rad(71), false, arc(0xFFFBBC05));
    canvas.drawArc(rect, _rad(40), _rad(106), false, arc(0xFF34A853));
    canvas.drawArc(rect, _rad(0), _rad(41), false, arc(0xFF4285F4));
    canvas.drawRect(Rect.fromLTRB(c.dx, c.dy - w / 2, c.dx + r + w / 2, c.dy + w / 2), Paint()..color = const Color(0xFF4285F4));
  }

  @override
  bool shouldRepaint(_GooglePainter old) => false;
}

// ───────────────────────── Pieces ─────────────────────────

/// Gentle convex arc along the top edge of the paper sheet.
class ArcClipper extends CustomClipper<Path> {
  const ArcClipper();
  @override
  Path getClip(Size size) => Path()
    ..moveTo(0, 30)
    ..quadraticBezierTo(size.width / 2, -6, size.width, 30)
    ..lineTo(size.width, size.height)
    ..lineTo(0, size.height)
    ..close();
  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

/// Small frosted pill for the dark hero (gallery link, theme, back).
class HeroPill extends StatelessWidget {
  final IconData icon;
  final String? label;
  final String semantics;
  final VoidCallback onTap;
  const HeroPill({super.key, required this.icon, this.label, required this.semantics, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final fg = AppColors.onChrome;
    return Semantics(
      button: true,
      label: semantics,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Container(
          height: 40,
          constraints: const BoxConstraints(minWidth: 40),
          padding: EdgeInsets.symmetric(horizontal: label == null ? 0 : 14),
          decoration: BoxDecoration(
            color: fg.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: fg.withValues(alpha: 0.16)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 18, color: fg),
            if (label != null) ...[
              const SizedBox(width: 7),
              Text(label!, style: Txt.small.copyWith(color: fg, fontSize: 13, fontWeight: FontWeight.w600)),
            ],
          ]),
        ),
      ),
    );
  }
}

/// One of the two big choices on "Create account": book, or get booked.
/// [art] sits on top; the card holds a title and a two-line caption.
class DoorCard extends StatelessWidget {
  final Widget art;
  final String title;
  final String caption;
  final bool selected;
  final VoidCallback onTap;
  const DoorCard({
    super.key,
    required this.art,
    required this.title,
    required this.caption,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '$title. $caption',
      excludeSemantics: true,
      child: Pressable(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.fromLTRB(12, 18, 12, 16),
          decoration: BoxDecoration(
            color: selected ? AppColors.accentSoft : AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: selected ? AppColors.text : AppColors.border, width: selected ? 1.5 : 1),
            boxShadow: selected ? null : AppColors.softShadow,
          ),
          child: Stack(clipBehavior: Clip.none, children: [
            Column(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(
                height: 64,
                child: Center(
                  child: AnimatedScale(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutBack,
                    scale: selected ? 1.06 : 1,
                    child: art,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // Shrinks on narrow phones or large text rather than cutting off.
              FittedBox(fit: BoxFit.scaleDown, child: Text(title, maxLines: 1, style: Txt.h2.copyWith(fontSize: 14))),
              const SizedBox(height: 3),
              Text(
                caption,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Txt.small.copyWith(height: 1.35),
              ),
              const SizedBox(width: double.infinity),
            ]),
            Positioned(
              right: -2,
              top: -8,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 160),
                opacity: selected ? 1 : 0,
                child: Icon(Icons.check_circle_rounded, size: 20, color: AppColors.text),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// A joiner glyph in a soft circle.
class GlyphBadge extends StatelessWidget {
  final Joiner joiner;
  final double size;
  final bool raised;
  const GlyphBadge(this.joiner, {super.key, this.size = 56, this.raised = false});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: raised ? AppColors.surface : AppColors.surface2,
          border: raised ? Border.all(color: AppColors.border) : null,
        ),
        alignment: Alignment.center,
        child: JoinerGlyph(joiner, size: size * 0.6),
      );
}

/// The three partner glyphs, overlapping like an avatar stack.
class PartnerStack extends StatelessWidget {
  final double size;
  const PartnerStack({super.key, this.size = 40});

  @override
  Widget build(BuildContext context) {
    const kinds = [Joiner.freelancer, Joiner.studio, Joiner.creator];
    final step = size * 0.68;
    return SizedBox(
      width: size + step * 2,
      height: size,
      child: Stack(children: [
        for (final (i, j) in kinds.indexed)
          Positioned(left: step * i, child: GlyphBadge(j, size: size, raised: true)),
      ]),
    );
  }
}

/// Small partner-type tile (glyph over label) shown once "Join as a partner" is picked.
class TypeTile extends StatelessWidget {
  final Joiner joiner;
  final bool selected;
  final VoidCallback onTap;
  const TypeTile({super.key, required this.joiner, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '${joiner.title}, ${joiner.caption}',
      excludeSemantics: true,
      child: Pressable(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          decoration: BoxDecoration(
            color: selected ? AppColors.accentSoft : AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? AppColors.text : AppColors.border, width: selected ? 1.5 : 1),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            GlyphBadge(joiner, size: 42, raised: selected),
            const SizedBox(height: 8),
            Text(joiner.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.h3.copyWith(fontSize: 13)),
            Text(
              joiner.caption,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Txt.small.copyWith(fontSize: 10.5),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Thin rule with "or" in the middle.
class OrDivider extends StatelessWidget {
  const OrDivider({super.key});

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: Divider(color: AppColors.border, height: 1)),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: Text('or', style: Txt.small)),
        Expanded(child: Divider(color: AppColors.border, height: 1)),
      ]);
}

/// Quiet filled pill, e.g. "Continue with email or mobile".
class SoftButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  const SoftButton({super.key, required this.icon, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: onTap != null,
        child: Pressable(
          onTap: onTap,
          child: Container(
            height: 52,
            decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(26)),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 19, color: AppColors.text),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Txt.button.copyWith(color: AppColors.text, fontSize: 15),
                ),
              ),
            ]),
          ),
        ),
      );
}

/// Full-width "Continue with …" button for a sign-in provider.
class ProviderButton extends StatelessWidget {
  final String label;
  final Widget logo;
  final VoidCallback? onTap;
  final bool dark;
  final bool busy;
  const ProviderButton({
    super.key,
    required this.label,
    required this.logo,
    required this.onTap,
    this.dark = false,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = dark ? AppColors.onPrimary : AppColors.text;
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: Pressable(
        onTap: onTap,
        child: Container(
          height: 52,
          decoration: BoxDecoration(
            color: dark ? AppColors.primary : AppColors.surface,
            borderRadius: BorderRadius.circular(26),
            border: dark ? null : Border.all(color: AppColors.border),
            boxShadow: AppColors.softShadow,
          ),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: busy
                ? SizedBox(key: const ValueKey('b'), width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2, color: fg))
                : Row(key: const ValueKey('l'), mainAxisAlignment: MainAxisAlignment.center, children: [
                    logo,
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.button.copyWith(color: fg, fontSize: 15)),
                    ),
                  ]),
          ),
        ),
      ),
    );
  }
}
