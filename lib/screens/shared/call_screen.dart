import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/comms.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import 'account_screens.dart';

/// Masked call for a booking (`POST /bookings/{id}/call`).
///
/// Art Crew rings the caller first, then dials the other side. Neither sees
/// the other's real number. [onSuggestChat] is offered when a call isn't
/// possible (left out when already in the chat).
Future<void> startBookingCall(
  BuildContext context, {
  required String bookingId,
  required String name,
  String? avatar,
  VoidCallback? onSuggestChat,
}) async {
  final go = await showModalBottomSheet<bool>(
    context: context,
    builder: (ctx) => SheetContainer(
      child: Column(children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.surface2),
          child: Icon(Icons.shield_outlined, color: AppColors.text, size: 32),
        ).animate().scale(duration: 500.ms, curve: Curves.elasticOut),
        const SizedBox(height: 16),
        Text(tr('Call {0}', [name]), style: Txt.h2, textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(
          tr('Art Crew rings your phone first, then connects you. Neither of you sees the other\'s real number.'),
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
            Expanded(child: Text(name, style: Txt.h3, overflow: TextOverflow.ellipsis)),
            Icon(Icons.visibility_off_outlined, color: AppColors.muted, size: 20),
          ]),
        ),
        const SizedBox(height: 20),
        GradientButton(label: tr('Call now'), icon: Icons.call_rounded, onTap: () => Navigator.pop(ctx, true)),
      ]),
    ),
  );
  if (go != true || !context.mounted) return;

  final state = context.read<AppState>();
  try {
    final r = await state.callBooking(bookingId);
    if (context.mounted) await _showRinging(context, r);
  } on ApiException catch (e) {
    if (!context.mounted) return;
    switch (e.code) {
      case 'PHONE_REQUIRED':
        showToast(context, tr('Add your phone number to make calls.'), icon: Icons.phone_outlined);
        await Navigator.of(context).push(fadeRoute(const ChangePhoneScreen()));
      case 'CALL_TOO_SOON':
        final s = e.retryAfter;
        showToast(context, s == null ? tr('You just called. Try again in a minute.') : tr('You just called. Try again in {0} seconds.', [s]), icon: Icons.schedule_rounded);
      case 'CALL_NOT_AVAILABLE' || 'CALLS_NOT_CONFIGURED':
        await _suggestChat(
          context,
          e.code == 'CALLS_NOT_CONFIGURED' ? tr('Calling isn\'t available yet. You can message {0} in the chat.', [name]) : e.message,
          onSuggestChat,
        );
      case 'CALL_FAILED':
        showToast(context, tr('The call didn\'t go through. Please try again.'), icon: Icons.error_outline_rounded);
      default:
        showError(context, e);
    }
  }
}

Future<void> _showRinging(BuildContext context, CallStart r) => showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SheetContainer(
        child: Column(children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.surface2),
            child: Icon(Icons.phone_in_talk_rounded, color: AppColors.text, size: 32),
          ).animate(onPlay: (c) => c.repeat(reverse: true)).scale(begin: const Offset(0.94, 0.94), duration: 700.ms),
          const SizedBox(height: 16),
          Text(tr('Connecting…'), style: Txt.h2),
          const SizedBox(height: 8),
          Text(r.message, textAlign: TextAlign.center, style: Txt.bodyMuted),
          if (r.callerId.isNotEmpty) ...[
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(16)),
              child: Column(children: [
                Text(tr('It will ring from'), style: Txt.small),
                const SizedBox(height: 4),
                Text(r.callerId, style: Txt.h2.copyWith(letterSpacing: 1)),
              ]),
            ),
          ],
          const SizedBox(height: 10),
          Text(tr('Calls can last up to {0} minutes.', [r.maxMinutes]), style: Txt.small),
          const SizedBox(height: 18),
          OutlineBtn(label: tr('Done'), onTap: () => Navigator.pop(ctx)),
        ]),
      ),
    );

Future<void> _suggestChat(BuildContext context, String message, VoidCallback? onChat) async {
  if (onChat == null) {
    showToast(context, message, icon: Icons.info_outline_rounded);
    return;
  }
  final open = await showModalBottomSheet<bool>(
    context: context,
    builder: (ctx) => SheetContainer(
      child: Column(children: [
        Text(tr('Can\'t call right now'), style: Txt.h2),
        const SizedBox(height: 8),
        Text(message, textAlign: TextAlign.center, style: Txt.bodyMuted),
        const SizedBox(height: 20),
        GradientButton(label: tr('Open chat'), icon: Icons.chat_bubble_outline_rounded, onTap: () => Navigator.pop(ctx, true)),
      ]),
    ),
  );
  if (open == true) onChat();
}
