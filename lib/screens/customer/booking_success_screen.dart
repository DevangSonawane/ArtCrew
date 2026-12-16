import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../widgets/common.dart';
import '../shared/booking_detail_screen.dart';

class BookingSuccessScreen extends StatefulWidget {
  final Booking booking;
  const BookingSuccessScreen({super.key, required this.booking});

  @override
  State<BookingSuccessScreen> createState() => _BookingSuccessScreenState();
}

class _BookingSuccessScreenState extends State<BookingSuccessScreen> with SingleTickerProviderStateMixin {
  late final _confetti = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200))..forward();
  final _particles = List.generate(60, (i) => _Particle(Random(i)));

  @override
  void dispose() {
    _confetti.dispose();
    super.dispose();
  }

  void _home() => Navigator.of(context).popUntil((r) => r.isFirst);

  @override
  Widget build(BuildContext context) {
    final b = widget.booking;
    final by = b.respondBy == null ? 'within 24 hours' : 'by ${timeLabel(b.respondBy!)}, ${relativeDay(b.respondBy!).toLowerCase()}';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _home();
      },
      child: Scaffold(
        body: Stack(children: [
          SafeArea(
            child: ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 80, 20, 30),
              children: [
                Center(
                  child: Stack(alignment: Alignment.center, children: [
                    for (var i = 0; i < 3; i++)
                      Container(
                        width: 84,
                        height: 84,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.accent.withValues(alpha: 0.45), width: 1.5),
                        ),
                      )
                          .animate(onPlay: (c) => c.repeat(), delay: (i * 600).ms)
                          .scale(begin: const Offset(0.8, 0.8), end: const Offset(1.8, 1.8), duration: 1800.ms)
                          .fadeOut(duration: 1800.ms),
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.text,
                        boxShadow: AppColors.softShadow,
                      ),
                      child: const Icon(Icons.check_rounded, color: Color(0xFFE9C46A), size: 38)
                          .animate()
                          .scale(delay: 300.ms, duration: 500.ms, curve: Curves.elasticOut),
                    ).animate().scale(duration: 600.ms, curve: Curves.elasticOut),
                  ]),
                ),
                const SizedBox(height: 24),
                Text('Request sent', textAlign: TextAlign.center, style: Txt.h1)
                    .animate()
                    .fadeIn(delay: 400.ms)
                    .slideY(begin: 0.3),
                const SizedBox(height: 8),
                Text('${money(b.advance)} paid. ${b.partnerName} will answer $by. If they can\'t make it, you get a full refund.',
                        textAlign: TextAlign.center, style: Txt.bodyMuted)
                    .animate()
                    .fadeIn(delay: 500.ms),
                const SizedBox(height: 28),
                Card2(
                  child: Column(children: [
                    Row(children: [
                      Avatar(url: b.partnerAvatar, name: b.partnerName, size: 48),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(b.partnerName, style: Txt.h3),
                          Text(b.shootType, style: Txt.small),
                        ]),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(10)),
                        child: Text(b.code, style: Txt.small.copyWith(color: AppColors.text)),
                      ),
                    ]),
                    const SizedBox(height: 16),
                    // Ticket-style dashed separator
                    Row(children: List.generate(
                      30,
                      (i) => Expanded(
                        child: Container(height: 1.5, color: i.isEven ? AppColors.border : Colors.transparent),
                      ),
                    )),
                    const SizedBox(height: 16),
                    Row(children: [
                      _cell(b.dates.length > 1 ? 'DATES' : 'DATE', b.datesShort),
                      const SizedBox(width: 12),
                      _cell(b.packageName != null ? 'PACKAGE' : 'TIME', b.slotLabel),
                    ]),
                    const SizedBox(height: 14),
                    Row(children: [
                      _cell('PAID', money(b.advance), color: AppColors.success),
                      _cell('BALANCE', money(b.balance)),
                      _cell('TOTAL', money(b.total)),
                    ]),
                  ]),
                ).animate().fadeIn(delay: 600.ms).slideY(begin: 0.2),
                const SizedBox(height: 24),
                OutlineBtn(
                  label: 'View booking',
                  onTap: () => Navigator.of(context).push(fadeRoute(BookingDetailScreen(bookingId: b.id))),
                ).animate().fadeIn(delay: 800.ms),
                const SizedBox(height: 12),
                GradientButton(label: 'Back to home', onTap: _home).animate().fadeIn(delay: 900.ms),
              ],
            ),
          ),
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _confetti,
              builder: (_, _) => CustomPaint(
                size: MediaQuery.of(context).size,
                painter: _ConfettiPainter(_particles, _confetti.value),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _cell(String k, String v, {Color? color}) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(k, style: Txt.tiny.copyWith(fontSize: 10)),
          const SizedBox(height: 3),
          Text(v, style: Txt.h3.copyWith(color: color)),
        ]),
      );
}

class _Particle {
  final double x, speed, drift, size, rot, spin;
  final Color color;
  _Particle(Random r)
      : x = r.nextDouble(),
        speed = 0.6 + r.nextDouble() * 0.8,
        drift = (r.nextDouble() - 0.5) * 0.3,
        size = 6 + r.nextDouble() * 6,
        rot = r.nextDouble() * pi,
        spin = (r.nextDouble() - 0.5) * 12,
        color = const [
          Color(0xFFA16207), Color(0xFFCA8A04), Color(0xFFE9C46A),
          Color(0xFF1C1917), Color(0xFF57534E), Color(0xFFD6D3D1),
        ][r.nextInt(6)];
}

class _ConfettiPainter extends CustomPainter {
  final List<_Particle> ps;
  final double t;
  _ConfettiPainter(this.ps, this.t);

  @override
  void paint(Canvas canvas, Size size) {
    if (t >= 1) return;
    final paint = Paint();
    for (final p in ps) {
      final y = -40 + (size.height + 80) * t * p.speed;
      final x = size.width * (p.x + p.drift * t) + sin(t * 10 + p.rot) * 14;
      paint.color = p.color.withValues(alpha: (1 - t).clamp(0, 1));
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(p.rot + p.spin * t);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: p.size, height: p.size * 0.5), const Radius.circular(2)),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.t != t;
}
