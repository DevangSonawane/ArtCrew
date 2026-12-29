import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode, visibleForTesting;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../../core/l10n.dart';

/// Base URL of the Art Crew API. Override at build time with
/// `--dart-define=API_BASE_URL=https://staging.example.com/api/v1`.
const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://api.tangoproduction.in/api/v1',
);

/// One field-level validation message from a 422 response.
class FieldError {
  final String field;
  final String _message;
  const FieldError(this.field, this._message);

  /// In the chosen language where the app knows the line.
  String get message => tr(_message);
}

/// Server messages can name the raw field ("bank_ifsc is required").
/// People should read "Bank IFSC is required".
String plainFieldMessage(String field, String message) {
  final key = field.split('.').last;
  if (key.isEmpty || !message.contains(key)) return message;
  const acronyms = {'pan': 'PAN', 'gstin': 'GSTIN', 'ifsc': 'IFSC', 'upi': 'UPI', 'id': 'ID', 'gst': 'GST', 'url': 'URL'};
  final words = [for (final w in key.split('_')) acronyms[w] ?? w].join(' ');
  final text = message.replaceAll(field, words).replaceAll(RegExp('\\b${RegExp.escape(key)}\\b'), words);
  return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
}

/// Any non-success answer from the API (or no answer at all).
///
/// Branch on [code], never on [message]; show [message] to the user.
class ApiException implements Exception {
  final int status;
  final String code;
  final String _message;
  final List<FieldError> errors;
  final int? retryAfter;

  /// The whole error body, for codes that carry extra fields.
  final Map<String, dynamic> body;

  const ApiException({
    required this.status,
    required this.code,
    required this._message,
    this.errors = const [],
    this.retryAfter,
    this.body = const {},
  });

  /// In the chosen language where the app knows the line.
  String get message => tr(_message);

  /// `partner_ids` of ENQUIRY_EXISTS / PARTNER_UNAVAILABLE (top level or in `data`/`details`).
  List<String> get partnerIds {
    for (final src in [body, body['data'], body['details'], body['meta']]) {
      if (src is Map && src['partner_ids'] is List) return [for (final id in src['partner_ids'] as List) '$id'];
    }
    return const [];
  }

  /// No connection, DNS failure, timeout.
  bool get isNetwork => code == 'NETWORK_ERROR';

  /// Route missing on the server, or the feature is switched off.
  bool get isNotFound => status == 404 || status == 501;

  /// First message for [field], for showing under an input.
  String? fieldError(String field) {
    for (final e in errors) {
      if (e.field == field) return e.message;
    }
    return null;
  }

  /// The best single line to show in a toast.
  String get userMessage {
    if (code == 'VALIDATION_ERROR' && errors.isNotEmpty) return errors.first.message;
    return message;
  }

  @override
  String toString() => 'ApiException($status $code: $message)';
}

/// A successful envelope: `data` plus optional pagination `meta`.
class ApiResponse {
  final dynamic data;
  final Map<String, dynamic>? meta;
  final String message;
  const ApiResponse(this.data, this.meta, this.message);

  Map<String, dynamic> get map => data is Map<String, dynamic> ? data as Map<String, dynamic> : const {};
  List<dynamic> get list {
    if (data is List) return data as List;
    // Some list endpoints wrap the array: { items: [...] }.
    for (final k in const ['items', 'results', 'data']) {
      if (map[k] is List) return map[k] as List;
    }
    return const [];
  }

  int get totalPages => (meta?['total_pages'] as num?)?.toInt() ?? 1;
}

/// Access + refresh tokens, kept in Android's encrypted storage.
class TokenStore {
  static const _storage = FlutterSecureStorage();
  static const _kAccess = 'ac_access_token';
  static const _kRefresh = 'ac_refresh_token';

  String? access;
  String? refresh;

  bool get hasSession => refresh != null && refresh!.isNotEmpty;

  Future<void> load() async {
    try {
      access = await _storage.read(key: _kAccess);
      refresh = await _storage.read(key: _kRefresh);
    } catch (_) {
      // Keystore can fail after a backup restore; start signed out.
      await clear();
    }
  }

  Future<void> save(Map<String, dynamic> tokens) async {
    access = tokens['access_token'] as String?;
    refresh = tokens['refresh_token'] as String? ?? refresh;
    await _storage.write(key: _kAccess, value: access);
    await _storage.write(key: _kRefresh, value: refresh);
  }

  Future<void> clear() async {
    access = null;
    refresh = null;
    try {
      await _storage.delete(key: _kAccess);
      await _storage.delete(key: _kRefresh);
    } catch (_) {}
  }
}

/// Thin JSON client for the Art Crew envelope.
///
/// - Adds `Authorization: Bearer` when signed in.
/// - On a 401 it calls `POST /auth/refresh` once (shared by parallel calls),
///   stores the rotated refresh token and retries. If the server rejects the
///   refresh token the session is cleared and [onSessionExpired] fires; an
///   outage leaves the session alone.
class ApiClient {
  ApiClient._();
  static final instance = ApiClient._();

  final tokens = TokenStore();
  http.Client _http = http.Client();

  /// Tests only: answers requests without the network.
  @visibleForTesting
  set httpClient(http.Client c) => _http = c;

  Future<bool>? _refreshing;

  /// Called when the refresh token is rejected: the app signs out.
  void Function()? onSessionExpired;

  static const _timeout = Duration(seconds: 25);

  Uri _uri(String path, [Map<String, dynamic>? query]) {
    final q = <String, String>{};
    query?.forEach((k, v) {
      if (v == null) return;
      if (v is String && v.isEmpty) return;
      q[k] = '$v';
    });
    return Uri.parse('$apiBaseUrl$path').replace(queryParameters: q.isEmpty ? null : q);
  }

  Future<ApiResponse> get(String path, {Map<String, dynamic>? query, bool auth = true}) =>
      _send('GET', path, query: query, auth: auth);
  Future<ApiResponse> post(String path, {Object? body, bool auth = true}) => _send('POST', path, body: body, auth: auth);

  /// The body is the file itself (the face-search selfie): not JSON, not multipart.
  Future<ApiResponse> postBytes(String path, List<int> bytes, String contentType) async =>
      _parse(await _raw('POST', path, bytes: bytes, contentType: contentType));
  Future<ApiResponse> patch(String path, {Object? body}) => _send('PATCH', path, body: body);
  Future<ApiResponse> put(String path, {Object? body}) => _send('PUT', path, body: body);
  Future<ApiResponse> delete(String path, {Object? body}) => _send('DELETE', path, body: body);

  /// A binary response (PDF / Excel). Errors are the usual JSON envelope.
  Future<Uint8List> getBytes(String path, {Map<String, dynamic>? query}) async =>
      (await getFile(path, query: query)).bytes;

  /// Binary download plus optional filename from `Content-Disposition`.
  Future<({Uint8List bytes, String? filename})> getFile(String path, {Map<String, dynamic>? query}) async {
    final res = await _raw('GET', path, query: query);
    if (res.statusCode < 200 || res.statusCode >= 300) _parse(res); // throws
    final cd = res.headers['content-disposition'];
    String? name;
    if (cd != null) {
      final m = RegExp(r'filename="?([^";]+)"?', caseSensitive: false).firstMatch(cd);
      name = m?.group(1)?.trim();
    }
    return (bytes: res.bodyBytes, filename: name);
  }

  Future<ApiResponse> _send(
    String method,
    String path, {
    Map<String, dynamic>? query,
    Object? body,
    bool auth = true,
    bool retried = false,
  }) async =>
      _parse(await _raw(method, path, query: query, body: body, auth: auth, retried: retried));

  Future<http.Response> _raw(
    String method,
    String path, {
    Map<String, dynamic>? query,
    Object? body,
    List<int>? bytes,
    String? contentType,
    bool auth = true,
    bool retried = false,
  }) async {
    final req = http.Request(method, _uri(path, query));
    req.headers['Accept'] = 'application/json';
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    } else if (bytes != null) {
      req.headers['Content-Type'] = contentType ?? 'application/octet-stream';
      req.bodyBytes = bytes;
    }
    final token = tokens.access;
    if (auth && token != null) req.headers['Authorization'] = 'Bearer $token';

    http.Response res;
    try {
      res = await http.Response.fromStream(await _http.send(req).timeout(bytes == null ? _timeout : const Duration(seconds: 90)));
    } on TimeoutException {
      throw const ApiException(status: 0, code: 'NETWORK_ERROR', message: 'The server is taking too long. Please try again.');
    } on SocketException {
      throw const ApiException(status: 0, code: 'NETWORK_ERROR', message: 'No internet connection.');
    } on http.ClientException {
      throw const ApiException(status: 0, code: 'NETWORK_ERROR', message: 'Could not reach Art Crew. Check your connection.');
    }

    if (res.statusCode == 401 && auth && !retried && tokens.hasSession && path != '/auth/refresh') {
      if (await _refresh()) {
        return _raw(method, path, query: query, body: body, bytes: bytes, contentType: contentType, auth: auth, retried: true);
      }
      // Only a rejected refresh token ends the session, not a dropped connection.
      if (tokens.hasSession) {
        throw const ApiException(status: 0, code: 'NETWORK_ERROR', message: 'Could not reach Art Crew. Please try again.');
      }
      onSessionExpired?.call();
    }
    return res;
  }

  /// Debug builds only: which call failed and which fields the server named.
  /// Leaves out messages and values, and all but the start of the path, which
  /// can hold share tokens.
  void _logError(http.Response res, Map<String, dynamic>? json) {
    if (!kDebugMode) return;
    final path = res.request?.url.pathSegments.skip(2).take(3).join('/') ?? '';
    final fields = [for (final e in (json?['errors'] as List? ?? const [])) if (e is Map) '${e['field']}'];
    debugPrint('[api] ${res.request?.method ?? ''} $path refused: ${res.statusCode} ${json?['code'] ?? ''}'
        '${fields.isEmpty ? '' : ' fields: ${fields.join(', ')}'}');
  }

  ApiResponse _parse(http.Response res) {
    Map<String, dynamic>? json;
    try {
      final decoded = res.body.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map<String, dynamic>) json = decoded;
    } catch (_) {}

    final ok = res.statusCode >= 200 && res.statusCode < 300 && (json?['success'] != false);
    if (ok) {
      return ApiResponse(json?['data'], json?['meta'] as Map<String, dynamic>?, json?['message'] as String? ?? '');
    }
    _logError(res, json);
    throw ApiException(
      status: res.statusCode,
      code: json?['code'] as String? ?? (res.statusCode == 404 ? 'NOT_FOUND' : 'SERVER_ERROR'),
      message: json?['message'] as String? ?? tr('Something went wrong ({0}). Please try again.', [res.statusCode]),
      errors: [
        for (final e in (json?['errors'] as List? ?? const []))
          if (e is Map) FieldError('${e['field'] ?? ''}', plainFieldMessage('${e['field'] ?? ''}', '${e['message'] ?? ''}')),
      ],
      retryAfter: (json?['retry_after'] as num?)?.toInt(),
      body: json ?? const {},
    );
  }

  /// Gets a fresh access token (the live socket closes with 4001 when it
  /// expires). False when offline or when the session has ended.
  Future<bool> refreshSession() async {
    if (!tokens.hasSession) return false;
    final ok = await _refresh();
    if (!ok && !tokens.hasSession) onSessionExpired?.call();
    return ok;
  }

  /// One refresh at a time; concurrent 401s wait for the same result.
  Future<bool> _refresh() {
    return _refreshing ??= () async {
      try {
        final r = await _send('POST', '/auth/refresh', body: {'refresh_token': tokens.refresh}, auth: false, retried: true);
        final t = r.map['tokens'];
        if (t is Map<String, dynamic>) {
          await tokens.save(t);
          return true;
        }
        return false;
      } on ApiException catch (e) {
        // Offline, busy or briefly down (502 while the server restarts): keep
        // the session and try again on the next call.
        if (e.isNetwork || e.status >= 500 || e.status == 408 || e.status == 429) return false;
        await tokens.clear();
        return false;
      } finally {
        _refreshing = null;
      }
    }();
  }

  /// A request to a full URL (signed media links), never with our auth header.
  Future<http.StreamedResponse> fetchUrl(String url) => _http.send(http.Request('GET', Uri.parse(url)));

  /// PUT raw bytes to a pre-signed upload URL (no auth header).
  Future<void> putBytes(String url, List<int> bytes, String contentType, {Map<String, String>? headers}) async {
    final uri = Uri.parse(url.startsWith('http') ? url : '${Uri.parse(apiBaseUrl).origin}$url');
    try {
      final res = await _http
          .put(uri, headers: {'Content-Type': contentType, ...?headers}, body: bytes)
          .timeout(const Duration(seconds: 90));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        // Show the server's reason (e.g. INVALID_IMAGE) when it gives one.
        String? code, message;
        try {
          final body = jsonDecode(res.body);
          if (body is Map) {
            code = body['code'] as String?;
            message = body['message'] as String?;
          }
        } catch (_) {}
        throw ApiException(
          status: res.statusCode,
          code: code ?? 'UPLOAD_FAILED',
          message: message ?? tr('Upload failed ({0}). Please try again.', [res.statusCode]),
        );
      }
    } on TimeoutException {
      throw const ApiException(status: 0, code: 'NETWORK_ERROR', message: 'Upload timed out. Please try again.');
    } on SocketException {
      throw const ApiException(status: 0, code: 'NETWORK_ERROR', message: 'No internet connection.');
    }
  }
}
