import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';

import 'session_cookie_manager.dart';

class TuitionPaymentService {
  TuitionPaymentService({Dio? dio}) : _dio = dio ?? Dio() {
    SessionCookieManager.install(_dio, _cookies);
    _dio.options.connectTimeout = const Duration(seconds: 15);
    _dio.options.receiveTimeout = const Duration(seconds: 20);
    _dio.options.sendTimeout = const Duration(seconds: 15);
  }
  static const agency = '430000000-100006001';
  static const _base = 'https://cwcx.hunau.edu.cn/SFPT_CLIENT_API';
  final Dio _dio;
  final CookieJar _cookies = CookieJar();
  final String _guestKey = _uuid();
  final String _deviceId = _uuid();
  String? _token;
  int? _academicYear;

  Future<Map<String, dynamic>> createSession() async {
    final data = await _request(
      'POST',
      '/api/query/anonToken',
      body: const {},
      includeAcademicYear: false,
    );
    _token = data['userToken']?.toString();
    if (_token?.isNotEmpty != true) throw Exception('学费查询会话初始化失败');
    try {
      final year = await _request(
        'GET',
        '/api/dm/anno/kjnd/current',
        includeAcademicYear: false,
      );
      final value = year['data'];
      final parsed = value is num ? value.toInt() : int.tryParse('$value');
      if (parsed != null) _academicYear = parsed;
    } catch (_) {
      // The current year fallback is accepted by the same API and keeps the
      // login form usable if the optional dictionary endpoint is unavailable.
    }
    return data;
  }

  Future<Map<String, dynamic>> fetchCaptcha() async {
    await _ensureSession();
    try {
      return await _request(
        'GET',
        '/api/common/captcha/create',
        query: const {'type': 'h5_login', 'firstRequired': 'true'},
        includeAcademicYear: false,
      );
    } catch (error) {
      if (!error.toString().contains('2004113')) rethrow;
      // A captcha can invalidate the anonymous session on the server. Retry
      // once with a fresh token so the next image and doQuery share a session.
      _token = null;
      await createSession();
      return _request(
        'GET',
        '/api/common/captcha/create',
        query: const {'type': 'h5_login', 'firstRequired': 'true'},
        includeAcademicYear: false,
      );
    }
  }

  Future<Uint8List> fetchCaptchaImage(String id) async {
    final r = await _dio.get<List<int>>(
      '$_base/api/common/captcha/$id.gif',
      options: Options(
        responseType: ResponseType.bytes,
        headers: _headers(includeAcademicYear: false),
      ),
    );
    if (r.statusCode != 200 || r.data == null) throw Exception('验证码图片加载失败');
    return Uint8List.fromList(r.data!);
  }

  Future<Map<String, dynamic>> queryStudent({
    required String idCard,
    required String name,
    required String captchaId,
    required String captchaCode,
    String? captchaVerification,
  }) async {
    await _ensureSession();
    final body = <String, dynamic>{
      'agencyNm': agency,
      'openid': null,
      'username': idCard.trim(),
      'xm': name.trim(),
      'captchaId': captchaId,
      'captchaCode': captchaCode.trim(),
    };
    final verification = captchaVerification?.trim();
    if (verification != null && verification.isNotEmpty) {
      body['captchaVerification'] = verification;
    }
    final data = await _request(
      'POST',
      '/api/query/doQuery',
      allowApiFailure: true,
      body: body,
    );
    final token = data['userToken']?.toString().trim();
    final candidates = data['studentLoginRespList'];
    final needsAccountSelection = candidates is List && candidates.length > 1;
    // The H5 client completes duplicate identities through selectUser.
    if (data['success'] == false ||
        ((token == null || token.isEmpty) && !needsAccountSelection)) {
      throw Exception(_message(data, '缴费平台暂时无法完成查询'));
    }
    if (candidates is! List || candidates.length <= 1) {
      if (token?.isNotEmpty == true) _token = token;
    }
    return data;
  }

  Future<Map<String, dynamic>> selectStudent(
    Map<String, dynamic> student,
  ) async {
    await _ensureSession();
    final data = await _request(
      'POST',
      '/api/query/selectUser',
      body: {
        'agencyNm': agency,
        'username': student['xh'],
        'xm': student['xm'],
        'xhid': student['xhid'],
      },
    );
    final token = data['userToken']?.toString().trim();
    if (data['success'] == false || token == null || token.isEmpty) {
      throw Exception(_message(data, '选择学生账号失败，请重新查询'));
    }
    _token = token;
    return data;
  }

  Future<List<Map<String, dynamic>>> getFeeTypes() async =>
      _list((await _request('GET', '/api/dm/anno/sflx'))['data']);

  Future<List<int>> getAcademicYears() async {
    try {
      final response = await _request(
        'GET',
        '/api/dm/kjnd/list',
        includeAcademicYear: false,
      );
      final data = response['data'];
      final years = <int>{};
      if (data is List) {
        for (final item in data) {
          final value = item is Map
              ? (item['kjnd'] ?? item['value'] ?? item['year'])
              : item;
          final year = value is num ? value.toInt() : int.tryParse('$value');
          if (year != null) years.add(year);
        }
      }
      if (_academicYear != null) years.add(_academicYear!);
      final result = years.toList()..sort((a, b) => b.compareTo(a));
      return result.isNotEmpty
          ? result
          : [_academicYear ?? DateTime.now().year];
    } catch (_) {
      return [_academicYear ?? DateTime.now().year];
    }
  }

  Future<List<Map<String, dynamic>>> getBatches({
    List<String>? typeCodes,
  }) async => _list(
    (await _request(
      'POST',
      '/api/wjpc/list',
      body: {'sfxmlxdm': typeCodes?.join(',')},
    ))['data'],
  );
  Future<List<Map<String, dynamic>>> getMyNotices({
    String status = 'unpaid',
    int? year,
  }) async {
    final statusCode = switch (status) {
      'unpaid' || '2' => '2',
      'paid' || '1' => '1',
      'cancelled' || '3' => '3',
      _ => throw ArgumentError.value(status, 'status'),
    };
    final response = await _request(
      'POST',
      '/api/wjpc/myNoticeList',
      body: {'payStatus': statusCode, 'openid': null, 'kjnd': year},
      academicYear: year,
    );
    final data = response['data'];
    if (data is List) return _list(data);
    if (data is Map) {
      final records = _list(data['list']);
      if (statusCode == '1') {
        for (final item in _list(data['oldList'])) {
          records.add({
            ...item,
            'payStatus': 1,
            'paidAmt': item['djzje'] ?? item['paidAmt'],
            'dueAmt': item['djzje'] ?? item['dueAmt'],
            'nonTaxPayCode': item['sfdbh'] ?? item['nonTaxPayCode'],
            'sqsj': item['sfDate'] ?? item['sqsj'],
            'type': item['type'],
          });
        }
      }
      return records;
    }
    throw Exception(_message(response, '缴费记录加载失败，请稍后重试'));
  }

  Future<List<Map<String, dynamic>>> getAllPaidNotices() async {
    final years = await getAcademicYears();
    final pages = await Future.wait(
      years.map((year) => getMyNotices(status: 'paid', year: year)),
    );
    final seen = <String>{};
    final records = <Map<String, dynamic>>[];
    for (final page in pages) {
      for (final item in page) {
        final identityParts = [
          item['nonTaxPayCode'],
          item['sfdbh'],
          item['sqsj'],
          item['paidAmt'],
          item['djzje'],
        ].map((value) => value?.toString() ?? '').toList();
        final identity = identityParts.any((part) => part.isNotEmpty)
            ? identityParts.join('|')
            : jsonEncode(item);
        if (seen.add(identity)) records.add(item);
      }
    }
    return records;
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? query,
    Object? body,
    bool allowApiFailure = false,
    bool includeAcademicYear = true,
    int? academicYear,
  }) async {
    final r = await _dio.request<dynamic>(
      '$_base$path',
      queryParameters: query,
      data: body,
      options: Options(
        method: method,
        headers: _headers(
          includeAcademicYear: includeAcademicYear,
          academicYear: academicYear,
        ),
        contentType: Headers.jsonContentType,
        validateStatus: (s) => s != null && s < 500,
      ),
    );
    if (r.statusCode == null || r.statusCode! >= 400) {
      throw Exception('学校缴费服务请求失败（HTTP ${r.statusCode}）');
    }
    if (r.data is! Map) throw Exception('学校缴费服务返回格式异常');
    final data = Map<String, dynamic>.from(r.data as Map);
    if (!allowApiFailure && data['success'] == false) {
      throw Exception(_message(data, '学校缴费服务拒绝了请求'));
    }
    return data;
  }

  Map<String, String> _headers({
    bool includeAcademicYear = true,
    int? academicYear,
  }) =>
      {
        'agencyNm': agency,
        'version': '1.0.0',
        'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
        'nonce': _randomText(16),
        'X-Guest-Key': _guestKey,
        'X-Device-Id': _deviceId,
        'userToken': _token ?? '',
        'Content-Type': 'application/json;charset=UTF-8',
        'Accept': 'application/json, text/javascript, */*; q=0.01',
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/140.0.0.0 Safari/537.36',
        'X-Requested-With': 'XMLHttpRequest',
        'Origin': 'https://cwcx.hunau.edu.cn',
        'Referer': 'https://cwcx.hunau.edu.cn/SFPT_H5/',
      }..addAll(
        includeAcademicYear
            ? {
                'kjnd': (academicYear ?? _academicYear ?? DateTime.now().year)
                    .toString(),
              }
            : const <String, String>{},
      );
  Future<void> _ensureSession() async {
    if (_token == null) await createSession();
  }

  static List<Map<String, dynamic>> _list(dynamic d) => d is List
      ? d.whereType<Map>().map(Map<String, dynamic>.from).toList()
      : const [];
  static String _message(Map<String, dynamic> d, String fallback) {
    final raw = (d['detailMsg'] ?? d['msg'] ?? d['message'])?.toString().trim();
    if (raw == null || raw.isEmpty) return fallback;
    final code = int.tryParse('${d['code']}');
    if (code == 2004108) {
      return '账号与姓名不匹配，请核对身份证号和姓名';
    }
    if (code == 2004113 || code == 2004111 || code == 2004116) {
      return '查询会话已失效，请刷新验证码后重试';
    }
    final text = raw.toLowerCase();
    if (text.contains('验证码') || text.contains('captcha')) {
      return '图片验证码错误（${d['code'] ?? '未知'}），请刷新后重试';
    }
    if (text.contains('token') ||
        text.contains('会话') ||
        text.contains('登录失效')) {
      return '查询会话已失效，请刷新验证码后重试';
    }
    return '缴费平台返回错误（${d['code'] ?? '未知'}）：$raw';
  }

  static String _uuid() {
    final b = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    b[6] = (b[6] & 15) | 64;
    b[8] = (b[8] & 63) | 128;
    final h = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  static String _randomText(int n) {
    const c = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    final r = Random.secure();
    return List.generate(n, (_) => c[r.nextInt(c.length)]).join();
  }
}
