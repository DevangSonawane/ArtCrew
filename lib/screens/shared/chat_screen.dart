import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import 'call_screen.dart';

class ChatScreen extends StatefulWidget {
  final ChatThread thread;
  /// Pre-filled message, e.g. a package enquiry the client can edit before sending.
  final String? draft;
  const ChatScreen({super.key, required this.thread, this.draft});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    if (widget.draft != null) {
      _input.text = widget.draft!;
      _hasText = true;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<AppState>().markThreadRead(widget.thread));
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send([String? text]) {
    final msg = (text ?? _input.text).trim();
    if (msg.isEmpty) return;
    context.read<AppState>().sendMessage(widget.thread, msg);
    _input.clear();
    setState(() => _hasText = false);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = widget.thread;
    final isVendor = state.role == Role.vendor;
    final v = state.vendorById(t.vendorId);
    final name = isVendor ? t.customerName : v.name;
    final avatar = isVendor ? t.customerAvatar : v.avatar;
    final masked = isVendor ? '+91 80 4XXX XX${(t.customerName.length * 7) % 90 + 10}' : v.maskedNumber;
    final quick = isVendor
        ? const ['Confirmed, see you then!', 'Can you share references?', 'Running 10 mins late', 'Photos delivered']
        : const ['Can we start 30 mins early?', 'Sharing my moodboard', 'What should I wear?', 'Thank you!'];

    // Keep newest message in view (list is reversed).
    final msgs = t.messages.reversed.toList();
    if (state.myThreads.contains(t)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if ((isVendor ? t.unreadVendor : t.unreadCustomer) > 0) state.markThreadRead(t);
      });
    }

    return Scaffold(
      body: Column(children: [
        // Header
        Container(
          padding: EdgeInsets.fromLTRB(16, MediaQuery.of(context).padding.top + 8, 16, 12),
          decoration: BoxDecoration(
            color: AppColors.surface,
            border: Border(bottom: BorderSide(color: AppColors.border)),
          ),
          child: Row(children: [
            const BackBtn(),
            const SizedBox(width: 12),
            Avatar(url: avatar, name: name, size: 42, online: true),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: Txt.h3, overflow: TextOverflow.ellipsis),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    t.typing ? 'typing…' : 'Online · replies ${v.responseTime}',
                    key: ValueKey(t.typing),
                    style: Txt.small.copyWith(color: t.typing ? AppColors.primary : AppColors.success, fontSize: 11.5),
                  ),
                ),
              ]),
            ),
            IconBtn(
              icon: Icons.call_rounded,
              color: AppColors.success,
              onTap: () => startMaskedCall(context, name: name, avatar: avatar, maskedNumber: masked),
            ),
          ]),
        ),
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            reverse: true,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            itemCount: msgs.length + 2,
            itemBuilder: (_, i) {
              if (i == 0) {
                return AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: t.typing ? const _TypingBubble() : const SizedBox.shrink(),
                );
              }
              if (i == msgs.length + 1) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(14)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.lock_rounded, size: 13, color: AppColors.accent),
                        const SizedBox(width: 6),
                        Flexible(child: Text('Messages are end-to-end encrypted', style: Txt.small.copyWith(fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis)),
                      ]),
                    ),
                  ),
                );
              }
              final m = msgs[i - 1];
              final mine = m.sender == state.role;
              return _Bubble(m: m, mine: mine, key: ValueKey(m.hashCode));
            },
          ),
        ),
        // Quick replies
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: quick.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) => Pressable(
              onTap: () => _send(quick[i]),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(quick[i], style: Txt.small.copyWith(color: AppColors.text)),
              ),
            ),
          ),
        ),
        // Composer
        Container(
          padding: EdgeInsets.fromLTRB(12, 10, 12, 10 + MediaQuery.of(context).padding.bottom),
          child: Row(children: [
            const IconBtn(icon: Icons.add_rounded),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _input,
                style: Txt.body,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (s) {
                  if (s.trim().isNotEmpty != _hasText) setState(() => _hasText = s.trim().isNotEmpty);
                },
                onSubmitted: (_) => _send(),
                decoration: InputDecoration(
                  hintText: 'Message…',
                  contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(26),
                    borderSide: BorderSide(color: AppColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(26),
                    borderSide: BorderSide(color: AppColors.primary),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Pressable(
              onTap: _send,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: _hasText ? AppColors.gradient : null,
                  color: _hasText ? null : AppColors.surface2,
                ),
                child: AnimatedRotation(
                  turns: _hasText ? 0 : -0.1,
                  duration: const Duration(milliseconds: 250),
                  child: Icon(Icons.send_rounded, size: 21, color: _hasText ? AppColors.onPrimary : AppColors.muted),
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  final Message m;
  final bool mine;
  const _Bubble({super.key, required this.m, required this.mine});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        decoration: BoxDecoration(
          gradient: mine ? AppColors.gradient : null,
          color: mine ? null : AppColors.surface,
          border: mine ? null : Border.all(color: AppColors.border),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(20),
            topRight: const Radius.circular(20),
            bottomLeft: Radius.circular(mine ? 20 : 6),
            bottomRight: Radius.circular(mine ? 6 : 20),
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(m.text, style: Txt.body.copyWith(color: mine ? AppColors.onPrimary : AppColors.text, height: 1.4)),
          const SizedBox(height: 3),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Text(timeLabel(m.time), style: Txt.tiny.copyWith(fontSize: 10, color: mine ? AppColors.onPrimary.withValues(alpha: 0.70) : AppColors.muted)),
            if (mine) ...[
              const SizedBox(width: 4),
              Icon(Icons.done_all_rounded, size: 13, color: AppColors.onPrimary.withValues(alpha: 0.70)),
            ],
          ]),
        ]),
      ),
    )
        .animate()
        .fadeIn(duration: 250.ms)
        .slideY(begin: 0.3, duration: 300.ms, curve: Curves.easeOutCubic)
        .scale(begin: const Offset(0.95, 0.95), alignment: mine ? Alignment.bottomRight : Alignment.bottomLeft);
  }
}

class _TypingBubble extends StatelessWidget {
  const _TypingBubble();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: AppColors.border)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(
            3,
            (i) => Container(
              width: 7,
              height: 7,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(color: AppColors.muted, shape: BoxShape.circle),
            )
                .animate(onPlay: (c) => c.repeat(reverse: true), delay: (i * 150).ms)
                .moveY(begin: 2, end: -3, duration: 400.ms)
                .fade(begin: 0.4, end: 1),
          ),
        ),
      ),
    );
  }
}
