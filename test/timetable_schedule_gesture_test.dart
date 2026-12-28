import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:smart_hunan_agri/pages/timetable_schedule_page.dart';
import 'package:smart_hunan_agri/providers/exam_provider.dart';
import 'package:smart_hunan_agri/providers/homework_provider.dart';
import 'package:smart_hunan_agri/providers/weather_provider.dart';
import 'package:smart_hunan_agri/services/schedule_repository.dart';
import 'package:smart_hunan_agri/services/weather_service.dart';

void main() {
  final initial = DateTime(2025, 5, 14);
  setUp(() async => SharedPreferences.setMockInitialValues({}));

  Future<void> mount(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          homeworkProvider.overrideWith((ref) => HomeworkNotifier(ref)),
          examProvider.overrideWith((ref) => ExamNotifier(ref)),
          weatherServiceProvider.overrideWith((ref) => WeatherService()),
          weatherLocationServiceProvider.overrideWith(
            (ref) => WeatherLocationService(),
          ),
        ],
        child: MaterialApp(home: TimetableSchedulePage(initialDate: initial)),
      ),
    );
    await tester.pumpAndSettle();
  }

  String dateText(DateTime date) =>
      '${date.month}月${date.day}日 · 星期${'一二三四五六日'[date.weekday - 1]}';

  Future<void> swipe(WidgetTester tester, Offset offset) async {
    await tester.fling(find.byType(PageView), offset, 1200);
    await tester.pumpAndSettle();
  }

  testWidgets('swipe left advances to next day', (tester) async {
    await mount(tester);
    await swipe(tester, const Offset(-400, 0));
    expect(
      find.text(dateText(initial.add(const Duration(days: 1)))),
      findsOneWidget,
    );
  });

  testWidgets('swipe right returns to previous day', (tester) async {
    await mount(tester);
    await swipe(tester, const Offset(400, 0));
    expect(
      find.text(dateText(initial.subtract(const Duration(days: 1)))),
      findsOneWidget,
    );
  });

  testWidgets('repeated horizontal swipes can return to the anchor day', (
    tester,
  ) async {
    await mount(tester);
    await swipe(tester, const Offset(-400, 0));
    await swipe(tester, const Offset(-400, 0));
    expect(
      find.text(dateText(initial.add(const Duration(days: 2)))),
      findsOneWidget,
    );
    await swipe(tester, const Offset(400, 0));
    await swipe(tester, const Offset(400, 0));
    expect(find.text(dateText(initial)), findsOneWidget);
  });

  testWidgets('time range stays on one line on a narrow screen', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'personal_schedule_${ScheduleRepository.dateKey(initial)}',
      ['{"title":"Event","start":"09:00","end":"10:40","type":"Test"}'],
    );
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await mount(tester);
    final time = tester.widget<Text>(find.text('09:00–10:40'));
    expect(time.maxLines, 1);
    expect(time.softWrap, isFalse);
    expect(tester.takeException(), isNull);
  });
}
