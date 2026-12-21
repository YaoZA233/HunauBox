import 'package:chilleast_core/chilleast_core.dart';
import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:smart_hunan_agri/pages/electricity_recharge_page.dart';
import 'package:smart_hunan_agri/providers/campus_api_provider.dart';

const _originalRoom = SavedElectricityRoom(
  areaName: '芷兰',
  buildingName: '1栋',
  roomId: '101',
  roomName: '101室',
  mertype: 'yk',
);
const _secondRoom = SavedElectricityRoom(
  areaName: '芷兰',
  buildingName: '1栋',
  roomId: '202',
  roomName: '202室',
  mertype: 'yk',
);

class _NoopElectricityDelegate extends ElectricitySessionDelegate {
  @override
  String? get openid => null;

  @override
  Future<String?> ensureAuthenticated({bool force = false}) async => null;
}

class RoomSelectionService implements ElectricityGateway {
  RoomSelectionService()
    : _store = ElectricityGatewayImpl(
        dio: Dio(),
        sessionDelegate: _NoopElectricityDelegate(),
        keyValueStore: SharedPreferencesKeyValueStore(),
      );

  final ElectricityGatewayImpl _store;
  int areaCalls = 0;
  bool failBalance = false;
  bool failNextRoomSave = false;
  Future<List<ElectricityRoom>>? delayedRooms;
  Completer<void>? pendingSave;

  @override
  Future<SavedElectricityRoom?> getSavedRoom({int slot = 0}) =>
      _store.getSavedRoom(slot: slot);

  @override
  Future<void> saveSavedRoom(SavedElectricityRoom room, {int slot = 0}) async {
    if (pendingSave != null) await pendingSave!.future;
    if (failNextRoomSave) {
      failNextRoomSave = false;
      throw StateError('room save failed');
    }
    await _store.saveSavedRoom(room, slot: slot);
  }

  @override
  Future<ElectricityBalance?> getSavedBalance({int slot = 0}) =>
      _store.getSavedBalance(slot: slot);

  @override
  Future<void> saveSavedBalance(ElectricityBalance info, {int slot = 0}) =>
      _store.saveSavedBalance(info, slot: slot);

  @override
  Future<void> clearSavedBalance({int slot = 0}) =>
      _store.clearSavedBalance(slot: slot);

  @override
  Future<List<ElectricityArea>> getAreas() async {
    areaCalls++;
    return [ElectricityArea(id: '芷兰', name: '芷兰')];
  }

  @override
  Future<List<ElectricityBuilding>> getBuildings(String areaName) async => [
    ElectricityBuilding(id: '1栋', name: '1栋'),
  ];

  @override
  Future<List<ElectricityRoom>> getRooms(
    String areaName,
    String buildingName,
  ) async => delayedRooms ?? availableRooms;

  static final availableRooms = [
    ElectricityRoom(id: '101', name: '101室', mertype: 'yk'),
    ElectricityRoom(id: '202', name: '202室', mertype: 'yk'),
  ];

  @override
  Future<ElectricityBalanceInfo> getBalance({
    required String areaName,
    required String buildingName,
    required String roomId,
    required String mertype,
    int? slot,
  }) async {
    if (failBalance) throw Exception('服务暂不可用');
    return ElectricityBalanceInfo(balance: roomId == '202' ? '28.00' : '10.00');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<GlobalKey<NavigatorState>> openRoomPage(
  WidgetTester tester,
  RoomSelectionService service,
) async {
  final navigatorKey = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigatorKey,
      home: const Scaffold(body: Text('概览')),
    ),
  );
  navigatorKey.currentState!.push(
    MaterialPageRoute<void>(
      builder: (_) => ElectricityRechargePage(roomSlot: 1, service: service),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  return navigatorKey;
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({'user': 'student'}));
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'saved_electricity_room': jsonEncode(_originalRoom.toJson()),
    }),
  );
  test('existing callers default to the original room slot', () {
    expect(const ElectricityRechargePage().roomSlot, 0);
  });

  test('the second overview entry can select its own room slot', () {
    expect(const ElectricityRechargePage(roomSlot: 1).roomSlot, 1);
  });

  testWidgets('第二槽位恢复自己的房间，切换房间不改动第一槽位', (tester) async {
    final service = RoomSelectionService();
    await service.saveSavedRoom(_secondRoom, slot: 1);
    await openRoomPage(tester, service);
    await tester.pumpAndSettle();
    expect(find.text('28.00 元'), findsOneWidget);
    expect(service.areaCalls, 0);
    await tester.tap(find.text('更换房间'));
    await tester.pumpAndSettle();
    expect(service.areaCalls, 1);
    final roomDropdown = find.byType(DropdownButtonFormField<String>).last;
    await Scrollable.ensureVisible(tester.element(roomDropdown), alignment: .4);
    await tester.pumpAndSettle();
    await tester.tap(roomDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('101室').last);
    await tester.pumpAndSettle();
    expect((await service.getSavedRoom(slot: 1))?.roomId, '101');
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('saved_electricity_room'),
      jsonEncode(_originalRoom.toJson()),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('刷新失败仍保留同一宿舍的余额并提示缓存状态', (tester) async {
    final service = RoomSelectionService();
    await service.saveSavedRoom(_secondRoom, slot: 1);
    await openRoomPage(tester, service);
    await tester.pumpAndSettle();
    service.failBalance = true;
    await tester.tap(find.byTooltip('刷新电费余额'));
    await tester.pumpAndSettle();
    expect(find.text('28.00 元'), findsOneWidget);
    expect(find.text('更新失败，显示上次余额'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final afterDisposal in [false, true]) {
    testWidgets('返回后到达的房间列表不再保存选择，已销毁=$afterDisposal', (tester) async {
      final rooms = Completer<List<ElectricityRoom>>();
      final service = RoomSelectionService()..delayedRooms = rooms.future;
      final navigator = await openRoomPage(tester, service);
      await navigator.currentState!.maybePop();
      if (afterDisposal) await tester.pumpAndSettle();
      rooms.complete(RoomSelectionService.availableRooms);
      await tester.pumpAndSettle();
      expect(find.text('概览'), findsOneWidget);
      expect(await service.getSavedRoom(slot: 1), isNull);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('保存房间失败后可重试，返回状态不会永久锁定', (tester) async {
    final service = RoomSelectionService()..failNextRoomSave = true;
    final navigator = await openRoomPage(tester, service);
    await tester.pumpAndSettle();
    expect(find.byType(ElectricityRechargePage), findsOneWidget);
    expect(await service.getSavedRoom(slot: 1), isNull);

    final roomDropdown = find.byType(DropdownButtonFormField<String>).last;
    await tester.tap(roomDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('202室').last);
    await tester.pumpAndSettle();
    expect((await service.getSavedRoom(slot: 1))?.roomId, '202');

    await navigator.currentState!.maybePop();
    await tester.pumpAndSettle();
    expect(find.byType(ElectricityRechargePage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('返回会等第二槽位的当前保存完成', (tester) async {
    final save = Completer<void>();
    final service = RoomSelectionService()..pendingSave = save;
    final navigator = await openRoomPage(tester, service);
    await navigator.currentState!.maybePop();
    await tester.pump();
    expect(find.byType(ElectricityRechargePage), findsOneWidget);
    expect(await service.getSavedRoom(slot: 1), isNull);
    save.complete();
    await tester.pumpAndSettle();
    expect(find.byType(ElectricityRechargePage), findsNothing);
    expect((await service.getSavedRoom(slot: 1))?.roomId, '101');
    expect(tester.takeException(), isNull);
  });

  for (final slot in [-1, 2]) {
    test('unsupported room slot $slot is rejected before opening the page', () {
      expect(
        () => ElectricityRechargePage(roomSlot: slot),
        throwsAssertionError,
      );
    });
  }
}
