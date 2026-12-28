import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/timetable_adjustment.dart';
import '../models/agent_models.dart';
import '../providers/campus_api_provider.dart';
import '../providers/homework_provider.dart';
import '../providers/chaoxing_course_provider.dart';
import '../widgets/questionnaire_widgets.dart';
import '../models/chaoxing_course.dart';
import 'chaoxing_messages_service.dart';
import '../utils/date_calculator.dart';
import 'agent_tool_registry.dart';
import 'auth_guard.dart';
import 'secure_storage_helper.dart';
import 'timetable_storage.dart';
import 'schedule_repository.dart';

const agentServiceLabels = <String, String>{
  'timetable': '课表',
  'homework': '作业',
  'notice': '通知',
  'scores': '成绩',
  'classroom': '空教室',
  'campus_card': '校园卡充值',
  'electricity': '电费充值',
  'questionnaire': '学工问卷',
  'sunshine': '阳光服务',
  'leave': '请假申请',
  'repair': '报修平台',
  'chaoxing_courses': '学习通课程',
  'chaoxing_messages': '学习通消息',
  'exam': '考试安排',
};

String agentClassroomSectionCode(int section) {
  if (section < 1 || section > 6) throw const AgentException('大节必须在 1–6 之间');
  return '${(section * 2 - 1).toString().padLeft(2, '0')}${(section * 2).toString().padLeft(2, '0')}';
}

DateTime parseAgentDeadline(String value) {
  final date = DateTime.tryParse(value);
  if (date == null ||
      !RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$').hasMatch(value) ||
      date.toIso8601String().substring(0, 19).replaceFirst('T', ' ') != value) {
    throw const AgentException('截止时间必须是有效的 YYYY-MM-DD HH:mm:ss');
  }
  return date;
}

List<CourseModel> filterAgentCourses(
  List<CourseModel> courses,
  Map<String, dynamic> args, {
  required DateTime now,
  DateTime? firstWeekMonday,
}) {
  final today = args['today'] == true;
  final week = today
      ? (firstWeekMonday == null
            ? null
            : DateCalculator.getCurrentWeekNumber(firstWeekMonday, now))
      : args['week'] as int?;
  if (today && week == null) {
    throw const AgentException('课表缺少学期起始日期，请先同步课表，不能准确判断今日课程');
  }
  final day = today ? now.weekday : args['dayOfWeek'] as int?;
  final keyword = (args['courseName'] as String? ?? '').trim().toLowerCase();
  final list = courses
      .where(
        (c) =>
            (day == null || day == c.dayOfWeek) &&
            (week == null || WeekParser.parseWeeks(c.weeks).contains(week)) &&
            (keyword.isEmpty ||
                '${c.name} ${c.teacher} ${c.classroom}'.toLowerCase().contains(
                  keyword,
                )),
      )
      .toList();
  list.sort(
    (a, b) => a.dayOfWeek != b.dayOfWeek
        ? a.dayOfWeek.compareTo(b.dayOfWeek)
        : a.startPeriod.compareTo(b.startPeriod),
  );
  return list;
}

/// 只注册当前项目已有能力；不移植参考仓库的默认代理、Key 或未实现接口。
AgentToolRegistry buildCampusAgentTools(
  WidgetRef ref, {
  required Future<void> Function(String) openService,
  Future<bool> Function()? isLoggedIn,
}) {
  const str = {'type': 'string'};
  const boolean = {'type': 'boolean'};
  final tools = <AgentTool>[
    AgentTool(
      name: 'add_schedule',
      label: '新增日程',
      description:
          '仅在用户明确要求创建且日期和开始时间确定时调用。日期或时间缺失、上午下午不明确时先追问，不得猜测。日期使用设备本地时区，时间使用24小时制。',
      properties: const {
        'title': {'type': 'string', 'description': '日程名称'},
        'date': {'type': 'string', 'description': '本地日期 YYYY-MM-DD'},
        'start': {'type': 'string', 'description': '本地开始时间 HH:mm，必须明确'},
        'end': {'type': 'string', 'description': '可选，本地结束时间 HH:mm'},
        'type': {'type': 'string', 'description': '可选，日程类型'},
        'description': {'type': 'string', 'description': '可选，备注'},
      },
      requiredFields: const ['title', 'date', 'start'],
      run: (args, ctx) async {
        final title = (args['title'] as String).trim();
        final date = args['date'] as String;
        final start = args['start'] as String;
        final end = args['end'] as String?;
        if (title.isEmpty || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
          throw const AgentException('请明确日程名称和有效日期 YYYY-MM-DD');
        }
        final parsed = DateTime.tryParse(date);
        if (parsed == null || ScheduleRepository.dateKey(parsed) != date) {
          throw const AgentException('日期无效，请确认日期');
        }
        bool validTime(String value) =>
            RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(value);
        if (!validTime(start) ||
            (end != null && (!validTime(end) || end.compareTo(start) <= 0))) {
          throw const AgentException('请确认有效的开始和结束时间，结束时间须晚于开始时间');
        }
        final entry = ScheduleEntry(
          title: title,
          date: date,
          start: start,
          end: end,
          type: (args['type'] as String?)?.trim().isNotEmpty == true
              ? (args['type'] as String).trim()
              : '自定义',
          description: args['description'] as String?,
        );
        final approved = await ctx.askConfirmation(
          '确认新增日程',
          '$date $start${end == null ? '' : '–$end'}\n$title\n类型：${entry.type}${entry.description == null ? '' : '\n备注：${entry.description}'}',
        );
        if (!approved) return {'cancelled': true};
        ctx.checkActive();
        await ScheduleRepository.instance.add(entry);
        return {'created': entry.toJson()};
      },
    ),
  ];
  void add(
    String name,
    String label,
    String description,
    Future<Object?> Function(Map<String, dynamic>, AgentToolContext) run, {
    Map<String, dynamic> properties = const {},
    List<String> required = const [],
  }) {
    tools.add(
      AgentTool(
        name: name,
        label: label,
        description: description,
        properties: properties,
        requiredFields: required,
        run: (args, ctx) async {
          if (!await (isLoggedIn?.call() ?? AuthGuard.hasSavedCredentials())) {
            throw const AgentException('请先点击右上角头像登录校园账号，再查询校园数据');
          }
          ctx.checkActive();
          return run(args, ctx);
        },
      ),
    );
  }

  const pagination = {
    'offset': {'type': 'integer', 'minimum': 0, 'maximum': 5000},
    'limit': {'type': 'integer', 'minimum': 1, 'maximum': 20},
  };
  String clip(String value, int max) =>
      value.length <= max ? value : '${value.substring(0, max)}…';
  Future<Map<String, dynamic>> messageCache(AgentToolContext ctx) async {
    final snapshot = await ref.read(chaoxingCacheProvider).read('messages');
    ctx.checkActive();
    if (snapshot == null) {
      throw const AgentException('暂无学习通消息缓存，请先打开学习通消息页面同步');
    }
    return snapshot;
  }

  List<ChaoxingConversation> conversations(Map<String, dynamic> snapshot) {
    final raw = snapshot['conversations'];
    if (raw is! List) throw const AgentException('消息缓存不可读，请在消息页面重新同步');
    final result = ChaoxingMessagesService.parseConversations(raw);
    if (result.length != raw.length) {
      throw const AgentException('消息缓存不可读，请在消息页面重新同步');
    }
    return result;
  }

  add(
    'query_chaoxing_courses',
    '查询学习通课程',
    '查询学习通课程缓存，支持关键词、分类和进度筛选。仅当用户明确要求刷新课程时设置 forceRefresh。',
    (a, ctx) async {
      final cache = ref.read(chaoxingCacheProvider);
      Map<String, dynamic>? snapshot;
      if (a['forceRefresh'] == true) {
        final owner = await cache.account();
        ctx.checkActive();
        if (owner == null || owner.isEmpty) {
          throw const AgentException('无法确认当前账号，请重新登录');
        }
        final fetched = await ref.read(chaoxingCourseFetcherProvider)();
        ctx.checkActive();
        if (owner != await cache.account()) {
          throw const AgentException('账号已切换，请重新查询');
        }
        ctx.checkActive();
        final previous = await cache.read('courses');
        ctx.checkActive();
        if (owner != await cache.account()) {
          throw const AgentException('账号已切换，请重新查询');
        }
        ctx.checkActive();
        try {
          validateCourseRefresh(previous, fetched);
        } catch (_) {
          throw const AgentException('本次未获取到课程，已保留上次的结果，请稍后重试或打开学习通确认');
        }
        snapshot = {
          'items': fetched.map((c) => c.toJson()).toList(),
          'updatedAt': DateTime.now().toIso8601String(),
          'verifiedEmpty': fetched.isEmpty,
        };
        await cache.write(owner, 'courses', snapshot);
        ctx.checkActive();
        ref.invalidate(chaoxingCoursesProvider);
      } else {
        snapshot = await cache.read('courses');
        ctx.checkActive();
      }
      if (snapshot == null) {
        throw const AgentException('暂无学习通课程缓存，请先打开学习通课程页面同步，或明确要求刷新课程');
      }
      final raw = snapshot['items'];
      if (raw is! List) throw const AgentException('课程缓存不可读，请在课程页面重新同步');
      if (raw.isEmpty && snapshot['verifiedEmpty'] != true) {
        throw const AgentException('课程缓存未确认，请先打开课程页面同步或明确要求刷新');
      }
      late List<ChaoxingCourse> courses;
      try {
        courses = raw
            .map(
              (v) =>
                  ChaoxingCourse.fromJson(Map<String, dynamic>.from(v as Map)),
            )
            .toList();
      } catch (_) {
        throw const AgentException('课程缓存不可读，请在课程页面重新同步');
      }
      final keyword = (a['keyword'] as String? ?? '').trim().toLowerCase();
      final folder = (a['folder'] as String? ?? '').trim().toLowerCase();
      final progress = a['progress'] as String? ?? 'all';
      final filtered = courses.where((c) {
        final p = c.progress;
        return ('${c.name} ${c.teacher} ${c.school}'.toLowerCase().contains(
              keyword,
            )) &&
            c.folder.toLowerCase().contains(folder) &&
            (progress == 'all' ||
                (progress == 'unknown' && p == null) ||
                (progress == 'completed' && p != null && p >= 1) ||
                (progress == 'incomplete' && p != null && p < 1));
      }).toList();
      final offset = a['offset'] as int? ?? 0;
      final limit = a['limit'] as int? ?? 10;
      return {
        'source': a['forceRefresh'] == true ? '刚刚同步' : '本地缓存',
        'updatedAt': snapshot['updatedAt'] ?? '未知',
        'totalCount': filtered.length,
        'offset': offset,
        'hasMore': offset + limit < filtered.length,
        'courses': filtered
            .skip(offset)
            .take(limit)
            .map(
              (c) => {
                'name': clip(c.name, 300),
                'teacher': clip(c.teacher, 200),
                'school': clip(c.school, 200),
                'folder': clip(c.folder, 200),
                'schedule': clip(c.schedule, 300),
                'finishedJobs': c.finishedJobs,
                'totalJobs': c.totalJobs,
                'progressPercent': c.progress == null
                    ? null
                    : (c.progress! * 100).round(),
              },
            )
            .toList(),
      };
    },
    properties: {
      'keyword': str,
      'folder': str,
      'progress': {
        'type': 'string',
        'enum': ['all', 'incomplete', 'completed', 'unknown'],
      },
      ...pagination,
      'forceRefresh': boolean,
    },
  );

  add(
    'query_chaoxing_conversations',
    '查询学习通会话',
    '只读学习通消息页面已同步的会话缓存，支持按名称或摘要搜索，不会刷新或标记已读。',
    (a, ctx) async {
      final snapshot = await messageCache(ctx);
      final keyword = (a['keyword'] as String? ?? '').trim().toLowerCase();
      final filtered = conversations(snapshot)
          .where(
            (c) => '${c.name} ${c.preview}'.toLowerCase().contains(keyword),
          )
          .toList();
      final details = snapshot['details'];
      final offset = a['offset'] as int? ?? 0;
      final limit = a['limit'] as int? ?? 10;
      return {
        'source': '本地缓存',
        'updatedAt': snapshot['updatedAt'] ?? '未知',
        'coverage': '仅包含 App 上次同步的会话，可能不完整，不提供未读状态。',
        'totalCount': filtered.length,
        'offset': offset,
        'hasMore': offset + limit < filtered.length,
        'conversations': filtered
            .skip(offset)
            .take(limit)
            .map(
              (c) => {
                'name': clip(c.name, 300),
                'preview': clip(c.preview, 300),
                'time': clip(c.time, 100),
                'detailCached':
                    details is Map && details['${c.index}:${c.name}'] is List,
              },
            )
            .toList(),
      };
    },
    properties: {'keyword': str, ...pagination},
  );

  add(
    'query_chaoxing_messages',
    '查询学习通聊天内容',
    '只查询用户之前在消息页面打开过并缓存的会话内容；不会刷新、标记已读或发送消息。',
    (a, ctx) async {
      final name = (a['conversation'] as String).trim().toLowerCase();
      if (name.isEmpty) throw const AgentException('请提供会话名称');
      final snapshot = await messageCache(ctx);
      final all = conversations(snapshot);
      var matches = all
          .where((c) => c.name.trim().toLowerCase() == name)
          .toList();
      if (matches.isEmpty) {
        matches = all
            .where((c) => c.name.toLowerCase().contains(name))
            .toList();
      }
      if (matches.isEmpty) {
        throw const AgentException('缓存中未找到该会话，请到学习通消息页面同步后重试');
      }
      if (matches.length != 1) {
        throw const AgentException('匹配到多个会话，请提供更准确的名称或在消息页面查看');
      }
      final conversation = matches.single;
      final details = snapshot['details'];
      final raw = details is Map
          ? details['${conversation.index}:${conversation.name}']
          : null;
      if (raw is! List) {
        throw const AgentException('该会话尚未缓存聊天内容，请先在学习通消息页面打开该会话，或查询会话摘要');
      }
      final parsed = ChaoxingMessagesService.parseMessages(raw);
      if (parsed.length != raw.length) {
        throw const AgentException('聊天缓存不可读，请在消息页面重新打开该会话');
      }
      final keyword = (a['keyword'] as String? ?? '').trim().toLowerCase();
      final filtered = parsed
          .where((m) => '${m.sender} ${m.text}'.toLowerCase().contains(keyword))
          .toList();
      final offset = a['offset'] as int? ?? 0;
      final limit = a['limit'] as int? ?? 10;
      return {
        'conversation': clip(conversation.name, 300),
        'source': '本地缓存',
        'conversationListSyncedAt': snapshot['updatedAt'] ?? '未知',
        'coverage': '仅包含曾在 App 中打开时缓存的聊天内容，可能不完整；详情缓存时间未知。',
        'totalCount': filtered.length,
        'offset': offset,
        'hasMore': offset + limit < filtered.length,
        'messages': filtered
            .skip(offset)
            .take(limit)
            .map(
              (m) => {
                'sender': clip(m.sender, 200),
                'text': clip(m.text, 600),
                'textTruncated': m.text.length > 600,
                'time': clip(m.time, 100),
                'mine': m.mine,
              },
            )
            .toList(),
      };
    },
    required: ['conversation'],
    properties: {'conversation': str, 'keyword': str, ...pagination},
  );

  add(
    'query_timetable',
    '查询课表',
    '查询本地课表，支持今日、周次、星期、课程关键词；没有数据时提醒同步。',
    (a, ctx) async {
      if (a['forceRefresh'] == true) {
        final synced = await ref
            .read(campusApiProvider)
            .timetable
            .fetchSemesterTimetable();
        await TimetableStorage().saveSyncedTimetable(synced);
      }
      ctx.checkActive();
      final storage = TimetableStorage();
      final courses = await storage.readCourseList();
      final meta = await storage.readMetadata();
      if (courses.isEmpty) return {'message': '本地暂无课表，请在课表页面同步当前学期'};
      final filtered = filterAgentCourses(
        courses,
        a,
        now: DateTime.now(),
        firstWeekMonday: DateTime.tryParse(
          meta?['firstWeekMonday']?.toString() ?? '',
        ),
      );
      final adjustments = await storage.readAdjustments();
      final requestedWeek = a['today'] == true
          ? DateCalculator.getCurrentWeekNumber(
              DateTime.tryParse(meta?['firstWeekMonday']?.toString() ?? '')!,
            )
          : a['week'] as int?;
      final effective = <CourseModel>[...filtered];
      if (requestedWeek != null) {
        for (final adjustment in adjustments.where(
          (item) => !item.cancelled && item.targetWeek == requestedWeek,
        )) {
          final original = courses
              .where((course) => course.id == adjustment.courseId)
              .firstOrNull;
          if (original == null) continue;
          if (adjustment.sourceWeek == requestedWeek) {
            effective.removeWhere((course) => course.id == original.id);
          }
          effective.add(
            original.copyWith(
              dayOfWeek: adjustment.targetDay,
              startPeriod: adjustment.targetStartPeriod,
              endPeriod: adjustment.targetEndPeriod,
              periods:
                  '${adjustment.targetStartPeriod}-${adjustment.targetEndPeriod}',
            ),
          );
        }
        effective.sort(
          (a, b) => a.dayOfWeek != b.dayOfWeek
              ? a.dayOfWeek.compareTo(b.dayOfWeek)
              : a.startPeriod.compareTo(b.startPeriod),
        );
      }
      return {
        'totalCount': filtered.length,
        'source': '本地课表',
        'savedAt': meta?['savedAt'],
        'currentWeek': meta?['firstWeekMonday'] == null
            ? null
            : DateCalculator.getCurrentWeekNumber(
                DateTime.tryParse(meta!['firstWeekMonday'].toString())!,
              ),
        'adjustments': adjustments
            .where(
              (item) => filtered.any((course) => course.id == item.courseId),
            )
            .map((item) => item.toJson())
            .toList(),
        'courses': filtered.take(100).map((c) => c.toJson()).toList(),
        'effectiveCourses': effective.take(100).map((c) => c.toJson()).toList(),
      };
    },
    properties: {
      'today': boolean,
      'week': {'type': 'integer', 'minimum': 1, 'maximum': 30},
      'dayOfWeek': {'type': 'integer', 'minimum': 1, 'maximum': 7},
      'courseName': str,
      'forceRefresh': boolean,
    },
  );

  add(
    'query_homework',
    '查询作业',
    '查询缓存作业；支持 pending/completed/archived/all，课程及标题关键词。',
    (a, ctx) async {
      if (a['forceRefresh'] == true) {
        await ref.read(homeworkProvider.notifier).refresh();
        ctx.checkActive();
        if (ref.read(homeworkProvider).hasError) {
          throw const AgentException('作业刷新失败，请在作业页面重试');
        }
      }
      final list =
          await ref.read(homeworkStorageProvider).readHomeworkList() ?? [];
      final status = a['status'] ?? 'pending';
      final keyword = (a['keyword'] as String? ?? '').toLowerCase();
      final course = (a['courseName'] as String? ?? '').toLowerCase();
      final filtered = list
          .where(
            (h) =>
                (status == 'all' || h.status.name == status) &&
                h.courseName.toLowerCase().contains(course) &&
                '${h.title} ${h.remarks}'.toLowerCase().contains(keyword),
          )
          .toList();
      filtered.sort(
        (a, b) => a.endTime == null
            ? (b.endTime == null ? 0 : 1)
            : b.endTime == null
            ? -1
            : a.endTime!.compareTo(b.endTime!),
      );
      return {
        'source': '本地缓存',
        'totalCount': filtered.length,
        'homeworkList': filtered
            .take(100)
            .map(
              (h) => {
                'id': h.id,
                'title': h.title,
                'courseName': h.courseName,
                'status': h.status.name,
                'endTime': h.endTime?.toIso8601String(),
                'isManual': h.isManual,
                'remarks': h.remarks,
              },
            )
            .toList(),
      };
    },
    properties: {
      'status': {
        'type': 'string',
        'enum': ['pending', 'completed', 'archived', 'all'],
      },
      'courseName': str,
      'keyword': str,
      'forceRefresh': boolean,
    },
  );

  add(
    'query_timetable_adjustments',
    '查询临时调课',
    '查询已经保存的临时调课和停课规则。返回原课程、源周次以及目标周次、星期和节次。',
    (a, ctx) async {
      final items = await TimetableStorage().readAdjustments();
      final courses = await TimetableStorage().readCourseList();
      final byId = {for (final course in courses) course.id: course};
      final keyword = (a['courseName'] as String? ?? '').trim().toLowerCase();
      final result = items
          .where((item) {
            final course = byId[item.courseId];
            return keyword.isEmpty ||
                (course != null && course.name.toLowerCase().contains(keyword));
          })
          .map((item) {
            final course = byId[item.courseId];
            return {
              'courseId': item.courseId,
              'courseName': course?.name ?? item.courseId,
              'sourceWeek': item.sourceWeek,
              'sourceDay': item.sourceDay,
              'targetWeek': item.targetWeek,
              'targetDay': item.targetDay,
              'targetStartPeriod': item.targetStartPeriod,
              'targetEndPeriod': item.targetEndPeriod,
              'cancelled': item.cancelled,
              'note': item.note,
            };
          })
          .toList();
      return {'totalCount': result.length, 'adjustments': result};
    },
    properties: {'courseName': str},
  );

  add(
    'adjust_timetable',
    'AI 调课',
    '保存一条临时调课或停课规则。必须先查询课表确认课程和源周次，再调用此工具。只修改本机临时安排，不改变教务原始课表；执行前必须让用户确认。星期使用 1=周一到 7=周日，节次使用实际小节编号。停课时 cancelled=true，目标位置仍需传入原课程位置。',
    (a, ctx) async {
      final courseName = (a['courseName'] as String).trim();
      final sourceWeek = a['sourceWeek'] as int;
      final sourceDay = a['sourceDay'] as int?;
      final targetWeek = a['targetWeek'] as int;
      final targetDay = a['targetDay'] as int;
      final targetStart = a['targetStartPeriod'] as int;
      final targetEnd = a['targetEndPeriod'] as int;
      final cancelled = a['cancelled'] == true;
      if (courseName.isEmpty) throw const AgentException('课程名称不能为空');
      if (targetEnd < targetStart) throw const AgentException('结束节次不能早于开始节次');
      if (sourceWeek < 1 ||
          targetWeek < 1 ||
          sourceDay == null ||
          sourceDay < 1 ||
          sourceDay > 7 ||
          targetDay < 1 ||
          targetDay > 7 ||
          targetStart < 1 ||
          targetEnd > 12) {
        throw const AgentException('周次、星期或节次超出有效范围');
      }
      final storage = TimetableStorage();
      final courses = await storage.readCourseList();
      final candidates = courses.where((course) {
        final sameName = course.name.toLowerCase().contains(
          courseName.toLowerCase(),
        );
        final inWeek = WeekParser.parseWeeks(course.weeks).contains(sourceWeek);
        return sameName && inWeek && course.dayOfWeek == sourceDay;
      }).toList();
      if (candidates.isEmpty) {
        throw const AgentException('没有找到符合课程名、源周次和星期的课程，请先查询课表确认参数');
      }
      if (candidates.length > 1) {
        throw AgentException(
          '匹配到多门课程：${candidates.take(5).map((e) => '${e.name}（周${e.dayOfWeek}第${e.periods}节）').join('、')}，请补充更完整的课程名称',
        );
      }
      final course = candidates.single;
      final existing = await storage.readAdjustments();
      final conflicts = courses
          .where((other) {
            if (other.id == course.id) return false;
            if (!WeekParser.parseWeeks(other.weeks).contains(targetWeek)) {
              return false;
            }
            return other.dayOfWeek == targetDay &&
                other.startPeriod <= targetEnd &&
                other.endPeriod >= targetStart;
          })
          .map((e) => e.name)
          .toSet()
          .toList();
      final note = (a['note'] as String? ?? '').trim();
      final detail = StringBuffer()
        ..writeln('课程：${course.name}')
        ..writeln('原安排：第$sourceWeek周 星期$sourceDay 第${course.periods}节')
        ..writeln(
          cancelled
              ? '调整：本次停课'
              : '新安排：第$targetWeek周 星期$targetDay 第$targetStart-$targetEnd节',
        )
        ..writeln(note.isEmpty ? '备注：无' : '备注：$note');
      if (conflicts.isNotEmpty) {
        detail.writeln('提示：目标时段已有课程「${conflicts.join('、')}」，请确认是否继续。');
      }
      if (!await ctx.askConfirmation('确认 AI 调课', detail.toString())) {
        return {'cancelled': true, 'message': '用户取消，未修改课表'};
      }
      ctx.checkActive();
      final adjustment = TimetableAdjustment(
        id: '${course.id}_$sourceWeek',
        courseId: course.id,
        sourceWeek: sourceWeek,
        sourceDay: course.dayOfWeek,
        targetWeek: targetWeek,
        targetDay: targetDay,
        targetStartPeriod: targetStart,
        targetEndPeriod: targetEnd,
        cancelled: cancelled,
        note: note,
      );
      final replaced =
          existing
              .where(
                (item) =>
                    !(item.courseId == course.id &&
                        item.sourceWeek == sourceWeek),
              )
              .toList()
            ..add(adjustment);
      await storage.saveAdjustments(replaced);
      return {
        'success': true,
        'courseName': course.name,
        'cancelled': cancelled,
        'sourceWeek': sourceWeek,
        'targetWeek': targetWeek,
        'targetDay': targetDay,
        'targetStartPeriod': targetStart,
        'targetEndPeriod': targetEnd,
        'conflicts': conflicts,
      };
    },
    properties: {
      'courseName': str,
      'sourceWeek': {'type': 'integer', 'minimum': 1, 'maximum': 30},
      'sourceDay': {'type': 'integer', 'minimum': 1, 'maximum': 7},
      'targetWeek': {'type': 'integer', 'minimum': 1, 'maximum': 30},
      'targetDay': {'type': 'integer', 'minimum': 1, 'maximum': 7},
      'targetStartPeriod': {'type': 'integer', 'minimum': 1, 'maximum': 12},
      'targetEndPeriod': {'type': 'integer', 'minimum': 1, 'maximum': 12},
      'cancelled': boolean,
      'note': str,
    },
    required: [
      'courseName',
      'sourceWeek',
      'sourceDay',
      'targetWeek',
      'targetDay',
      'targetStartPeriod',
      'targetEndPeriod',
    ],
  );

  add(
    'restore_timetable_course',
    '恢复原课表',
    '删除指定课程某一源周次的临时调课或停课规则，恢复教务原始安排。执行前必须让用户确认。',
    (a, ctx) async {
      final name = (a['courseName'] as String).trim().toLowerCase();
      final week = a['sourceWeek'] as int;
      final day = a['sourceDay'] as int;
      final storage = TimetableStorage();
      final courses = await storage.readCourseList();
      final matches = courses
          .where(
            (course) =>
                course.name.toLowerCase().contains(name) &&
                WeekParser.parseWeeks(course.weeks).contains(week) &&
                course.dayOfWeek == day,
          )
          .toList();
      if (matches.length != 1) {
        throw const AgentException('没有唯一匹配到需要恢复的课程，请先查询课表并补充课程名称、周次和星期');
      }
      final course = matches.single;
      final existing = await storage.readAdjustments();
      final found = existing
          .where(
            (item) => item.courseId == course.id && item.sourceWeek == week,
          )
          .toList();
      if (found.isEmpty) return {'message': '该课程没有保存的临时调课，无需恢复'};
      if (!await ctx.askConfirmation(
        '恢复原课表',
        '将删除「${course.name}」第$week周星期$day的临时安排，恢复原始课表。',
      )) {
        return {'cancelled': true};
      }
      ctx.checkActive();
      await storage.saveAdjustments(
        existing
            .where(
              (item) =>
                  !(item.courseId == course.id && item.sourceWeek == week),
            )
            .toList(),
      );
      return {'success': true, 'courseName': course.name, 'sourceWeek': week};
    },
    properties: {
      'courseName': str,
      'sourceWeek': {'type': 'integer', 'minimum': 1, 'maximum': 30},
      'sourceDay': {'type': 'integer', 'minimum': 1, 'maximum': 7},
    },
    required: ['courseName', 'sourceWeek', 'sourceDay'],
  );

  add(
    'add_homework',
    '添加手动作业',
    '新增手动作业，界面确认后保存。截止时间必须换算为绝对时间 YYYY-MM-DD HH:mm:ss。',
    (a, ctx) async {
      final title = (a['title'] as String).trim();
      if (title.isEmpty) throw const AgentException('作业标题不能为空');
      final deadline = a['endTime'] == null
          ? null
          : parseAgentDeadline(a['endTime'] as String);
      if (!await ctx.askConfirmation(
        '添加手动作业',
        '标题：$title\n课程：${a['courseName'] ?? '自定义作业'}\n截止：${a['endTime'] ?? '无'}\n备注：${a['remarks'] ?? '无'}',
      )) {
        return {'cancelled': true, 'message': '用户取消，未新增作业'};
      }
      final user = await SecureStorageHelper().getUsername() ?? '';
      ctx.checkActive();
      final item = HomeworkModel(
        id: 'manual_${DateTime.now().microsecondsSinceEpoch}',
        title: title,
        courseName: a['courseName'] as String? ?? '',
        endTime: deadline,
        status: HomeworkStatus.pending,
        studentId: user,
        isManual: true,
        createdAt: DateTime.now(),
        remarks: a['remarks'] as String? ?? '',
      );
      await ref
          .read(homeworkProvider.notifier)
          .addManualHomework(item, checkActive: ctx.checkActive);
      return {
        'success': true,
        'id': item.id,
        'title': title,
        'endTime': item.endTime?.toIso8601String(),
      };
    },
    properties: {
      'title': str,
      'endTime': str,
      'courseName': str,
      'remarks': str,
    },
    required: ['title'],
  );

  add(
    'complete_homework',
    '完成手动作业',
    '按 ID 将手动作业标记完成。学习通作业不可代交，界面确认后修改。',
    (a, ctx) async {
      final items =
          await ref.read(homeworkStorageProvider).readHomeworkList() ?? [];
      final matched = items.where((h) => h.id == a['id']).toList();
      if (matched.isEmpty) throw const AgentException('未找到对应作业，请重新查询');
      final item = matched.first;
      if (!item.isManual) throw const AgentException('学习通作业须前往学习通完成，不能在本地代交');
      if (item.status == HomeworkStatus.completed) {
        return {'message': '该手动作业已经完成，无需再次修改'};
      }
      if (!await ctx.askConfirmation('完成手动作业', '将「${item.title}」标记为已完成？')) {
        return {'cancelled': true};
      }
      await ref
          .read(homeworkProvider.notifier)
          .completeManualHomework(item.id, checkActive: ctx.checkActive);
      return {'success': true, 'id': item.id, 'title': item.title};
    },
    properties: {'id': str},
    required: ['id'],
  );

  add('query_notice', '查询通知', '读取最近一页校园通知，可用标题关键词筛选，不会标记已读。', (a, ctx) async {
    final result = await ref.read(campusApiProvider).notices.fetchMessageList();
    final key = (a['keyword'] as String? ?? '').toLowerCase();
    return {
      'hasMore': result.hasMore,
      'notices': result.messages
          .where((m) => m.title.toLowerCase().contains(key))
          .take(30)
          .map(
            (m) => {
              'title': m.title,
              'content': m.content.length > 1500
                  ? m.content.substring(0, 1500)
                  : m.content,
              'sender': m.createrName,
              'sendTime': m.sendTime,
              'isRead': m.isRead,
            },
          )
          .toList(),
    };
  }, properties: {'keyword': str});

  add('query_scores', '查询成绩', '查询当前学期成绩，或提供教务 semesterId 查询指定学期。', (
    a,
    ctx,
  ) async {
    final scoresGateway = ref.read(campusApiProvider).scores;
    final semesters = await scoresGateway.fetchSemesterList();
    final requestedId = a['semesterId'] as String?;
    final targetSemester = (requestedId != null && requestedId.isNotEmpty)
        ? requestedId
        : (semesters.where((s) => s.isActive).firstOrNull?.value ??
              semesters.firstOrNull?.value ??
              '');
    final scores = await scoresGateway.fetchScores(semester: targetSemester);
    return {
      'semesters': semesters
          .map((s) => {'semesterId': s.value, 'name': s.name})
          .toList(),
      'scores': scores
          .map(
            (s) => {
              'courseName': s.courseName,
              'score': s.score,
              'credit': s.credit,
            },
          )
          .toList(),
    };
  }, properties: {'semesterId': str});

  add('query_campus_card', '查询校园卡余额', '查询校园卡余额，只读，不创建充值订单。', (a, ctx) async {
    final info = await ref
        .read(campusApiProvider)
        .campusCard
        .fetchRechargeInfo(forceRefresh: true);
    return {'balance': info.balance, 'unit': '元'};
  });

  add(
    'query_electricity',
    '查询电费余额',
    '查询电费页面记住的宿舍余额；未选择宿舍时要求用户先在电费页面选择。不会充值扣款。',
    (a, ctx) async {
      final service = ref.read(campusApiProvider).electricity;
      final room = await service.getSavedRoom();
      if (room == null) throw const AgentException('请先在电费页面选择并记住宿舍');
      final info = await service.getBalance(
        areaName: room.areaName,
        buildingName: room.buildingName,
        roomId: room.roomId,
        mertype: room.mertype,
      );
      return {
        'location': '${room.areaName} ${room.buildingName} ${room.roomName}',
        'balance': info.balance,
        'unit': '元',
      };
    },
  );

  add('query_questionnaires', '查询学工问卷', '查询学工问卷列表、待填或已提交状态，不提交答案。', (
    a,
    ctx,
  ) async {
    final list = await ref.read(campusApiProvider).questionnaire.fetchList();
    return {
      'questionnaires': list
          .take(60)
          .map(
            (q) => {
              'id': q.dm,
              'title': q.title,
              'status': q.statusLabel,
              'endTime': q.endTime,
            },
          )
          .toList(),
    };
  });

  add(
    'query_questionnaire_detail',
    '查询问卷题目',
    '根据问卷 ID 或标题查询题目、必填状态和选项。用户要求填写时先查询题目；不得猜测个人信息或答案。',
    (a, ctx) async {
      final service = ref.read(campusApiProvider).questionnaire;
      final list = await service.fetchList();
      final input = (a['id'] as String).trim();
      final match = list
          .where(
            (q) =>
                q.dm == input ||
                q.taskTimeM == input ||
                q.title.contains(input),
          )
          .toList();
      if (match.isEmpty) throw const AgentException('未找到问卷，请刷新列表');
      final detail = await service.fetchDetail(match.first);
      return {
        'id': match.first.dm,
        'title': detail.title,
        'canSubmit': detail.canSubmit,
        'isSubmitted': match.first.isSubmitted,
        'questions': detail.questions
            .take(60)
            .map(
              (q) => {
                'id': q.dm,
                'title': q.title,
                'description': q.desc,
                'type': q.typeLabel,
                'required': q.required,
                'options': q.options
                    .map((o) => {'id': o.dm, 'name': o.name})
                    .toList(),
              },
            )
            .toList(),
      };
    },
    properties: {'id': str},
    required: ['id'],
  );

  add(
    'submit_questionnaire',
    '代填学工问卷',
    '按用户明确提供或可核实的答案填写学工问卷，并在提交前展示逐题预览、要求用户确认。题目答案对象的 key 使用题目标题或题目 ID；单选传选项名，多选传选项名数组，填空/日期传文本。缺少必填答案时必须向用户询问，不得编造。',
    (a, ctx) async {
      final input = (a['questionnaire'] as String).trim();
      final rawAnswers = a['answers'];
      if (input.isEmpty || rawAnswers is! Map) {
        throw const AgentException('请提供问卷标题或 ID，以及题目答案对象');
      }
      final service = ref.read(campusApiProvider).questionnaire;
      final list = await service.fetchList();
      final matches = list
          .where(
            (q) =>
                q.dm == input ||
                q.taskTimeM == input ||
                q.title == input ||
                q.title.contains(input) ||
                input.contains(q.title),
          )
          .toList();
      if (matches.isEmpty) throw const AgentException('未找到该问卷，请先查询问卷列表');
      final item = matches.first;
      final detail = await service.fetchDetail(item);
      if (!detail.canSubmit) {
        throw AgentException('问卷《${detail.title}》当前不可提交（可能已截止）');
      }

      final payload = <String, dynamic>{};
      final preview = <String>[];
      for (final question in detail.questions) {
        final hit = _agentQuestionnaireAnswer(
          question.dm,
          question.title,
          rawAnswers,
        );
        if (question.isChoice) {
          final mapped = _agentMapQuestionnaireChoice(question, hit);
          if (mapped == null && question.required) {
            final options = question.options.map((o) => o.name).join('、');
            throw AgentException(
              '必填题“${question.title}”缺少有效答案${options.isEmpty ? '' : '，可选项：$options'}。请先询问用户。',
            );
          }
          payload[question.dm] =
              mapped ?? (question.isMultiChoice ? <String>[] : '');
          preview.add(
            '${question.title}：${_agentQuestionnairePreview(question, mapped)}',
          );
        } else {
          final answer = hit?.toString().trim() ?? '';
          if (answer.isEmpty && question.required) {
            throw AgentException('必填题“${question.title}”缺少答案，请先询问用户。');
          }
          payload[question.dm] = answer;
          preview.add('${question.title}：${answer.isEmpty ? '（未填写）' : answer}');
        }
      }
      final details = [
        '问卷：${detail.title}',
        if (item.isSubmitted) '注意：该问卷已提交过，继续将覆盖原答案。',
        ...preview,
        '',
        '确认后将向学校学工系统提交以上答案。',
      ].join('\n');
      if (!await ctx.askConfirmation('确认提交问卷', details)) {
        return {'cancelled': true, 'submitted': false, 'message': '用户取消，问卷未提交'};
      }
      await service.submit(detail: detail, answers: payload);
      return {
        'success': true,
        'submitted': true,
        'title': detail.title,
        'message': '问卷已提交成功',
      };
    },
    properties: {
      'questionnaire': str,
      'answers': {'type': 'object', 'maxProperties': 60},
    },
    required: ['questionnaire', 'answers'],
  );

  add(
    'query_empty_classroom_options',
    '查询空教室选项',
    '查询学校支持的楼栋名称和空教室筛选条件。楼栋不明确时先调用此工具，让用户选择。',
    (a, ctx) async {
      final options = await ref
          .read(campusApiProvider)
          .classrooms
          .fetchOptions();
      return {
        'buildings': options.buildings
            .map((b) => {'id': b.buildingId, 'name': b.buildingName})
            .toList(),
        'nodes': options.nodes
            .map((n) => {'id': n.nodeId, 'name': n.nodeName})
            .toList(),
        'dateRange': options.dateRange == null
            ? null
            : {
                'startDate': options.dateRange!.startDate
                    .toIso8601String()
                    .split('T')
                    .first,
                'endDate': options.dateRange!.endDate
                    .toIso8601String()
                    .split('T')
                    .first,
              },
      };
    },
  );

  add(
    'query_empty_classrooms',
    '查询空教室',
    '按日期、节次 ID 和教学楼 ID 查询空教室。',
    (a, ctx) async {
      final list = await ref
          .read(campusApiProvider)
          .classrooms
          .queryClassrooms(
            date: a['date'] as String,
            nodeId: a['nodeId'] as String,
            buildingId: (a['buildingId'] as String?) ?? '',
          );
      return {
        'classrooms': list
            .take(100)
            .map((c) => {'name': c.jsmc, 'seats': c.zws})
            .toList(),
      };
    },
    properties: {'date': str, 'nodeId': str, 'buildingId': str},
    required: ['date', 'nodeId'],
  );

  add('query_sunshine', '查询阳光服务', '查询已提交的阳光服务诉求及办理状态，只读，不提交诉求。', (
    a,
    ctx,
  ) async {
    final items = await ref.read(campusApiProvider).sunshine.fetchLetters();
    final keyword = (a['keyword'] as String? ?? '').trim().toLowerCase();
    final filtered = items.where(
      (item) =>
          keyword.isEmpty ||
          '${item.title} ${item.department} ${item.type}'
              .toLowerCase()
              .contains(keyword),
    );
    return {
      'totalCount': filtered.length,
      'tickets': filtered
          .take(50)
          .map(
            (item) => {
              'id': item.id,
              'title': item.title,
              'department': item.department,
              'type': item.type,
              'date': item.date,
              'status': item.statusLabel,
            },
          )
          .toList(),
    };
  }, properties: {'keyword': str});

  add('query_leave', '查询请假申请', '查询请假申请记录和审核状态，只读，不提交或撤销。', (a, ctx) async {
    final items = await ref.read(campusApiProvider).leave.fetchList();
    final keyword = (a['keyword'] as String? ?? '').trim().toLowerCase();
    final filtered = items.where(
      (item) =>
          keyword.isEmpty ||
          '${item.typeName} ${item.reason} ${item.startTime} ${item.endTime}'
              .toLowerCase()
              .contains(keyword),
    );
    return {
      'totalCount': filtered.length,
      'leaves': filtered
          .take(50)
          .map(
            (item) => {
              'id': item.id,
              'type': item.typeName,
              'startTime': item.startTime,
              'endTime': item.endTime,
              'duration': item.durationLabel,
              'reason': item.reason,
              'status': item.statusLabel,
            },
          )
          .toList(),
    };
  }, properties: {'keyword': str});

  add('query_repairs', '查询报修工单', '查询报修平台工单，只读，不创建或取消工单。', (a, ctx) async {
    final orders = await ref
        .read(campusApiProvider)
        .repair
        .fetchOrders(ongoing: a['ongoing'] != false);
    final keyword = (a['keyword'] as String? ?? '').trim().toLowerCase();
    final filtered = orders.where(
      (item) =>
          keyword.isEmpty ||
          '${item.title} ${item.description} ${item.catalog} ${item.status}'
              .toLowerCase()
              .contains(keyword),
    );
    return {
      'totalCount': filtered.length,
      'orders': filtered
          .take(50)
          .map(
            (item) => {
              'id': item.id,
              'code': item.code,
              'title': item.title,
              'catalog': item.catalog,
              'status': item.status,
              'description': item.description,
              'department': item.department,
            },
          )
          .toList(),
    };
  }, properties: {'ongoing': boolean, 'keyword': str});

  add(
    'open_campus_service',
    '打开校园服务',
    '用户需要手动完成充值或查看原服务页面时使用。问卷填写请使用 submit_questionnaire；本工具不会执行支付或其他提交。',
    (a, ctx) async {
      final page = a['service'] as String;
      if (!await ctx.askConfirmation(
        '打开${agentServiceLabels[page]}',
        '将进入原功能页面，由你核对并操作。Agent 不会代付或提交。',
      )) {
        return {'cancelled': true};
      }
      await openService(page);
      return {'opened': agentServiceLabels[page], 'message': '已打开页面，未代付、未提交'};
    },
    properties: {
      'service': {'type': 'string', 'enum': agentServiceLabels.keys.toList()},
    },
    required: ['service'],
  );
  return AgentToolRegistry(tools);
}

Object? _agentQuestionnaireAnswer(String id, String title, Map answers) {
  if (answers.containsKey(id)) return answers[id];
  if (answers.containsKey(title)) return answers[title];
  for (final entry in answers.entries) {
    final key = entry.key.toString().trim();
    if (key.isNotEmpty && (title.contains(key) || key.contains(title))) {
      return entry.value;
    }
  }
  return null;
}

Object? _agentMapQuestionnaireChoice(dynamic question, Object? raw) {
  String? matchOne(String value) {
    final key = value.trim();
    if (key.isEmpty) return null;
    for (final option in question.options) {
      if (option.dm == key || option.name == key) return option.dm as String;
    }
    for (final option in question.options) {
      if (option.name.contains(key) || key.contains(option.name)) {
        return option.dm as String;
      }
    }
    return null;
  }

  if (raw is List) {
    final values = raw
        .map((value) => matchOne(value.toString()))
        .whereType<String>()
        .toList();
    if (values.isEmpty) return null;
    return question.isMultiChoice ? values : values.first;
  }
  if (raw is! String) return null;
  if (question.isMultiChoice && RegExp(r'[,，、;；]').hasMatch(raw)) {
    final values = raw
        .split(RegExp(r'[,，、;；]'))
        .map(matchOne)
        .whereType<String>()
        .toList();
    return values.isEmpty ? null : values;
  }
  return matchOne(raw);
}

String _agentQuestionnairePreview(dynamic question, Object? value) {
  String optionName(String id) {
    for (final option in question.options) {
      if (option.dm == id) return option.name as String;
    }
    return id;
  }

  if (value is List) {
    return value.map((id) => optionName(id.toString())).join('、');
  }
  if (value is String && value.isNotEmpty && question.isChoice) {
    return optionName(value);
  }
  if (value == null || value == '') return '（未填写）';
  return value.toString();
}
