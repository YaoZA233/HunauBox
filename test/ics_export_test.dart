import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_hunan_agri/models/timetable_adjustment.dart';
import 'package:smart_hunan_agri/utils/ics_generator.dart';
import 'package:smart_hunan_agri/utils/ics_parser.dart';

void main() {
  final course = CourseModel(
    id: 'course1',
    name: '植物,学;实验',
    teacher: '王老师',
    classroom: r'教室\A',
    weeks: '1-3(周)',
    periods: '1-2',
    dayOfWeek: 1,
    startPeriod: 1,
    endPeriod: 2,
  );
  final monday = DateTime(2026, 9, 7);

  test('exports valid escaped calendar text and reads it back', () {
    final ics = IcsGenerator.generate([course], monday);
    expect(ics, contains(r'SUMMARY:植物\,学\;实验'));
    expect(ics, contains(r'LOCATION:教室\\A'));
    expect(ics, contains(r'教师：王老师\n周次：第1-3周'));
    expect(ics, matches(RegExp(r'DTSTAMP:\d{8}T\d{6}Z\r\n')));
    final parsed = IcsParser.parse(ics).single;
    expect(parsed.name, course.name);
    expect(parsed.classroom, course.classroom);
    expect(parsed.teacher, course.teacher);
    expect(parsed.weeks, '1-3(周)');
  });

  test('export includes moved occurrences and excludes cancelled ones', () {
    final adjustments = [
      const TimetableAdjustment(
        id: 'a',
        courseId: 'course1',
        sourceWeek: 1,
        sourceDay: 1,
        targetWeek: 2,
        targetDay: 3,
        targetStartPeriod: 3,
        targetEndPeriod: 4,
      ),
      const TimetableAdjustment(
        id: 'b',
        courseId: 'course1',
        sourceWeek: 2,
        sourceDay: 1,
        targetWeek: 2,
        targetDay: 1,
        targetStartPeriod: 1,
        targetEndPeriod: 2,
        cancelled: true,
      ),
    ];
    final ics = IcsGenerator.generate(
      [course],
      monday,
      adjustments: adjustments,
    );
    expect(RegExp('BEGIN:VEVENT').allMatches(ics).length, 2);
    expect(ics, contains('DTSTART:20260916T100500'));
    expect(ics, contains('DTEND:20260916T114500'));
    expect(ics, contains('DTSTART:20260921T080000'));
    expect(ics, isNot(contains('DTSTART:20260914T080000')));
  });
}
