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

  Map<String, dynamic> toJson() => {
    'name': name,
    'value': value,
    'unit': unit,
    'score': score,
    'level': level,
  };

  factory PhysicalFitnessMetric.fromJson(Map<String, dynamic> json) =>
      PhysicalFitnessMetric(
        name: json['name']?.toString() ?? '',
        value: json['value']?.toString() ?? '',
        unit: json['unit']?.toString() ?? '',
        score: json['score']?.toString() ?? '',
        level: json['level']?.toString() ?? '',
      );
}

class PhysicalFitnessYearOption {
  const PhysicalFitnessYearOption({required this.value, required this.label});

  final String value;
  final String label;

  Map<String, dynamic> toJson() => {'value': value, 'label': label};

  factory PhysicalFitnessYearOption.fromJson(Map<String, dynamic> json) =>
      PhysicalFitnessYearOption(
        value: json['value']?.toString() ?? '',
        label: json['label']?.toString() ?? '',
      );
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

  Map<String, dynamic> toJson() => {
    'yearLabel': yearLabel,
    'standardScore': standardScore,
    'bonusScore': bonusScore,
    'totalScore': totalScore,
    'level': level,
    'metrics': metrics.map((m) => m.toJson()).toList(),
  };

  factory PhysicalFitnessYearResult.fromJson(Map<String, dynamic> json) =>
      PhysicalFitnessYearResult(
        yearLabel: json['yearLabel']?.toString() ?? '',
        standardScore: json['standardScore']?.toString() ?? '--',
        bonusScore: json['bonusScore']?.toString() ?? '--',
        totalScore: json['totalScore']?.toString() ?? '--',
        level: json['level']?.toString() ?? '',
        metrics: (json['metrics'] as List? ?? [])
            .whereType<Map>()
            .map(
              (m) =>
                  PhysicalFitnessMetric.fromJson(Map<String, dynamic>.from(m)),
            )
            .toList(),
      );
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

  PhysicalFitnessYearResult? yearFor(String value) {
    final option = yearOptions
        .where((entry) => entry.value == value)
        .firstOrNull;
    final year = _academicYear(option?.label ?? value) ?? _academicYear(value);
    if (year == null) return null;
    final exact = years
        .where((entry) => entry.yearLabel == (option?.label ?? value))
        .firstOrNull;
    if (exact != null) return exact;
    return years
        .where((entry) => _academicYear(entry.yearLabel) == year)
        .firstOrNull;
  }

  Map<String, dynamic> toJson() => {
    'title': title,
    'message': message,
    'years': years.map((y) => y.toJson()).toList(),
    'yearOptions': yearOptions.map((o) => o.toJson()).toList(),
  };

  factory PhysicalFitnessResult.fromJson(
    Map<String, dynamic> json,
  ) => PhysicalFitnessResult(
    title: json['title']?.toString() ?? '体测成绩',
    message: json['message']?.toString() ?? '',
    years: (json['years'] as List? ?? [])
        .whereType<Map>()
        .map(
          (y) =>
              PhysicalFitnessYearResult.fromJson(Map<String, dynamic>.from(y)),
        )
        .toList(),
    yearOptions: (json['yearOptions'] as List? ?? [])
        .whereType<Map>()
        .map(
          (o) =>
              PhysicalFitnessYearOption.fromJson(Map<String, dynamic>.from(o)),
        )
        .toList(),
  );
}

class FitnessPortalOption {
  const FitnessPortalOption({required this.value, required this.label});

  final String value;
  final String label;
}

class FitnessPortalField {
  const FitnessPortalField({
    required this.name,
    required this.label,
    required this.type,
    required this.value,
    this.required = false,
    this.checked = false,
    this.options = const [],
  });

  final String name;
  final String label;
  final String type;
  final String value;
  final bool required;
  final bool checked;
  final List<FitnessPortalOption> options;
}

class FitnessPortalForm {
  const FitnessPortalForm({
    required this.action,
    required this.method,
    required this.fields,
    required this.hiddenFields,
    required this.submitLabel,
  });

  final String action;
  final String method;
  final List<FitnessPortalField> fields;
  final Map<String, String> hiddenFields;
  final String submitLabel;
}

class FitnessPortalLink {
  const FitnessPortalLink({required this.label, required this.url});

  final String label;
  final String url;
}

class FitnessPortalTable {
  const FitnessPortalTable({required this.headers, required this.rows});

  final List<String> headers;
  final List<List<String>> rows;
}

class FitnessPortalDocument {
  const FitnessPortalDocument({
    required this.title,
    required this.summary,
    required this.links,
    required this.forms,
    required this.tables,
  });

  final String title;
  final String summary;
  final List<FitnessPortalLink> links;
  final List<FitnessPortalForm> forms;
  final List<FitnessPortalTable> tables;
}

class _PhysicalFitnessTable {
  const _PhysicalFitnessTable({
    required this.headers,
    required this.rows,
    required this.caption,
  });

  final String caption;

  final List<String> headers;
  final List<List<String>> rows;
}

class PhysicalFitnessService {
  PhysicalFitnessService({Dio? dio}) : _dio = dio ?? Dio() {
    _dio.interceptors.add(CookieManager(_cookies));
    _dio.options.connectTimeout = const Duration(seconds: 10);
    _dio.options.receiveTimeout = const Duration(seconds: 12);
    _dio.options.sendTimeout = const Duration(seconds: 10);
  }

  static const _base = 'http://ndtzcs.hunau.edu.cn';
  static const _secretKey = 'G2UJmsauiQbQuryahBhOKQ==';
  final Dio _dio;
  final CookieJar _cookies = CookieJar();
  String? _stuNo;
  String? _schoolId;
  List<PhysicalFitnessYearOption> _yearOptions = const [];
  List<PhysicalFitnessYearResult> _defaultScores = const [];
  List<PhysicalFitnessYearResult>? _officialHistory;
  ({Uri uri, String method, Map<String, String> fields})? _historyRequest;

  bool get hasActiveSession => _stuNo?.isNotEmpty == true;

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
    _officialHistory = null;
    _historyRequest = null;
    _stuNo = studentId.trim();
    _schoolId = null;
    _rememberSessionFields(document);
    final scoreDocument = await _findScoreDocument(document);
    final resultDocument = scoreDocument ?? document;
    _yearOptions = _extractYearOptions(resultDocument);
    if (_yearOptions.isEmpty) _yearOptions = _extractYearOptions(document);
    final currentResult = _buildResult(
      resultDocument,
      title: '体测成绩',
      requestedYear: _selectedScoreYear(resultDocument)?.label,
    );
    _defaultScores = currentResult.years;
    final yearsByLabel = <String, PhysicalFitnessYearResult>{
      for (final year in currentResult.years) year.yearLabel: year,
    };

    _historyRequest =
        _historyNavigation(resultDocument) ?? _historyNavigation(document);
    if (_historyRequest != null) {
      try {
        for (final year in await _loadOfficialHistory()) {
          final previousKey = yearsByLabel.keys
              .where(
                (key) => _academicYear(key) == _academicYear(year.yearLabel),
              )
              .firstOrNull;
          if (previousKey != null &&
              currentResult.years.any(
                (entry) => entry.yearLabel == previousKey,
              )) {
            yearsByLabel.remove(previousKey);
          }
          yearsByLabel[year.yearLabel] = year;
        }
      } on DioException {
        // A history failure should not hide the default scores. Retry on demand.
      } on FormatException {
        // The same session may still have returned a usable default score page.
      }
    } else {
      for (final option in _yearOptions) {
        if (currentResult.yearFor(option.value) != null) continue;
        try {
          final historical = await _loadHistoricalScore(option.value);
          for (final year in historical.years) {
            yearsByLabel[year.yearLabel] = year;
          }
        } on DioException {
          continue;
        }
      }
    }

    final years = yearsByLabel.values.toList()
      ..sort((a, b) => b.yearLabel.compareTo(a.yearLabel));
    return PhysicalFitnessResult(
      title: currentResult.title,
      message: currentResult.message,
      years: years,
      yearOptions: _resolvedYearOptions(years),
    );
  }

  Future<PhysicalFitnessResult> loadYear(String year) async {
    if (_stuNo == null || _stuNo!.isEmpty) {
      throw Exception('体测查询会话已失效，请返回重新登录');
    }
    if (_historyRequest == null) return _loadHistoricalScore(year);
    final history = await _loadOfficialHistory();
    final label =
        _yearOptions.where((item) => item.value == year).firstOrNull?.label ??
        year;
    final target = _academicYear(label);
    final exact = history.where((item) => item.yearLabel == label).toList();
    final list = exact.isNotEmpty
        ? exact
        : history
              .where((item) => _academicYear(item.yearLabel) == target)
              .toList();
    return PhysicalFitnessResult(
      title: '体测成绩',
      message: list.isEmpty ? '学校历年成绩中没有该学年的记录' : '',
      years: list,
      yearOptions: _resolvedYearOptions(history),
    );
  }

  ({Uri uri, String method, Map<String, String> fields})? _historyNavigation(
    dom.Document document,
  ) {
    for (final element in document.querySelectorAll(
      'form[action], a[href], [onclick], [data-href]',
    )) {
      final uri = _navigationUri(element);
      if (uri?.path != '/spQuery' ||
          uri?.queryParameters['method'] != 'scoreTotal') {
        continue;
      }
      final form = element.localName == 'form' ? element : null;
      if (form == null) {
        return (uri: uri!, method: 'GET', fields: const {});
      }
      final fields = <String, String>{
        for (final input in form.querySelectorAll('input[type=hidden][name]'))
          input.attributes['name']!: input.attributes['value'] ?? '',
      };
      return (
        uri: uri!,
        method: form.attributes['method']?.toUpperCase() == 'POST'
            ? 'POST'
            : 'GET',
        fields: fields,
      );
    }
    return null;
  }

  Uri? _navigationUri(dom.Element element) {
    final direct =
        element.attributes['action'] ??
        element.attributes['href'] ??
        element.attributes['data-href'];
    final script = element.attributes['onclick'] ?? direct ?? '';
    final staticLink =
        direct != null &&
        !direct.startsWith('#') &&
        !direct.toLowerCase().startsWith('javascript:');
    final raw = staticLink
        ? direct
        : RegExp(
            r'''["']([^"']*spQuery\?[^"']+)["']''',
            caseSensitive: false,
          ).firstMatch(script)?.group(1);
    if (raw == null || raw.trim().isEmpty) return null;
    final base = Uri.parse(_base);
    final uri = base.resolve(raw.trim().replaceAll('&amp;', '&'));
    if (uri.host != base.host ||
        uri.userInfo.isNotEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }
    return uri;
  }

  Future<dom.Document> _getHistoryDocument(
    Uri uri, {
    String method = 'GET',
    Map<String, String> fields = const {},
  }) async {
    final response = await _dio.request<List<int>>(
      uri.toString(),
      queryParameters: method == 'GET' && fields.isNotEmpty ? fields : null,
      data: method == 'POST' ? fields : null,
      options: Options(
        method: method,
        responseType: ResponseType.bytes,
        contentType: method == 'POST'
            ? Headers.formUrlEncodedContentType
            : null,
        headers: {
          'Referer': '$_base/spQuery?method=healthscore',
          'User-Agent': _userAgent,
        },
      ),
    );
    return html_parser.parse(_decode(response.data ?? const []));
  }

  Future<List<PhysicalFitnessYearResult>> _loadOfficialHistory() async {
    if (_officialHistory != null) return _officialHistory!;
    final request = _historyRequest!;
    final document = await _getHistoryDocument(
      request.uri,
      method: request.method,
      fields: request.fields,
    );
    final results = <PhysicalFitnessYearResult>[];
    var foundTable = false;
    for (final table in document.querySelectorAll('table')) {
      final headings = table.querySelectorAll('th').map(_cellText).toList();
      int column(List<String> labels) => headings.indexWhere(labels.contains);
      final yearIndex = column(const ['学年', '学年学期', '测试年度']);
      final scoreIndex = column(const ['得分', '总分', '成绩', '学年总分']);
      if (yearIndex < 0 || scoreIndex < 0) continue;
      foundTable = true;
      final bonusIndex = column(const ['加分', '附加分']);
      final levelIndex = column(const ['等级']);
      final detailIndex = column(const ['详情']);
      for (final row in table.querySelectorAll('tbody > tr')) {
        final cells = row.children
            .where((cell) => cell.localName == 'td')
            .toList();
        String cellAt(int i) =>
            i >= 0 && i < cells.length ? _cellText(cells[i]) : '';
        final label = cellAt(yearIndex);
        if (_academicYear(label) == null) continue;
        final score = cellAt(scoreIndex);
        if (score.isEmpty) continue;
        var metrics = const <PhysicalFitnessMetric>[];
        var standardScore = '--';
        if (detailIndex >= 0 && detailIndex < cells.length) {
          final detail = cells[detailIndex].querySelector(
            'a[href], [onclick], [data-href]',
          );
          final uri = detail == null ? null : _navigationUri(detail);
          final method = uri?.queryParameters['method']?.toLowerCase();
          if (uri?.path == '/spQuery' &&
              method != null &&
              method != 'scoretotal' &&
              (method.contains('score') || method.contains('detail'))) {
            try {
              final detailDocument = await _getHistoryDocument(uri!);
              final result = _buildResult(
                detailDocument,
                title: '体测成绩',
                requestedYear: label,
              );
              final matched = result.years
                  .where(
                    (year) =>
                        _academicYear(year.yearLabel) == _academicYear(label),
                  )
                  .firstOrNull;
              final anonymous = result.years.singleOrNull;
              final detailResult =
                  matched ?? (anonymous?.yearLabel == '本学年' ? anonymous : null);
              if (detailResult != null) {
                metrics = detailResult.metrics;
                standardScore = detailResult.standardScore;
              }
            } on DioException {
              // The historical summary is still available if a detail request fails.
            }
          }
        }
        results.add(
          PhysicalFitnessYearResult(
            yearLabel: label,
            standardScore: standardScore,
            bonusScore: cellAt(bonusIndex).isEmpty ? '--' : cellAt(bonusIndex),
            totalScore: score,
            level: cellAt(levelIndex),
            metrics: metrics,
          ),
        );
      }
    }
    if (!foundTable) throw const FormatException('学校系统未返回历年成绩表');
    return _officialHistory = results;
  }

  Future<PhysicalFitnessResult> _loadHistoricalScore(String year) async {
    final option = _yearOptions
        .where((entry) => entry.value == year)
        .firstOrNull;
    final label = option?.label ?? year;
    final target = _academicYear(label) ?? _academicYear(year);
    if (target == null) throw ArgumentError('无效的体测学年');
    PhysicalFitnessYearResult? match;
    await _requestScoreDocument(
      year: year,
      accepts: (document) {
        final responseYear = _selectedScoreYear(document);
        final selected =
            responseYear?.value == year ||
            _academicYear(responseYear?.label ?? '') == target;
        final result = _buildResult(
          document,
          title: '体测成绩',
          requestedYear: selected ? label : null,
        );
        match = result.years
            .where((entry) => _academicYear(entry.yearLabel) == target)
            .firstOrNull;
        if (match != null) return true;
        // The school can ignore an unsupported year and repeat its default result.
        // Never label an anonymous response from an unlisted year as historical data.
        final anonymous = result.years.singleOrNull;
        if (option != null &&
            responseYear == null &&
            anonymous != null &&
            _academicYear(anonymous.yearLabel) == null &&
            _defaultScores.isNotEmpty &&
            !_defaultScores.any((entry) => _sameScores(entry, anonymous))) {
          match = _withYearLabel(anonymous, label);
        }
        return match != null;
      },
    );
    final years = [if (match != null) match!];
    return PhysicalFitnessResult(
      title: '体测成绩',
      message: match == null ? '$label 暂无可核对的体测成绩' : '',
      years: years,
      yearOptions: _resolvedYearOptions(years),
    );
  }

  static bool _sameScores(
    PhysicalFitnessYearResult a,
    PhysicalFitnessYearResult b,
  ) {
    Map<String, dynamic> values(PhysicalFitnessYearResult result) =>
        result.toJson()..remove('yearLabel');
    return jsonEncode(values(a)) == jsonEncode(values(b));
  }

  Future<FitnessPortalDocument> loadPortalMenu() {
    if (_stuNo?.isNotEmpty != true) {
      throw Exception('体测登录会话已失效，请重新验证后进入体测服务');
    }
    return openPortalLink('/weixin/main.jsp');
  }

  Future<FitnessPortalDocument> openPortalLink(String rawUrl) async {
    final uri = Uri.parse(_base).resolve(rawUrl);
    if (uri.host != Uri.parse(_base).host ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw ArgumentError.value(rawUrl, 'rawUrl', '只允许访问体测系统站内地址');
    }
    final response = await _dio.get<List<int>>(
      uri.toString(),
      options: Options(
        responseType: ResponseType.bytes,
        headers: {
          'Referer': '$_base/weixin/main.jsp',
          'User-Agent': _userAgent,
        },
      ),
    );
    if (response.statusCode != 200 || response.data == null) {
      throw Exception('体测服务页面加载失败（HTTP ${response.statusCode}）');
    }
    return _parsePortalDocument(html_parser.parse(_decode(response.data!)));
  }

  Future<FitnessPortalDocument> submitPortalForm({
    required String action,
    required String method,
    required Map<String, String> values,
  }) async {
    final uri = Uri.parse(_base).resolve(action);
    if (uri.host != Uri.parse(_base).host) {
      throw ArgumentError.value(action, 'action', '只允许提交到体测系统站内地址');
    }
    final response = await _dio.request<List<int>>(
      uri.toString(),
      queryParameters: method.toUpperCase() == 'GET' ? values : null,
      data: method.toUpperCase() == 'GET' ? null : values,
      options: Options(
        method: method.toUpperCase() == 'GET' ? 'GET' : 'POST',
        responseType: ResponseType.bytes,
        contentType: Headers.formUrlEncodedContentType,
        headers: {
          'Referer': '$_base/weixin/main.jsp',
          'User-Agent': _userAgent,
        },
      ),
    );
    if (response.statusCode != 200 || response.data == null) {
      throw Exception('体测服务提交失败（HTTP ${response.statusCode}）');
    }
    final content = _decode(response.data!).trim();
    if (content.startsWith('{')) {
      try {
        final decoded = jsonDecode(content);
        if (decoded is Map) {
          final payload = Map<String, dynamic>.from(decoded);
          final code = payload['retcode']?.toString();
          final success = payload['success'] == true || code == '000000';
          final message =
              (payload['message'] ?? payload['msg'] ?? payload['detailMsg'])
                  ?.toString()
                  .trim();
          if (message?.isNotEmpty == true) {
            return FitnessPortalDocument(
              title: success ? '操作完成' : '提交失败',
              summary: message!,
              links: const [],
              forms: const [],
              tables: const [],
            );
          }
        }
      } on FormatException {
        // The server may return a page fragment that starts with a brace.
      }
    }
    return _parsePortalDocument(html_parser.parse(content));
  }

  Future<void> logout() async {
    try {
      await _dio.get<List<int>>(
        '$_base/wxlogin',
        queryParameters: const {'method': 'logout'},
        options: Options(
          responseType: ResponseType.bytes,
          headers: {'User-Agent': _userAgent},
        ),
      );
    } finally {
      await _cookies.deleteAll();
      _stuNo = null;
      _schoolId = null;
      _yearOptions = const [];
      _defaultScores = const [];
      _officialHistory = null;
      _historyRequest = null;
    }
  }

  FitnessPortalDocument _parsePortalDocument(dom.Document document) {
    final title = document.querySelector('title')?.text.trim();
    final links = <FitnessPortalLink>[];
    final seenLinks = <String>{};
    for (final element in document.querySelectorAll(
      'a[href], a[onclick], button[onclick], [data-href]',
    )) {
      final label = element.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      var href =
          element.attributes['href']?.trim() ??
          element.attributes['data-href']?.trim() ??
          '';
      if (href.isEmpty || href.startsWith('javascript:')) {
        final script = element.attributes['onclick'] ?? '';
        final match = RegExp(
          r'''['"]((?:https?://|/)[^'"]+)['"]''',
          caseSensitive: false,
        ).firstMatch(script);
        if (match != null) href = match.group(1)!;
      }
      if (label.isEmpty || href.isEmpty || href.startsWith('javascript:')) {
        continue;
      }
      final uri = Uri.parse(_base).resolve(href);
      if (uri.host == Uri.parse(_base).host && seenLinks.add(uri.toString())) {
        links.add(FitnessPortalLink(label: label, url: uri.toString()));
      }
    }

    final forms = <FitnessPortalForm>[];
    for (final form in document.querySelectorAll('form')) {
      final hidden = <String, String>{};
      final fields = <FitnessPortalField>[];
      final radioNames = <String>{};
      for (final element in form.querySelectorAll(
        'input[name], select[name], textarea[name]',
      )) {
        final name = element.attributes['name']?.trim() ?? '';
        if (name.isEmpty) continue;
        final type = (element.attributes['type'] ?? element.localName ?? 'text')
            .toLowerCase();
        if (type == 'hidden') {
          hidden[name] = element.attributes['value'] ?? '';
          continue;
        }
        if (type == 'submit' || type == 'button' || type == 'reset') continue;
        if (type == 'radio' && !radioNames.add(name)) continue;
        final id = element.attributes['id'];
        final label =
            (id == null
                    ? null
                    : document.querySelector('label[for="$id"]')?.text)
                ?.replaceAll(RegExp(r'\s+'), ' ')
                .trim();
        final fallbackLabel =
            element.attributes['aria-label'] ??
            element.attributes['placeholder'] ??
            element.parent?.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        final optionElements = element.localName == 'select'
            ? element.querySelectorAll('option')
            : type == 'radio'
            ? form.querySelectorAll('input[type="radio"][name="$name"]')
            : const <dom.Element>[];
        final options = optionElements
            .map((option) {
              final optionId = option.attributes['id'];
              final optionLabel = element.localName == 'select'
                  ? option.text
                  : (optionId == null
                            ? null
                            : document
                                  .querySelector('label[for="$optionId"]')
                                  ?.text) ??
                        option.parent?.text ??
                        option.attributes['value'] ??
                        '';
              return FitnessPortalOption(
                value: option.attributes['value'] ?? option.text.trim(),
                label: optionLabel.replaceAll(RegExp(r'\s+'), ' ').trim(),
              );
            })
            .where((option) => option.label.isNotEmpty)
            .toList();
        final selectedOption = optionElements
            .where(
              (option) => option.attributes.containsKey(
                element.localName == 'select' ? 'selected' : 'checked',
              ),
            )
            .firstOrNull;
        final value =
            selectedOption?.attributes['value'] ??
            (element.localName == 'select'
                ? options.firstOrNull?.value ?? ''
                : type == 'radio'
                ? ''
                : element.attributes['value'] ?? element.text);
        final required =
            element.attributes.containsKey('required') ||
            element.classes.contains('required') ||
            (type == 'radio' &&
                optionElements.any(
                  (option) => option.attributes.containsKey('required'),
                ));
        fields.add(
          FitnessPortalField(
            name: name,
            label: label?.isNotEmpty == true
                ? label!
                : fallbackLabel?.isNotEmpty == true
                ? fallbackLabel!
                : name,
            type: element.localName == 'select'
                ? 'select'
                : type == 'radio'
                ? 'radio'
                : type,
            value: value,
            required: required,
            checked: element.attributes.containsKey('checked'),
            options: options,
          ),
        );
      }
      final action = form.attributes['action']?.trim() ?? '';
      final resolvedAction = Uri.parse(_base).resolve(action);
      if (resolvedAction.host != Uri.parse(_base).host) continue;
      final submit = form.querySelector(
        'button[type="submit"], input[type="submit"]',
      );
      final submitLabel = (submit?.text ?? submit?.attributes['value'] ?? '')
          .trim();
      forms.add(
        FitnessPortalForm(
          action: resolvedAction.toString(),
          method: form.attributes['method'] ?? 'GET',
          fields: fields,
          hiddenFields: hidden,
          submitLabel: submitLabel.isEmpty ? '提交' : submitLabel,
        ),
      );
    }

    final tables = <FitnessPortalTable>[];
    for (final table in document.querySelectorAll('table')) {
      final rows = table
          .querySelectorAll('tr')
          .map(
            (row) => row
                .querySelectorAll('th, td')
                .map((cell) => cell.text.replaceAll(RegExp(r'\s+'), ' ').trim())
                .toList(),
          )
          .where((row) => row.isNotEmpty && row.any((cell) => cell.isNotEmpty))
          .toList();
      if (rows.length > 1) {
        tables.add(
          FitnessPortalTable(headers: rows.first, rows: rows.skip(1).toList()),
        );
      }
    }

    final summaryDocument = html_parser.parse(document.body?.innerHtml ?? '');
    for (final element in summaryDocument.querySelectorAll(
      'script, style, form, table',
    )) {
      element.remove();
    }
    final summary =
        summaryDocument.body?.text.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
    return FitnessPortalDocument(
      title: title?.isNotEmpty == true ? title! : '体测服务',
      summary: summary,
      links: links,
      forms: forms,
      tables: tables,
    );
  }

  void _rememberSessionFields(dom.Document document) {
    final student = document
        .querySelector('input[name="stuNo"]')
        ?.attributes['value'];
    final school = document
        .querySelector('input[name="schoolid"]')
        ?.attributes['value'];
    if (student?.isNotEmpty == true) _stuNo = student;
    if (school?.isNotEmpty == true) _schoolId = school;
  }

  Future<dom.Document?> _findScoreDocument(dom.Document root) async {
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
    for (final url in candidates.take(3)) {
      try {
        final response = await _dio.get<List<int>>(
          url,
          options: Options(
            responseType: ResponseType.bytes,
            receiveTimeout: const Duration(seconds: 4),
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

  Future<dom.Document?> _requestScoreDocument({
    String? year,
    bool Function(dom.Document)? accepts,
  }) async {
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
      if (accepts?.call(document) ?? _extractTables(document).isNotEmpty) {
        return document;
      }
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
        if (accepts?.call(document) ?? _extractTables(document).isNotEmpty) {
          return document;
        }
      }
    }
    return null;
  }

  PhysicalFitnessResult _buildResult(
    dom.Document document, {
    required String title,
    String? requestedYear,
  }) {
    final tables = _extractTables(document);
    final grouped = <String, _YearAccumulator>{};
    for (final table in tables) {
      final label = _yearLabel(table);
      final accumulator = grouped.putIfAbsent(label, _YearAccumulator.new);
      accumulator.consume(table);
    }
    var years = grouped.entries
        .map((entry) => entry.value.toResult(entry.key))
        .where((year) => year.metrics.isNotEmpty || year.totalScore != '--')
        .toList();
    if (years.length == 1 &&
        requestedYear != null &&
        _yearNumber(years.single.yearLabel) == null) {
      years = [_withYearLabel(years.single, requestedYear)];
    }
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
      yearOptions: _resolvedYearOptions(years),
    );
  }

  List<PhysicalFitnessYearOption> _resolvedYearOptions(
    List<PhysicalFitnessYearResult> years,
  ) {
    final options = <String, PhysicalFitnessYearOption>{
      for (final option in _yearOptions) option.value: option,
    };
    final official = _officialHistory;
    if (official != null && official.isNotEmpty) {
      return official
          .map(
            (item) => PhysicalFitnessYearOption(
              value: item.yearLabel,
              label: item.yearLabel,
            ),
          )
          .toList()
        ..sort((a, b) => b.label.compareTo(a.label));
    }
    final knownYears = options.values
        .map((option) => _academicYear(option.label))
        .toSet();
    for (final year in years) {
      final value = _yearNumber(year.yearLabel);
      if (value != null && knownYears.add(value)) {
        options.putIfAbsent(
          value,
          () => PhysicalFitnessYearOption(value: value, label: year.yearLabel),
        );
      }
    }
    final result = options.values.toList();
    result.sort((a, b) => b.label.compareTo(a.label));
    return result;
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
      const keywords = [
        '学年总分',
        '体测项目',
        '总分',
        '标准分',
        '肺活量',
        '50米',
        '跳远',
        '坐体前屈',
        '引体向上',
        '仰卧起坐',
        '1000米',
        '800米',
        '身高',
        '体重',
        '项目名称',
        '测试项目',
        '成绩',
      ];
      if (!keywords.any((kw) => text.contains(kw))) continue;
      tables.add(
        _PhysicalFitnessTable(
          headers: rows.first,
          rows: rows.skip(1).toList(),
          caption:
              table.children
                  .where((child) => child.localName == 'caption')
                  .firstOrNull
                  ?.text ??
              '',
        ),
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
      r'''(?:kjnd|year|xn|学年)[=:/"'\s]*(20\d{2}(?:[-至/]20\d{2})?)''',
      caseSensitive: false,
    ).allMatches(document.outerHtml)) {
      final value = match.group(1)!;
      options.putIfAbsent(
        value,
        () => PhysicalFitnessYearOption(value: value, label: value),
      );
    }
    for (final element in document.querySelectorAll(
      '[data-kjnd], [data-year]',
    )) {
      final value =
          (element.attributes['data-kjnd'] ??
                  element.attributes['data-year'] ??
                  '')
              .trim();
      final label = element.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (_looksLikeYear(value) || _looksLikeYear(label)) {
        final key = _yearNumber(value) ?? value;
        if (key.isNotEmpty) {
          options[key] = PhysicalFitnessYearOption(
            value: key,
            label: label.isNotEmpty ? label : key,
          );
        }
      }
    }
    final result = options.values.toList();
    result.sort((a, b) => b.label.compareTo(a.label));
    return result;
  }

  PhysicalFitnessYearOption? _selectedScoreYear(dom.Document document) {
    final options = _extractYearOptions(document);
    for (final select in document.querySelectorAll('select')) {
      final selected = select.querySelector('option[selected]');
      if (selected == null) continue;
      final value = selected.attributes['value']?.trim();
      final label = selected.text.trim();
      final option = options
          .where((entry) => entry.value == value && entry.label == label)
          .firstOrNull;
      if (option != null) return option;
    }
    return null;
  }

  String _yearLabel(_PhysicalFitnessTable table) {
    for (final cell in [table.caption, ...table.headers]) {
      final year = _academicYear(cell);
      if (year != null) return year;
    }
    for (final row in table.rows) {
      final heading = row.first;
      if (RegExp(r'学[年度]|年度|^20\d{2}$').hasMatch(heading)) {
        final year = _academicYear(row.join(' '));
        if (year != null) return year;
      }
    }
    return '本学年';
  }

  static PhysicalFitnessYearResult _withYearLabel(
    PhysicalFitnessYearResult source,
    String label,
  ) => PhysicalFitnessYearResult(
    yearLabel: label,
    standardScore: source.standardScore,
    bonusScore: source.bonusScore,
    totalScore: source.totalScore,
    level: source.level,
    metrics: source.metrics,
  );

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

  static String? _yearNumber(String value) => _academicYear(value);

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

String? _academicYear(String text) {
  final match = RegExp(
    r'(?<!\d)(20\d{2})(?:\s*[-–—至/－]\s*(20\d{2}))?(?![\d.])',
  ).firstMatch(text);
  if (match == null) return null;
  final end = match.group(2);
  return end == null ? match.group(1) : '${match.group(1)}-$end';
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
      '跳远',
      '坐体前屈',
      '前屈',
      '引体向上',
      '引体',
      '仰卧起坐',
      '仰卧',
      '1000米跑',
      '1000米',
      '800米跑',
      '800米',
      '成绩总分',
      '总分',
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
