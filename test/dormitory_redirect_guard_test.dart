import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_hunan_agri/services/dormitory_redirect_guard.dart';

import 'support/session_http_adapter.dart';

void main() {
  const oauth =
      'https://auth.chaoxing.com/connect/oauth2/authorize?appid=38dd1e4799a442628765c36f825e9a31';
  for (final target in [
    'https://attacker.example/path?code=secret',
    'http://auth.chaoxing.com/path',
    'https://auth.chaoxing.com@attacker.example/path',
    'https://gy.hunau.edu.cn:444/path',
  ]) {
    test('拒绝宿舍认证跳转至 $target', () async {
      final adapter = SessionHttpAdapter((_) => sessionResponse('ok'));
      final dio = Dio()..httpClientAdapter = adapter;
      dio.interceptors.add(DormitoryRedirectGuard());
      await expectLater(
        dio.get(target, options: Options(headers: {'Referer': oauth})),
        throwsA(isA<DioException>()),
      );
      expect(adapter.requests, isEmpty);
    });
  }
  test('允许宿舍认证在预期 HTTPS 域名之间跳转', () async {
    final adapter = SessionHttpAdapter((_) => sessionResponse('ok'));
    final dio = Dio()..httpClientAdapter = adapter;
    dio.interceptors.add(DormitoryRedirectGuard());
    await dio.get(
      'https://gy.hunau.edu.cn/app',
      options: Options(headers: {'Referer': oauth}),
    );
    expect(adapter.requests.single.uri.host, 'gy.hunau.edu.cn');
  });
  test('拒绝从宿舍域名继续跳转到其他域名', () async {
    final adapter = SessionHttpAdapter((_) => sessionResponse('ok'));
    final dio = Dio()..httpClientAdapter = adapter;
    dio.interceptors.add(DormitoryRedirectGuard());
    await expectLater(
      dio.get(
        'https://attacker.example/',
        options: Options(
          headers: {'referer': 'https://gy.hunau.edu.cn/app?code=secret'},
        ),
      ),
      throwsA(isA<DioException>()),
    );
    expect(adapter.requests, isEmpty);
  });
}
