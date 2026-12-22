import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tangoproductions/data/api/api_client.dart';

ApiClient get api => ApiClient.instance;

/// Renewing the login while the server is down must not log people out.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  var expired = 0;

  void answerRefreshWith(int status, [Map<String, dynamic> body = const {}]) {
    expired = 0;
    api.onSessionExpired = () => expired++;
    api.tokens
      ..access = 'old'
      ..refresh = 'r1';
    api.httpClient = MockClient((req) async {
      if (req.url.path.endsWith('/auth/refresh')) return http.Response(jsonEncode(body), status);
      final ok = req.headers['Authorization'] == 'Bearer new';
      return http.Response(jsonEncode({'success': ok, 'data': {}}), ok ? 200 : 401);
    });
  }

  tearDown(() {
    api.onSessionExpired = null;
    api.tokens
      ..access = null
      ..refresh = null;
  });

  for (final status in [500, 502, 503, 429]) {
    test('a $status while renewing keeps the login, and the next try works', () async {
      answerRefreshWith(status);
      await expectLater(api.get('/me'), throwsA(isA<ApiException>().having((e) => e.isNetwork, 'isNetwork', true)));
      expect(api.tokens.refresh, 'r1');
      expect(await api.refreshSession(), isFalse);
      expect(expired, 0);

      answerRefreshWith(200, {'success': true, 'data': {'tokens': {'access_token': 'new', 'refresh_token': 'r2'}}});
      await api.get('/me');
      expect(expired, 0);
    });
  }

  test('a rejected refresh token still ends the session', () async {
    answerRefreshWith(401, {'success': false, 'code': 'INVALID_TOKEN'});
    await expectLater(api.get('/me'), throwsA(isA<ApiException>()));
    expect(api.tokens.hasSession, isFalse);
    expect(expired, 1);
  });
}
