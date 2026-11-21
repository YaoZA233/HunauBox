import 'dart:convert';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:fast_gbk/fast_gbk.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:pointycastle/export.dart';

class PhysicalFitnessMetric {
  const PhysicalFitnessMetric({
    required this.name,
    required this.value,
    required this.unit,
    required this.score,
    required this.level,
  });

  final String name;
  final String value;
  final String unit;
  final String score;
  final String level;
}

class PhysicalFitnessYearOption {
  const PhysicalFitnessYearOption({required this.value, required this.label});

  final String value;
  final String label;
}

class PhysicalFitnessYearResult {
  const PhysicalFitnessYearResult({
    required this.yearLabel,
    required this.standardScore,
    required this.bonusScore,
    required this.totalScore,
    required this.level,
    required this.metrics,
  });

  final String yearLabel;
  final String standardScore;
  final String bonusScore;
  final String totalScore;
  final String level;
  final List<PhysicalFitnessMetric> metrics;
}

class PhysicalFitnessResult {
  const PhysicalFitnessResult({
    required this.title,
    required this.message,
    required this.years,
    required this.yearOptions,
  });

  final String title;
  final String message;
  final List<PhysicalFitnessYearResult> years;
  final List<PhysicalFitnessYearOption> yearOptions;
}

class _PhysicalFitnessTable {
  const _PhysicalFitnessTable({required this.headers, required this.rows});

  final List<String> headers;
  final List<List<String>> rows;
}

class PhysicalFitnessService {
  PhysicalFitnessService({Dio? dio}) : _dio = dio ?? Dio() {
    _dio.interceptors.add(CookieManager(_cookies));
    _dio.options.connectTimeout = const Duration(seconds: 15);
    _dio.options.receiveTimeout = const Duration(seconds: 20);
  }

  static const _base = 'http://ndtzcs.hunau.edu.cn';
  static const _secretKey = 'G2UJmsauiQbQuryahBhOKQ==';
  final Dio _dio;
  final CookieJar _cookies = CookieJar();
  String? _stuNo;
  String? _schoolId;
  List<PhysicalFitnessYearOption> _yearOptions = const [];

  Future<Uint8List> fetchCaptcha() async {
    await _dio.get<List<int>>(
      '$_base/wxlogin',
      queryParameters: const {'method': 'login'},
      options: Options(responseType: ResponseType.bytes),
    );
    final response = await _dio.get<List<int>>(
      '$_base/servlet/UpdateDate',
      queryParameters: {
        'method': 'validateCode',
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      },
      options: Options(
        responseType: ResponseType.bytes,
        headers: {
          'Referer': '$_base/wxlogin?method=login',
          'User-Agent': _userAgent,
        },
      ),
    );
    if (response.statusCode != 200 || response.data == null) {
      throw Exception('体测验证码加载失败，请点击刷新重试');
    }
    return Uint8List.fromList(response.data!);
  }

  Future<PhysicalFitnessResult> login({
    required String studentId,
    required String password,
    required String captcha,
  }) async {
    final encryptedId = Uri.encodeComponent(_encrypt(studentId.trim()));
    final encryptedPassword = Uri.encodeComponent(_encrypt(password));
    final ajax = await _dio.post<List<int>>(
      '$_base/wxlogin',
      queryParameters: const {'method': 'ajaxLogin'},
      data: {
        'vIDNo': encryptedId,
        'vIDPwd': encryptedPassword,
        'vICode': captcha.trim(),
        'loginFlag': '1',
      },
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        responseType: ResponseType.bytes,
        headers: {
          'Referer': '$_base/wxlogin?method=login',
          'User-Agent': _userAgent,
        },
      ),
    );
    final ajaxMessage = _decode(ajax.data ?? const []).trim();
    if (ajaxMessage != 'success') {
      throw Exception(
        ajaxMessage.isEmpty ? '体测系统登录失败，请检查学号、密码和验证码' : ajaxMessage,
      );
    }

    final page = await _dio.post<List<int>>(
      '$_base/wxlogin',
      queryParameters: const {'method': 'login'},
      data: {
        'dIDNo': studentId.trim(),
        'dIDPwd': password,
        'vICode': captcha.trim(),
        'vIDNo': encryptedId,
        'vIDPwd': encryptedPassword,
        'loginType': '0',
        'loginFlag': '1',
      },
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        responseType: ResponseType.bytes,
        headers: {
          'Referer': '$_base/wxlogin?method=login',
          'User-Agent': _userAgent,
        },
      ),
    );
    final document = html_parser.parse(_decode(page.data ?? const []));
    _rememberSessionFields(document);
    final scoreDocument = await _findScoreDocument(document);
    final resultDocument = scoreDocument ?? document;
    _yearOptions = _extractYearOptions(resultDocument);
    if (_yearOptions.isEmpty) _yearOptions = _extractYearOptions(document);
    return _buildResult(resultDocument, title: '体测成绩');
  }

  Future<PhysicalFitnessResult> loadYear(String year) async {
    if (_stuNo == null || _stuNo!.isEmpty) {
      throw Exception('体测查询会话已失效，请返回重新登录');
    }
    final document = await _requestScoreDocument(year: year);
    if (document == null) throw Exception('学校系统没有返回该学年的成绩');
    return _buildResult(document, title: '体测成绩');
  }

  void _rememberSessionFields(dom.Document document) {
    _stuNo = document.querySelector('input[name="stuNo"]')?.attributes['value'];
    _schoolId = document
        .querySelector('input[name="schoolid"]')
        ?.attributes['value'];
  }

  Future<dom.Document?> _findScoreDocument(dom.Document root) async {
    _rememberSessionFields(root);
    final direct = await _requestScoreDocument();
    if (direct != null) return direct;

    final candidates = <String>{};
    void addCandidate(String? raw) {
      if (raw == null || raw.trim().isEmpty) return;
      var value = raw.trim();
      if (value.startsWith('javascript:')) {
        final match = RegExp(
          r'''(?:['"])((?:https?://|/)[^'"]*(?:spQuery|score|grade)[^'"]*)(?:['"])''',
          caseSensitive: false,
        ).firstMatch(value);
        value = match?.group(1) ?? '';
      }
      if (value.isEmpty) return;
      final lower = value.toLowerCase();
      if (lower.contains('logout') || lower.contains('setpassword')) return;
      if (!(lower.contains('spquery') ||
          lower.contains('score') ||
          lower.contains('grade') ||
          lower.contains('成绩'))) {
        return;
      }
      try {
        final uri = Uri.parse(value);
        candidates.add(
          uri.hasScheme
              ? uri.toString()
              : Uri.parse(_base).resolveUri(uri).toString(),
        );
      } catch (_) {
        // Ignore malformed menu entries.
      }
    }

    for (final element in root.querySelectorAll(
      'a[href], frame[src], iframe[src], form[action], [onclick]',
    )) {
      final attrs = element.attributes;
      addCandidate(attrs['href']);
      addCandidate(attrs['src']);
      addCandidate(attrs['action']);
      addCandidate(attrs['onclick']);
    }
    for (final match in RegExp(
      r'''['"]((?:https?://|/)[^'"]*(?:spQuery|score|grade)[^'"]*)['"]''',
      caseSensitive: false,
    ).allMatches(root.outerHtml)) {
      addCandidate(match.group(1));
    }
    for (final url in candidates) {
      try {
        final response = await _dio.get<List<int>>(
          url,
          options: Options(
            responseType: ResponseType.bytes,
            headers: {
              'Referer': '$_base/wxlogin?method=login',
              'User-Agent': _userAgent,
            },
          ),
        );
        if (response.statusCode != 200 || response.data == null) continue;
        final document = html_parser.parse(_decode(response.data!));
        if (_extractTables(document).isNotEmpty) return document;
      } on DioException {
        continue;
      }
    }
    return null;
  }

  Future<dom.Document?> _requestScoreDocument({String? year}) async {
    final body = <String, String>{
      'method': 'healthscore',
      if (_stuNo?.isNotEmpty == true) 'stuNo': _stuNo!,
      if (_schoolId?.isNotEmpty == true) 'schoolid': _schoolId!,
      if (year != null && year.isNotEmpty) 'kjnd': year,
    };
    final response = await _dio.post<List<int>>(
      '$_base/spQuery',
      data: body,
      options: Options(
        responseType: ResponseType.bytes,
        contentType: Headers.formUrlEncodedContentType,
        headers: {
          'Referer': '$_base/wxlogin?method=login',
          'User-Agent': _userAgent,
        },
      ),
    );
    if (response.statusCode == 200 && response.data != null) {
      final document = html_parser.parse(_decode(response.data!));
      if (_extractTables(document).isNotEmpty) return document;
    }
    if (year != null && year.isNotEmpty) {
      final retry = await _dio.post<List<int>>(
        '$_base/spQuery',
        queryParameters: {'method': 'healthscore', 'kjnd': year},
        data: {
          if (_stuNo?.isNotEmpty == true) 'stuNo': _stuNo!,
          if (_schoolId?.isNotEmpty == true) 'schoolid': _schoolId!,
        },
        options: Options(
          responseType: ResponseType.bytes,
          contentType: Headers.formUrlEncodedContentType,
          headers: {
            'Referer': '$_base/wxlogin?method=login',
            'User-Agent': _userAgent,
          },
        ),
      );
      if (retry.statusCode == 200 && retry.data != null) {
        final document = html_parser.parse(_decode(retry.data!));
        if (_extractTables(document).isNotEmpty) return document;
      }
    }
    return null;
  }

  PhysicalFitnessResult _buildResult(
    dom.Document document, {
    required String title,
  }) {
    final tables = _extractTables(document);
    final grouped = <String, _YearAccumulator>{};
    for (final table in tables) {
      final label = _yearLabel(table);
      final accumulator = grouped.putIfAbsent(label, _YearAccumulator.new);
      accumulator.consume(table);
    }
    final years = grouped.entries
        .map((entry) => entry.value.toResult(entry.key))
        .where((year) => year.metrics.isNotEmpty || year.totalScore != '--')
        .toList();
    final pageText =
        document.body?.text.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
    return PhysicalFitnessResult(
      title: title,
      message: years.isEmpty
          ? (pageText.contains('学生服务平台')
                ? '登录成功，但学校系统没有返回可展示的成绩。'
                : pageText.isEmpty
                ? '学校系统没有返回可展示的成绩。'
                : pageText)
          : '',
      years: years,
      yearOptions: _yearOptions,
    );
  }

  List<_PhysicalFitnessTable> _extractTables(dom.Document document) {
    final tables = <_PhysicalFitnessTable>[];
    for (final table in document.querySelectorAll('table')) {
      final rows = table
          .querySelectorAll('tr')
          .where((row) {
            var parent = row.parentNode;
            while (parent != null && !identical(parent, table)) {
              if (parent is dom.Element && parent.localName == 'table') {
                return false;
              }
              parent = parent.parentNode;
            }
            return identical(parent, table);
          })
          .map(
            (row) => row.children
                .where(
                  (cell) => cell.localName == 'th' || cell.localName == 'td',
                )
                .map(_cellText)
                .toList(),
          )
          .where((row) => row.length >= 2 && row.any((cell) => cell.isNotEmpty))
          .toList();
      if (rows.length < 2) continue;
      final text = table.text;
      if (!text.contains('学年总分') && !text.contains('体测项目')) continue;
      tables.add(
        _PhysicalFitnessTable(headers: rows.first, rows: rows.skip(1).toList()),
      );
    }
    return tables;
  }

  List<PhysicalFitnessYearOption> _extractYearOptions(dom.Document document) {
    final options = <String, PhysicalFitnessYearOption>{};
    for (final option in document.querySelectorAll('select option')) {
      final value = option.attributes['value']?.trim() ?? '';
      final label = option.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      final key = value.isNotEmpty ? value : _yearNumber(label);
      if (key != null && _looksLikeYear(label)) {
        options[key] = PhysicalFitnessYearOption(value: key, label: label);
      }
    }
    for (final match in RegExp(
      r'''(?:kjnd|year|xn|学年)[=:/"'' ]+(20\d{2}(?:[-至/]20\d{2})?)''',
      caseSensitive: false,
    ).allMatches(document.outerHtml)) {
      final value = match.group(1)!;
      options.putIfAbsent(
        value,
        () => PhysicalFitnessYearOption(value: value, label: value),
      );
    }
    final result = options.values.toList();
    result.sort((a, b) => b.value.compareTo(a.value));
    return result;
  }

  String _yearLabel(_PhysicalFitnessTable table) {
    final text = [
      ...table.headers,
      ...table.rows.expand((row) => row),
    ].join(' ');
    final match = RegExp(r'20\d{2}\s*[-至/]\s*20\d{2}').firstMatch(text);
    if (match != null) return match.group(0)!.replaceAll(RegExp(r'\s+'), '');
    final single = RegExp(r'20\d{2}').firstMatch(text);
    return single?.group(0) ?? '本学年';
  }

  static String _cellText(dom.Element cell) {
    final parts = <String>[];
    for (final node in cell.nodes) {
      if (node is dom.Text) {
        parts.add(node.data);
      } else if (node is dom.Element && node.localName != 'table') {
        parts.add(node.text);
      }
    }
    return parts.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static bool _looksLikeYear(String value) =>
      RegExp(r'20\d{2}').hasMatch(value) || value.contains('学年');

  static String? _yearNumber(String value) =>
      RegExp(r'20\d{2}(?:[-至/]20\d{2})?').firstMatch(value)?.group(0);

  String _encrypt(String value) {
    final key = base64Decode(_secretKey);
    final cipher =
        PaddedBlockCipherImpl(PKCS7Padding(), ECBBlockCipher(AESEngine()))
          ..init(
            true,
            PaddedBlockCipherParameters<KeyParameter, Null>(
              KeyParameter(key),
              null,
            ),
          );
    return base64Encode(cipher.process(Uint8List.fromList(utf8.encode(value))));
  }

  static String _decode(List<int> bytes) {
    final header = ascii
        .decode(bytes.take(600).toList(), allowInvalid: true)
        .toLowerCase();
    if (header.contains('charset=gbk') || header.contains('charset="gbk"')) {
      return gbk.decode(bytes);
    }
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return gbk.decode(bytes);
    }
  }

  static const _userAgent =
      'Mozilla/5.0 (Linux; Android 10) AppleWebKit/537.36 '
      'Chrome/140.0 Mobile Safari/537.36';
}

class _YearAccumulator {
  String standardScore = '--';
  String bonusScore = '--';
  String totalScore = '--';
  String level = '';
  final Map<String, PhysicalFitnessMetric> metricMap = {};

  void consume(_PhysicalFitnessTable table) {
    final text = [
      ...table.headers,
      ...table.rows.expand((row) => row),
    ].join(' ');
    standardScore = _numberAfter(text, '标准分') ?? standardScore;
    bonusScore = _numberAfter(text, '附加分') ?? bonusScore;
    totalScore = _numberAfter(text, '学年总分') ?? totalScore;
    final levelMatch = RegExp(r'(优秀|良好|及格|不及格)').firstMatch(text);
    if (levelMatch != null) level = levelMatch.group(1)!;
    for (final row in table.rows) {
      final metric = _metricFromRow(row);
      if (metric != null) metricMap[metric.name] = metric;
    }
  }

  PhysicalFitnessYearResult toResult(String yearLabel) {
    final total = metricMap['成绩总分'];
    if (total != null && totalScore == '--') totalScore = total.score;
    if (total != null && level.isEmpty) level = total.level;
    return PhysicalFitnessYearResult(
      yearLabel: yearLabel,
      standardScore: standardScore,
      bonusScore: bonusScore,
      totalScore: totalScore,
      level: level,
      metrics: metricMap.values
          .where((metric) => metric.name != '成绩总分')
          .toList(),
    );
  }

  static String? _numberAfter(String text, String label) {
    final match = RegExp(
      '$label\\s*[:：]?\\s*(-?\\d+(?:\\.\\d+)?)',
    ).firstMatch(text);
    return match?.group(1);
  }

  static PhysicalFitnessMetric? _metricFromRow(List<String> row) {
    if (row.isEmpty) return null;
    final nameIndex = row.indexWhere((value) => value.trim().isNotEmpty);
    if (nameIndex < 0) return null;
    final name = row[nameIndex].trim();
    const known = {
      '身高',
      '体重',
      '肺活量',
      '50米跑',
      '50米',
      '立定跳远',
      '坐体前屈',
      '引体向上',
      '仰卧起坐',
      '1000米跑',
      '800米跑',
      '成绩总分',
    };
    if (!known.any((item) => name.contains(item))) return null;
    final rest = row
        .skip(nameIndex + 1)
        .where((value) => value.isNotEmpty)
        .toList();
    final numeric = rest
        .where((value) => double.tryParse(value) != null)
        .toList();
    if (numeric.isEmpty) return null;
    final value = numeric.first;
    final score = numeric.length > 1 ? numeric.last : numeric.first;
    final unit = rest
        .where((item) => double.tryParse(item) == null && !_isLevel(item))
        .join(' ');
    final itemLevel = rest.lastWhere(_isLevel, orElse: () => '');
    return PhysicalFitnessMetric(
      name: name,
      value: value,
      unit: unit,
      score: score,
      level: itemLevel,
    );
  }

  static bool _isLevel(String value) =>
      value == '优秀' || value == '良好' || value == '及格' || value == '不及格';
}
