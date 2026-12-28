import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_hunan_agri/services/schedule_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'reads legacy events and persists concurrent additions with notifications',
    () async {
      SharedPreferences.setMockInitialValues({
        'personal_schedule_2026-12-29': ['09:00|自定义|旧日程'],
      });
      final repo = ScheduleRepository.instance;
      var notifications = 0;
      void listener() => notifications++;
      repo.addListener(listener);
      final date = DateTime(2026, 12, 29);
      await Future.wait([
        repo.add(
          const ScheduleEntry(
            title: '组会',
            date: '2026-12-29',
            start: '14:00',
            type: '自定义',
            end: '15:00',
            description: '讨论',
          ),
        ),
        repo.add(
          const ScheduleEntry(
            title: '其他|事项',
            date: '2026-12-29',
            start: '16:00',
            type: '作业',
          ),
        ),
      ]);
      final entries = await repo.read(date);
      expect(entries.map((e) => e.title), ['旧日程', '组会', '其他|事项']);
      expect(entries[1].end, '15:00');
      expect(entries[1].description, '讨论');
      expect(notifications, 2);
      repo.removeListener(listener);
    },
  );

  test('removes one matching event and keeps other events', () async {
    SharedPreferences.setMockInitialValues({
      'personal_schedule_2026-12-30': [
        '09:00|自定义|旧日程',
        '{"title":"保留","date":"2026-12-30","start":"10:00","type":"自定义"}',
      ],
    });
    final repo = ScheduleRepository.instance;
    await repo.remove(
      const ScheduleEntry(
        title: '旧日程',
        date: '2026-12-30',
        start: '09:00',
        type: '自定义',
      ),
    );
    final entries = await repo.read(DateTime(2026, 12, 30));
    expect(entries.map((entry) => entry.title), ['保留']);
  });
}
