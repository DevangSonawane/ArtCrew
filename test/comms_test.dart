// Phase 5: notifications, chat, live events, masked calls (PHASE5_API.md).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:tangoproductions/core/theme.dart';
import 'package:tangoproductions/data/api/api_client.dart';
import 'package:tangoproductions/data/api/live_socket.dart';
import 'package:tangoproductions/data/comms.dart';
import 'package:tangoproductions/data/models.dart';
import 'package:tangoproductions/data/push.dart';
import 'package:tangoproductions/screens/shared/chat_list_screen.dart';
import 'package:tangoproductions/screens/shared/chat_screen.dart';
import 'package:tangoproductions/screens/shared/notifications_screen.dart';
import 'package:tangoproductions/state/app_state.dart';

import 'fake_comms_api.dart';

const _user = AppUser(id: 'u1', name: 'Harpreet Kaur', email: 'h@example.com', role: 'customer');

/// Smallest valid JPEG header: enough for the byte sniffing.
final _jpeg = [0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(64, 0)];

AppState _signedIn(FakeCommsApi api) {
  ApiClient.instance.httpClient = api.client;
  return AppState()..debugSeed(user: _user, role: Role.customer);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  FlutterSecureStorage.setMockInitialValues({});

  group('JSON', () {
    test('notification from the spec', () {
      final n = notificationFromJson({
        'id': '3f2a',
        'type': 'booking_confirmed',
        'title': 'Booking confirmed',
        'body': 'Lens Light confirmed your shoot on 14 Feb 2027.',
        'data': {'screen': 'booking', 'booking_id': '8b1d', 'booking_code': 'AC1042'},
        'read': false,
        'read_at': null,
        'created_at': '2026-12-17T10:30:00.000Z',
      });
      expect(n.kind, NotifKind.booking);
      expect(n.data['screen'], 'booking');
      expect(n.data['booking_id'], '8b1d');
      expect(n.read, isFalse);
      expect(notifKindOf('kyc_rejected'), NotifKind.kyc);
      expect(notifKindOf('refund_processed'), NotifKind.payment);
      expect(notifKindOf('shoot_reminder'), NotifKind.reminder);
    });

    test('thread and messages from the spec', () {
      final t = chatThreadFromJson({
        'id': 'c1d2',
        'booking': {'id': '8b1d', 'code': 'AC1042', 'status': 'confirmed', 'dates': ['2027-02-14']},
        'other': {'id': 'x', 'partner_id': '0b6a', 'name': 'Lens Light', 'avatar': 'https://a', 'role': 'partner'},
        'last_message': {'preview': 'See you at 10!', 'at': '2026-12-17T10:30:00.000Z'},
        'unread_count': 2,
        'can_send': true,
        'image_url_ttl': 3600,
      });
      expect(t.bookingCode, 'AC1042');
      expect(t.other.partnerId, '0b6a');
      expect(t.unread, 2);
      expect(t.canCall, isTrue);
      expect(t.dates, [DateTime(2027, 2, 14)]);

      final m = chatMessageFromJson({'id': 'm1', 'sender_id': 'u9', 'kind': 'text', 'text': 'Call me on •••', 'masked': true, 'created_at': '2026-12-17T10:31:00.000Z'},
          myUserId: 'u1', threadId: 'c1d2');
      expect(m.isMine, isFalse);
      expect(m.masked, isTrue);
      expect(m.threadId, 'c1d2');
      final img = chatMessageFromJson({'id': 'm0', 'kind': 'image', 'image_url': 'https://x', 'is_mine': true, 'created_at': '2026-12-17T10:30:00.000Z'});
      expect(img.isImage, isTrue);
      expect(img.preview, 'Photo');
    });

    test('call answer', () {
      final c = callStartFromJson({'status': 'connecting', 'caller_id': '08047112233', 'message': 'Ring', 'max_minutes': 30});
      expect(c.callerId, '08047112233');
      expect(c.maxMinutes, 30);
    });

    test('socket URL', () {
      final u = LiveSocket.urlFor('abc');
      expect(u.scheme, 'wss');
      expect(u.path, endsWith('/api/v1/ws'));
      expect(u.queryParameters['token'], 'abc');
    });
  });

  group('notifications', () {
    test('badge, read one, read all', () async {
      final api = FakeCommsApi()
        ..addNotification('n1', 'booking_paid')
        ..addNotification('n2', 'kyc_approved', read: true)
        ..addNotification('n3', 'booking_confirmed', data: {'screen': 'booking', 'booking_id': 'b1'});
      final s = _signedIn(api);
      await s.loadNotifications();
      expect(s.notifications.length, 3);
      expect(s.unreadNotifications, 2);

      await s.markNotificationReadById('n3');
      expect(s.unreadNotifications, 1);
      expect(api.calls, contains('POST /notifications/n3/read'));

      await s.loadNotifications(unreadOnly: true);
      expect(s.notifications.map((n) => n.id), ['n1']);

      await s.markAllRead();
      expect(s.unreadNotifications, 0);
      expect(s.notifications.every((n) => n.read), isTrue);
    });

    test('a live notification bumps the badge once, even with its push', () async {
      final api = FakeCommsApi();
      final s = _signedIn(api);
      await s.loadNotifications();
      final n = {'id': 'n9', 'type': 'kyc_rejected', 'title': 'KYC rejected', 'body': 'Blurry PAN', 'data': {'screen': 'kyc'}, 'read': false, 'created_at': DateTime.now().toUtc().toIso8601String()};
      s.handleLiveEvent('notification', {'notification': n});
      s.handleLiveEvent('notification', {'notification': n});
      expect(s.unreadNotifications, 1);
      expect(s.notifications.first.title, 'KYC rejected');
      expect(s.banner.value?.id, 'n9');

      // The same item as an FCM push while open: no second banner.
      s.hideBanner();
      Push.onForeground!(AppNotification(id: 'n9', type: 'kyc_rejected', kind: NotifKind.kyc, title: 'KYC rejected', body: '', data: {'notification_id': 'n9'}));
      expect(s.banner.value, isNull);
    });

    test('device token is registered and removed on logout', () async {
      final api = FakeCommsApi();
      final s = _signedIn(api);
      Push.onToken!('tok-1');
      await Future<void>.delayed(Duration.zero);
      expect(api.devices, {'tok-1'});
      Push.token = 'tok-1';
      await s.logout();
      expect(api.devices, isEmpty);
      Push.token = null;
    });
  });

  group('chat', () {
    test('no chat before the advance is paid', () async {
      final api = FakeCommsApi()..bookings['b9'] = 'held';
      final s = _signedIn(api);
      expect(() => s.openBookingChat('b9'), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'CHAT_NOT_AVAILABLE')));
    });

    test('list, open, read, send, masked text', () async {
      final api = FakeCommsApi()..addThread('t1', 'b1', unread: 2);
      api.addMessage('t1', 'Hello!');
      final s = _signedIn(api);
      await s.loadThreads();
      expect(s.unreadChats, 2);

      final t = await s.openBookingChat('b1');
      await s.loadMessages(t.id);
      s.chatOpened(t.id);
      await Future<void>.delayed(Duration.zero);
      expect(api.readThreads, ['t1']);
      expect(s.unreadChats, 0);

      await s.sendText(t, 'Call me on 98765 43210');
      final mine = s.logFor('t1').messages.first;
      expect(mine.isMine, isTrue);
      expect(mine.masked, isTrue);
      expect(mine.text, isNot(contains('98765')));
      expect(mine.state, MsgState.sent);
      expect(t.lastPreview, mine.text);
    });

    test('older messages page with before=', () async {
      final api = FakeCommsApi()..addThread('t1', 'b1');
      final start = DateTime(2027, 1, 1, 10);
      for (var i = 0; i < 35; i++) {
        api.addMessage('t1', 'm$i', at: start.add(Duration(minutes: i)));
      }
      final s = _signedIn(api);
      await s.loadThreads();
      await s.loadMessages('t1');
      final log = s.logFor('t1');
      expect(log.messages.length, 30);
      expect(log.hasMore, isTrue);
      await s.loadMessages('t1', older: true);
      expect(log.messages.length, 35);
      expect(log.hasMore, isFalse);
      expect(log.messages.last.text, 'm0');
    });

    test('photo: upload ticket, PUT without auth, then send the key', () async {
      final api = FakeCommsApi()..addThread('t1', 'b1');
      final s = _signedIn(api);
      ApiClient.instance.tokens.access = 'access-token';
      final t = await s.loadThread('t1');
      await s.loadMessages('t1');
      await s.sendPhoto(t, _jpeg);
      ApiClient.instance.tokens.access = null;
      expect(api.uploaded.length, 1);
      expect(api.uploaded.values.single, isFalse, reason: 'no Authorization on the storage PUT');
      final m = s.logFor('t1').messages.first;
      expect(m.isImage, isTrue);
      expect(m.imageUrl, startsWith('https://storage.test/chats/b1/'));
    });

    test('a GIF is refused before anything is uploaded', () async {
      final api = FakeCommsApi()..addThread('t1', 'b1');
      final s = _signedIn(api);
      final t = await s.loadThread('t1');
      expect(() => s.sendPhoto(t, [0x47, 0x49, 0x46, 0x38, 0x39, 0x61]), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'INVALID_IMAGE')));
      expect(api.calls.where((c) => c.contains('uploads')), isEmpty);
    });

    test('a cancelled booking closes the chat', () async {
      final api = FakeCommsApi()..addThread('t1', 'b1');
      final s = _signedIn(api);
      final t = await s.loadThread('t1');
      await s.loadMessages('t1');
      api.threads['t1']!['can_send'] = false;
      await expectLater(s.sendText(t, 'Hi'), throwsA(isA<ApiException>()));
      expect(t.canSend, isFalse);
      expect(s.logFor('t1').messages, isEmpty);
    });

    test('a failed send can be retried', () async {
      final api = FakeCommsApi()..addThread('t1', 'b1');
      final s = _signedIn(api);
      final t = await s.loadThread('t1');
      await s.loadMessages('t1');
      ApiClient.instance.httpClient = MockClient((_) async => throw http.ClientException('offline'));
      await expectLater(s.sendText(t, 'Are you there?'), throwsA(isA<ApiException>()));
      final failed = s.logFor('t1').messages.single;
      expect(failed.state, MsgState.failed);
      ApiClient.instance.httpClient = api.client;
      await s.retryMessage(t, failed);
      expect(s.logFor('t1').messages.single.state, MsgState.sent);
    });

    test('live messages: open chat is marked read, others get a badge and banner', () async {
      final api = FakeCommsApi()
        ..addThread('t1', 'b1')
        ..addThread('t2', 'b2');
      final s = _signedIn(api);
      await s.loadThreads();
      await s.loadMessages('t1');
      s.chatOpened('t1');
      await Future<void>.delayed(Duration.zero);
      api.readThreads.clear();

      Map<String, dynamic> msg(String id, String tid) =>
          {'id': id, 'thread_id': tid, 'sender_id': 'p-user', 'kind': 'text', 'text': 'Hey', 'masked': false, 'created_at': DateTime.now().toUtc().toIso8601String()};

      s.handleLiveEvent('message', {'thread_id': 't1', 'message': msg('x1', 't1')});
      s.handleLiveEvent('message', {'thread_id': 't1', 'message': msg('x1', 't1')}); // duplicate
      await Future<void>.delayed(Duration.zero);
      expect(s.logFor('t1').messages.where((m) => m.id == 'x1').length, 1);
      expect(s.logFor('t1').messages.first.isMine, isFalse);
      expect(api.readThreads, ['t1']);
      expect(s.banner.value, isNull);

      s.handleLiveEvent('message', {'thread_id': 't2', 'message': msg('x2', 't2')});
      expect(s.threadById('t2')!.unread, 1);
      expect(s.unreadChats, 1);
      expect(s.banner.value?.data['thread_id'], 't2');
      expect(s.myThreads.first.id, 't2', reason: 'latest activity first');
    });

    test('read event shows seen ticks up to read_at', () async {
      final api = FakeCommsApi()..addThread('t1', 'b1');
      final s = _signedIn(api);
      await s.loadThreads();
      final at = DateTime.now().toUtc();
      s.handleLiveEvent('read', {'thread_id': 't1', 'user_id': 'u1', 'read_at': at.toIso8601String()});
      expect(s.threadById('t1')!.otherReadAt, isNull, reason: 'my own read on another phone');
      s.handleLiveEvent('read', {'thread_id': 't1', 'user_id': 'p-user', 'read_at': at.toIso8601String()});
      expect(s.threadById('t1')!.otherReadAt, at.toLocal());
    });
  });

  group('calls', () {
    test('ringing, then the codes the app handles', () async {
      final api = FakeCommsApi()..addThread('t1', 'b1');
      final s = _signedIn(api);
      final r = await s.callBooking('b1');
      expect(r.callerId, '08047112233');

      api.callMode = 'CALL_TOO_SOON';
      await expectLater(s.callBooking('b1'), throwsA(isA<ApiException>().having((e) => e.retryAfter, 'retry_after', 42)));

      api.callMode = 'CALLS_NOT_CONFIGURED';
      await expectLater(s.callBooking('b1'), throwsA(isA<ApiException>()));
      expect(s.callsAvailable, isFalse, reason: 'call buttons hide');
    });
  });

  group('live socket', () {
    test('ready, events, and a 4001 close refreshes the token and reconnects', () async {
      // The test binding fakes every HttpClient; this test needs a real local socket.
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = overrides);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final tokensSeen = <String>[];
      var n = 0;
      server.listen((req) async {
        final ws = await WebSocketTransformer.upgrade(req);
        tokensSeen.add(req.uri.queryParameters['token'] ?? '');
        ws.add(jsonEncode({'type': 'ready', 'user_id': 'u1'}));
        if (n++ == 0) {
          ws.add(jsonEncode({'type': 'notification', 'notification': {'id': 'n1', 'type': 'booking_paid', 'title': 'Paid', 'body': ''}}));
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await ws.close(4001, 'token expired');
        }
      });

      ApiClient.instance.tokens
        ..access = 'old'
        ..refresh = 'r1';
      ApiClient.instance.httpClient = MockClient((req) async {
        if (req.url.path.endsWith('/auth/refresh')) {
          return http.Response(jsonEncode({'success': true, 'data': {'tokens': {'access_token': 'new', 'refresh_token': 'r2'}}}), 200);
        }
        return http.Response('{}', 404);
      });

      final events = <String>[];
      var connects = 0;
      final reconnected = Completer<void>();
      final live = LiveSocket(
        onEvent: (type, _) => events.add(type),
        onConnected: () {
          if (++connects == 2) reconnected.complete();
        },
        connect: (uri) => WebSocket.connect('ws://127.0.0.1:${server.port}/ws?token=${uri.queryParameters['token']}'),
      );
      live.start();
      await reconnected.future.timeout(const Duration(seconds: 5));
      expect(events, containsAllInOrder(['ready', 'notification', 'ready']));
      expect(tokensSeen, ['old', 'new']);
      expect(live.connected, isTrue);
      live.stop();
      expect(live.connected, isFalse);
      await server.close(force: true);
      ApiClient.instance.tokens
        ..access = null
        ..refresh = null;
    });
  });

  group('screens', () {
    Future<void> pump(WidgetTester tester, AppState s, Widget w) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: s,
        child: MaterialApp(theme: buildTheme(), home: w),
      ));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('chat list, chat with a hidden number, closed chat, bell', (tester) async {
      final api = FakeCommsApi()
        ..addThread('t1', 'b1', unread: 1)
        ..addThread('t2', 'b2', status: 'cancelled');
      api.addMessage('t1', 'Hi! Looking forward to it.');
      api.messages['t1']!.insert(0, {...api.addMessage('t1', 'x'), 'text': 'Call me on •••', 'masked': true});
      api.messages['t1']!.removeAt(1);
      api.addNotification('n1', 'booking_confirmed', data: {'screen': 'booking', 'booking_id': 'b1'});
      final s = _signedIn(api);

      await pump(tester, s, const ChatListScreen(showBack: true));
      expect(find.text('Lens Light'), findsNWidgets(2));
      expect(find.text('ACb2 · closed'), findsOneWidget);

      await pump(tester, s, const ChatScreen(threadId: 't1'));
      expect(find.text('Call me on •••'), findsOneWidget);
      expect(find.text(maskedNote), findsOneWidget);
      expect(find.byTooltip('Close'), findsNothing);
      await tester.enterText(find.byType(TextField), 'See you at 10');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Send'));
      await tester.pumpAndSettle();
      expect(find.text('See you at 10'), findsOneWidget);
      // Sent bubbles sit on the right edge; received bubbles sit on the left edge.
      expect(tester.getTopRight(find.text('See you at 10')).dx, greaterThan(280));
      expect(tester.getTopLeft(find.text('Call me on •••')).dx, lessThan(40));

      await pump(tester, s, const ChatScreen(threadId: 't2'));
      expect(find.textContaining('This chat is for booking ACb2'), findsOneWidget);
      expect(find.textContaining('You can still read the chat'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);

      await pump(tester, s, const NotificationsScreen());
      expect(find.text('Title n1'), findsOneWidget);
      expect(find.text('1 unread'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
