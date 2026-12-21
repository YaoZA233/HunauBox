import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smart_hunan_agri/providers/exam_provider.dart';
import 'package:smart_hunan_agri/pages/exam_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('ExamPage renders empty state when no exams', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [examProvider.overrideWith((ref) => _FakeExamNotifier([]))],
        child: const MaterialApp(home: ExamPage()),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('考试安排'), findsOneWidget);
    expect(find.text('暂无本学期考试安排'), findsOneWidget);
    expect(find.text('添加考试'), findsWidgets);
  });

  testWidgets('ExamPage renders exam cards correctly', (tester) async {
    final futureDate = DateTime.now().add(const Duration(days: 3));
    final sampleExams = [
      ExamScheduleModel(
        id: 'exam_1',
        title: '大学英语期末考试',
        courseName: '大学英语',
        time: futureDate,
        status: '进行中',
        location: '十教南204',
        remarks: '自带准考证',
        isManual: true,
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          examProvider.overrideWith((ref) => _FakeExamNotifier(sampleExams)),
        ],
        child: const MaterialApp(home: ExamPage()),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('大学英语'), findsOneWidget);
    expect(find.text('进行中'), findsOneWidget);
    expect(find.text('十教南204'), findsOneWidget);
    expect(find.text('自带准考证'), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
  });

  testWidgets('按日期排序，同组时间不重复日期，保留跨日结束日期', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          examProvider.overrideWith(
            (ref) => _FakeExamNotifier([
              ExamScheduleModel(
                id: 'b',
                isManual: true,
                title: '第二天考试',
                time: DateTime(2099, 12, 22, 9),
              ),
              ExamScheduleModel(
                id: 'a',
                isManual: true,
                title: '线上考试',
                time: DateTime(2099, 12, 21, 8),
                endTime: DateTime(2099, 12, 22, 17),
              ),
              ExamScheduleModel(
                id: 'a2',
                isManual: true,
                title: '笔试',
                time: DateTime(2099, 12, 21, 10),
              ),
            ]),
          ),
        ],
        child: const MaterialApp(home: ExamPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2 场'), findsOneWidget);
    expect(find.text('08:00 – 12月22日 17:00'), findsOneWidget);
    expect(find.text('10:00'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('线上考试')).dy,
      lessThan(tester.getTopLeft(find.text('第二天考试')).dy),
    );
  });
}

class _FakeExamNotifier
    extends StateNotifier<AsyncValue<List<ExamScheduleModel>>>
    implements ExamNotifier {
  _FakeExamNotifier(List<ExamScheduleModel> initial)
    : super(AsyncValue.data(initial));

  @override
  Future<void> pruneExpiredManualExams() async {}

  @override
  Future<void> refresh() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
