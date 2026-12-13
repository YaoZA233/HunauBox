import 'dart:convert';
import 'dart:typed_data';

import 'local_http_api.dart';

/// A temporary, isolated tuition query session owned by one local server.
class LocalTuitionApi {
  LocalTuitionApi({
    required this.fetchCaptcha,
    required this.fetchCaptchaImage,
    required this.queryStudent,
    required this.selectStudent,
    required this.getAcademicYears,
    required this.getMyNotices,
  });
  final Future<Map<String, dynamic>> Function() fetchCaptcha;
  final Future<Uint8List> Function(String) fetchCaptchaImage;
  final Future<Map<String, dynamic>> Function({
    required String idCard,
    required String name,
    required String captchaId,
    required String captchaCode,
    String? captchaVerification,
  })
  queryStudent;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>)
  selectStudent;
  final Future<List<int>> Function() getAcademicYears;
  final Future<List<Map<String, dynamic>>> Function({String status, int? year})
  getMyNotices;
  bool _busy = false;
  String? _captchaId;
  bool _authenticated = false;
  List<Map<String, dynamic>> _accounts = [];

  Future<T> _exclusive<T>(Future<T> Function() action) async {
    if (_busy) throw const LocalCampusConflict();
    _busy = true;
    try {
      return await action();
    } finally {
      _busy = false;
    }
  }

  void _requireAuthenticated() {
    if (!_authenticated) throw const LocalCampusBadRequest();
  }

  Map<String, Future<Object?> Function()> get handlers => {
    '/v1/tuition-captcha': () => _exclusive(() async {
      _captchaId = null;
      _authenticated = false;
      _accounts = [];
      final response = await fetchCaptcha();
      final raw = response['data'];
      final id =
          (raw is Map ? raw['id'] : null)?.toString() ??
          response['id']?.toString();
      if (id == null || !RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(id)) {
        throw StateError('Invalid captcha identifier');
      }
      final image = await fetchCaptchaImage(id);
      _captchaId = id;
      return {'imageBase64': base64Encode(image)};
    }),
    '/v1/tuition-years': () => _exclusive(() async {
      _requireAuthenticated();
      return getAcademicYears();
    }),
  };

  Map<String, LocalCampusJsonRoute> get jsonHandlers => {
    '/v1/tuition-login': LocalCampusJsonRoute(
      requiredFields: {'id_card', 'name', 'captcha'},
      optionalFields: {'captcha_verification'},
      handle: (body) => _exclusive(() async {
        final id = _captchaId;
        if (id == null) throw const LocalCampusBadRequest();
        _captchaId = null;
        _authenticated = false;
        _accounts = [];
        final result = await queryStudent(
          idCard: body['id_card']!,
          name: body['name']!,
          captchaId: id,
          captchaCode: body['captcha']!,
          captchaVerification: body['captcha_verification'],
        );
        final list = result['studentLoginRespList'];
        if (list is List && list.length > 1) {
          _accounts = list
              .whereType<Map>()
              .map((row) => Map<String, dynamic>.from(row))
              .toList();
          if (_accounts.length != list.length) {
            _accounts = [];
            throw StateError('Invalid account list');
          }
          return {
            'selectionRequired': true,
            'accounts': [
              for (var i = 0; i < _accounts.length; i++)
                {
                  'index': i,
                  'name': _accounts[i]['xm']?.toString() ?? '',
                  'studentId': _accounts[i]['xh']?.toString() ?? '',
                  'major': _accounts[i]['zymc']?.toString() ?? '',
                  'className': _accounts[i]['bjmc']?.toString() ?? '',
                  'enrollmentYear': _accounts[i]['rxnd']?.toString() ?? '',
                },
            ],
          };
        }
        _authenticated = true;
        return {'selectionRequired': false};
      }),
    ),
    '/v1/tuition-select': LocalCampusJsonRoute(
      requiredFields: {'index'},
      handle: (body) => _exclusive(() async {
        final index = int.tryParse(body['index']!);
        if (index == null || index < 0 || index >= _accounts.length) {
          throw const LocalCampusBadRequest();
        }
        await selectStudent(_accounts[index]);
        _accounts = [];
        _authenticated = true;
        return {'selected': true};
      }),
    ),
  };

  Map<String, LocalCampusQueryRoute> get queryHandlers => {
    '/v1/tuition-notices': LocalCampusQueryRoute(
      requiredParameters: {'status'},
      optionalParameters: {'year'},
      handle: (q) => _exclusive(() async {
        _requireAuthenticated();
        final status = q['status']!;
        if (!{'unpaid', 'paid', 'cancelled'}.contains(status)) {
          throw const LocalCampusBadRequest();
        }
        final year = q['year'] == null ? null : int.tryParse(q['year']!);
        if (q['year'] != null && (year == null || year < 1900 || year > 2200)) {
          throw const LocalCampusBadRequest();
        }
        return getMyNotices(status: status, year: year);
      }),
    ),
  };
}
