import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'api_client.dart';

/// The connection that carries live events while the app is open.
///
/// `wss://…/api/v1/ws?token=<access_token>`. It only receives: sending always
/// goes through REST. Events: `ready`, `message`, `read`, `notification`.
///
/// - Pings every 25 s.
/// - Close code 4001 = access token expired: refresh, then reconnect.
/// - Any other drop: reconnect with backoff (1 s, 2 s, 5 s, 10 s, 20 s, 30 s).
/// - Events sent while disconnected are not replayed, so [onConnected] fires
///   on every (re)connect for the app to reload what's on screen.
/// - [stop] when the app goes to the background; pushes take over.
class LiveSocket {
  LiveSocket({required this.onEvent, this.onConnected, Future<WebSocket> Function(Uri uri)? connect})
      : _connect = connect ?? ((uri) => WebSocket.connect(uri.toString()));

  final void Function(String type, Map<String, dynamic> payload) onEvent;

  /// After `ready`: reload badges and the open chat.
  final VoidCallback? onConnected;

  final Future<WebSocket> Function(Uri uri) _connect;

  static const _backoff = [1, 2, 5, 10, 20, 30];
  static const pingEvery = Duration(seconds: 25);

  WebSocket? _ws;
  StreamSubscription? _sub;
  Timer? _ping;
  Timer? _retry;
  int _attempt = 0;
  bool _wanted = false;
  bool _connecting = false;

  /// True between `ready` and the next drop. Chat pushes are only sent by
  /// the server while this is false.
  bool get connected => _ready;
  bool _ready = false;

  static Uri urlFor(String token) {
    final base = Uri.parse(apiBaseUrl);
    return base.replace(
      scheme: base.scheme == 'http' ? 'ws' : 'wss',
      path: '${base.path}/ws',
      queryParameters: {'token': token},
    );
  }

  /// Opens the connection (no-op if already open or opening).
  void start() {
    _wanted = true;
    if (_ws != null || _connecting) return;
    _retry?.cancel();
    unawaited(_open());
  }

  /// Closes the connection and stops reconnecting.
  void stop() {
    _wanted = false;
    _retry?.cancel();
    _attempt = 0;
    _teardown(close: true);
  }

  Future<void> _open() async {
    final token = ApiClient.instance.tokens.access;
    if (token == null || !_wanted) return;
    _connecting = true;
    try {
      final ws = await _connect(urlFor(token));
      _connecting = false;
      if (!_wanted) {
        unawaited(ws.close());
        return;
      }
      _ws = ws;
      _sub = ws.listen(_onData, onDone: () => _onClosed(ws.closeCode), onError: (_) => _onClosed(null), cancelOnError: true);
      _ping = Timer.periodic(pingEvery, (_) => _send({'type': 'ping'}));
    } catch (e) {
      _connecting = false;
      // Never print the error itself: it holds the address with the login token.
      if (kDebugMode) debugPrint('[live] connect failed: ${e.runtimeType}');
      // A rejected handshake can mean an expired token; refreshing is cheap.
      if (e is WebSocketException) await ApiClient.instance.refreshSession();
      _scheduleRetry();
    }
  }

  void _send(Map<String, dynamic> m) {
    try {
      _ws?.add(jsonEncode(m));
    } catch (_) {}
  }

  void _onData(dynamic raw) {
    Map<String, dynamic> m;
    try {
      final d = jsonDecode(raw is List<int> ? utf8.decode(raw) : '$raw');
      if (d is! Map<String, dynamic>) return;
      m = d;
    } catch (_) {
      return;
    }
    final type = '${m['type']}';
    if (type == 'pong') return;
    if (type == 'ready') {
      _ready = true;
      _attempt = 0;
      onConnected?.call();
    }
    // Payload fields sit next to `type` ({type, thread_id, message}) or
    // under `data`/`payload`; accept both.
    final inner = m['data'] ?? m['payload'];
    onEvent(type, inner is Map<String, dynamic> ? {...m, ...inner} : m);
  }

  Future<void> _onClosed(int? code) async {
    _teardown(close: false);
    if (!_wanted) return;
    if (code == 4001) {
      // Access token expired (~15 min): refresh, then reconnect at once.
      if (await ApiClient.instance.refreshSession()) {
        _attempt = 0;
        start();
        return;
      }
    }
    _scheduleRetry();
  }

  void _scheduleRetry() {
    if (!_wanted) return;
    final s = _backoff[_attempt.clamp(0, _backoff.length - 1)];
    _attempt++;
    _retry?.cancel();
    _retry = Timer(Duration(seconds: s), () {
      if (_wanted) start();
    });
  }

  void _teardown({required bool close}) {
    _ready = false;
    _ping?.cancel();
    _ping = null;
    unawaited(_sub?.cancel());
    _sub = null;
    final ws = _ws;
    _ws = null;
    if (close && ws != null) unawaited(ws.close(1000));
  }

  /// Tests: feed one raw frame as if the server sent it.
  @visibleForTesting
  void debugReceive(Map<String, dynamic> frame) => _onData(jsonEncode(frame));
}
