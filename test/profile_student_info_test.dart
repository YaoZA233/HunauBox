import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_hunan_agri/pages/profile_page.dart';
import 'package:smart_hunan_agri/pages/student_info_page.dart';
import 'package:smart_hunan_agri/providers/campus_api_provider.dart';

void main() {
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(StudentInfoPage), findsOneWidget);
    expect(find.text('班级甲'), findsOneWidget);
    expect(find.text('本科'), findsOneWidget);
  });

  testWidgets('all profile fields render after API success', (tester) async {
    await tester.pumpWidget(_app(_FakeCampusApi()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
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

  testWidgets('loading and safe retry error are shown', (tester) async {
    final api = _FakeCampusApi(fail: true);
    await tester.pumpWidget(_app(api));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(find.text('学籍信息暂时无法加载，请稍后重试。'), findsOneWidget);
    expect(find.textContaining('cookie'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('student-info-retry')));
    await tester.pump();
    expect(api.calls, 2);
  });

  testWidgets('mismatched account profile is rejected', (tester) async {
    await tester.pumpWidget(_app(_FakeCampusApi(id: '999')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(find.text('张三'), findsNothing);
    expect(find.text('学籍信息暂时无法加载，请稍后重试。'), findsOneWidget);
  });
}

Widget _app(CampusApi api) => ProviderScope(
  overrides: [campusApiProvider.overrideWithValue(api)],
  child: const MaterialApp(
    home: StudentInfoPage(realName: '张三', studentId: '20240001'),
  ),
);

class _FakeCampusApi extends Fake implements CampusApi {
  _FakeCampusApi({this.fail = false, this.id = '20240001'});
  final bool fail;
  final String id;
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
