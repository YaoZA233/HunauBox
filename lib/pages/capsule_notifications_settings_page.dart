import 'package:flutter/material.dart';

import '../widgets/top_fade_scroll_view.dart';

import '../services/unified_capsule_service.dart';
import '../services/course_notification_service.dart';
import '../services/course_notification_settings_store.dart';
import '../services/enhanced_live_course_service.dart';
import '../widgets/campus_loading_mark.dart';

/// 胶囊通知设置页面
///
/// 统一管理所有类型的胶囊通知：
/// - 课程提醒
/// - 作业提醒
/// - 校园通知
/// - 考试提醒
/// - 活动提醒
class CapsuleNotificationsSettingsPage extends StatefulWidget {
  const CapsuleNotificationsSettingsPage({super.key});

  @override
  State<CapsuleNotificationsSettingsPage> createState() =>
      _CapsuleNotificationsSettingsPageState();
}

class _CapsuleNotificationsSettingsPageState
    extends State<CapsuleNotificationsSettingsPage> {
  final _service = UnifiedCapsuleService.instance;

  Map<String, dynamic>? _deviceInfo;
  Set<String> _enabledTypes = {};
  bool _loading = true;
  bool _busy = false;
  CourseNotificationSettings _courseSettings = const CourseNotificationSettings(
    enabled: false,
    minutesBefore: 15,
  );

  // 所有支持的通知类型
  static const _allTypes = [
    UnifiedCapsuleService.typesCourse,
    UnifiedCapsuleService.typesHomework,
    UnifiedCapsuleService.typesMessage,
    UnifiedCapsuleService.typesExam,
    UnifiedCapsuleService.typesActivity,
  ];

  @override
  void initState() {
    super.initState();

    _loadSettings();
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _loadSettings() async {
    try {
      final deviceInfo = await _service.capabilities();
      final enabledTypes = await _service.loadEnabledTypes();
      final courseStore = CourseNotificationSettingsStore.instance;
      await courseStore.load();

      if (mounted) {
        setState(() {
          _deviceInfo = deviceInfo;
          _enabledTypes = enabledTypes;
          _courseSettings = courseStore.settings.value;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        _showMessage('加载设置失败：$e');
      }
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
    } catch (e) {
      _showMessage('课程实况设置失败：$e');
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
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _requestPermission() async {
    final granted = await CourseNotificationService.instance
        .requestPermission();
    if (!granted && mounted) {
      _showMessage('请在系统设置中允许通知权限');
    }
    return granted;
  }

  Future<void> _toggleType(String type) async {
    if (_busy) return;

    setState(() => _busy = true);

    try {
      final newTypes = Set<String>.from(_enabledTypes);
      if (newTypes.contains(type)) {
        newTypes.remove(type);
      } else {
        newTypes.add(type);
        // 首次启用时请求权限
        if (!await _requestPermission()) {
          if (mounted) setState(() => _busy = false);
          return;
        }
        final store = CourseNotificationSettingsStore.instance;
        await store.load();
        final current = store.settings.value;
        if (type == UnifiedCapsuleService.typesMessage &&
            current.messageEnabled) {
          await store.save(current.copyWith(messageEnabled: false));
          await CourseNotificationService.instance
              .cancelNewMessageNotifications();
        } else if (type == UnifiedCapsuleService.typesHomework &&
            (current.homeworkEnabled || current.homeworkDeadlineEnabled)) {
          await store.save(
            current.copyWith(
              homeworkEnabled: false,
              homeworkDeadlineEnabled: false,
            ),
          );
          await CourseNotificationService.instance.rescheduleIfEnabled();
          await CourseNotificationService.instance
              .cancelNewHomeworkNotifications();
        }
      }

      await _service.saveEnabledTypes(newTypes);
      // Rebuild from the local timetable/homework cache. Passing empty lists
      // here used to erase the payload and made the capsule appear broken.
      await _service.syncLocal();

      if (mounted) {
        setState(() {
          _enabledTypes = newTypes;
          _busy = false;
        });

        _showMessage(
          newTypes.contains(type)
              ? '已启用${_service.getTypeName(type)}'
              : '已关闭${_service.getTypeName(type)}',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        _showMessage('操作失败：$e');
      }
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final supported = _deviceInfo?['supported'] == true;
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;

    if (_loading) {
      return Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(title: const Text('通知与课程实况')),
        body: Padding(
          padding: EdgeInsets.only(top: topInset),
          child: const Center(child: CampusLoadingMark(size: 36)),
        ),
      );
    }

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('通知与课程实况')),
      body: TopFadeScrollView(
        topInset: topInset,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, topInset + 12, 16, 32),
          children: [
            Text(
              '需要提醒的内容会出现在系统通知栏。课程进行中时，会显示教室、时间和倒计时。',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 16),
            _buildCourseLiveCard(
              Theme.of(context),
              Theme.of(context).colorScheme,
              supported,
            ),
            const SizedBox(height: 24),
            Text('通知类型', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (var index = 0; index < _allTypes.length; index++) ...[
                    _buildSimpleTypeTile(_allTypes[index], supported),
                    if (index != _allTypes.length - 1) const Divider(height: 1),
                  ],
                ],
              ),
            ),
            if (!supported) ...[
              const SizedBox(height: 12),
              Text(
                '当前设备不支持 Android 胶囊展示，但普通通知仍可使用。',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSimpleTypeTile(String type, bool supported) {
    final enabled = _enabledTypes.contains(type);
    return SwitchListTile.adaptive(
      value: enabled,
      onChanged: supported && !_busy ? (_) => _toggleType(type) : null,
      title: Text(_service.getTypeName(type)),
      subtitle: Text(_typeShortDescription(type)),
      secondary: Icon(_typeIcon(type)),
    );
  }

  String _typeShortDescription(String type) {
    switch (type) {
      case UnifiedCapsuleService.typesCourse:
        return '上课前和上课中显示课程、教室与倒计时';
      case UnifiedCapsuleService.typesHomework:
        return '显示待完成作业和截止时间；启用后会关闭同类系统作业提醒';
      case UnifiedCapsuleService.typesMessage:
        return '显示新的校园通知；启用后会关闭同类系统消息提醒';
      case UnifiedCapsuleService.typesExam:
        return '显示近期考试时间与地点';
      case UnifiedCapsuleService.typesActivity:
        return '显示近期校园活动';
      default:
        return '';
    }
  }

  IconData _typeIcon(String type) {
    switch (type) {
      case UnifiedCapsuleService.typesCourse:
        return Icons.menu_book_outlined;
      case UnifiedCapsuleService.typesHomework:
        return Icons.assignment_outlined;
      case UnifiedCapsuleService.typesMessage:
        return Icons.notifications_none_rounded;
      case UnifiedCapsuleService.typesExam:
        return Icons.event_note_outlined;
      case UnifiedCapsuleService.typesActivity:
        return Icons.campaign_outlined;
      default:
        return Icons.notifications_none_rounded;
    }
  }

  Widget _buildCourseLiveCard(
    ThemeData theme,
    ColorScheme colors,
    bool supported,
  ) {
    final enabled = _courseSettings.liveActivityEnabled;
    return Card(
      margin: EdgeInsets.zero,
      color: enabled
          ? colors.primaryContainer.withValues(alpha: 0.55)
          : colors.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                Icon(Icons.view_agenda_outlined, color: colors.primary),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '课程实况',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      SizedBox(height: 3),
                      Text('教室、时间、倒计时与课程胶囊使用同一套设置'),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: enabled,
                  onChanged: supported && !_busy ? _toggleCourseLive : null,
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: supported && enabled && !_busy
                    ? _showCourseSample
                    : null,
                icon: const Icon(Icons.play_circle_outline_rounded),
                label: const Text('发送课程实况示例'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
