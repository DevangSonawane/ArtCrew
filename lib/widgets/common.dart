import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../core/l10n.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../data/api/api_client.dart';
import '../data/models.dart';

/// Smooth fade + slide page transition used across the app.
Route<T> fadeRoute<T>(Widget page) => PageRouteBuilder<T>(
  transitionDuration: const Duration(milliseconds: 420),
  reverseTransitionDuration: const Duration(milliseconds: 320),
  pageBuilder: (_, _, _) => page,
  transitionsBuilder: (_, anim, _, child) {
    final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.04),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  },
);

/// Scales down slightly on press — gives every tappable a tactile feel.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.scale = 0.98,
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null
          ? null
          : (_) => setState(() => _down = true),
      onTapUp: widget.onTap == null
          ? null
          : (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap == null
          ? null
          : () {
              HapticFeedback.lightImpact();
              widget.onTap!();
            },
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 120),
          opacity: _down ? 0.85 : 1,
          child: widget.child,
        ),
      ),
    );
  }
}

class GradientButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool loading;
  final double height;
  final Gradient? gradient;

  const GradientButton({
    super.key,
    required this.label,
    this.onTap,
    this.icon,
    this.loading = false,
    this.height = 50,
    this.gradient,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    return Pressable(
      onTap: loading ? null : onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: disabled ? 0.3 : 1,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            gradient: gradient ?? AppColors.gradient,
            borderRadius: BorderRadius.circular(height / 2),
            boxShadow: disabled
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
          ),
          alignment: Alignment.center,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: loading
                ? SizedBox(
                    key: ValueKey('l'),
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.6,
                      color: AppColors.onPrimary,
                    ),
                  )
                : Row(
                    key: const ValueKey('t'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          label,
                          style: Txt.button,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (icon != null) ...[
                        const SizedBox(width: 8),
                        Icon(icon, color: AppColors.onPrimary, size: 20),
                      ],
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class OutlineBtn extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final Color? color;
  final double height;
  const OutlineBtn({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.color,
    this.height = 46,
  });

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? AppColors.text;
    return Pressable(
      onTap: onTap,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(height / 2),
          border: Border.all(color: AppColors.border),
        ),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 17, color: color),
              const SizedBox(width: 7),
            ],
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: Txt.body.copyWith(
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Network image with shimmer placeholder + fade-in + graceful fallback.
class NetImg extends StatelessWidget {
  final String url;
  final BoxFit fit;
  final double? width;
  final double? height;
  final BorderRadius? radius;

  const NetImg(
    this.url, {
    super.key,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.radius,
  });

  @override
  Widget build(BuildContext context) {
    final image = Image.network(
      url,
      fit: fit,
      width: width,
      height: height,
      frameBuilder: (context, child, frame, sync) {
        if (sync) return child;
        return Stack(
          fit: StackFit.passthrough,
          children: [
            const ShimmerBox(),
            AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: const Duration(milliseconds: 450),
              curve: Curves.easeOut,
              child: child,
            ),
          ],
        );
      },
      errorBuilder: (_, _, _) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(color: AppColors.surface2),
        child: Icon(Icons.photo_camera_rounded, color: AppColors.muted),
      ),
    );
    return radius == null
        ? image
        : ClipRRect(borderRadius: radius!, child: image);
  }
}

class ShimmerBox extends StatelessWidget {
  final double? width;
  final double? height;
  final double radius;
  const ShimmerBox({super.key, this.width, this.height, this.radius = 0});

  @override
  Widget build(BuildContext context) {
    return Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: AppColors.surface2,
            borderRadius: BorderRadius.circular(radius),
          ),
        )
        .animate(onPlay: (c) => c.repeat())
        .shimmer(duration: 1300.ms, color: Colors.white.withValues(alpha: 0.7));
  }
}

class Avatar extends StatelessWidget {
  final String? url;
  final String name;
  final double size;
  final bool ring;
  final bool online;

  const Avatar({
    super.key,
    this.url,
    required this.name,
    this.size = 44,
    this.ring = false,
    this.online = false,
  });

  static const _palette = [
    Color(0xFF8C6A4F),
    Color(0xFF5B6B5A),
    Color(0xFF6B5B73),
    Color(0xFF4F6475),
    Color(0xFF9A7B4F),
    Color(0xFF57534E),
  ];

  @override
  Widget build(BuildContext context) {
    final c = _palette[name.codeUnitAt(0) % _palette.length];
    Widget inner = ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: url != null
            ? NetImg(url!)
            : Container(
                decoration: BoxDecoration(color: c),
                alignment: Alignment.center,
                child: Text(
                  initials(name),
                  style: Txt.h3.copyWith(
                    fontSize: size * 0.36,
                    color: Colors.white,
                  ),
                ),
              ),
      ),
    );
    if (ring) {
      inner = Container(
        padding: const EdgeInsets.all(1.5),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.accent,
        ),
        child: Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.bg,
          ),
          child: inner,
        ),
      );
    }
    if (!online) return inner;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        inner,
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            width: size * 0.28,
            height: size * 0.28,
            decoration: BoxDecoration(
              color: AppColors.success,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.bg, width: 2),
            ),
          ),
        ),
      ],
    );
  }
}

/// Circular frosted-glass icon button (used over images).
class GlassButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final Color? color;
  final double size;
  const GlassButton({
    super.key,
    required this.icon,
    this.onTap,
    this.color,
    this.size = 44,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: ClipOval(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.35),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            ),
            child: Icon(icon, color: color ?? Colors.white, size: size * 0.48),
          ),
        ),
      ),
    );
  }
}

class IconBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final int badge;
  final Color? color;
  const IconBtn({
    super.key,
    required this.icon,
    this.onTap,
    this.badge = 0,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: SizedBox(
        width: 48,
        height: 48,
        child: Center(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.border),
                ),
                child: Icon(icon, size: 18, color: color ?? AppColors.text),
              ),
              if (badge > 0)
                Positioned(
                  right: -2,
                  top: -2,
                  child:
                      Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5.5,
                              vertical: 2,
                            ),
                            constraints: const BoxConstraints(minWidth: 20),
                            decoration: BoxDecoration(
                              color: AppColors.accent,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: AppColors.bg, width: 2),
                            ),
                            child: Text(
                              '$badge',
                              textAlign: TextAlign.center,
                              style: Txt.tiny.copyWith(
                                color: AppColors.onPrimary,
                                fontSize: 10,
                              ),
                            ),
                          )
                          .animate(key: ValueKey(badge))
                          .scale(duration: 300.ms, curve: Curves.elasticOut),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class BackBtn extends StatelessWidget {
  const BackBtn({super.key});
  @override
  Widget build(BuildContext context) => IconBtn(
    icon: Icons.arrow_back_ios_new_rounded,
    onTap: () => Navigator.of(context).maybePop(),
  );
}

class SectionTitle extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  const SectionTitle(this.title, {super.key, this.action, this.onAction});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(title, style: Txt.h2)),
        if (action != null)
          GestureDetector(
            onTap: onAction,
            child: Text(
              action!,
              style: Txt.small.copyWith(
                color: AppColors.accent,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }
}

class Card2 extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? color;
  final double radius;
  const Card2({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.onTap,
    this.color,
    this.radius = 14,
  });

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? AppColors.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: AppColors.border.withValues(alpha: 0.7)),
      ),
      // ListTiles and switches inside paint their ink on the nearest Material.
      child: Material(type: MaterialType.transparency, child: child),
    );
    return onTap == null
        ? box
        : Pressable(onTap: onTap, scale: 0.98, child: box);
  }
}

class RatingPill extends StatelessWidget {
  final double rating;
  final int? count;
  final bool dark;
  const RatingPill(this.rating, {super.key, this.count, this.dark = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: dark
            ? Colors.black.withValues(alpha: 0.45)
            : AppColors.accentSoft,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star_rounded, color: AppColors.secondary, size: 15),
          const SizedBox(width: 3),
          Text(
            rating.toStringAsFixed(1),
            style: Txt.small.copyWith(
              color: dark ? Colors.white : AppColors.text,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (count != null)
            Text(
              ' ($count)',
              style: Txt.small.copyWith(
                fontSize: 11.5,
                color: dark ? Colors.white70 : AppColors.muted,
              ),
            ),
        ],
      ),
    );
  }
}

class StatusChip extends StatelessWidget {
  final BookingStatus status;
  const StatusChip(this.status, {super.key});

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      BookingStatus.held => (tr('Unpaid'), AppColors.secondary),
      BookingStatus.expired => (tr('Expired'), AppColors.muted),
      BookingStatus.pending => (tr('Awaiting'), AppColors.secondary),
      BookingStatus.confirmed => (tr('Confirmed'), AppColors.success),
      BookingStatus.completed => (tr('Completed'), AppColors.info),
      BookingStatus.cancelled => (tr('Cancelled'), AppColors.danger),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: Txt.tiny.copyWith(color: color, letterSpacing: Txt.sp(0.2)),
          ),
        ],
      ),
    );
  }
}

class Tag extends StatelessWidget {
  final String label;
  final IconData? icon;
  const Tag(this.label, {super.key, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: AppColors.accent),
            const SizedBox(width: 6),
          ],
          Flexible(child: Text(tr(label), style: Txt.small.copyWith(color: AppColors.text))),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 30),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.accentSoft,
            ),
            child: Icon(icon, color: AppColors.accent, size: 28),
          ).animate().scale(duration: 500.ms, curve: Curves.elasticOut),
          const SizedBox(height: 18),
          Text(title, style: Txt.h3, textAlign: TextAlign.center),
          const SizedBox(height: 6),
          Text(subtitle, style: Txt.bodyMuted, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

/// Animated segmented toggle with a sliding gradient pill.
class SegmentedToggle extends StatelessWidget {
  final List<String> options;
  final int index;
  final ValueChanged<int> onChanged;
  final List<IconData>? icons;
  const SegmentedToggle({
    super.key,
    required this.options,
    required this.index,
    required this.onChanged,
    this.icons,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 42,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.surface2,
        borderRadius: BorderRadius.circular(14),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final w = c.maxWidth / options.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutCubic,
                left: w * index,
                top: 0,
                bottom: 0,
                width: w,
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(9),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: List.generate(options.length, (i) {
                  final sel = i == index;
                  return Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        onChanged(i);
                      },
                      child: Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (icons != null) ...[
                              Icon(
                                icons![i],
                                size: 15,
                                color: sel ? AppColors.text : AppColors.muted,
                              ),
                              const SizedBox(width: 6),
                            ],
                            AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 200),
                              style: Txt.body.copyWith(
                                fontWeight: FontWeight.w600,
                                color: sel ? AppColors.text : AppColors.muted,
                              ),
                              child: Flexible(
                                child: Text(
                                  options[i],
                                  style: const TextStyle(fontSize: 13),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ],
          );
        },
      ),
    );
  }
}

void showToast(
  BuildContext context,
  String msg, {
  IconData icon = Icons.check_circle_rounded,
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.text,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 100),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        content: Row(
          children: [
            Icon(icon, color: const Color(0xFF86EFAC), size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(msg, style: Txt.body.copyWith(color: AppColors.bg)),
            ),
          ],
        ),
      ),
    );
}

/// Standard bottom sheet container with grabber.
class SheetContainer extends StatelessWidget {
  final Widget child;
  const SheetContainer({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(
        22,
        12,
        22,
        22 + MediaQuery.of(context).padding.bottom,
      ),
      // The whole column, not [child]: some sheets pass a Flexible.
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 5,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(height: 18),
            child,
          ],
        ),
      ),
    );
  }
}

/// Shows an API error (or any error) as a toast. Returns the message.
String showError(BuildContext context, Object e) {
  final msg = switch (e) {
    ApiException x => x.userMessage,
    _ => tr('Something went wrong. Please try again.'),
  };
  if (context.mounted) showToast(context, msg, icon: Icons.error_outline_rounded);
  return msg;
}

/// Toast for features whose backend arrives in a later phase.
void showComingSoon(BuildContext context, String feature) =>
    showToast(context, tr('{0}: coming soon', [feature]), icon: Icons.schedule_rounded);

/// A full tab or screen for a feature that isn't on the server yet.
class ComingSoonView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  /// Show a back button (when pushed as its own route).
  final bool showBack;
  const ComingSoonView({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.showBack = false,
  });

  @override
  Widget build(BuildContext context) {
    final body = SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 110),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (showBack) ...[const BackBtn(), const SizedBox(height: 12)],
          Text(title, style: Txt.display),
          Expanded(
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.accentSoft),
                  child: Icon(icon, color: AppColors.accent, size: 30),
                ).animate().scale(duration: 500.ms, curve: Curves.elasticOut),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(20)),
                  child: Text(tr('COMING SOON'), style: Txt.tiny.copyWith(color: AppColors.text, letterSpacing: Txt.sp(1))),
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text(subtitle, style: Txt.bodyMuted, textAlign: TextAlign.center),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
    return showBack ? Scaffold(body: body) : body;
  }
}

/// Error panel with a retry button, for failed loads.
class ErrorRetry extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const ErrorRetry({super.key, required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 30),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.cloud_off_rounded, color: AppColors.muted, size: 32),
          const SizedBox(height: 12),
          Text(message, style: Txt.bodyMuted, textAlign: TextAlign.center),
          const SizedBox(height: 14),
          SizedBox(width: 160, child: OutlineBtn(label: tr('Try again'), icon: Icons.refresh_rounded, onTap: onRetry)),
        ]),
      );
}

/// Runs an API call, shows [done] on success or the server's message on failure.
/// Returns true when it worked.
Future<bool> runAction(BuildContext context, Future<void> Function() action, {String? done, IconData icon = Icons.check_circle_rounded}) async {
  try {
    await action();
    if (done != null && context.mounted) showToast(context, done, icon: icon);
    return true;
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
}

/// Asks before something that can't be undone. True when they go ahead.
Future<bool> confirmDialog(BuildContext context, {required String title, required String body, required String action}) async {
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
