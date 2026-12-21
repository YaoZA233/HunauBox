import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_hunan_agri/pages/sunshine_page.dart';

class _FakeSunshineGateway extends Fake implements SunshineGateway {
  bool renewalSucceeds = true;
  String? submitError;
  int writes = 0;

  @override
  Future<SunshineStatistics> fetchStatistics() async {
    if (!renewalSucceeds) {
      throw const CampusException('统一认证未能自动恢复，请重新登录', code: 'auth_failed');
    }
    return const SunshineStatistics('1', '0', '1');
  }

  @override
  Future<List<SunshineLetter>> fetchLetters() async {
    if (!renewalSucceeds) {
      throw const CampusException('统一认证未能自动恢复，请重新登录', code: 'auth_failed');
    }
    return const [
      SunshineLetter(
        id: '1',
        title: '测试诉求',
        department: '后勤处',
        type: '建议',
        date: '2026-12-01',
        status: '1',
      ),
    ];
  }

  @override
  Future<SunshineFormData> fetchForm() async {
    if (!renewalSucceeds) {
      throw const CampusException('统一认证未能自动恢复，请重新登录', code: 'auth_failed');
    }
    return const SunshineFormData(
      SunshineIdentity('20230001', '测试同学', '13800138000', 'test@hunau.edu.cn'),
      [SunshineDepartment('1', '后勤处')],
    );
  }

  @override
  Future<String> submit({
    required SunshineIdentity identity,
    required SunshineDepartment department,
    required String type,
    required String title,
    required String content,
    required String phone,
    required String email,
    required String finishTime,
  }) async {
    writes++;
    if (submitError != null) {
      throw CampusException(submitError!, code: 'submit_failed');
    }
    return 'ok';
  }
}

void main() {
  testWidgets('个人诉求先展示，可按需展开平台概况', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: SunshinePage(service: _FakeSunshineGateway())),
    );
    await tester.pumpAndSettle();
    expect(find.text('测试诉求'), findsOneWidget);
    expect(find.text('已办结 1'), findsNothing);
    await tester.tap(find.text('平台办理概况'));
    await tester.pumpAndSettle();
    expect(find.text('已办结 1'), findsOneWidget);
    expect(find.text('测试诉求'), findsOneWidget);
  });
  testWidgets('阳光表单加载失败可返回和重试，不停留在无限加载', (tester) async {
    final gateway = _FakeSunshineGateway()..renewalSucceeds = false;
    await tester.pumpWidget(
      MaterialApp(home: SunshineFormPage(service: gateway)),
    );
    await tester.pumpAndSettle();
    expect(find.text('提交诉求'), findsOneWidget);
    expect(find.text('重新加载'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    gateway.renewalSucceeds = true;
    await tester.tap(find.text('重新加载'));
    await tester.pumpAndSettle();
    expect(find.text('写下你想推动的改变'), findsOneWidget);
    expect(find.text('重新加载'), findsNothing);
  });

  testWidgets('阳光列表展示可操作的登录错误和重试入口', (tester) async {
    final gateway = _FakeSunshineGateway()..renewalSucceeds = false;
    await tester.pumpWidget(MaterialApp(home: SunshinePage(service: gateway)));
    await tester.pumpAndSettle();
    expect(find.textContaining('统一认证未能自动恢复'), findsOneWidget);
    gateway.renewalSucceeds = true;
    await tester.tap(find.text('重新加载'));
    await tester.pumpAndSettle();
    expect(find.text('测试诉求'), findsOneWidget);
  });

  testWidgets('提交返回手机号校验失败保留表单，不提示成功', (tester) async {
    final gateway = _FakeSunshineGateway()..submitError = '手机号或验证码校验失败，请检查后重试';
    await tester.pumpWidget(
      MaterialApp(home: SunshineFormPage(service: gateway)),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), '标题');
    await tester.enterText(find.byType(TextField).at(1), '具体内容');
    tester.testTextInput.hide();
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('确认提交'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('确认提交'));
    await tester.pumpAndSettle();
    expect(find.text('手机号或验证码校验失败，请检查后重试'), findsOneWidget);
    expect(find.text('诉求提交成功'), findsNothing);
    expect(find.text('确认提交'), findsOneWidget);
    expect(gateway.writes, 1);
  });
}
