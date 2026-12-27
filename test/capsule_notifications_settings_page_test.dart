import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_hunan_agri/pages/capsule_notifications_settings_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    const channel = MethodChannel('hunaubox/unified_capsule');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'capabilities':
          return {'supported': false};
        case 'configure':
        case 'refresh':
          return null;
        default:
          return null;
      }
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('hunaubox/unified_capsule'), null);
  });

  testWidgets('shows notification sections and disables unsupported capsule switches',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(
      home: CapsuleNotificationsSettingsPage(),
    ));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('通知偏好设置'), findsOneWidget);
    expect(find.text('当前设备不支持胶囊展示'), findsOneWidget);
    expect(find.byKey(const ValueKey('capsule-course')), findsOneWidget);
    final courseSwitch = tester.widget<SwitchListTile>(
      find.byKey(const ValueKey('capsule-course')),
    );
    expect(courseSwitch.onChanged, isNull);
    expect(find.text('系统设置'), findsNothing);
    expect(find.text('通知权限状态暂不可读取'), findsOneWidget);
    expect(find.text('Android 胶囊内容'), findsOneWidget);
    expect(find.text('这些开关只控制 Android 胶囊内容。课程、作业的本机提醒可在设置页单独管理。'), findsOneWidget);
  });

  testWidgets('long explanatory copy lays out on narrow large-text screen',
      (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.6)),
          child: child!,
        ),
        home: const CapsuleNotificationsSettingsPage(),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('已导入或同步到本机'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('已同步的校园活动时间与地点'), 300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('已同步的校园活动时间与地点'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
