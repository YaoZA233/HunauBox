import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_hunan_agri/services/local_http_api.dart';

void main() {
  test(
    'loopback API requires a secret and blocks browser origins and invalid hosts',
    () async {
      var calls = 0;
      final api = await LocalCampusHttpApi.start(
        handlers: {
          '/v1/scores': () async {
            calls++;
            return {
              'scores': [90],
            };
          },
          '/v1/fail': () async => throw StateError('private details'),
        },
      );
      final client = HttpClient()..findProxy = (_) => 'DIRECT';
      Future<(int, String)> request(
        String path, {
        String? token,
        String? origin,
        String? host,
        String method = 'GET',
      }) async {
        final req = await client.openUrl(
          method,
          Uri.parse('http://127.0.0.1:${api.port}$path'),
        );
        if (token != null) {
          req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        }
        if (origin != null) req.headers.set('Origin', origin);
        if (host != null) req.headers.set('Host', host);
        final res = await req.close();
        return (res.statusCode, await utf8.decoder.bind(res).join());
      }

      try {
        expect((await request('/v1/scores')).$1, 401);
        expect((await request('/v1/scores', token: 'wrong')).$1, 401);
        expect(
          (await request(
            '/v1/scores',
            token: api.accessToken,
            origin: 'https://example.com',
          )).$1,
          403,
        );
        expect(
          (await request(
            '/v1/scores',
            token: api.accessToken,
            host: 'example.com',
          )).$1,
          403,
        );
        expect(
          (await request(
            '/v1/scores',
            token: api.accessToken,
            method: 'POST',
          )).$1,
          405,
        );
        expect(
          (await request('/v1/scores?token=abc', token: api.accessToken)).$1,
          404,
        );
        expect(calls, 0);
        final result = await request('/v1/scores', token: api.accessToken);
        expect(result.$1, 200);
        expect(jsonDecode(result.$2)['data']['scores'], [90]);
        expect(calls, 1);
        final failed = await request('/v1/fail', token: api.accessToken);
        expect(failed.$1, 500);
        expect(failed.$2, isNot(contains('private details')));
      } finally {
        client.close(force: true);
        await api.close();
      }
    },
  );
}
