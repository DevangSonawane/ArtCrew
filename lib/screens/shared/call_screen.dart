import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../core/theme.dart';
import '../../widgets/common.dart';

/// Shows a privacy explainer sheet, then opens the masked call screen.
Future<void> startMaskedCall(BuildContext context,
    {required String name, String? avatar, required String maskedNumber}) async {
  final go = await showModalBottomSheet<bool>(
    context: context,
    builder: (ctx) => SheetContainer(
      child: Column(children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.success.withValues(alpha: 0.12),
          ),
          child: Icon(Icons.shield_rounded, color: AppColors.success, size: 34),
        ).animate().scale(duration: 500.ms, curve: Curves.elasticOut),
        const SizedBox(height: 16),
        Text('Call', style: Txt.h2),
        const SizedBox(height: 8),
        Text(
          'Your call is routed through Art Crew Secure Line. Neither you nor $name will see each other\'s real phone number.',
          textAlign: TextAlign.center,
          style: Txt.bodyMuted,
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            Avatar(url: avatar, name: name, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: Txt.h3),
                Text(maskedNumber, style: Txt.small.copyWith(letterSpacing: 1)),
              ]),
            ),
            Icon(Icons.visibility_off_rounded, color: AppColors.muted, size: 20),
          ]),
        ),
        const SizedBox(height: 20),
        GradientButton(
          label: 'Call now',
          icon: Icons.call_rounded,
          gradient: const LinearGradient(colors: [Color(0xFF16A34A), Color(0xFF15803D)]),
          onTap: () => Navigator.pop(ctx, true),
        ),
      ]),
    ),
  );
  if (go == true && context.mounted) {
    Navigator.of(context).push(fadeRoute(CallScreen(name: name, avatar: avatar, maskedNumber: maskedNumber)));
  }
}

class CallScreen extends StatefulWidget {
  final String name;
  final String? avatar;
  final String maskedNumber;
  const CallScreen({super.key, required this.name, this.avatar, required this.maskedNumber});

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  String _status = 'Connecting securely…';
  int _seconds = 0;
  bool _connected = false;
  bool _mute = false, _speaker = false;
  Timer? _timer;
  final List<Timer> _pending = [];

  @override
  void initState() {
    super.initState();
    _pending.add(Timer(const Duration(milliseconds: 1500), () => setState(() => _status = 'Ringing…')));
    _pending.add(Timer(const Duration(milliseconds: 4000), () {
      HapticFeedback.mediumImpact();
      setState(() => _connected = true);
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _seconds++));
    }));
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final t in _pending) {
      t.cancel();
    }
    super.dispose();
  }

  String get _clock =>
      '${(_seconds ~/ 60).toString().padLeft(2, '0')}:${(_seconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(fit: StackFit.expand, children: [
        if (widget.avatar != null)
          ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
            child: NetImg(widget.avatar!),
          ),
        Container(color: Colors.black.withValues(alpha: 0.65)),
        SafeArea(
          child: Column(children: [
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.success.withValues(alpha: 0.3)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.shield_rounded, size: 15, color: Color(0xFF86EFAC)),
                const SizedBox(width: 6),
                Text('Number masked · Art Crew Secure Line',
                    style: Txt.small.copyWith(color: const Color(0xFF86EFAC), fontSize: 12)),
              ]),
            ).animate().fadeIn().slideY(begin: -0.5),
            const Spacer(),
            Stack(alignment: Alignment.center, children: [
              if (!_connected)
                for (var i = 0; i < 3; i++)
                  Container(
                    width: 150,
                    height: 150,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.12),
                    ),
                  )
                      .animate(onPlay: (c) => c.repeat(), delay: (i * 500).ms)
                      .scale(begin: const Offset(1, 1), end: const Offset(2, 2), duration: 1500.ms)
                      .fadeOut(duration: 1500.ms),
              Avatar(url: widget.avatar, name: widget.name, size: 140, ring: true),
            ]),
            const SizedBox(height: 34),
            Text(widget.name, style: Txt.h1.copyWith(color: Colors.white)),
            const SizedBox(height: 6),
            Text(widget.maskedNumber, style: Txt.bodyMuted.copyWith(letterSpacing: 1.5, color: Colors.white70)),
            const SizedBox(height: 14),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: Text(
                _connected ? _clock : _status,
                key: ValueKey(_connected ? 'c' : _status),
                style: Txt.h3.copyWith(color: _connected ? const Color(0xFF86EFAC) : Colors.white),
              ),
            ),
            const Spacer(flex: 2),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              _CallAction(
                icon: _mute ? Icons.mic_off_rounded : Icons.mic_rounded,
                label: 'Mute',
                active: _mute,
                onTap: () => setState(() => _mute = !_mute),
              ),
              _CallAction(
                icon: Icons.volume_up_rounded,
                label: 'Speaker',
                active: _speaker,
                onTap: () => setState(() => _speaker = !_speaker),
              ),
              const _CallAction(icon: Icons.dialpad_rounded, label: 'Keypad'),
            ]),
            const SizedBox(height: 36),
            Pressable(
              onTap: () => Navigator.pop(context),
              child: Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.danger,
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 30)],
                ),
                child: const Icon(Icons.call_end_rounded, color: Colors.white, size: 34),
              ),
            ).animate().scale(delay: 200.ms, duration: 500.ms, curve: Curves.elasticOut),
            const SizedBox(height: 40),
          ]),
        ),
      ]),
    );
  }
}

class _CallAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback? onTap;
  const _CallAction({required this.icon, required this.label, this.active = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap ?? () {},
      child: Column(children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? Colors.white : Colors.white.withValues(alpha: 0.12),
          ),
          child: Icon(icon, color: active ? Colors.black : Colors.white, size: 26),
        ),
        const SizedBox(height: 8),
        Text(label, style: Txt.small.copyWith(color: Colors.white70)),
      ]),
    );
  }
}
