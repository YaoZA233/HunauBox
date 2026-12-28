import 'package:chilleast_core/chilleast_core.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:smart_hunan_agri/services/chaoxing_avatar_service.dart';

void main() {
  test('does not confuse the campus SSO cookie with a Chaoxing UID', () {
    final jar = CampusCookieJar()
      ..absorbFromResponse(Uri.parse('https://sso.hunau.edu.cn/login'), [
        'TGC=ticket; Path=/; Secure',
      ]);

    expect(ChaoxingAvatarService.resolveUid(jar), isNull);
  });

  test('reads host-only UID through its request URI', () {
    final jar = CampusCookieJar()
      ..absorbFromResponse(Uri.parse('https://passport2.chaoxing.com/login'), [
        'UID=uid-host; Path=/; Secure',
      ]);

    expect(ChaoxingAvatarService.resolveUid(jar), 'uid-host');
  });

  test('reads domain UID variants and rejects unrelated host cookies', () {
    final jar = CampusCookieJar()
      ..absorbFromResponse(
        Uri.parse('https://passport2-api.chaoxing.com/api/login'),
        ['UID=uid-domain; Domain=.chaoxing.com; Path=/; Secure'],
      )
      ..absorbFromResponse(Uri.parse('https://notchaoxing.com/login'), [
        '_uid=attacker; Path=/; Secure',
      ]);

    expect(ChaoxingAvatarService.resolveUid(jar), 'uid-domain');
  });

  test(
    'does not fetch an avatar without an authenticated Chaoxing UID',
    () async {
      final path = await ChaoxingAvatarService(
        cookieJar: CampusCookieJar(),
      ).loadOrFetch();

      expect(path, isNull);
    },
  );
  test('requests the standard Chaoxing avatar variant over HTTPS', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final jar = CampusCookieJar()
      ..absorbFromResponse(Uri.parse('https://passport2.chaoxing.com/login'), [
        'UID=test-user; Path=/; Secure',
      ]);
    Uri? requestedUri;
    final dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requestedUri = options.uri;
            handler.resolve(
              Response<List<int>>(
                requestOptions: options,
                statusCode: 404,
                data: const [],
              ),
            );
          },
        ),
      );

    final path = await ChaoxingAvatarService(
      dio: dio,
      cookieJar: jar,
    ).loadOrFetch();

    expect(path, isNull);
    expect(requestedUri?.scheme, 'https');
    expect(requestedUri?.host, 'photo.chaoxing.com');
    expect(requestedUri?.path, '/p/test-user_100');
  });
}
