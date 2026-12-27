import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:logger/logger.dart';
import 'package:chilleast_core/chilleast_core.dart';
import '../utils/ics_parser.dart';
import 'course_notification_settings_store.dart';
import 'course_schedule_service.dart';
import 'homework_storage.dart';
import 'timetable_storage.dart';
import 'live_course_service.dart';

class CourseNotificationService with WidgetsBindingObserver {
  CourseNotificationService._(this._notifications);
  @visibleForTesting
  CourseNotificationService.forTesting(
    FlutterLocalNotificationsPlugin notifications,
  ) : this._(notifications);
  static final instance = CourseNotificationService._(
    FlutterLocalNotificationsPlugin(),
  );
  static const _channelId = 'course_reminders';
  static const _messageChannelId = 'message_updates';
  static const _homeworkChannelId = 'homework_updates';
  static const _homeworkDeadlineChannelId = 'homework_deadlines';
  static const _maxScheduledNotifications = 60;
  static const _homeworkNotificationStartId = 1001;
  static const _seenMessagesKey = 'notification_seen_message_ids';
  static const _seenHomeworkKey = 'notification_seen_homework_ids';
  static const _shownMessagesKey = 'notification_shown_message_ids';
  static const _shownHomeworkKey = 'notification_shown_homework_ids';
  final FlutterLocalNotificationsPlugin _notifications;
  final Map<int, Timer> _foregroundTimers = <int, Timer>{};
  final Logger _logger = Logger();
  bool _initialized = false;
  bool _isForeground = false;
  bool _observerRegistered = false;
  bool _isRescheduling = false;
  DateTime? _lastReschedule;
  Future<void> _scheduleOperation = Future<void>.value();

  Future<void> initialize() async {
    if (_initialized) return;
    tz.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Shanghai'));
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );
    await _notifications.initialize(settings: settings);
    _isForeground =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (!_observerRegistered) {
      WidgetsBinding.instance.addObserver(this);
      _observerRegistered = true;
    }
    _initialized = true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_isForeground == foreground) return;
    _isForeground = foreground;
    _logger.i(
      'App lifecycle changed: ${foreground ? "foreground" : "background"}',
    );

    // 避免频繁重新调度：只在必要时重新调度
    // 从后台返回前台时，检查是否需要重新调度
    if (foreground) {
      _runLifecycleTask('sync live course', LiveCourseService.instance.sync);
      final now = DateTime.now();
      // 如果上次调度超过30分钟或从未调度过，则重新调度
      if (_lastReschedule == null ||
          now.difference(_lastReschedule!) > const Duration(minutes: 30)) {
        _logger.i(
          'Rescheduling notifications on foreground (last schedule: $_lastReschedule)',
        );
        _runLifecycleTask('reschedule notifications', rescheduleIfEnabled);
      }
    }
  }

  void _runLifecycleTask(String name, Future<void> Function() task) {
    unawaited(() async {
      try {
        await task();
      } catch (error, stackTrace) {
        _logger.e(
          'Lifecycle task failed: $name',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }());
  }

  Future<bool> requestPermission() async {
    await initialize();
    _logger.i('Requesting notification permissions');
    final android = _notifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    // 先请求精确闹钟权限（Android 12+必需）
    if (android != null) {
      final exactAlarmPermission = await android.requestExactAlarmsPermission();
      _logger.i('Exact alarm permission: $exactAlarmPermission');

      // 再请求通知权限
      final notificationPermission = await android
          .requestNotificationsPermission();
      _logger.i('Notification permission: $notificationPermission');

      if (notificationPermission == true) {
        return true;
      }
    }

    final ios = _notifications
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      final iosGranted = await ios.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      _logger.i('iOS permission: $iosGranted');
      return iosGranted ?? false;
    }

    return false;
  }

  Future<void> rescheduleIfEnabled() {
    return _enqueueSchedule(() async {
      if (_isRescheduling) {
        _logger.w('Already rescheduling, skipping duplicate call');
        return;
      }

      _isRescheduling = true;
      try {
        final store = CourseNotificationSettingsStore.instance;
        await store.load();
        final settings = store.settings.value;
        await LiveCourseService.instance.sync();
        _logger.i(
          'Reschedule: course=${settings.enabled}, homework=${settings.homeworkDeadlineEnabled}',
        );

        if (!settings.enabled && !settings.homeworkDeadlineEnabled) {
          await initialize();
          await _cancelScheduledNotifications();
          _cancelForegroundTimers();
          _logger.i('All notifications disabled, cancelled all schedules');
          return;
        }
        await _rescheduleInternal(settings);
        _lastReschedule = DateTime.now();
      } finally {
        _isRescheduling = false;
      }
    });
  }

  Future<void> reschedule({required int minutesBefore}) {
    return _enqueueSchedule(() async {
      final store = CourseNotificationSettingsStore.instance;
      await store.load();
      await _rescheduleInternal(
        store.settings.value.copyWith(
          minutesBefore: _validMinutes(minutesBefore),
        ),
      );
      await LiveCourseService.instance.sync();
    });
  }

  Future<void> cancelAll() {
    return _enqueueSchedule(() async {
      await initialize();
      await _cancelScheduledNotifications();
      _cancelForegroundTimers();
    });
  }

  Future<void> _rescheduleInternal(CourseNotificationSettings settings) async {
    await initialize();
    _logger.i('Internal reschedule starting...');
    await _cancelScheduledNotifications();
    _cancelForegroundTimers();

    int courseCount = 0;
    int homeworkCount = 0;

    if (settings.enabled) {
      courseCount = await _scheduleCourseReminders(settings.minutesBefore);
      _logger.i('Scheduled $courseCount course reminders');
    }

    if (settings.homeworkDeadlineEnabled) {
      homeworkCount = await _scheduleHomeworkDeadlineReminders(
        settings.homeworkMinutesBefore,
      );
      _logger.i('Scheduled $homeworkCount homework deadline reminders');
    }

    _logger.i(
      'Reschedule complete: $courseCount courses, $homeworkCount homework',
    );
  }

  Future<int> _scheduleCourseReminders(int minutesBefore) async {
    final storage = TimetableStorage();
    final metadata = await storage.readMetadata();
    final icsContent = await storage.readTimetable();
    final value = metadata?['firstWeekMonday'];
    if (icsContent == null || value is! String) {
      _logger.w('No timetable data found');
      return 0;
    }

    final monday = DateTime.tryParse(value);
    if (monday == null) {
      _logger.e('Invalid firstWeekMonday: $value');
      return 0;
    }

    final now = DateTime.now();
    final adjustments = await storage.readAdjustments();
    final occurrences = CourseScheduleService.upcomingOccurrences(
      courses: IcsParser.parse(icsContent),
      firstWeekMonday: monday,
      from: now.subtract(Duration(minutes: minutesBefore)),
      adjustments: adjustments,
      limit: _maxScheduledNotifications,
    );

    var id = 1;
    var scheduledCount = 0;

    for (final occurrence in occurrences) {
      final at = occurrence.start.subtract(Duration(minutes: minutesBefore));
      if (!at.isAfter(now)) continue;

      final classroom = occurrence.course.classroom.trim().isEmpty
          ? '待定教室'
          : occurrence.course.classroom;
      final success = await _scheduleNotification(
        id: id++,
        title: '下一节课：${occurrence.course.name}',
        body: '$minutesBefore分钟后在$classroom上课',
        scheduledAt: at,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            '上课提醒',
            channelDescription: '下一节课程开始前的提醒',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
      );

      if (success) scheduledCount++;
      if (id > _maxScheduledNotifications) break;
    }

    return scheduledCount;
  }

  Future<int> _scheduleHomeworkDeadlineReminders(int minutesBefore) async {
    final homework =
        await HomeworkStorage().readHomeworkList() ?? const <HomeworkModel>[];
    final now = DateTime.now();
    var id = _homeworkNotificationStartId;
    var scheduledCount = 0;

    for (final item in homework) {
      final deadline = item.endTime;
      if (item.status != HomeworkStatus.pending || deadline == null) continue;

      final at = deadline.subtract(Duration(minutes: minutesBefore));
      if (!at.isAfter(now)) continue;

      final subject = item.courseName.trim().isEmpty
          ? item.title
          : '${item.courseName}：${item.title}';
      final success = await _scheduleNotification(
        id: id++,
        title: '作业截止提醒',
        body: '$subject将在${_formatDateTime(deadline)}截止（提前$minutesBefore分钟提醒）',
        scheduledAt: at,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            _homeworkDeadlineChannelId,
            '作业截止提醒',
            channelDescription: '作业截止前的提醒',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
      );

      if (success) scheduledCount++;
      if (id >= _homeworkNotificationStartId + _maxScheduledNotifications) {
        break;
      }
    }

    return scheduledCount;
  }

  Future<bool> _scheduleNotification({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledAt,
    required NotificationDetails notificationDetails,
  }) async {
    final delay = scheduledAt.difference(DateTime.now());
    if (delay <= Duration.zero) {
      _logger.w('Notification $id scheduled in the past, skipping');
      return false;
    }

    _logger.d(
      'Scheduling notification $id: "$title" at $scheduledAt (in ${delay.inMinutes}m)',
    );

    // 仅使用系统调度器，避免 Timer 与系统闹钟各展示一次。

    final date = tz.TZDateTime.from(scheduledAt, tz.local);
    try {
      // 首先尝试使用精确闹钟模式（Android 12+）
      await _notifications.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: date,
        notificationDetails: notificationDetails,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
      _logger.d('Notification $id scheduled with exactAllowWhileIdle');
      return true;
    } catch (e) {
      _logger.w(
        'exactAllowWhileIdle failed for notification $id, trying inexact: $e',
      );
      try {
        // 降级到非精确模式
        await _notifications.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: date,
          notificationDetails: notificationDetails,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
        _logger.w(
          'Notification $id scheduled with inexactAllowWhileIdle (may be delayed)',
        );
        return true;
      } catch (e2, stack) {
        _logger.e(
          'Failed to schedule notification $id',
          error: e2,
          stackTrace: stack,
        );
        return false;
      }
    }
  }

  Future<void> notifyNewMessages(List<MessageModel> messages) async =>
      _notifyNewItems(
        ids: messages.map(_messageId).toList(),
        fingerprints: messages
            .map(
              (m) => _fingerprint([
                m.title,
                m.content,
                m.createrName,
                m.sendTime,
                m.isRead.toString(),
              ]),
            )
            .toList(),
        titleFor: (_) => '新校园通知',
        bodyFor: (i) => messages[i].title,
        preference: (s) => s.messageEnabled,
        seenKey: _seenMessagesKey,
        shownKey: _shownMessagesKey,
        channelId: _messageChannelId,
        channelName: '消息通知',
      );

  Future<void> notifyNewHomework(List<HomeworkModel> homework) async =>
      _notifyNewItems(
        ids: homework.map((item) => item.id).toList(),
        fingerprints: homework
            .map(
              (h) => _fingerprint([
                h.title,
                h.courseName,
                h.endTime?.toUtc().toIso8601String() ?? '',
                h.status.name,
              ]),
            )
            .toList(),
        titleFor: (_) => '新作业提醒',
        bodyFor: (i) {
          final item = homework[i];
          return item.courseName.isEmpty
              ? item.title
              : '${item.courseName}：${item.title}';
        },
        preference: (s) => s.homeworkEnabled,
        seenKey: _seenHomeworkKey,
        shownKey: _shownHomeworkKey,
        channelId: _homeworkChannelId,
        channelName: '作业通知',
      );

  Future<void> _notifyNewItems({
    required List<String> ids,
    required List<String> fingerprints,
    required String Function(int) titleFor,
    required String Function(int) bodyFor,
    required bool Function(CourseNotificationSettings) preference,
    required String seenKey,
    required String shownKey,
    required String channelId,
    required String channelName,
  }) => _enqueueSchedule(() async {
    await initialize();
    final store = CourseNotificationSettingsStore.instance;
    await store.load();
    final prefs = await SharedPreferences.getInstance();
    final previous = prefs.getStringList(seenKey);
    final versionsKey = '${seenKey}_versions';
    final encoded = prefs.getString(versionsKey);
    final versions = encoded == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(encoded) as Map);
    final legacy = previous?.toSet() ?? <String>{};
    final indexes = <int>[];
    final processed = <String>{};
    for (var i = 0; i < ids.length; i++) {
      final id = ids[i];
      if (id.isEmpty || !processed.add(id)) continue;
      final prior = versions[id];
      if (previous != null &&
          (prior != null ? prior != fingerprints[i] : !legacy.contains(id))) {
        indexes.add(i);
      }
    }
    // The first refresh and disabled categories establish a baseline without
    // notifying. Eligible updates are committed only after show succeeds.
    if (previous == null || !preference(store.settings.value)) {
      for (var i = 0; i < ids.length; i++) {
        if (ids[i].isEmpty) continue;
        versions[ids[i]] = fingerprints[i];
        legacy.add(ids[i]);
      }
      await prefs.setString(versionsKey, jsonEncode(versions));
      await prefs.setStringList(seenKey, legacy.toList());
      return;
    }
    for (final index in indexes.take(3)) {
      final lastId = prefs.getInt('notification_next_update_id') ?? 1000000;
      final id = lastId >= 0x7ffffffe ? 1000000 : lastId + 1;
      await prefs.setInt('notification_next_update_id', id);
      try {
        await _notifications.show(
          id: id,
          title: titleFor(index),
          body: bodyFor(index),
          notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails(
              channelId,
              channelName,
              channelDescription: channelName,
              importance: Importance.defaultImportance,
              priority: Priority.defaultPriority,
            ),
            iOS: const DarwinNotificationDetails(
              presentAlert: true,
              presentBadge: true,
              presentSound: true,
            ),
          ),
        );
      } catch (error, stackTrace) {
        _logger.e('Failed to show notification for ${ids[index]}', error: error, stackTrace: stackTrace);
        continue;
      }
      final shown = prefs.getStringList(shownKey) ?? const <String>[];
      final updated = <String>{...shown, '$id'}.toList();
      await prefs.setStringList(shownKey, updated);
      final itemId = ids[index];
      versions[itemId] = fingerprints[index];
      legacy.add(itemId);
      await prefs.setString(versionsKey, jsonEncode(versions));
      await prefs.setStringList(seenKey, legacy.toList());
    }
  });

  Future<void> cancelNewMessageNotifications() =>
      _enqueueSchedule(() => _cancelTrackedNotifications(_shownMessagesKey));

  Future<void> cancelNewHomeworkNotifications() =>
      _enqueueSchedule(() => _cancelTrackedNotifications(_shownHomeworkKey));

  Future<void> _cancelTrackedNotifications(String key) async {
    await initialize();
    final prefs = await SharedPreferences.getInstance();
    final ids = prefs.getStringList(key) ?? const <String>[];
    for (final value in ids) {
      final id = int.tryParse(value);
      if (id != null) await _notifications.cancel(id: id);
    }
    await prefs.remove(key);
  }

  String _fingerprint(List<String> fields) => sha256
      .convert(
        utf8.encode(
          jsonEncode(
            fields
                .map((value) => value.trim().replaceAll(RegExp(r'\s+'), ' '))
                .toList(),
          ),
        ),
      )
      .toString();

  String _messageId(MessageModel message) => message.uuid.isNotEmpty
      ? message.uuid
      : (message.idCode.isNotEmpty
            ? message.idCode
            : '${message.title}|${message.sendTime}');

  Future<void> _cancelScheduledNotifications() async {
    for (var id = 1; id <= _maxScheduledNotifications; id++) {
      await _notifications.cancel(id: id);
    }
    for (
      var id = _homeworkNotificationStartId;
      id < _homeworkNotificationStartId + _maxScheduledNotifications;
      id++
    ) {
      await _notifications.cancel(id: id);
    }
  }

  void _cancelForegroundTimers() {
    for (final timer in _foregroundTimers.values) {
      timer.cancel();
    }
    _foregroundTimers.clear();
  }

  Future<void> _enqueueSchedule(Future<void> Function() action) {
    final next = _scheduleOperation.then((_) => action());
    _scheduleOperation = next.catchError((_) {});
    return next;
  }

  static int _validMinutes(int value) =>
      const [10, 15, 20, 30].contains(value) ? value : 15;
  static String _formatDateTime(DateTime value) {
    final v = value.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${v.month}月${v.day}日 ${two(v.hour)}:${two(v.minute)}';
  }
}
