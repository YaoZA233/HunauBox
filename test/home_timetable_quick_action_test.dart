import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_hunan_agri/pages/home_page.dart';
import 'package:smart_hunan_agri/pages/timetable_page.dart';
import 'package:smart_hunan_agri/services/quick_action_store.dart';
import 'package:smart_hunan_agri/widgets/app_ui_kit.dart';
import 'package:smart_hunan_agri/widgets/weather_widgets.dart';

const _quickActions = [
  'timetable',
  'exam',
  'score',
  'empty_classroom',
  'library_books',
  'library_borrowing',
  'campus_card_recharge',
  'payment_code',
];

Future<void> _pumpHome(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  final directory = Directory(
    '${Directory.systemTemp.path}/hunaubox_home_test_$pid',
  );
  directory.createSync(recursive: true);
  File(
    '${directory.path}/quick_actions.json',
  ).writeAsStringSync(jsonEncode(_quickActions));
  QuickActionStore.instance.selectedIds.value = List.of(_quickActions);
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async => directory.path,
  );
  addTearDown(() async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
    directory.deleteSync(recursive: true);
  });

  await tester.pumpWidget(
    const ProviderScope(
      child: MaterialApp(home: Scaffold(body: HomePage())),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('快捷服务的整张卡片都可点击', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 88,
              height: 120,
              child: AppServiceItem(
                icon: Icons.calendar_month_outlined,
                label: '课程表',
                onTap: () => tapped = true,
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tapAt(
      tester.getTopLeft(find.byType(AppServiceItem)) + const Offset(44, 112),
    );
    expect(tapped, isTrue);
  });

  testWidgets('快捷服务名称允许换行且同一行图标保持对齐', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 76,
                  height: 96,
                  child: AppServiceItem(
                    icon: Icons.credit_card_outlined,
                    label: '校园卡',
                  ),
                ),
                SizedBox(
                  width: 76,
                  height: 96,
                  child: AppServiceItem(
                    icon: Icons.add_card_outlined,
                    label: '校园卡充值',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final label = tester.widget<Text>(find.text('校园卡充值'));
    expect(label.maxLines, 2);
    expect(label.overflow, TextOverflow.ellipsis);
    expect(
      tester.getTopLeft(find.byIcon(Icons.credit_card_outlined)).dy,
      tester.getTopLeft(find.byIcon(Icons.add_card_outlined)).dy,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('首页问候语在窄屏和大字号下保持单行并自动缩放', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(child: WeatherGreeting(realName: '姚政安')),
                  SizedBox(width: 12),
                  Icon(Icons.person),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final greeting = find.byType(WeatherGreeting);
    final text = tester.widget<Text>(
      find.descendant(of: greeting, matching: find.byType(Text)),
    );
    expect(text.maxLines, 1);
    expect(
      find.ancestor(of: find.byType(Text), matching: find.byType(FittedBox)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('首页快捷服务在窄屏和大字号下为名称预留高度', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await _pumpHome(tester);
    final action = find.text('校园卡充值');
    await tester.ensureVisible(action);
    await tester.pump();

    final grid = tester.widget<GridView>(find.byType(GridView).first);
    final delegate =
        grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(delegate.mainAxisExtent, greaterThan(110));
    expect(tester.takeException(), isNull);
  });

  testWidgets('未登录点击首页主卡片导入课表可打开本地课表', (tester) async {
    await _pumpHome(tester);

    final timetableEntry = find.text('导入课表');
    expect(timetableEntry, findsOneWidget);
    await tester.tap(timetableEntry);
    await tester.pumpAndSettle();

    expect(find.byType(TimetablePage), findsOneWidget);
    expect(find.text('我的课表'), findsOneWidget);
    // The page exposes the local recovery menu without requiring a login.
    expect(find.byTooltip('课表功能'), findsOneWidget);
  });

  testWidgets('未登录点击快捷课表入口可打开本地课表', (tester) async {
    await _pumpHome(tester);

    final timetableActions = find.text('课程表');
    expect(timetableActions, findsOneWidget);
    await tester.ensureVisible(timetableActions);
    await tester.tap(timetableActions);
    await tester.pumpAndSettle();

    expect(find.byType(TimetablePage), findsOneWidget);
    expect(find.byTooltip('课表功能'), findsOneWidget);
  });

  testWidgets('未登录点击其他校园服务仍要求认证', (tester) async {
    await _pumpHome(tester);

    final examAction = find.text('考试安排');
    expect(examAction, findsOneWidget);
    await tester.ensureVisible(examAction);
    await tester.tap(examAction);
    await tester.pumpAndSettle();

    expect(find.byType(TimetablePage), findsNothing);
    expect(find.text('欢迎登录'), findsOneWidget);
  });
}
