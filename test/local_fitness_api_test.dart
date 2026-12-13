import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_hunan_agri/services/local_http_api.dart';
import 'package:smart_hunan_agri/services/physical_fitness_service.dart';
import 'package:smart_hunan_agri/services/local_fitness_api.dart';

void main() {
  test('体测接口按验证码、登录和年份顺序工作，校验 JSON 与授权', () async {
    var loginCalls = 0;
    var closed = false;
    final apiRoutes = LocalFitnessApi(
      fetchCaptcha: () async => Uint8List.fromList([1, 2, 3]),
      login: ({required studentId, required password, required captcha}) async {
        loginCalls++;
        expect(studentId, 'student');
        expect(password, 'password');
        expect(captcha, '1234');
        return const PhysicalFitnessResult(
          title: '体测',
          message: '',
          years: [],
          yearOptions: [],
        );
      },
      loadYear: (year) async => PhysicalFitnessResult(
        title: year,
        message: '',
        years: const [],
        yearOptions: const [],
      ),
    );
    final api = await LocalCampusHttpApi.start(
      handlers: apiRoutes.handlers,
      queryHandlers: apiRoutes.queryHandlers,
      jsonHandlers: apiRoutes.jsonHandlers,
      onClose: () async {
        closed = true;
      },
    );
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    Future<(int, dynamic)> request(
      String path, {
      String method = 'GET',
      String? body,
      bool auth = true,
      String? origin,
      String contentType = 'application/json',
    }) async {
      final req = await client.openUrl(
        method,
        Uri.parse('http://127.0.0.1:${api.port}$path'),
      );
      if (auth) {
        req.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${api.accessToken}',
        );
      }
      if (origin != null) req.headers.set('Origin', origin);
      if (body != null) {
        req.headers.set(HttpHeaders.contentTypeHeader, contentType);
        req.write(body);
      }
      final res = await req.close();
      return (res.statusCode, jsonDecode(await utf8.decoder.bind(res).join()));
    }

    const body =
        '{"student_id":"student","password":"password","captcha":"1234"}';
    try {
      expect(
        (await request(
          '/v1/fitness-login',
          method: 'POST',
          body: body,
          auth: false,
        )).$1,
        401,
      );
      expect(
        (await request(
          '/v1/fitness-login',
          method: 'POST',
          body: body,
          origin: 'https://example.com',
        )).$1,
        403,
      );
      expect(
        (await request('/v1/fitness-login', method: 'POST', body: body)).$1,
        400,
      );
      expect((await request('/v1/fitness-year?year=2026')).$1, 400);
      final captcha = await request('/v1/fitness-captcha');
      expect(captcha.$2['data']['imageBase64'], base64Encode([1, 2, 3]));
      expect(
        (await request('/v1/fitness-login', method: 'POST', body: '{}')).$1,
        400,
      );
      expect(
        (await request(
          '/v1/fitness-login',
          method: 'POST',
          body: body,
          contentType: 'text/plain',
        )).$1,
        400,
      );
      expect(
        (await request(
          '/v1/fitness-login',
          method: 'POST',
          body: 'x' * 4097,
        )).$1,
        400,
      );
      final login = await request(
        '/v1/fitness-login',
        method: 'POST',
        body: body,
      );
      expect(login.$1, 200);
      expect(login.$2['data']['title'], '体测');
      expect(loginCalls, 1);
      expect(
        (await request('/v1/fitness-year?year=2026')).$2['data']['title'],
        '2026',
      );
      expect(
        (await request('/v1/fitness-login', method: 'POST', body: body)).$1,
        400,
      );
    } finally {
      client.close(force: true);
      await api.close();
    }
    expect(closed, isTrue);
  });

  test('验证码正在获取时拒绝并发请求', () async {
    final started = Completer<void>();
    final finish = Completer<Uint8List>();
    final routes = LocalFitnessApi(
      fetchCaptcha: () {
        started.complete();
        return finish.future;
      },
      login:
          ({required studentId, required password, required captcha}) async =>
              throw StateError('unexpected'),
      loadYear: (_) async => throw StateError('unexpected'),
    );
    final first = routes.handlers['/v1/fitness-captcha']!();
    await started.future;
    await expectLater(
      routes.handlers['/v1/fitness-captcha']!(),
      throwsA(isA<LocalCampusConflict>()),
    );
    finish.complete(Uint8List.fromList([1]));
    await first;
  });
}
