import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_hunan_agri/services/balance_insights_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'records valid daily snapshots separately for accounts and rooms',
    () async {
      var account = 'first';
      var date = DateTime(2026, 1, 1);
      final service = BalanceInsightsService(
        readAccount: () async => account,
        clock: () => date,
      );
      final first = (await service.account())!;
      final roomA = service.roomKey('a', 'b', '1', 'yk');
      final roomB = service.roomKey('a', 'b', '2', 'yk');
      await service.recordCard('¥12.30');
      await service.recordCard('11元');
      await service.recordCard('余额未知');
      await service.recordElectricity(roomA, '35');
      date = date.add(const Duration(days: 1));
      await service.recordCard('10');
      account = 'second';
      await service.recordCard('9');
      expect((await service.history(first, 'card')).map((p) => p.amount), [
        11,
        10,
      ]);
      expect(
        (await service.history(first, 'electricity_$roomA')).single.amount,
        35,
      );
      expect(await service.history(first, 'electricity_$roomB'), isEmpty);
      expect(
        (await service.history(
          (await service.account())!,
          'card',
        )).single.amount,
        9,
      );
    },
  );

  test(
    'damaged snapshots are ignored and do not block future records',
    () async {
      final service = BalanceInsightsService(
        readAccount: () async => 'student',
        clock: () => DateTime(2026, 1, 2),
      );
      final account = (await service.account())!;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('balance_history_${account}_card', [
        '{"time":"2026-01-01T00:00:00.000","amount":12}',
        'damaged snapshot',
        '{"time":"2026-01-02T08:00:00.000","amount":"invalid"}',
      ]);

      await service.recordCard('9.50');

      final history = await service.history(account, 'card');
      expect(history.map((point) => point.amount), [12, 9.5]);
      expect(history.map((point) => point.time.day), [1, 2]);
    },
  );

  test('alert is retried after failure and rearmed after recovery', () async {
    var attempts = 0;
    final service = BalanceInsightsService(
      readAccount: () async => 'student',
      sendAlert: (_) async {
        attempts++;
        if (attempts == 1) throw StateError('notification failed');
      },
    );
    final account = (await service.account())!;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('balance_alert_${account}_enabled', true);
    await prefs.setDouble('balance_alert_${account}_threshold', 20);
    await expectLater(service.recordCard('20'), throwsStateError);
    await service.recordCard('19');
    await service.recordCard('18');
    expect(attempts, 2);
    await service.recordCard('21');
    await service.recordCard('20');
    expect(attempts, 3);
  });
}
