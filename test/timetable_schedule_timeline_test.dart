import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_hunan_agri/pages/timetable_schedule_page.dart';
import 'package:smart_hunan_agri/services/schedule_repository.dart';

void main() {
  final date = DateTime(2025, 5, 14);
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'personal_schedule_${ScheduleRepository.dateKey(date)}': [
        '{"title":"早间","start":"09:00","type":"自定义"}',
        '{"title":"午间","start":"12:00","type":"考试"}',
        '{"title":"晚间","start":"20:00","type":"作业"}',
      ],
    });
  });

  testWidgets('groups toggle and next marker follows the clock', (
    tester,
  ) async {
    var now = DateTime(2025, 5, 14, 8, 59, 59);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: TimetableSchedulePage(initialDate: date, now: () => now),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final color = Theme.of(
      tester.element(find.text('09:00')),
    ).colorScheme.tertiary;
    expect(tester.widget<Text>(find.text('09:00')).style!.color, color);
    expect(find.byKey(const ValueKey('next-timeline-node')), findsOneWidget);
    now = DateTime(2025, 5, 14, 9, 0, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<Text>(find.text('12:00')).style!.color, color);
    await tester.tap(find.text('上午'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('早间'), findsNothing);
    expect(find.text('午间'), findsOneWidget);
    await tester.tap(find.text('上午'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('早间'), findsOneWidget);
    await tester.tap(find.text('下午'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('午间'), findsNothing);
    expect(find.text('晚间'), findsNothing);
    await tester.tap(find.text('下午'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('午间'), findsOneWidget);
  });
}
