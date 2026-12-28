import 'dart:async';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_hunan_agri/pages/profile_page.dart';
import 'package:smart_hunan_agri/pages/student_info_page.dart';
import 'package:smart_hunan_agri/providers/campus_api_provider.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('identity card opens student info page', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [campusApiProvider.overrideWithValue(_FakeCampusApi())],
        child: MaterialApp(
          home: ProfilePage(
            realName: '张三',
            studentId: '20240001',
            onLogout: () {},
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('profile-student-info-card')));
    await tester.pumpAndSettle();
    expect(find.byType(StudentInfoPage), findsOneWidget);
    expect(find.text('班级甲'), findsOneWidget);
    expect(find.text('本科'), findsOneWidget);
  });

  testWidgets('all profile fields render after API success', (tester) async {
    await tester.pumpWidget(_app(_FakeCampusApi()));
    await tester.pumpAndSettle();
    for (final value in [
      '20240001',
      '张三',
      '女',
      '2005-02-03',
      '班级甲',
      '专业乙',
      '学院丙',
      '本科',
      '2024',
    ]) {
      expect(find.text(value), findsOneWidget);
    }
  });

  testWidgets('cached profile is shown on reopen without another request', (
    tester,
  ) async {
    final api = _FakeCampusApi();
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    expect(find.text('班级甲'), findsOneWidget);
    expect(api.calls, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    expect(find.text('班级甲'), findsOneWidget);
    expect(api.calls, 1);
  });

  testWidgets('loading and safe retry error are shown', (tester) async {
    final pending = Completer<void>();
    final api = _FakeCampusApi(fail: true, pending: pending);
    await tester.pumpWidget(_app(api));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    pending.complete();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('学籍信息暂时无法加载，请检查网络后重试。'), findsOneWidget);
    expect(find.textContaining('cookie'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('student-info-retry')));
    await tester.pumpAndSettle();
    expect(api.calls, 2);
  });

  testWidgets('mismatched account profile is rejected', (tester) async {
    await tester.pumpWidget(_app(_FakeCampusApi(id: '999')));
    await tester.pumpAndSettle();
    expect(find.text('张三'), findsNothing);
    expect(find.text('学籍信息暂时无法加载，请检查网络后重试。'), findsOneWidget);
  });
}

Widget _app(CampusApi api) => ProviderScope(
  overrides: [campusApiProvider.overrideWithValue(api)],
  child: const MaterialApp(
    home: StudentInfoPage(realName: '张三', studentId: '20240001'),
  ),
);

class _FakeCampusApi extends Fake implements CampusApi {
  _FakeCampusApi({this.fail = false, this.id = '20240001', this.pending});
  final bool fail;
  final String id;
  final Completer<void>? pending;
  int calls = 0;
  @override
  StudentProfileGateway get studentProfile => _Gateway(this);
}

class _Gateway extends Fake implements StudentProfileGateway {
  _Gateway(this.owner);
  final _FakeCampusApi owner;
  @override
  Future<StudentProfile> fetchStudentProfile() async {
    owner.calls++;
    if (owner.pending != null && !owner.pending!.isCompleted) {
      await owner.pending!.future;
    }
    if (owner.fail) throw Exception('private auth detail must not appear');
    return StudentProfile(
      studentId: owner.id,
      name: '张三',
      gender: '女',
      dateBirth: '2005-02-03',
      className: '班级甲',
      majorName: '专业乙',
      academy: '学院丙',
      trainingLevel: '本科',
      inGrade: '2024',
    );
  }
}
