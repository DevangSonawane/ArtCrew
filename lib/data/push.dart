// The classic FCM token API (getToken/onTokenRefresh/deleteToken) is kept on
// purpose: server SDKs send to it, while the newer FID register() flow needs
// a native opt-in and server support. Revisit when the backend adds push.
// ignore_for_file: deprecated_member_use


import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';
import 'comms.dart';
import 'models.dart';

/// Background isolate entry point. Messages with a `notification` block are
/// shown in the system tray by FCM itself; this only has to exist so
/// data-only messages wake the app without errors.
@pragma('vm:entry-point')
Future<void> firebaseBackgroundHandler(RemoteMessage message) async {
  final options = DefaultFirebaseOptions.currentPlatform;
  if (options != null) await Firebase.initializeApp(options: options);
}

/// Firebase Cloud Messaging for Art Crew.
///
/// - [init] once at start (before runApp).
/// - [enable] after sign-in: asks for permission and reports the device token.
/// - Foreground messages are handed to [onForeground] (the in-app banner).
/// - Taps on a tray notification are handed to [onOpened].
///
/// The token goes to `POST /me/devices` from [onToken] (AppState). Tap
/// targets come in `data.screen` (booking | chat | kyc), see PHASE5_API.md.
class Push {
  Push._();

  static bool _ready = false;
  static bool get ready => _ready;

  static String? token;

  static void Function(AppNotification n)? onForeground;
  static void Function(Map<String, String> data)? onOpened;
  static void Function(String token)? onToken;

  static final List<StreamSubscription> _subs = [];

  static Future<void> init() async {
    final options = DefaultFirebaseOptions.currentPlatform;
    if (options == null) return;
    try {
      await Firebase.initializeApp(options: options);
      FirebaseMessaging.onBackgroundMessage(firebaseBackgroundHandler);
      _ready = true;
    } catch (e) {
      debugPrint('[push] Firebase init failed: $e');
    }
  }

  /// Asks for notification permission (Android 13+, iOS) and starts listening.
  static Future<void> enable() async {
    if (!_ready) return;
    final fm = FirebaseMessaging.instance;
    try {
      final settings = await fm.requestPermission(alert: true, badge: true, sound: true);
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;
      // iOS: show alerts for messages arriving while the app is open is
      // handled by our own banner, so keep the system one quiet.
      await fm.setForegroundNotificationPresentationOptions(alert: false, badge: true, sound: false);

      if (_subs.isEmpty) {
        _subs.add(FirebaseMessaging.onMessage.listen(_foreground));
        _subs.add(FirebaseMessaging.onMessageOpenedApp.listen((m) => onOpened?.call(_data(m))));
        _subs.add(fm.onTokenRefresh.listen(_gotToken));
        final initial = await fm.getInitialMessage();
        if (initial != null) onOpened?.call(_data(initial));
      }

      if (defaultTargetPlatform == TargetPlatform.iOS && await fm.getAPNSToken() == null) {
        // No APNs token yet (simulator, or APNs key not uploaded in Firebase).
        return;
      }
      final t = await fm.getToken();
      if (t != null) _gotToken(t);
    } catch (e) {
      debugPrint('[push] enable failed: $e');
    }
  }

  /// On sign-out: drop the token so this device stops getting the old
  /// account's notifications. A new one is issued on the next [enable].
  static Future<void> disable() async {
    token = null;
    if (!_ready) return;
    try {
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
  }

  static void _gotToken(String t) {
    token = t;
    // Needed to send test pushes; never printed in the released app.
    if (kDebugMode) debugPrint('[push] FCM token: $t');
    onToken?.call(t);
  }

  static Map<String, String> _data(RemoteMessage m) => {for (final e in m.data.entries) e.key: '${e.value}'};

  static void _foreground(RemoteMessage m) {
    final data = _data(m);
    final title = m.notification?.title ?? data['title'];
    final body = m.notification?.body ?? data['body'] ?? '';
    if (title == null && body.isEmpty) return;
    final type = data['type'] ?? '';
    onForeground?.call(AppNotification(
      id: data['notification_id'] ?? m.messageId ?? DateTime.now().microsecondsSinceEpoch.toString(),
      type: type,
      kind: data['screen'] == 'chat'
          ? NotifKind.message
          : (data['screen'] == 'ticket' || data['screen'] == 'dispute')
              ? NotifKind.support
              : notifKindOf(type),
      title: title ?? 'Art Crew',
      body: body,
      data: data,
      time: m.sentTime,
    ));
  }
}
