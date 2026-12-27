import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_hunan_agri/services/course_notification_service.dart';
import 'package:smart_hunan_agri/services/course_notification_settings_store.dart';

class FakeNotifications implements FlutterLocalNotificationsPlugin {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  final displayed = <int, String?>{};
  final cancelled = <int>[];
  int shows = 0;
  bool failNextShow = false;

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async => true;

  @override
  Future<void> show({
    required int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails,
    String? payload,
  }) async {
    shows++;
    if (failNextShow) {
      failNextShow = false;
      throw StateError('test show failure');
    }
    displayed[id] = body;
  }

  @override
  Future<void> cancel({required int id, String? tag}) async {
    cancelled.add(id);
    displayed.remove(id);
  }
}

MessageModel message(String id, {String? title}) => MessageModel(
  idCode: id,
  title: title ?? id,
  content: '',
  createrName: '',
  sendTime: '',
  isRead: false,
  hasRedDot: false,
  countAll: 0,
  countRead: 0,
);
HomeworkModel homework(String id) => HomeworkModel(
  id: id,
  title: id,
  courseName: '课程',
  status: HomeworkStatus.pending,
  studentId: 'test',
  isManual: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('failed show is retried on the next refresh', () async {
    SharedPreferences.setMockInitialValues({});
    await CourseNotificationSettingsStore.instance.save(
      const CourseNotificationSettings(
        enabled: false,
        minutesBefore: 15,
        messageEnabled: true,
        homeworkEnabled: true,
      ),
    );
    final plugin = FakeNotifications()..failNextShow = true;
    final service = CourseNotificationService.forTesting(plugin);
    await service.notifyNewMessages([]);
    await service.notifyNewMessages([message('retry')]);
    expect(plugin.displayed, isEmpty);
    await service.notifyNewMessages([message('retry')]);
    expect(plugin.displayed.values, contains('retry'));
    expect(plugin.shows, 2);
  });

  test(
    'messages and homework deduplicate, persist dismissals, update changed content, and cancel',
    () async {
      SharedPreferences.setMockInitialValues({});
      await CourseNotificationSettingsStore.instance.save(
        const CourseNotificationSettings(
          enabled: false,
          minutesBefore: 15,
          messageEnabled: true,
          homeworkEnabled: true,
        ),
      );
      final plugin = FakeNotifications();
      final service = CourseNotificationService.forTesting(plugin);
      await service.notifyNewMessages([]);
      await service.notifyNewHomework([]);
      await Future.wait([
        service.notifyNewMessages([message('m'), message('m')]),
        service.notifyNewMessages([message('m')]),
        service.notifyNewHomework([homework('h'), homework('h')]),
        service.notifyNewHomework([homework('h')]),
      ]);
      expect(plugin.shows, 2);
      expect(plugin.displayed.length, 2);
      final messageId = plugin.displayed.entries
          .firstWhere((e) => e.value == 'm')
          .key;
      plugin.displayed.remove(messageId); // Simulate a system swipe.
      await service.notifyNewMessages([message('m')]);
      await service.notifyNewHomework([homework('h')]);
      expect(plugin.shows, 2);
      await service.notifyNewMessages([message('m'), message('new')]);
      expect(plugin.shows, 3);
      await service.notifyNewMessages([message('m', title: 'changed')]);
      expect(plugin.shows, 4);
      await service.notifyNewMessages([message('m', title: 'changed')]);
      expect(plugin.shows, 4);
      final persistedPlugin = FakeNotifications();
      final reloaded = CourseNotificationService.forTesting(persistedPlugin);
      await reloaded.notifyNewMessages([message('m', title: 'changed')]);
      await reloaded.notifyNewHomework([homework('h')]);
      expect(persistedPlugin.shows, 0);
      final visible = plugin.displayed.keys.toSet();
      await service.cancelNewMessageNotifications();
      await service.cancelNewHomeworkNotifications();
      expect(plugin.displayed, isEmpty);
      expect(plugin.cancelled.toSet(), containsAll(visible));
    },
  );
}
