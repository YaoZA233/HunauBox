import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_hunan_agri/services/local_http_api.dart';
import 'package:smart_hunan_agri/services/local_campus_web_assets.dart';

void main() {
  test('同源网页资源公开，校园接口仍要求令牌并拒绝跨站', () async {
    final api = await LocalCampusHttpApi.start(
      handlers: {
        '/v1/example': () async => {'value': 42},
      },
      jsonHandlers: {
        '/v1/login': LocalCampusJsonRoute(
          requiredFields: {'code'},
          handle: (body) async => {'received': body['code']},
        ),
      },
      webAssets: localCampusWebAssets(),
    );
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    final origin = 'http://127.0.0.1:${api.port}';
    Future<(int, String, HttpHeaders)> request(
      String path, {
      String method = 'GET',
      String? token,
      String? requestOrigin,
      String? host,
      String? body,
    }) async {
      final req = await client.openUrl(method, Uri.parse('$origin$path'));
      if (token != null) req.headers.set('Authorization', 'Bearer $token');
      if (requestOrigin != null) req.headers.set('Origin', requestOrigin);
      if (host != null) req.headers.set('Host', host);
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(body);
      }
      final response = await req.close();
      return (
        response.statusCode,
        await utf8.decoder.bind(response).join(),
        response.headers,
      );
    }

    try {
      final page = await request('/');
      expect(page.$1, 200);
      expect(page.$3.contentType?.mimeType, 'text/html');
      expect(
        page.$3.value('content-security-policy'),
        contains("frame-ancestors 'none'"),
      );
      expect(page.$3.value('cache-control'), 'no-store');
      expect(page.$2, isNot(contains(api.accessToken)));
      expect((await request('/app.js')).$1, 200);
      expect(
        (await request('/', requestOrigin: 'https://example.com')).$1,
        403,
      );
      expect((await request('/v1/example', requestOrigin: origin)).$1, 401);
      expect(
        (await request(
          '/v1/login',
          method: 'POST',
          requestOrigin: origin,
          body: '{"code":"123"}',
        )).$1,
        401,
      );
      final get = await request(
        '/v1/example',
        requestOrigin: origin,
        token: api.accessToken,
      );
      expect(get.$1, 200);
      expect(jsonDecode(get.$2)['data']['value'], 42);
      expect(get.$3.value('access-control-allow-origin'), isNull);
      final post = await request(
        '/v1/login',
        method: 'POST',
        requestOrigin: origin,
        token: api.accessToken,
        body: '{"code":"123"}',
      );
      expect(post.$1, 200);
      expect(jsonDecode(post.$2)['data']['received'], '123');
      expect(
        (await request(
          '/v1/example',
          requestOrigin: 'https://example.com',
          token: api.accessToken,
        )).$1,
        403,
      );
      expect(
        (await request(
          '/v1/example',
          host: 'example.com',
          token: api.accessToken,
        )).$1,
        403,
      );
    } finally {
      client.close(force: true);
      await api.close();
    }
  });

  test('业务路径和非法路径不能注册为公开资源', () async {
    for (final path in ['/v1', '/v1/example', '/../secret']) {
      expect(
        () => LocalCampusHttpApi.start(
          handlers: {},
          webAssets: {
            path: LocalCampusWebAsset(contentType: ContentType.text, bytes: []),
          },
        ),
        throwsArgumentError,
      );
    }
  });
}
