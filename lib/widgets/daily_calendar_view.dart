import 'package:chilleast_core/chilleast_core.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/timetable_adjustment.dart';
import '../services/timetable_adjustment_service.dart';
import '../utils/date_calculator.dart';
import 'app_motion.dart';
import 'top_fade_scroll_view.dart';

class DailyCalendarView extends StatefulWidget {
  const DailyCalendarView({
    super.key,
    required this.courses,
    required this.firstWeekMonday,
    this.adjustments = const [],
    this.onCourseLongPress,
    this.active = true,
    this.initialDate,
    this.topInset = 0,
    this.now = DateTime.now,
  });

  final List<CourseModel> courses;
  final DateTime firstWeekMonday;
  final List<TimetableAdjustment> adjustments;
  final void Function(CourseModel course, int weekNumber)? onCourseLongPress;
  final bool active;
  final DateTime? initialDate;
  final double topInset;
  final DateTime Function() now;

  @override
  DailyCalendarViewState createState() => DailyCalendarViewState();
}

class DailyCalendarViewState extends State<DailyCalendarView>
    with WidgetsBindingObserver {
  final _selectedDateKey = GlobalKey();
  final _dateScroll = ScrollController();
  final _courseScroll = ScrollController();
  final _schedule = <DateTime, List<TimetableSlot>>{};
  late DateTime _selectedDate;
  late DateTime _now;
  late bool _followToday;
  Timer? _timer;

  int get currentWeekNumber => DateCalculator.getCurrentWeekNumber(
    widget.firstWeekMonday,
    _selectedDate,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _now = widget.now();
    _selectedDate = DateUtils.dateOnly(widget.initialDate ?? _now);
    _followToday = DateUtils.isSameDay(_selectedDate, _now);
    _resolveSchedule();
    _scheduleClock();
    _revealSelectedDate();
  }

  @override
  void didUpdateWidget(covariant DailyCalendarView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _resolveSchedule();
    _now = widget.now();
    if (_followToday) _selectedDate = DateUtils.dateOnly(_now);
    _scheduleClock();
    if (widget.active && !oldWidget.active) _revealSelectedDate();
  }

  void _resolveSchedule() {
    _schedule.clear();
    for (final slot in TimetableAdjustmentService.slots(
      widget.courses,
      widget.adjustments,
    )) {
      if (slot.cancelled) continue;
      final date = DateUtils.dateOnly(
        DateCalculator.calculateDate(
          firstWeekMonday: widget.firstWeekMonday,
          weekNumber: slot.week,
          dayOfWeek: slot.day,
        ),
      );
      (_schedule[date] ??= []).add(slot);
    }
    for (final slots in _schedule.values) {
      slots.sort((a, b) {
        final start = a.start.compareTo(b.start);
        if (start != 0) return start;
        final end = a.end.compareTo(b.end);
        return end != 0 ? end : a.course.name.compareTo(b.course.name);
      });
    }
  }

  void _scheduleClock() {
    _timer?.cancel();
    if (!widget.active) return;
    // Course boundaries are minute-aligned; also update the date at midnight.
    final delay = 60000 - _now.second * 1000 - _now.millisecond;
    _timer = Timer(Duration(milliseconds: delay), _refreshClock);
  }

  void _refreshClock() {
    if (!mounted) return;
    final previous = _selectedDate;
    setState(() {
      _now = widget.now();
      if (_followToday) _selectedDate = DateUtils.dateOnly(_now);
    });
    if (previous != _selectedDate) {
      _resetCourseScroll();
      _revealSelectedDate();
    }
    _scheduleClock();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshClock();
    if (state == AppLifecycleState.paused) _timer?.cancel();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _dateScroll.dispose();
    _courseScroll.dispose();
    super.dispose();
  }

  void jumpToToday() => _selectDate(widget.now());

  void showDate(DateTime date) => _selectDate(date);

  void _selectDate(DateTime date) {
    setState(() {
      _now = widget.now();
      _selectedDate = DateUtils.dateOnly(date);
      _followToday = DateUtils.isSameDay(_selectedDate, _now);
    });
    _resetCourseScroll();
    _revealSelectedDate();
  }

  void _resetCourseScroll() {
    if (_courseScroll.hasClients) _courseScroll.jumpTo(0);
  }

  void _revealSelectedDate() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _selectedDateKey.currentContext;
      if (!mounted || target == null || !_dateScroll.hasClients) return;
      _dateScroll.position.ensureVisible(
        target.findRenderObject()!,
        alignment: .5,
      );
    });
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      currentDate: widget.now(),
      firstDate: DateTime(math.min(2000, _selectedDate.year)),
      lastDate: DateTime(math.max(2100, _selectedDate.year), 12, 31),
    );
    if (mounted && date != null) _selectDate(date);
  }

  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  String _dateLabel(DateTime date) => '${date.year}年${date.month}月${date.day}日';

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final monday = DateUtils.dateOnly(
      DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day - _selectedDate.weekday + 1,
      ),
    );
    final courses = _schedule[_selectedDate] ?? const <TimetableSlot>[];
    final isToday = DateUtils.isSameDay(_selectedDate, _now);
    final scroll = CustomScrollView(
      controller: _courseScroll,
      slivers: [
        if (widget.topInset > 0)
          SliverToBoxAdapter(child: SizedBox(height: widget.topInset + 22)),
        SliverToBoxAdapter(
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: '上一周',
                    onPressed: () => _selectDate(
                      DateTime(
                        _selectedDate.year,
                        _selectedDate.month,
                        _selectedDate.day - 7,
                      ),
                    ),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Expanded(
                    child: TextButton(
                      onPressed: _pickDate,
                      child: Column(
                        children: [
                          Text(
                            _dateLabel(_selectedDate),
                            textAlign: TextAlign.center,
                          ),
                          Text(
                            '${currentWeekNumber < 1 ? '学期开始前' : '第$currentWeekNumber周'} · 星期${_weekdays[_selectedDate.weekday - 1]}',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '下一周',
                    onPressed: () => _selectDate(
                      DateTime(
                        _selectedDate.year,
                        _selectedDate.month,
                        _selectedDate.day + 7,
                      ),
                    ),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
              LayoutBuilder(
                builder: (context, constraints) {
                  final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                  final width = math.max(
                    48.0 * scale,
                    (constraints.maxWidth - 48) / 7,
                  );
                  return SingleChildScrollView(
                    controller: _dateScroll,
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        for (var day = 0; day < 7; day++)
                          Padding(
                            padding: EdgeInsets.only(right: day == 6 ? 0 : 4),
                            child: _dateButton(
                              DateTime(
                                monday.year,
                                monday.month,
                                monday.day + day,
                              ),
                              width,
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${isToday ? '今日课程' : '当天课程'} · ${courses.length}门',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (courses.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.free_breakfast_outlined,
                    size: 48,
                    color: colors.primary,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    isToday ? '今天没有课程' : '当天没有课程',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  const Text('可通过上方日期查看其他安排', textAlign: TextAlign.center),
                ],
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              12,
              0,
              12,
              16 + MediaQuery.paddingOf(context).bottom,
            ),
            sliver: SliverList.builder(
              itemCount: courses.length,
              itemBuilder: (context, index) => _courseCard(courses[index]),
            ),
          ),
      ],
    );
    return widget.topInset == 0
        ? scroll
        : TopFadeScrollView(
            topInset: widget.topInset,
            fadeExtent: 20,
            child: scroll,
          );
  }

  Widget _dateButton(DateTime date, double width) {
    final colors = Theme.of(context).colorScheme;
    final selected = date == _selectedDate;
    final today = DateUtils.isSameDay(date, _now);
    final count = _schedule[date]?.length ?? 0;
    final foreground = selected ? colors.onPrimaryContainer : colors.onSurface;
    return Semantics(
      selected: selected,
      button: true,
      onTap: () => _selectDate(date),
      label:
          '${_dateLabel(date)}，星期${_weekdays[date.weekday - 1]}${today ? '，今天' : ''}，${count == 0 ? '无课' : '$count门课程'}',
      excludeSemantics: true,
      child: SizedBox(
        key: selected
            ? _selectedDateKey
            : ValueKey('day-${date.toIso8601String()}'),
        width: width,
        child: Material(
          color: selected
              ? colors.primaryContainer.withValues(alpha: .8)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          clipBehavior: Clip.antiAlias,
          child: AppPressable(
            onTap: () => _selectDate(date),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                children: [
                  Text(
                    _weekdays[date.weekday - 1],
                    style: TextStyle(
                      color: today && !selected ? colors.primary : foreground,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${date.day}',
                    style: TextStyle(
                      color: foreground,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    count == 0 ? '休' : '$count课',
                    style: TextStyle(color: foreground, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  TimeOfDay _start(TimetableSlot slot) =>
      DateCalculator.getSectionTime(slot.start)['start']!;
  TimeOfDay _end(TimetableSlot slot) =>
      DateCalculator.getSectionTime(slot.end)['end']!;
  String _time(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  String _period(TimetableSlot slot) =>
      slot.start == slot.end ? '${slot.start}节' : '${slot.start}-${slot.end}节';

  String _status(TimetableSlot slot) {
    DateTime at(TimeOfDay time) => DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      time.hour,
      time.minute,
    );
    if (!_now.isBefore(at(_end(slot)))) return '已结束';
    return _now.isBefore(at(_start(slot))) ? '未开始' : '上课中';
  }

  Widget _courseCard(TimetableSlot slot) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = _status(slot);
    final active = status == '上课中';
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final accent = active ? colors.onPrimaryContainer : colors.onSurface;
    final times = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _time(_start(slot)),
          style: theme.textTheme.titleMedium?.copyWith(color: accent),
        ),
        Text(_time(_end(slot)), style: muted),
        Text(_period(slot), style: muted),
      ],
    );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(slot.course.name, style: theme.textTheme.titleMedium),
        const SizedBox(height: 5),
        Text(
          '教室：${slot.course.classroom.trim().isEmpty ? '暂未提供' : slot.course.classroom}',
          style: muted,
        ),
        Text(
          '老师：${slot.course.teacher.trim().isEmpty ? '暂未提供' : slot.course.teacher}',
          style: muted,
        ),
        const SizedBox(height: 7),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            Text(
              status,
              style: theme.textTheme.labelMedium?.copyWith(
                color: active
                    ? colors.onPrimaryContainer
                    : colors.onSurfaceVariant,
              ),
            ),
            if (slot.adjustment != null)
              Text(
                '已调课',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.primary,
                ),
              ),
          ],
        ),
      ],
    );
    return Column(
      key: ValueKey('daily-course-${slot.course.id}-${slot.sourceWeek}'),
      children: [
        Material(
          type: MaterialType.transparency,
          child: AppPressable(
            onTap: () => _showDetail(slot),
            onLongPress: widget.onCourseLongPress == null
                ? null
                : () => widget.onCourseLongPress!(slot.course, slot.sourceWeek),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
                  if (scale > 1.6 || constraints.maxWidth < 250) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [times, const SizedBox(height: 10), details],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 60 * scale, child: times),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(2, 6, 12, 0),
                        child: Icon(
                          Icons.circle,
                          size: 7,
                          color: active
                              ? colors.primary
                              : colors.outlineVariant,
                        ),
                      ),
                      Expanded(child: details),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        Divider(
          height: 1,
          indent: 8,
          endIndent: 8,
          color: colors.outlineVariant.withValues(alpha: .40),
        ),
      ],
    );
  }

  Widget _info(IconData icon, String text) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(
        icon,
        size: 18,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    ],
  );

  void _showDetail(TimetableSlot slot) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                slot.course.name,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              Text('日期：${_dateLabel(_selectedDate)}'),
              Text(
                '时间：${_time(_start(slot))}–${_time(_end(slot))} · ${_period(slot)}',
              ),
              const SizedBox(height: 12),
              _info(
                Icons.location_on_outlined,
                '教室：${slot.course.classroom.trim().isEmpty ? '暂未提供' : slot.course.classroom}',
              ),
              const SizedBox(height: 8),
              _info(
                Icons.person_outline_rounded,
                '老师：${slot.course.teacher.trim().isEmpty ? '暂未提供' : slot.course.teacher}',
              ),
              if (slot.adjustment != null) ...[
                const SizedBox(height: 12),
                Text(
                  '已调课 · 原第${slot.sourceWeek}周星期${_weekdays[slot.course.dayOfWeek - 1]}',
                ),
                if (slot.adjustment!.note.trim().isNotEmpty)
                  Text('备注：${slot.adjustment!.note}'),
              ],
              if (widget.onCourseLongPress != null) ...[
                const SizedBox(height: 16),
                FilledButton.tonalIcon(
                  onPressed: () {
                    Navigator.pop(context);
                    widget.onCourseLongPress!(slot.course, slot.sourceWeek);
                  },
                  icon: const Icon(Icons.swap_horiz_rounded),
                  label: const Text('调整这次课程'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
