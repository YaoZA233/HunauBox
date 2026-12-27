import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../services/course_notification_service.dart';
import '../services/course_notification_settings_store.dart';
import '../services/enhanced_live_course_service.dart';
import '../services/unified_capsule_service.dart';
import '../widgets/campus_loading_mark.dart';
import '../widgets/top_fade_scroll_view.dart';

/// 本机提醒与 Android 胶囊展示偏好。
class CapsuleNotificationsSettingsPage extends StatefulWidget {
  const CapsuleNotificationsSettingsPage({super.key});

  @override
  State<CapsuleNotificationsSettingsPage> createState() =>
      _CapsuleNotificationsSettingsPageState();
}

class _CapsuleNotificationsSettingsPageState
    extends State<CapsuleNotificationsSettingsPage> with WidgetsBindingObserver {
  final _service = UnifiedCapsuleService.instance;
  Map<String, dynamic>? _deviceInfo;
  Set<String> _enabledTypes = {};
  bool _loading = true;
  bool _busy = false;
  bool? _notificationsAllowed;
  CourseNotificationSettings _courseSettings = const CourseNotificationSettings(
    enabled: false,
    minutesBefore: 15,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadSettings();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadSettings();
  }

  Future<void> _loadSettings() async {
    try {
      final deviceInfo = await _service.capabilities();
      final enabledTypes = await _service.loadEnabledTypes();
      final store = CourseNotificationSettingsStore.instance;
      await store.load();
      await CourseNotificationService.instance.initialize();
      final plugin = FlutterLocalNotificationsPlugin();
      final android = plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
      final ios = plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();
      final allowed = android != null
          ? await android.areNotificationsEnabled()
          : ios != null
          ? await ios.checkPermissions().then((value) => value?.isEnabled ?? false)
          : null;
      if (!mounted) return;
      setState(() {
        _deviceInfo = deviceInfo;
        _enabledTypes = enabledTypes;
        _courseSettings = store.settings.value;
        _notificationsAllowed = allowed;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showMessage('加载设置失败：$error');
    }
  }

  Future<void> _toggleCourseLive(bool enabled) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (enabled && !await _requestPermission()) return;
      final next = _courseSettings.copyWith(
        liveActivityEnabled: enabled,
        enabled: enabled || _courseSettings.enabled,
      );
      await CourseNotificationSettingsStore.instance.save(next);
      await EnhancedLiveCourseService.instance.sync();
      if (mounted) setState(() => _courseSettings = next);
      _showMessage(enabled ? '课程实况已启用' : '课程实况已关闭');
    } catch (error) {
      _showMessage('课程实况设置失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showCourseSample() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!await _requestPermission()) return;
      await EnhancedLiveCourseService.instance.showSample(upcoming: false);
      _showMessage('课程实况示例已发送，请下拉通知栏查看');
    } catch (error) {
      _showMessage('发送示例失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _requestPermission() async {
    final granted = await CourseNotificationService.instance.requestPermission();
    if (mounted) setState(() => _notificationsAllowed = granted);
    if (!granted && mounted) {
      _showMessage('未获得通知权限；可在系统设置中为本应用开启通知');
    }
    return granted;
  }

  Future<void> _openSystemNotificationSettings() async {
    try {
      await EnhancedLiveCourseService.instance.openNotificationSettings();
    } catch (_) {
      if (mounted) _showMessage('无法打开系统通知设置，请从系统设置进入本应用通知');
    }
  }

  Future<void> _toggleType(String type) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final next = Set<String>.from(_enabledTypes);
      final enabling = !next.contains(type);
      if (enabling) {
        if (!await _requestPermission()) return;
        next.add(type);
        final store = CourseNotificationSettingsStore.instance;
        await store.load();
        final current = store.settings.value;
        if (type == UnifiedCapsuleService.typesMessage && current.messageEnabled) {
          await store.save(current.copyWith(messageEnabled: false));
          await CourseNotificationService.instance.cancelNewMessageNotifications();
        } else if (type == UnifiedCapsuleService.typesHomework &&
            (current.homeworkEnabled || current.homeworkDeadlineEnabled)) {
          await store.save(current.copyWith(
            homeworkEnabled: false,
            homeworkDeadlineEnabled: false,
          ));
          await CourseNotificationService.instance.rescheduleIfEnabled();
          await CourseNotificationService.instance.cancelNewHomeworkNotifications();
        }
      } else {
        next.remove(type);
      }
      await _service.saveEnabledTypes(next);
      await _service.syncLocal();
      if (!mounted) return;
      setState(() => _enabledTypes = next);
      _showMessage('${enabling ? '已启用' : '已关闭'}${_service.getTypeName(type)}');
    } catch (error) {
      _showMessage('操作失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final supported = _deviceInfo?['supported'] == true;
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    if (_loading) {
      return Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(title: const Text('通知偏好设置')),
        body: Padding(
          padding: EdgeInsets.only(top: topInset),
          child: const Center(child: CampusLoadingMark(size: 36)),
        ),
      );
    }

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('通知偏好设置')),
      body: TopFadeScrollView(
        topInset: topInset,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, topInset + 12, 16, 32),
          children: [
            Text(
              '分别管理本机提醒与 Android 胶囊显示。提醒使用已导入或同步到本机的数据，不代表后台实时推送。',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            _buildPermissionStatus(),
            const SizedBox(height: 20),
            if (supported) ...[
              _section('课程实况', '显示当前课程、教室与剩余时间'),
              _courseLiveSection(Theme.of(context).colorScheme),
              const SizedBox(height: 20),
              _section('课程与作业', '仅控制 Android 胶囊中的内容'),
              _typeGroup([UnifiedCapsuleService.typesCourse,
                UnifiedCapsuleService.typesHomework]),
              const SizedBox(height: 20),
              _section('校园信息', '显示本机已同步的通知、考试及活动'),
              _typeGroup([UnifiedCapsuleService.typesMessage,
                UnifiedCapsuleService.typesExam,
                UnifiedCapsuleService.typesActivity]),
            ] else ...[
              _section('Android 胶囊内容', '当前设备不支持胶囊展示'),
              _typeGroup([UnifiedCapsuleService.typesCourse,
                UnifiedCapsuleService.typesHomework,
                UnifiedCapsuleService.typesMessage,
                UnifiedCapsuleService.typesExam,
                UnifiedCapsuleService.typesActivity]),
              const SizedBox(height: 10),
              Text(
                '这些开关只控制 Android 胶囊内容。课程、作业的本机提醒可在设置页单独管理。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPermissionStatus() {
    final colors = Theme.of(context).colorScheme;
    final allowed = _notificationsAllowed;
    final text = allowed == null
        ? '通知权限状态暂不可读取'
        : allowed
        ? '系统通知已允许'
        : '系统通知未允许；开启提醒前需授予权限';
    return Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(allowed == true ? Icons.notifications_active_outlined :
            Icons.notifications_off_outlined,
            size: 20, color: allowed == true ? colors.primary : colors.error),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall)),
          if (allowed != true && _deviceInfo?['supported'] == true)
            TextButton(
              onPressed: _openSystemNotificationSettings,
              child: const Text('系统设置'),
            ),
        ],
      ),
    );
  }

  Widget _section(String title, String description) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w700)),
      const SizedBox(height: 2),
      Text(description, style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant)),
    ]),
  );

  Widget _typeGroup(List<String> types) {
    final colors = Theme.of(context).colorScheme;
    return Column(children: [
      for (var i = 0; i < types.length; i++) ...[
        _typeTile(types[i]),
        if (i < types.length - 1)
          Divider(height: 1, indent: 16, endIndent: 16,
            color: colors.outlineVariant.withValues(alpha: .65)),
      ],
    ]);
  }

  Widget _typeTile(String type) {
    final enabled = _enabledTypes.contains(type);
    final supported = _deviceInfo?['supported'] == true;
    final name = _service.getTypeName(type);
    return SwitchListTile.adaptive(
      key: ValueKey('capsule-$type'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
      value: enabled,
      onChanged: supported && !_busy ? (_) => _toggleType(type) : null,
      title: Text(name),
      subtitle: Text(_typeDescription(type)),
      secondary: Icon(_typeIcon(type), size: 21),
    );
  }

  String _typeDescription(String type) {
    switch (type) {
      case UnifiedCapsuleService.typesCourse:
        return '课表中的课程、教室和上课倒计时';
      case UnifiedCapsuleService.typesHomework:
        return '待完成作业与截止时间；与系统作业提醒互斥';
      case UnifiedCapsuleService.typesMessage:
        return '已同步的校园通知；与系统新消息提醒互斥';
      case UnifiedCapsuleService.typesExam:
        return '已同步的考试时间与地点';
      case UnifiedCapsuleService.typesActivity:
        return '已同步的校园活动时间与地点';
      default:
        return '';
    }
  }

  IconData _typeIcon(String type) {
    switch (type) {
      case UnifiedCapsuleService.typesCourse: return Icons.menu_book_outlined;
      case UnifiedCapsuleService.typesHomework: return Icons.assignment_outlined;
      case UnifiedCapsuleService.typesMessage: return Icons.notifications_none_rounded;
      case UnifiedCapsuleService.typesExam: return Icons.event_note_outlined;
      case UnifiedCapsuleService.typesActivity: return Icons.campaign_outlined;
      default: return Icons.notifications_none_rounded;
    }
  }

  Widget _courseLiveSection(ColorScheme colors) {
    final enabled = _courseSettings.liveActivityEnabled;
    final supported = _deviceInfo?['supported'] == true;
    return Column(children: [
      SwitchListTile.adaptive(
        key: const ValueKey('course-live-switch'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
        value: enabled,
        onChanged: supported && !_busy ? _toggleCourseLive : null,
        title: const Text('课程实况'),
        subtitle: Text(supported
            ? '课程进度显示在系统通知；胶囊外观由设备决定'
            : '此设备不支持课程实况胶囊'),
        secondary: const Icon(Icons.view_agenda_outlined),
      ),
      Divider(height: 1, indent: 16, endIndent: 16,
        color: colors.outlineVariant.withValues(alpha: .65)),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            onPressed: supported && enabled && !_busy ? _showCourseSample : null,
            icon: const Icon(Icons.play_circle_outline_rounded),
            label: const Text('发送课程实况示例'),
          ),
        ),
      ),
    ]);
  }
}
