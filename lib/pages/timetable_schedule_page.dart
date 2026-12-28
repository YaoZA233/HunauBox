import 'dart:async';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/timetable_adjustment.dart';
import '../models/weather.dart';
import '../providers/exam_provider.dart';
import '../providers/homework_provider.dart';
import '../providers/weather_provider.dart';
import '../services/schedule_repository.dart';
import '../services/timetable_adjustment_service.dart';
import '../utils/date_calculator.dart';
import '../widgets/campus_records_ui.dart';

class TimetableSchedulePage extends ConsumerStatefulWidget {
  const TimetableSchedulePage({
    super.key,
    this.courses = const [],
    this.firstWeekMonday,
    this.adjustments = const [],
    this.initialDate,
    this.now,
  });
  final List<CourseModel> courses;
  final DateTime? firstWeekMonday;
  final List<TimetableAdjustment> adjustments;
  final DateTime? initialDate;
  final DateTime Function()? now;

  @override
  ConsumerState<TimetableSchedulePage> createState() =>
      _TimetableSchedulePageState();
}

class _TimetableSchedulePageState extends ConsumerState<TimetableSchedulePage> {
  late DateTime _date;
  late final DateTime _anchorDate;
  List<ScheduleEntry> _events = const [];
  final Map<String, List<ScheduleEntry>> _eventsByDate = {};
  int _loadGeneration = 0;
  Timer? _clockTimer;
  bool _morningExpanded = true;
  bool _afternoonExpanded = true;
  static const int _initialPage = 10000;
  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    _anchorDate = DateUtils.dateOnly(widget.initialDate ?? _now());
    _date = _anchorDate;
    _pageController = PageController(initialPage: _initialPage);
    // The timeline only displays minute-resolution times; rebuilding every
    // second needlessly re-renders the full day's schedule.
    _scheduleClockRefresh();
    ScheduleRepository.instance.addListener(_load);
    _load();
  }

  DateTime _now() => widget.now?.call() ?? DateTime.now();

  void _scheduleClockRefresh() {
    final now = _now();
    final nextMinute = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute + 1,
    );
    _clockTimer = Timer(nextMinute.difference(now), () {
      if (!mounted) return;
      setState(() {});
      _scheduleClockRefresh();
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _pageController.dispose();
    ScheduleRepository.instance.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    final requested = _date;
    final key = ScheduleRepository.dateKey(requested);
    final events = await ScheduleRepository.instance.read(requested);
    _eventsByDate[key] = events;
    if (mounted && generation == _loadGeneration && requested == _date) {
      setState(() => _events = events);
    }
  }

  void _setDate(DateTime date, {bool animate = false}) {
    final normalized = DateUtils.dateOnly(date);
    final offset = normalized.difference(_anchorDate).inDays;
    final page = _initialPage + offset;
    if (_pageController.hasClients && _pageController.page?.round() != page) {
      if (animate) {
        _pageController.animateToPage(
          page,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      } else {
        _pageController.jumpToPage(page);
      }
    } else {
      _changeDate(normalized);
    }
  }

  void _changeDate(DateTime date, {int? page}) {
    final normalized = DateUtils.dateOnly(date);
    if (normalized == _date) return;
    setState(() {
      _date = normalized;
      _events = const [];
    });
    _load();
  }

  DateTime _dateForPage(int page) =>
      DateUtils.dateOnly(_anchorDate.add(Duration(days: page - _initialPage)));

  List<_Course> _courses(DateTime date) {
    final monday = widget.firstWeekMonday;
    if (monday == null) return const [];
    final week = DateCalculator.getCurrentWeekNumber(monday, date);
    if (week < 1) return const [];
    final slots =
        TimetableAdjustmentService.slots(widget.courses, widget.adjustments)
            .where(
              (s) => !s.cancelled && s.week == week && s.day == date.weekday,
            )
            .toList()
          ..sort((a, b) => a.start.compareTo(b.start));
    return [
      for (final slot in slots)
        _Course(
          slot.course.name,
          slot.start,
          slot.end,
          DateCalculator.getSectionTime(slot.start)['start']!,
          DateCalculator.getSectionTime(slot.end)['end']!,
        ),
    ];
  }

  List<_TimelineItem> _items(DateTime date) {
    final result = <_TimelineItem>[];
    for (final course in _courses(date)) {
      final start = _at(date, course.startTime);
      result.add(
        _TimelineItem(
          start,
          '${_formatTime(course.startTime)}–${_formatTime(course.endTime)}',
          course.title,
          '课程 · ${course.start}-${course.end}节',
        ),
      );
    }
    final homework =
        ref.watch(homeworkProvider).valueOrNull ?? const <HomeworkModel>[];
    for (final item in homework) {
      final due = item.endTime;
      if (due != null && DateUtils.isSameDay(due, date)) {
        result.add(_TimelineItem(due, _formatTime(due), item.title, '作业'));
      }
    }
    final exams =
        ref.watch(examProvider).valueOrNull ?? const <ExamScheduleModel>[];
    for (final item in exams) {
      final time = item.time;
      if (time != null && DateUtils.isSameDay(time, date)) {
        result.add(
          _TimelineItem(
            time,
            _formatTime(time),
            item.title.isNotEmpty ? item.title : item.courseName,
            '考试',
          ),
        );
      }
    }
    final events =
        _eventsByDate[ScheduleRepository.dateKey(date)] ??
        (date == _date ? _events : const <ScheduleEntry>[]);
    for (final event in events) {
      final start = _parseTime(event.start);
      result.add(
        _TimelineItem(
          start == null ? null : _at(date, start),
          event.end == null ? event.start : '${event.start}–${event.end}',
          event.title,
          event.type,
          event: event,
        ),
      );
    }
    result.sort((a, b) {
      if (a.start == null) return b.start == null ? 0 : 1;
      if (b.start == null) return -1;
      return a.start!.compareTo(b.start!);
    });
    return result;
  }

  DateTime _at(DateTime date, TimeOfDay time) =>
      DateTime(date.year, date.month, date.day, time.hour, time.minute);
  static TimeOfDay? _parseTime(String value) {
    final parts = value.split(':');
    if (parts.length != 2) return null;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null || hour > 23 || minute > 59) return null;
    return TimeOfDay(hour: hour, minute: minute);
  }

  static String _formatTime(dynamic value) {
    if (value is TimeOfDay) {
      return '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
    }
    final time = value as DateTime;
    return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date != null) _setDate(date, animate: true);
  }

  Future<void> _add() async {
    final result = await showModalBottomSheet<_EventFormResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _EventForm(),
    );
    if (result == null || !mounted) return;
    await ScheduleRepository.instance.add(
      ScheduleEntry(
        date: ScheduleRepository.dateKey(_date),
        title: result.title,
        start: result.start,
        end: result.end,
        type: result.type,
      ),
    );
  }

  Future<void> _delete(ScheduleEntry entry) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除日程？'),
        content: Text('将删除「${entry.title}」'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (yes == true) await ScheduleRepository.instance.remove(entry);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('日程图'),
        actions: [
          IconButton(
            tooltip: '选择日期',
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_month_outlined),
          ),
        ],
      ),
      floatingActionButton: _items(_date).isEmpty
          ? null
          : FloatingActionButton(
              tooltip: '添加日程',
              onPressed: _add,
              child: const Icon(Icons.add),
            ),
      body: PageView.builder(
        controller: _pageController,
        itemBuilder: (context, page) {
          final pageDate = _dateForPage(page);
          return _dayPage(context, pageDate);
        },
        onPageChanged: (page) => _changeDate(_dateForPage(page), page: page),
      ),
    );
  }

  Widget _dayPage(BuildContext context, DateTime pageDate) {
    final items = _items(pageDate);
    final weather = ref.watch(weatherProvider);
    final colors = Theme.of(context).colorScheme;
    return Stack(
      children: [
        ListView(
          key: ValueKey(pageDate),
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    colors.primaryContainer,
                    Color.lerp(
                      colors.primaryContainer,
                      colors.surfaceContainerHigh,
                      .38,
                    )!,
                  ],
                ),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${pageDate.month}月${pageDate.day}日 · 星期${'一二三四五六日'[pageDate.weekday - 1]}',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                                color: colors.onPrimaryContainer,
                              ),
                        ),
                      ],
                    ),
                  ),
                  if (weather.data != null &&
                      weather.data!.freshAt(DateTime.now()))
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Icon(
                          weather.data!.icon,
                          size: 25,
                          color: colors.onPrimaryContainer,
                        ),
                        Text(
                          '${weather.data!.label} ${weatherTemperature(weather.data!.temperature, weather.settings.unit)}',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: colors.onPrimaryContainer),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            if (items.isEmpty)
              CampusRecordsEmpty(
                title: '当天暂无安排',
                description: '左右滑动切换日期，也可以为这一天添加一个日程。',
                action: FilledButton.tonalIcon(
                  onPressed: _add,
                  icon: const Icon(Icons.add),
                  label: const Text('添加日程'),
                ),
              )
            else
              _timeline(context, items),
          ],
        ),
      ],
    );
  }

  Widget _timeline(BuildContext context, List<_TimelineItem> items) {
    final morning = items.where((item) => _isMorning(item)).toList();
    final afternoon = items
        .where((item) => item.start != null && !_isMorning(item))
        .toList();
    final undated = items.where((item) => item.start == null).toList();
    final now = _now();
    final next =
        items.isNotEmpty &&
            items.first.start != null &&
            DateUtils.isSameDay(items.first.start!, now)
        ? _nextItem(items, now)
        : null;
    return Column(
      children: [
        _timelineGroup(context, '上午', morning, _morningExpanded, () {
          setState(() => _morningExpanded = !_morningExpanded);
        }, next),
        _timelineGroup(context, '下午', afternoon, _afternoonExpanded, () {
          setState(() => _afternoonExpanded = !_afternoonExpanded);
        }, next),
        for (final item in undated)
          _timelineRow(
            context,
            item,
            false,
            false,
            Theme.of(context).colorScheme,
          ),
      ],
    );
  }

  static bool _isMorning(_TimelineItem item) =>
      item.start != null && item.start!.hour < 12;

  static _TimelineItem? _nextItem(List<_TimelineItem> items, DateTime now) {
    final timed = items.where((item) => item.start != null).toList();
    final upcoming = timed.where((item) => !item.start!.isBefore(now));
    return upcoming.isEmpty ? null : upcoming.first;
  }

  Widget _timelineGroup(
    BuildContext context,
    String label,
    List<_TimelineItem> items,
    bool expanded,
    VoidCallback toggle,
    _TimelineItem? next,
  ) {
    if (items.isEmpty) return const SizedBox.shrink();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 220);
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          expanded: expanded,
          label: '$label日程',
          child: InkWell(
            onTap: toggle,
            child: Padding(
              padding: const EdgeInsets.only(top: 18, bottom: 12),
              child: Row(
                children: [
                  Icon(
                    label == '上午'
                        ? Icons.wb_sunny_outlined
                        : Icons.nights_stay_outlined,
                    size: 19,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 9),
                  Text(
                    label,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  AnimatedRotation(
                    turns: expanded ? 0 : -0.25,
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    child: const Icon(Icons.expand_more),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: duration,
          curve: Curves.easeOutCubic,
          child: expanded
              ? Column(
                  children: [
                    for (var i = 0; i < items.length; i++)
                      _timelineRow(
                        context,
                        items[i],
                        i != items.length - 1,
                        identical(items[i], next),
                        colors,
                      ),
                  ],
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _timelineRow(
    BuildContext context,
    _TimelineItem item,
    bool hasLine,
    bool isNext,
    ColorScheme colors,
  ) {
    final markerColor = isNext ? colors.tertiary : colors.primary;
    final markerBackground = isNext
        ? colors.tertiaryContainer
        : colors.primaryContainer;
    final markerIconColor = isNext
        ? colors.onTertiaryContainer
        : colors.onPrimaryContainer;
    final timeStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: isNext ? colors.tertiary : null,
      fontWeight: isNext ? FontWeight.w700 : null,
    );
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 94,
            child: Padding(
              padding: const EdgeInsets.only(top: 14, right: 6),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.topLeft,
                child: Text(
                  item.time,
                  maxLines: 1,
                  softWrap: false,
                  style: timeStyle,
                ),
              ),
            ),
          ),
          SizedBox(
            width: 20,
            child: Column(
              children: [
                Container(
                  key: isNext ? const ValueKey('next-timeline-node') : null,
                  width: 24,
                  height: 24,
                  margin: const EdgeInsets.only(top: 10),
                  decoration: BoxDecoration(
                    color: markerBackground,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _itemIcon(item),
                    size: 14,
                    color: markerIconColor,
                  ),
                ),
                if (hasLine)
                  Expanded(
                    child: CustomPaint(
                      painter: _DottedLinePainter(color: colors.outlineVariant),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: GestureDetector(
                onLongPress: item.event == null
                    ? null
                    : () => _delete(item.event!),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: isNext
                          ? markerColor.withValues(alpha: .45)
                          : colors.outlineVariant.withValues(alpha: .35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        item.type,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  IconData _itemIcon(_TimelineItem item) {
    if (item.type.startsWith('课程')) return Icons.school_outlined;
    if (item.type == '作业') return Icons.assignment_outlined;
    if (item.type == '考试') return Icons.event_available_outlined;
    return Icons.event_note_outlined;
  }
}

class _DottedLinePainter extends CustomPainter {
  const _DottedLinePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    const radius = 1.5;
    const spacing = 8.0;
    for (var y = 2.0; y < size.height; y += spacing) {
      canvas.drawCircle(Offset(size.width / 2, y), radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DottedLinePainter oldDelegate) =>
      oldDelegate.color != color;
}

class _TimelineItem {
  const _TimelineItem(
    this.start,
    this.time,
    this.title,
    this.type, {
    this.event,
  });
  final DateTime? start;
  final String time, title, type;
  final ScheduleEntry? event;
}

class _Course {
  const _Course(this.title, this.start, this.end, this.startTime, this.endTime);
  final String title;
  final int start, end;
  final TimeOfDay startTime, endTime;
}

class _EventFormResult {
  const _EventFormResult(this.title, this.start, this.end, this.type);
  final String title, start, type;
  final String? end;
}

class _EventForm extends StatefulWidget {
  const _EventForm();
  @override
  State<_EventForm> createState() => _EventFormState();
}

class _EventFormState extends State<_EventForm> {
  final _title = TextEditingController();
  TimeOfDay? _start = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay? _end;
  String _type = '自定义';
  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  String _time(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  Future<void> _pick(bool end) async {
    final value = await showTimePicker(
      context: context,
      initialTime: (end ? _end : _start) ?? const TimeOfDay(hour: 9, minute: 0),
    );
    if (value != null) {
      setState(() {
        if (end) {
          _end = value;
        } else {
          _start = value;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      8,
      20,
      MediaQuery.viewInsetsOf(context).bottom + 24,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('新增日程', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 18),
        TextField(
          controller: _title,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '日程名称',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _type,
          decoration: const InputDecoration(
            labelText: '类型',
            border: OutlineInputBorder(),
          ),
          items: const [
            '自定义',
            '作业',
            '考试',
          ].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
          onChanged: (v) {
            if (v != null) setState(() => _type = v);
          },
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: () => _pick(false),
                icon: const Icon(Icons.play_arrow_outlined),
                label: Text(_start == null ? '开始时间' : _time(_start!)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: () => _pick(true),
                icon: const Icon(Icons.stop_outlined),
                label: Text(_end == null ? '结束时间' : _time(_end!)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () {
              final title = _title.text.trim();
              if (title.isEmpty) return;
              if (_start != null &&
                  _end != null &&
                  (_end!.hour * 60 + _end!.minute) <=
                      (_start!.hour * 60 + _start!.minute)) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('结束时间必须晚于开始时间')));
                return;
              }
              Navigator.pop(
                context,
                _EventFormResult(
                  title,
                  _start == null ? '时间未定' : _time(_start!),
                  _end == null ? null : _time(_end!),
                  _type,
                ),
              );
            },
            child: const Text('保存'),
          ),
        ),
      ],
    ),
  );
}
