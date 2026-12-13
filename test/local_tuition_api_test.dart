import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_hunan_agri/services/local_http_api.dart';
import 'package:smart_hunan_agri/services/local_tuition_api.dart';

void main() {
  test('学费查询隔离验证码与账号选择，验证输入并隐藏上游令牌', () async {
    final events = <String>[];
    final routes = LocalTuitionApi(
      fetchCaptcha: () async => {
        'data': {'id': 'captcha-id'},
      },
      fetchCaptchaImage: (id) async {
        events.add('captcha:$id');
        return Uint8List.fromList([1, 2]);
      },
      queryStudent:
          ({
            required idCard,
            required name,
            required captchaId,
            required captchaCode,
            captchaVerification,
          }) async {
            events.add('login:$captchaId:$captchaCode');
            return {
              'userToken': 'upstream-secret',
              'studentLoginRespList': [
                {'xm': '学生A', 'xh': '01', 'xhid': 'internal-1'},
                {'xm': '学生B', 'xh': '02', 'xhid': 'internal-2'},
              ],
            };
          },
      selectStudent: (student) async {
        events.add('select:${student['xhid']}');
        return {'userToken': 'secret'};
      },
      getAcademicYears: () async => [2026, 2025],
      getMyNotices: ({status = 'unpaid', year}) async {
        events.add('notices:$status:$year');
        return [
          {'amount': '10'},
        ];
      },
    );
    final api = await LocalCampusHttpApi.start(
      handlers: routes.handlers,
      queryHandlers: routes.queryHandlers,
      jsonHandlers: routes.jsonHandlers,
    );
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    Future<(int, Map)> request(
      String path, {
      String method = 'GET',
      String? body,
    }) async {
      final req = await client.openUrl(
        method,
        Uri.parse('http://127.0.0.1:${api.port}$path'),
      );
      req.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${api.accessToken}',
      );
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(body);
      }
      final res = await req.close();
      return (
        res.statusCode,
        jsonDecode(await utf8.decoder.bind(res).join()) as Map,
      );
    }

    const login = '{"id_card":"test-id","name":"student","captcha":"1234"}';
    try {
      expect((await request('/v1/tuition-years')).$1, 400);
      expect(
        (await request('/v1/tuition-login', method: 'POST', body: login)).$1,
        400,
      );
      expect(
        (await request('/v1/tuition-captcha')).$2['data']['imageBase64'],
        base64Encode([1, 2]),
      );
      final result = await request(
        '/v1/tuition-login',
        method: 'POST',
        body: login,
      );
      expect(result.$1, 200);
      expect(result.$2['data']['selectionRequired'], true);
      expect(jsonEncode(result.$2), isNot(contains('secret')));
      expect(jsonEncode(result.$2), isNot(contains('internal-2')));
      expect((await request('/v1/tuition-years')).$1, 400);
      expect(
        (await request(
          '/v1/tuition-select',
          method: 'POST',
          body: '{"index":"2"}',
        )).$1,
        400,
      );
      expect(
        (await request(
          '/v1/tuition-select',
          method: 'POST',
          body: '{"index":"1"}',
        )).$1,
        200,
      );
      expect((await request('/v1/tuition-years')).$2['data'], [2026, 2025]);
      expect(
        (await request(
          '/v1/tuition-notices?status=paid&year=2026',
        )).$2['data'][0]['amount'],
        '10',
      );
      expect((await request('/v1/tuition-notices?status=wrong')).$1, 400);
      expect(
        (await request('/v1/tuition-notices?status=paid&year=21000')).$1,
        400,
      );
      expect(events, [
        'captcha:captcha-id',
        'login:captcha-id:1234',
        'select:internal-2',
        'notices:paid:2026',
      ]);
    } finally {
      client.close(force: true);
      await api.close();
    }
  });
}
