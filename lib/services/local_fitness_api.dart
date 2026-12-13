import 'dart:convert';
import 'dart:typed_data';

import 'local_http_api.dart';
import 'physical_fitness_service.dart';

/// A single physical-fitness login session belongs to one loopback server.
class LocalFitnessApi {
  LocalFitnessApi({
    required this.fetchCaptcha,
    required this.login,
    required this.loadYear,
  });

  final Future<Uint8List> Function() fetchCaptcha;
  final Future<PhysicalFitnessResult> Function({
    required String studentId,
    required String password,
    required String captcha,
  })
  login;
  final Future<PhysicalFitnessResult> Function(String) loadYear;
  bool _busy = false;
  bool _captchaReady = false;
  bool _loggedIn = false;

  Future<T> _exclusive<T>(Future<T> Function() action) async {
    if (_busy) throw const LocalCampusConflict();
    _busy = true;
    try {
      return await action();
    } finally {
      _busy = false;
    }
  }

  Map<String, Future<Object?> Function()> get handlers => {
    '/v1/fitness-captcha': () => _exclusive(() async {
      _captchaReady = false;
      _loggedIn = false;
      final image = await fetchCaptcha();
      _captchaReady = true;
      return {'imageBase64': base64Encode(image)};
    }),
  };

  Map<String, LocalCampusJsonRoute> get jsonHandlers => {
    '/v1/fitness-login': LocalCampusJsonRoute(
      requiredFields: {'student_id', 'password', 'captcha'},
      handle: (body) => _exclusive(() async {
        if (!_captchaReady) throw const LocalCampusBadRequest();
        _captchaReady = false;
        _loggedIn = false;
        final result = await login(
          studentId: body['student_id']!,
          password: body['password']!,
          captcha: body['captcha']!,
        );
        _loggedIn = true;
        return result.toJson();
      }),
    ),
  };

  Map<String, LocalCampusQueryRoute> get queryHandlers => {
    '/v1/fitness-year': LocalCampusQueryRoute(
      requiredParameters: {'year'},
      handle: (q) => _exclusive(() async {
        if (!_loggedIn) throw const LocalCampusBadRequest();
        return (await loadYear(q['year']!)).toJson();
      }),
    ),
  };
}
