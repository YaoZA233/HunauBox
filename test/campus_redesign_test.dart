import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:smart_hunan_agri/pages/help_feedback_page.dart';
import 'package:smart_hunan_agri/pages/timetable_page.dart';
import 'package:smart_hunan_agri/widgets/weekly_calendar_view.dart';

import 'timetable_adjustment_service_test.dart' show course;
import 'timetable_adjustment_widget_test.dart' show MemoryTimetableStorage;

void main() {
  testWidgets('帮助可搜索、展开回答、清除筛选', (tester) async {
    PackageInfo.setMockInitialValues(
      appName: 'Campus',
      packageName: 'test',
      version: '1.0.10',
      buildNumber: '1',
      buildSignature: '',
    );
    await tester.pumpWidget(const MaterialApp(home: HelpFeedbackPage()));
    await tester.enterText(find.byType(TextField), '临时调课');
    await tester.pumpAndSettle();
    expect(find.text('在哪里登录校园账号？'), findsNothing);
    await tester.tap(find.text('怎样临时调课或停课？'));
    await tester.pumpAndSettle();
    expect(find.textContaining('长按课程可带入'), findsOneWidget);
    await tester.tap(find.byTooltip('清除搜索'));
    await tester.pumpAndSettle();
    expect(find.text('在哪里登录校园账号？'), findsOneWidget);
  });

  testWidgets('周表同列按单个节次排布，点星期可切换到当天', (tester) async {
    final now = DateTime.now();
    final monday = DateTime(now.year, now.month, now.day - now.weekday + 1);
    final tuesday = DateTime(monday.year, monday.month, monday.day + 1);
    final storage = MemoryTimetableStorage(monday);
    storage.courses
      ..clear()
      ..addAll([
        course('第二节', day: 2, start: 2, end: 2),
        course('第一节', day: 2, start: 1, end: 1),
      ]);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(home: TimetablePage(storage: storage)),
      ),
    );
    await tester.pumpAndSettle();
    final first = tester.getTopLeft(find.text('第一节'));
    final second = tester.getTopLeft(find.text('第二节'));
    expect(first.dx, second.dx);
    expect(first.dy, lessThan(second.dy));
    await tester.tap(find.text('周二'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        '${tuesday.month}月${tuesday.day}日 · 星期${'一二三四五六日'[tuesday.weekday - 1]}',
      ),
      findsOneWidget,
    );
    expect(find.text('第二节'), findsOneWidget);
  });

  testWidgets('周表只把今天的空课日标成今天', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final today = DateUtils.dateOnly(DateTime.now());
    final monday = DateTime(
      today.year,
      today.month,
      today.day - today.weekday + 1,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeeklyCalendarView(courses: const [], firstWeekMonday: monday),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('今天没有安排课程'), findsOneWidget);
    expect(find.text('当天没有安排课程'), findsNWidgets(6));
  });

  testWidgets('周表课程名和教室完整展示，重叠课程可分别查看且窄屏不溢出', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.8)),
          child: child!,
        ),
        home: Scaffold(
          body: WeeklyCalendarView(
            courses: [
              course(
                '课程名称完整显示示例甲',
                start: 1,
                end: 2,
              ).copyWith(classroom: '农大综合实验楼A101教室'),
              course(
                '课程名称完整显示示例乙',
                start: 2,
                end: 3,
              ).copyWith(classroom: '农大综合实验楼B202教室'),
              course(
                '周表课程名完整显示验证',
                day: 4,
                start: 4,
                end: 4,
              ).copyWith(classroom: '综合楼农学实验室A208'),
            ],
            firstWeekMonday: DateTime.now(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('周表课程名完整显示验证'));
    expect(find.text('综合楼农学实验室A208'), findsOneWidget);
    await tester.ensureVisible(find.text('2 门课'));
    await tester.tap(find.text('2 门课'));
    await tester.pumpAndSettle();
    final overlapSheet = find.byType(BottomSheet);
    expect(
      find.descendant(of: overlapSheet, matching: find.text('课程名称完整显示示例甲')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: overlapSheet, matching: find.text('农大综合实验楼A101教室')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: overlapSheet, matching: find.text('课程名称完整显示示例乙')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: overlapSheet, matching: find.text('农大综合实验楼B202教室')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
