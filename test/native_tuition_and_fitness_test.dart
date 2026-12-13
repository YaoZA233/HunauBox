import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_hunan_agri/pages/physical_fitness_page.dart';
import 'package:smart_hunan_agri/pages/tuition_payment_page.dart';
import 'package:smart_hunan_agri/services/fitness_cache_store.dart';
import 'package:smart_hunan_agri/services/physical_fitness_service.dart';
import 'package:smart_hunan_agri/services/tuition_cache_store.dart';
import 'package:smart_hunan_agri/services/tuition_payment_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('PhysicalFitness Model and Cache Tests', () {
    test('PhysicalFitnessResult serialization & deserialization', () {
      const metric = PhysicalFitnessMetric(
        name: '50米跑',
        value: '7.2',
        unit: '秒',
        score: '85',
        level: '良好',
      );
      const year = PhysicalFitnessYearResult(
        yearLabel: '2024-2025学年',
        standardScore: '80.0',
        bonusScore: '5.0',
        totalScore: '85.0',
        level: '良好',
        metrics: [metric],
      );
      const opt = PhysicalFitnessYearOption(
        value: '2024',
        label: '2024-2025学年',
      );
      const result = PhysicalFitnessResult(
        title: '体测成绩',
        message: '查询成功',
        years: [year],
        yearOptions: [opt],
      );

      final json = result.toJson();
      final restored = PhysicalFitnessResult.fromJson(json);

      expect(restored.years.length, 1);
      expect(restored.years.first.yearLabel, '2024-2025学年');
      expect(restored.years.first.totalScore, '85.0');
      expect(restored.years.first.metrics.first.name, '50米跑');
      expect(restored.years.first.metrics.first.score, '85');
    });

    test('FitnessCacheStore read and write', () async {
      final store = FitnessCacheStore();
      const result = PhysicalFitnessResult(
        title: '体测成绩',
        message: '',
        years: [],
        yearOptions: [],
      );

      await store.write(studentId: '2022010101', result: result);
      final cached = await store.read(studentId: '2022010101');
      expect(cached, isNotNull);
      expect(cached!.result.title, '体测成绩');
      final preferences = await SharedPreferences.getInstance();
      expect(
        preferences.getKeys().any((key) => key.contains('2022010101')),
        isFalse,
      );

      await store.clear(studentId: '2022010101');
      final cleared = await store.read(studentId: '2022010101');
      expect(cleared, isNull);
    });

    test(
      'FitnessCacheStore merges historical years instead of replacing them',
      () async {
        final store = FitnessCacheStore();
        const firstYear = PhysicalFitnessYearResult(
          yearLabel: '2025年',
          standardScore: '70',
          bonusScore: '2',
          totalScore: '72',
          level: '及格',
          metrics: [],
        );
        const secondYear = PhysicalFitnessYearResult(
          yearLabel: '2024年',
          standardScore: '80',
          bonusScore: '3',
          totalScore: '83',
          level: '良好',
          metrics: [],
        );

        await store.write(
          studentId: '2022010101',
          result: const PhysicalFitnessResult(
            title: '体测成绩',
            message: '',
            years: [firstYear],
            yearOptions: [
              PhysicalFitnessYearOption(value: '2025', label: '2025年'),
            ],
          ),
        );
        await store.write(
          studentId: '2022010101',
          result: const PhysicalFitnessResult(
            title: '体测成绩',
            message: '',
            years: [secondYear],
            yearOptions: [
              PhysicalFitnessYearOption(value: '2024', label: '2024年'),
            ],
          ),
        );

        final cached = await store.read(studentId: '2022010101');
        expect(cached!.result.years.map((year) => year.yearLabel), [
          '2025年',
          '2024年',
        ]);
        expect(cached.result.yearOptions.map((year) => year.value), [
          '2025',
          '2024',
        ]);
      },
    );

    test('fitness login loads every available academic year', () async {
      final dio = DioAdapter();
      final service = PhysicalFitnessService(dio: dio.dio);
      const currentScore = '''<html><body>
        <select name="kjnd"><option value="2026">2026年</option><option value="2025">2025年</option></select>
        <table><tr><th>2026年测试项目</th><th>成绩</th></tr><tr><td>学年总分</td><td>90</td></tr></table>
      </body></html>''';
      const historicalScore = '''<html><body>
        <table><tr><th>2025年测试项目</th><th>成绩</th></tr><tr><td>学年总分</td><td>80</td></tr></table>
      </body></html>''';
      dio.enqueueRaw(
        (request) => request.uri.queryParameters['method'] == 'ajaxLogin',
        'success',
      );
      dio.enqueueRaw(
        (request) => request.uri.queryParameters['method'] == 'login',
        '<html><body><input name="stuNo" value="2022010101"><input name="schoolid" value="1"></body></html>',
      );
      dio.enqueueRaw(
        (request) =>
            request.path.endsWith('/spQuery') &&
            request.data is Map &&
            request.data['method'] == 'healthscore' &&
            !request.data.containsKey('kjnd'),
        currentScore,
      );
      dio.enqueueRaw(
        (request) =>
            request.path.endsWith('/spQuery') &&
            request.data is Map &&
            request.data['kjnd'] == '2025',
        historicalScore,
      );

      final result = await service.login(
        studentId: '2022010101',
        password: 'test-password',
        captcha: '1234',
      );

      expect(result.years, hasLength(2));
      expect(result.years.map((year) => year.totalScore), ['90', '80']);
      expect(result.yearOptions.map((year) => year.value), ['2026', '2025']);
      expect(
        dio.requests.any(
          (request) =>
              request.path.endsWith('/spQuery') &&
              request.data is Map &&
              request.data['kjnd'] == '2025',
        ),
        isTrue,
      );
    });

    test(
      'uses the school history link and keeps scores associated with their rows',
      () async {
        final adapter = DioAdapter();
        final service = PhysicalFitnessService(dio: adapter.dio);
        adapter.enqueueRaw(
          (r) => r.uri.queryParameters['method'] == 'ajaxLogin',
          'success',
        );
        adapter.enqueueRaw(
          (r) => r.uri.queryParameters['method'] == 'login',
          '<html></html>',
        );
        adapter.enqueueRaw(
          (r) => r.path.endsWith('/spQuery') && r.method == 'POST',
          """
        <table><thead><tr><th>项目</th><th>成绩</th></tr></thead>
        <tr><td>学年总分</td><td>91</td></tr></table>
        <a href="spQuery?method=scoreTotal&amp;stuNo=test-session">历年体测</a>
      """,
        );
        adapter.enqueueRaw(
          (r) =>
              r.method == 'GET' &&
              r.uri.path == '/spQuery' &&
              r.uri.queryParameters['method'] == 'scoreTotal' &&
              r.uri.queryParameters['stuNo'] == 'test-session',
          """
        <title>历年体测查询</title>
        <table><thead><tr><th>学年</th><th>年级</th><th>加分</th><th>得分</th><th>等级</th><th>详情</th></tr></thead><tbody>
        <tr><td>2025－2026</td><td>大二</td><td>2</td><td>87.5</td><td>良好</td>
            <td><a href="/spQuery?method=scoreDetail&amp;record=one">详情</a></td></tr>
        <tr><td>2024-2025</td><td>大一</td><td>0</td><td>78</td><td>及格</td>
            <td><a href="https://example.invalid/outside">详情</a></td></tr></tbody></table>
      """,
        );
        adapter.enqueueRaw(
          (r) =>
              r.uri.queryParameters['method'] == 'scoreDetail' &&
              r.uri.queryParameters['record'] == 'one',
          """
        <table><tr><th>体测项目</th><th>成绩</th></tr>
        <tr><td>肺活量</td><td>3600</td></tr></table>
      """,
        );
        final result = await service.login(
          studentId: '2024010101',
          password: 'test-password',
          captcha: '1234',
        );
        expect(
          result.yearFor('2025-2026')?.totalScore,
          '87.5',
          reason: adapter.requests
              .map((r) => '${r.method} ${r.uri}')
              .join('\n'),
        );
        expect(result.yearFor('2025-2026')?.bonusScore, '2');
        expect(result.yearFor('2025-2026')?.level, '良好');
        expect(result.yearFor('2025-2026')?.metrics.single.value, '3600');
        expect(result.yearFor('2024-2025')?.totalScore, '78');
        expect(result.yearFor('2024-2025')?.level, '及格');
        expect(
          (await service.loadYear('2024-2025')).years.single.totalScore,
          '78',
        );
        expect(adapter.requests, hasLength(5));
      },
    );

    test(
      'historical query never returns a different year as the selected year',
      () async {
        final adapter = DioAdapter();
        final service = PhysicalFitnessService(dio: adapter.dio);
        const current =
            '<table><caption>2026学年</caption>'
            '<tr><th>项目</th><th>成绩</th></tr>'
            '<tr><td>学年总分</td><td>90</td></tr></table>';
        adapter.enqueueRaw(
          (r) => r.queryParameters['method'] == 'ajaxLogin',
          'success',
        );
        adapter.enqueueRaw(
          (r) => r.queryParameters['method'] == 'login',
          '<html></html>',
        );
        adapter.enqueueRaw((r) => r.path.endsWith('/spQuery'), current);
        final first = await service.login(
          studentId: '2023010101',
          password: 'test-password',
          captcha: '1234',
        );
        expect(first.years.single.yearLabel, '2026');
        adapter.enqueueRaw(
          (r) => r.path.endsWith('/spQuery') && r.data['kjnd'] == '2025',
          current,
        );
        adapter.enqueueRaw((r) => r.queryParameters['kjnd'] == '2025', '''
        <table><caption>2025学年</caption>
          <tr><th>项目</th><th>成绩</th></tr>
          <tr><td>学年总分</td><td>81</td></tr>
          <tr><td>肺活量</td><td>2022</td></tr>
        </table>
      ''');
        final result = await service.loadYear('2025');
        expect(result.years.single.yearLabel, '2025');
        expect(result.years.single.totalScore, '81');
        expect(result.years.single.metrics.last.value, '2022');
      },
    );

    test(
      'historical query does not relabel repeated school default scores',
      () async {
        final adapter = DioAdapter();
        final service = PhysicalFitnessService(dio: adapter.dio);
        const score =
            '<table><tr><th>项目</th><th>成绩</th></tr>'
            '<tr><td>学年总分</td><td>90</td></tr>'
            '<tr><td>肺活量</td><td>2022</td></tr></table>';
        adapter.enqueueRaw(
          (r) => r.queryParameters['method'] == 'ajaxLogin',
          'success',
        );
        adapter.enqueueRaw(
          (r) => r.queryParameters['method'] == 'login',
          '<html></html>',
        );
        adapter.enqueueRaw((r) => r.path.endsWith('/spQuery'), score);
        final first = await service.login(
          studentId: '2023010101',
          password: 'test-password',
          captcha: '1234',
        );
        expect(first.years.single.yearLabel, '本学年');
        adapter.enqueueRaw(
          (r) => r.path.endsWith('/spQuery') && r.data['kjnd'] == '2025',
          score,
        );
        adapter.enqueueRaw((r) => r.queryParameters['kjnd'] == '2025', score);
        final history = await service.loadYear('2025');
        expect(history.years, isEmpty);
      },
    );

    test(
      'fitness portal parses native links, fields, hidden values and rows',
      () async {
        final dio = DioAdapter();
        final service = PhysicalFitnessService(dio: dio.dio);
        dio.enqueueRaw(
          (request) => request.path.endsWith('/fixture'),
          '''<!doctype html><html><head><title>预约测试</title></head><body>
          <a href="javascript:;" onclick="openPage('/spQuery?method=bookingList')">预约记录</a>
          <form action="/spQuery?method=booking" method="post">
            <input type="hidden" name="stuNo" value="student-session">
            <label for="test-date">测试日期</label>
            <input id="test-date" name="testDate" type="date" required>
            <select name="semester">
              <option value="old">往年</option>
              <option value="current" selected>本学年</option>
            </select>
            <input id="male" type="radio" name="gender" value="M">
            <label for="male">男</label>
            <input id="female" type="radio" name="gender" value="F" checked>
            <label for="female">女</label>
            <label><input type="checkbox" name="confirmed" value="yes" checked>确认信息</label>
            <label for="reason">申请说明</label>
            <textarea id="reason" name="reason"></textarea>
            <button type="submit">确认预约</button>
          </form>
          <table><tr><th>项目</th><th>状态</th></tr>
            <tr><td>体测</td><td>可预约</td></tr></table>
        </body></html>''',
        );

        final page = await service.openPortalLink('/fixture');

        expect(page.title, '预约测试');
        expect(page.links.single.label, '预约记录');
        expect(page.links.single.url, contains('/spQuery?method=bookingList'));
        expect(page.forms.single.hiddenFields['stuNo'], 'student-session');
        final fields = {
          for (final field in page.forms.single.fields) field.name: field,
        };
        expect(fields['testDate']?.type, 'date');
        expect(fields['testDate']?.label, '测试日期');
        expect(fields['semester']?.value, 'current');
        expect(fields['gender']?.type, 'radio');
        expect(fields['gender']?.options.map((option) => option.value), [
          'M',
          'F',
        ]);
        expect(fields['gender']?.value, 'F');
        expect(fields['confirmed']?.checked, isTrue);
        expect(fields['reason']?.type, 'textarea');
        expect(page.forms.single.submitLabel, '确认预约');
        expect(page.tables.single.rows.single, ['体测', '可预约']);
      },
    );

    test(
      'password change handles the school JSON confirmation response',
      () async {
        final dio = DioAdapter();
        final service = PhysicalFitnessService(dio: dio.dio);
        dio.enqueueRaw(
          (request) => request.path.contains('/spQuery'),
          '{"retcode":"000000","message":"密码修改成功"}',
        );

        final result = await service.submitPortalForm(
          action: '/spQuery?method=updatePassword',
          method: 'POST',
          values: const {
            'oldPassword': 'old-password',
            'newPassword': 'New!Pass123',
            'newPassword2': 'New!Pass123',
            'stuNo': 'student-session',
            'schoolid': 'school-id',
          },
        );

        expect(result.title, '操作完成');
        expect(result.summary, '密码修改成功');
        expect(
          dio.requests.single.uri.queryParameters['method'],
          'updatePassword',
        );
        expect(dio.requests.single.data['newPassword2'], 'New!Pass123');
      },
    );

    test(
      'fitness logout calls the school logout route and clears session',
      () async {
        final dio = DioAdapter();
        final service = PhysicalFitnessService(dio: dio.dio);
        dio.enqueueRaw(
          (request) => request.path.endsWith('/wxlogin'),
          'logged out',
        );

        await service.logout();

        expect(dio.requests.single.queryParameters['method'], 'logout');
        expect(service.hasActiveSession, isFalse);
      },
    );
  });

  group('Tuition Model and Cache Tests', () {
    test('Tuition service accepts a token-only query response', () async {
      final dio = DioAdapter();
      final service = TuitionPaymentService(dio: dio.dio);
      dio.enqueue((request) => request.path.endsWith('/api/query/anonToken'), {
        'userToken': 'anon-token',
      });
      dio.enqueue((request) => request.path.endsWith('/api/query/doQuery'), {
        'userToken': 'student-token',
      });

      final result = await service.queryStudent(
        idCard: '430101200001011234',
        name: '张三',
        captchaId: 'captcha-id',
        captchaCode: '1234',
      );

      expect(result['userToken'], 'student-token');
      final query = dio.requests.singleWhere(
        (request) => request.path.endsWith('/api/query/doQuery'),
      );
      expect(query.data['username'], '430101200001011234');
      expect(query.data['xm'], '张三');
      expect(query.data['captchaId'], 'captcha-id');
      expect(query.data['captchaCode'], '1234');
    });

    test(
      'Tuition duplicate identity requires account selection before bills',
      () async {
        final dio = DioAdapter();
        final service = TuitionPaymentService(dio: dio.dio);
        dio.enqueue(
          (request) => request.path.endsWith('/api/query/anonToken'),
          {'userToken': 'anon-token'},
        );
        dio.enqueue((request) => request.path.endsWith('/api/query/doQuery'), {
          'studentLoginRespList': [
            {'xh': '20220001', 'xm': '张三', 'xhid': 'xhid-1'},
            {'xh': '20220002', 'xm': '张三', 'xhid': 'xhid-2'},
          ],
        });
        dio.enqueue(
          (request) => request.path.endsWith('/api/query/selectUser'),
          {'success': true, 'userToken': 'student-token'},
        );
        dio.enqueue(
          (request) => request.path.endsWith('/api/wjpc/myNoticeList'),
          {'success': true, 'data': []},
        );

        final result = await service.queryStudent(
          idCard: '430101200001011234',
          name: '张三',
          captchaId: 'captcha-id',
          captchaCode: '1234',
        );
        final account = Map<String, dynamic>.from(
          (result['studentLoginRespList'] as List).first as Map,
        );
        await service.selectStudent(account);
        await service.getMyNotices(status: 'unpaid');

        final selectionRequest = dio.requests.singleWhere(
          (request) => request.path.endsWith('/api/query/selectUser'),
        );
        expect(selectionRequest.data['username'], '20220001');
        expect(selectionRequest.data['xhid'], 'xhid-1');
        final noticeRequest = dio.requests.singleWhere(
          (request) => request.path.endsWith('/api/wjpc/myNoticeList'),
        );
        expect(noticeRequest.data['payStatus'], '2');
        expect(noticeRequest.data['openid'], isNull);
      },
    );

    test(
      'paid history includes oldList records from the H5 response',
      () async {
        final dio = DioAdapter();
        final service = TuitionPaymentService(dio: dio.dio);
        dio.enqueue(
          (request) => request.path.endsWith('/api/query/anonToken'),
          {'userToken': 'anon-token'},
        );
        dio.enqueue(
          (request) => request.path.endsWith('/api/wjpc/myNoticeList'),
          {
            'success': true,
            'data': {
              'list': [
                {'nonTaxPayCode': 'new-order', 'paidAmt': 100},
              ],
              'oldList': [
                {'sfdbh': 'old-order', 'djzje': 500, 'sfDate': '2024-09-01'},
              ],
            },
          },
        );

        final records = await service.getMyNotices(status: 'paid', year: 2025);

        expect(records, hasLength(2));
        expect(records.last['nonTaxPayCode'], 'old-order');
        expect(records.last['paidAmt'], 500);
        final request = dio.requests.singleWhere(
          (request) => request.path.endsWith('/api/wjpc/myNoticeList'),
        );
        expect(request.data['payStatus'], '1');
        expect(request.data['kjnd'], 2025);
      },
    );

    test(
      'all paid history queries every academic year and deduplicates records',
      () async {
        final dio = DioAdapter();
        final service = TuitionPaymentService(dio: dio.dio);
        dio.enqueue(
          (request) => request.path.endsWith('/api/query/anonToken'),
          {'userToken': 'anon-token'},
        );
        dio.enqueue((request) => request.path.endsWith('/api/dm/kjnd/list'), {
          'success': true,
          'data': [
            {'kjnd': 2025},
            {'kjnd': 2024},
          ],
        });
        dio.enqueue(
          (request) =>
              request.path.endsWith('/api/wjpc/myNoticeList') &&
              request.data['kjnd'] == 2025,
          {
            'success': true,
            'data': {
              'list': [
                {'nonTaxPayCode': 'order-2025', 'paidAmt': 200},
              ],
              'oldList': [
                {'sfdbh': 'legacy-order', 'djzje': 150, 'sfDate': '2025-02-01'},
              ],
            },
          },
        );
        dio.enqueue(
          (request) =>
              request.path.endsWith('/api/wjpc/myNoticeList') &&
              request.data['kjnd'] == 2024,
          {
            'success': true,
            'data': {
              'list': [
                {'nonTaxPayCode': 'order-2024', 'paidAmt': 300},
              ],
              'oldList': [
                {'sfdbh': 'legacy-order', 'djzje': 150, 'sfDate': '2025-02-01'},
              ],
            },
          },
        );

        final records = await service.getAllPaidNotices();

        expect(records.map((item) => item['nonTaxPayCode']).toSet(), {
          'order-2025',
          'order-2024',
          'legacy-order',
        });
        expect(
          dio.requests
              .where(
                (request) => request.path.endsWith('/api/wjpc/myNoticeList'),
              )
              .map((request) => request.data['kjnd'])
              .toSet(),
          {2025, 2024},
        );
      },
    );

    test(
      'TuitionCacheStore read, write and total amount calculation',
      () async {
        final store = TuitionCacheStore();
        final unpaid = [
          {'sflxmc': '学费', 'dueAmt': '4500.00', 'sfxmdm': '2025-2026'},
          {'sflxmc': '住宿费', 'dueAmt': '1000.00', 'sfxmdm': '2025-2026'},
        ];
        final paid = [
          {'sflxmc': '教材费', 'amount': '500.00', 'payTime': '2025-09-01'},
        ];

        await store.write(
          idCard: '430101200001011234',
          name: '张三',
          unpaidItems: unpaid,
          paidItems: paid,
        );

        final cached = await store.read(
          idCard: '430101200001011234',
          name: '张三',
        );
        expect(cached, isNotNull);
        expect(cached!.name, '张三');
        expect(cached.unpaidItems.length, 2);
        expect(cached.paidItems.length, 1);
        expect(cached.totalUnpaidAmount, 5500.0);
        final preferences = await SharedPreferences.getInstance();
        expect(
          preferences.getKeys().any(
            (key) => key.contains('430101200001011234'),
          ),
          isFalse,
        );
        final storedJson = preferences.getString(
          preferences.getKeys().singleWhere(
            (key) => key.startsWith('tuition_cache_v1:'),
          ),
        )!;
        expect(storedJson, isNot(contains('430101200001011234')));
        expect(storedJson, isNot(contains('张三')));

        await store.clear(idCard: '430101200001011234');
        final cleared = await store.read(idCard: '430101200001011234');
        expect(cleared, isNull);
      },
    );

    test(
      'legacy tuition cache migrates without retaining identity fields',
      () async {
        const idCard = '430101200001011234';
        final preferences = await SharedPreferences.getInstance();
        const legacyKey = 'tuition_cache_v1:$idCard';
        await preferences.setString(
          legacyKey,
          jsonEncode({
            'idCard': idCard,
            'name': '张三',
            'unpaid': <Object>[],
            'paid': <Object>[],
            'updatedAt': DateTime(2026, 1, 1).toIso8601String(),
          }),
        );

        final cached = await TuitionCacheStore().read(
          idCard: idCard,
          name: '张三',
        );
        expect(cached, isNotNull);
        expect(cached!.name, '张三');
        expect(preferences.containsKey(legacyKey), isFalse);
        final newKey = preferences.getKeys().singleWhere(
          (key) => key.startsWith('tuition_cache_v1:'),
        );
        expect(newKey, isNot(contains(idCard)));
        final storedJson = preferences.getString(newKey)!;
        expect(storedJson, isNot(contains(idCard)));
        expect(storedJson, isNot(contains('张三')));
      },
    );
  });

  group('UI Rendering Tests', () {
    testWidgets('PhysicalFitnessPage renders correctly', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: PhysicalFitnessPage()));
      await tester.pump();

      expect(find.text('大学生体测查询'), findsOneWidget);
      expect(find.text('体测系统身份验证'), findsOneWidget);
      expect(find.text('学号'), findsOneWidget);
      expect(find.text('体测系统密码'), findsOneWidget);
      expect(find.text('记住学号与密码（本地安全加密）'), findsOneWidget);
      expect(find.text('查询体测成绩'), findsOneWidget);
    });

    testWidgets('TuitionPaymentPage renders correctly', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: TuitionPaymentPage()));
      await tester.pump();

      expect(find.text('学费与学杂费'), findsOneWidget);
      expect(find.text('学生身份核验'), findsOneWidget);
      expect(find.text('身份证号'), findsOneWidget);
      expect(find.text('姓名'), findsOneWidget);
      expect(find.text('记住身份证号与姓名（本地安全加密）'), findsOneWidget);
      expect(find.text('查询应缴费用'), findsOneWidget);
    });

    testWidgets(
      'native year selector shows cached history and never falls back for an empty year',
      (tester) async {
        const studentId = '2023010101';
        FlutterSecureStorage.setMockInitialValues({
          'fitness_student_id': studentId,
        });
        final service = _HistoryViewService();
        final scores = PhysicalFitnessResult(
          title: '体测成绩',
          message: '',
          years: [
            for (final (year, score) in [('2026', '91'), ('2025', '82')])
              PhysicalFitnessYearResult(
                yearLabel: year,
                standardScore: '--',
                bonusScore: '--',
                totalScore: score,
                level: '',
                metrics: const [],
              ),
          ],
          yearOptions: const [
            PhysicalFitnessYearOption(value: 'current', label: '2026年'),
            PhysicalFitnessYearOption(value: 'old', label: '2025年'),
            PhysicalFitnessYearOption(value: 'empty', label: '2024年'),
          ],
        );
        await FitnessCacheStore().write(studentId: studentId, result: scores);
        await tester.pumpWidget(
          MaterialApp(home: PhysicalFitnessPage(service: service)),
        );
        await tester.pumpAndSettle();
        expect(find.text('查询学年'), findsOneWidget);
        expect(find.text('91'), findsWidgets);

        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('2025年').last);
        await tester.pumpAndSettle();
        expect(find.text('82'), findsWidgets);
        expect(find.text('91'), findsNothing);

        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('2024年').last);
        await tester.pumpAndSettle();
        expect(service.requestedYears, ['empty']);
        expect(find.text('2024年'), findsOneWidget);
        expect(find.text('该学年暂无可核对的体测成绩'), findsOneWidget);
        expect(find.text('82'), findsNothing);
        expect(find.text('91'), findsNothing);
      },
    );
  });
}

class _HistoryViewService extends PhysicalFitnessService {
  final requestedYears = <String>[];

  @override
  bool get hasActiveSession => true;

  @override
  Future<PhysicalFitnessResult> loadYear(String year) async {
    requestedYears.add(year);
    return const PhysicalFitnessResult(
      title: '体测成绩',
      message: '学校没有返回该学年的成绩',
      years: [],
      yearOptions: [],
    );
  }
}

class DioAdapter {
  DioAdapter() {
    dio.httpClientAdapter = _Adapter(this);
  }

  final dio = Dio();
  final requests = <RequestOptions>[];
  final _responses = <(bool Function(RequestOptions), Object)>[];

  void enqueue(
    bool Function(RequestOptions) matches,
    Map<String, dynamic> response,
  ) {
    _responses.add((matches, response));
  }

  void enqueueRaw(bool Function(RequestOptions) matches, String response) {
    _responses.add((matches, response));
  }
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.owner);

  final DioAdapter owner;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    owner.requests.add(options);
    final index = owner._responses.indexWhere((item) => item.$1(options));
    if (index < 0) {
      return ResponseBody.fromString(
        '{"success":false,"msg":"unexpected request"}',
        500,
      );
    }
    final response = owner._responses.removeAt(index).$2;
    if (response is String) {
      return ResponseBody.fromString(
        response,
        200,
        headers: {
          Headers.contentTypeHeader: ['text/html; charset=utf-8'],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode(response),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }
}
