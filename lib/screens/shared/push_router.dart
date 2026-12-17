import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../main.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import '../vendor/kyc_screen.dart';
import 'booking_detail_screen.dart';
import 'chat_screen.dart';
import 'notifications_screen.dart';

/// Opens the screen a push, banner or bell item points to.
///
/// `data.screen`: `booking` (booking_id), `chat` (thread_id), `kyc`.
/// Non-chat pushes also carry `notification_id`, which is marked read.
///
/// A tap that arrives before the signed-in shell is on screen (the app was
/// started from the notification) waits in [_pending] until [shellReady].
class PushRouter {
  PushRouter._();

  static Map<String, String>? _pending;
  static bool _shellUp = false;

  /// Called by the customer and partner shells once they are shown.
  static void shellReady() {
    _shellUp = true;
    final p = _pending;
    _pending = null;
    if (p != null) WidgetsBinding.instance.addPostFrameCallback((_) => open(p));
  }

  /// Called when a shell leaves (sign-out).
  static void shellGone() => _shellUp = false;

  static void open(Map<String, String> data) {
    final nav = navKey.currentState;
    final ctx = navKey.currentContext;
    if (!_shellUp || nav == null || ctx == null) {
      _pending = data;
      return;
    }
    final state = ctx.read<AppState>();
    if (state.role == null) return;
    final nid = data['notification_id'];
    if (nid != null && nid.isNotEmpty) state.markNotificationReadById(nid);

    final page = target(data, partner: state.role == Role.vendor);
    nav.push(fadeRoute(page));
  }

  /// The page for [data]; the bell list when it names nothing we know.
  static Widget target(Map<String, String> data, {required bool partner}) {
    final booking = data['booking_id'];
    final thread = data['thread_id'];
    return switch (data['screen']) {
      'chat' when thread != null && thread.isNotEmpty => ChatScreen(threadId: thread),
      'booking' when booking != null && booking.isNotEmpty => BookingDetailScreen(bookingId: booking),
      'kyc' when partner => const KycScreen(),
      _ => const NotificationsScreen(),
    };
  }
}
