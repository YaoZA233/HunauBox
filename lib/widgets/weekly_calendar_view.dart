import 'dart:math' as math;

import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/motion_settings.dart';
import '../models/timetable_adjustment.dart';
import '../services/timetable_adjustment_service.dart';
import '../utils/course_color_utils.dart';
import '../utils/date_calculator.dart';
import 'app_motion.dart';
import 'course_detail_sheet.dart';
import 'top_fade_scroll_view.dart';

class WeeklyCalendarView extends StatefulWidget {
  const WeeklyCalendarView({
    super.key,
    required this.courses,
    required this.firstWeekMonday,
    this.adjustments = const [],
    this.onCourseLongPress,
    this.onDaySelected,
    this.topInset = 0,
  });

  final List<CourseModel> courses;
  final DateTime firstWeekMonday;
  final List<TimetableAdjustment> adjustments;
  final void Function(CourseModel course, int weekNumber)? onCourseLongPress;
  final ValueChanged<DateTime>? onDaySelected;
  final double topInset;

  @override
  WeeklyCalendarViewState createState() => WeeklyCalendarViewState();
}

class WeeklyCalendarViewState extends State<WeeklyCalendarView> {
  late final PageController _pages;
  late int _currentWeekNumber;
  late Map<int, List<TimetableSlot>> _weeks;
  int get currentWeekNumber => _currentWeekNumber;
  int _weekCount = 20;

  @override
  void initState() {
    super.initState();
    _resolveWeeks();
    _currentWeekNumber = DateCalculator.getCurrentWeekNumber(
      widget.firstWeekMonday,
    ).clamp(1, _weekCount);
    _pages = PageController(initialPage: _currentWeekNumber - 1);
  }

  @override
  void didUpdateWidget(covariant WeeklyCalendarView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.courses == oldWidget.courses &&
        widget.adjustments == oldWidget.adjustments) {
      return;
    }
    _resolveWeeks();
    if (_currentWeekNumber > _weekCount) {
      _currentWeekNumber = _weekCount;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pages.hasClients) {
          _pages.jumpToPage(_currentWeekNumber - 1);
        }
      });
    }
  }

  void _resolveWeeks() {
    _weeks = {};
    _weekCount = 20;
    for (final slot in TimetableAdjustmentService.slots(
      widget.courses,
      widget.adjustments,
    )) {
      _weekCount = math.max(_weekCount, math.max(slot.sourceWeek, slot.week));
      if (slot.cancelled ||
          slot.day < 1 ||
          slot.day > 7 ||
          slot.start < 1 ||
          slot.end > 12 ||
          slot.end < slot.start) {
        continue;
      }
      (_weeks[slot.week] ??= []).add(slot);
    }
  }

  void jumpToToday() =>
      _goToWeek(DateCalculator.getCurrentWeekNumber(widget.firstWeekMonday));

  void _goToWeek(int week) {
    if (!_pages.hasClients) return;
    final page = week.clamp(1, _weekCount) - 1;
    final motion = MotionSettings.of(context);
    if (motion.reduced(context) || motion.transition == AppTransition.none) {
      _pages.jumpToPage(page);
    } else {
      _pages.animateToPage(
        page,
        duration: motion.duration(context),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PageView.builder(
    controller: _pages,
    itemCount: _weekCount,
    onPageChanged: (index) => setState(() => _currentWeekNumber = index + 1),
    itemBuilder: (context, index) => AppMotionPage(
      controller: _pages,
      index: index,
      child: _weekSheet(index + 1),
    ),
  );

  Widget _weekSheet(int week) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final monday = DateCalculator.getWeekMonday(widget.firstWeekMonday, week);
    final days = List.generate(
      7,
      (index) => DateTime(monday.year, monday.month, monday.day + index),
    );
    final today = days.indexWhere(
      (day) => DateUtils.isSameDay(day, DateTime.now()),
    );
    final slots = _weeks[week] ?? const <TimetableSlot>[];
    final scroll = SingleChildScrollView(
      key: PageStorageKey('timetable-week-$week'),
      padding: EdgeInsets.fromLTRB(
        12,
        widget.topInset + (widget.topInset > 0 ? 22 : 6),
        12,
        18 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: 8,
              end: 0,
              bottom: 8,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('第$week周', style: theme.textTheme.titleLarge),
                      Text(
                        '${DateFormat('M/d').format(days.first)} – ${DateFormat('M/d').format(days.last)} · ${slots.length} 次课',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '上一周',
                  onPressed: week > 1 ? () => _goToWeek(week - 1) : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                IconButton(
                  tooltip: '下一周',
                  onPressed: week < _weekCount
                      ? () => _goToWeek(week + 1)
                      : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              // Seven readable course columns do not fit on a phone. Use a
              // full-width agenda there so every course name and classroom
              // remains visible without horizontal scrolling.
              if (constraints.maxWidth < 680) {
                return _weekAgenda(days, today, slots);
              }
              return _grid(constraints.maxWidth, days, today, slots);
            },
          ),
        ],
      ),
    );
    return widget.topInset == 0
        ? scroll
        : TopFadeScrollView(
            topInset: widget.topInset,
            fadeExtent: 20,
            child: scroll,
          );
  }

  Widget _weekAgenda(
    List<DateTime> days,
    int today,
    List<TimetableSlot> slots,
  ) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow.withValues(alpha: .54),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Row(
              children: [
                for (final (index, day) in days.indexed)
                  Expanded(child: _dayHeading(day, index == today)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        for (final (index, day) in days.indexed) ...[
          _agendaDaySection(
            day,
            index == today,
            slots.where((slot) => slot.day == index + 1).toList(),
          ),
          if (index < days.length - 1) const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _agendaDaySection(
    DateTime day,
    bool today,
    List<TimetableSlot> daySlots,
  ) {
    final colors = Theme.of(context).colorScheme;
    final grouped = _groupOverlaps(daySlots);
    final courseCount = daySlots.length;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow.withValues(alpha: .48),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: today
              ? colors.primary.withValues(alpha: .34)
              : colors.outlineVariant.withValues(alpha: .18),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _agendaDayHeader(day, today, courseCount),
            const SizedBox(height: 11),
            if (grouped.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  today ? '今天没有安排课程' : '当天没有安排课程',
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
              )
            else
              for (final (index, group) in grouped.indexed) ...[
                if (index > 0) const SizedBox(height: 8),
                if (group.length > 1) ...[
                  _overlapLabel(group, day),
                  const SizedBox(height: 6),
                ],
                for (final (slotIndex, slot) in group.indexed) ...[
                  if (slotIndex > 0) const SizedBox(height: 6),
                  _agendaCourseCard(slot, day),
                ],
              ],
          ],
        ),
      ),
    );
  }

  Widget _agendaDayHeader(DateTime day, bool today, int courseCount) {
    final colors = Theme.of(context).colorScheme;
    const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
    final label = '周${weekdays[day.weekday - 1]}';
    return Semantics(
      label:
          '${day.month}月${day.day}日，$label${today ? '，今天' : ''}，$courseCount门课',
      child: InkWell(
        onTap: widget.onDaySelected == null
            ? null
            : () => widget.onDaySelected!(day),
        borderRadius: BorderRadius.circular(12),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 4,
              height: 32,
              decoration: BoxDecoration(
                color: today ? colors.primary : colors.outlineVariant,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: today ? colors.primary : colors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${DateFormat('M月d日').format(day)} · $courseCount 门课',
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (today)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  child: Text(
                    '今天',
                    style: TextStyle(
                      color: colors.onPrimaryContainer,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _overlapLabel(List<TimetableSlot> group, DateTime day) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: '${group.length} 门课时间重叠，点击查看详情',
      child: Material(
        color: colors.tertiaryContainer.withValues(alpha: .46),
        borderRadius: BorderRadius.circular(10),
        child: AppPressable(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _showDetails(group, day),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              children: [
                Icon(
                  Icons.layers_outlined,
                  size: 16,
                  color: colors.onTertiaryContainer,
                ),
                const SizedBox(width: 7),
                Text(
                  '${group.length} 门课',
                  style: TextStyle(
                    color: colors.onTertiaryContainer,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    '时间重叠 · 点击查看合并详情',
                    softWrap: true,
                    style: TextStyle(
                      color: colors.onTertiaryContainer.withValues(alpha: .82),
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _agendaCourseCard(TimetableSlot slot, DateTime date) {
    final colors = Theme.of(context).colorScheme;
    final accent = Color.lerp(
      CourseColorUtils.getColorForCourse(slot.course.name),
      colors.primary,
      .28,
    )!;
    final classroom = slot.course.classroom.trim();
    final classroomLabel = classroom.isEmpty ? '教室待定' : classroom;
    const radius = BorderRadius.all(Radius.circular(16));
    return Semantics(
      label:
          '${slot.course.name}，${date.month}月${date.day}日，${_slotTime(slot)}，$classroomLabel',
      child: Material(
        color: colors.surfaceContainerHighest.withValues(alpha: .72),
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: AppPressable(
          borderRadius: radius,
          onTap: () => _showDetails([slot], date),
          onLongPress: widget.onCourseLongPress == null
              ? null
              : () => widget.onCourseLongPress!(slot.course, slot.sourceWeek),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: .16),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 7,
                    ),
                    child: Column(
                      children: [
                        Text(
                          '第${slot.start == slot.end ? slot.start : '${slot.start}-${slot.end}'}节',
                          style: TextStyle(
                            color: accent,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _clock(
                            DateCalculator.getSectionTime(slot.start)['start']!,
                          ),
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        slot.course.name,
                        softWrap: true,
                        style: TextStyle(
                          color: colors.onSurface,
                          fontSize: 16,
                          height: 1.28,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.location_on_outlined,
                            size: 16,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              classroomLabel,
                              softWrap: true,
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                                fontSize: 13,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 5),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 19,
                  color: colors.onSurfaceVariant.withValues(alpha: .7),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _grid(
    double width,
    List<DateTime> days,
    int today,
    List<TimetableSlot> slots,
  ) {
    final colors = Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final gutter = math.min(44.0 * scale.clamp(1, 1.4), width * .18);
    final column = (width - gutter) / 7;
    final periodHeight = 88.0 * scale.clamp(1, 2);
    const gap = 12.0;
    double offset(int index) => periodHeight * index + (index ~/ 4) * gap;
    final gridHeight = offset(11) + periodHeight;
    return Column(
      children: [
        Row(
          children: [
            SizedBox(
              width: gutter,
              child: const Text('节次', style: TextStyle(fontSize: 11)),
            ),
            for (final (index, date) in days.indexed)
              Expanded(child: _dayHeading(date, index == today)),
          ],
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: gridHeight,
          child: Stack(
            children: [
              if (today >= 0)
                Positioned(
                  top: 0,
                  bottom: 0,
                  left: gutter + today * column,
                  width: column,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.primary.withValues(alpha: .07),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              for (var index = 0; index < 12; index++) ...[
                Positioned(
                  top: offset(index),
                  left: 0,
                  right: 0,
                  child: Divider(
                    height: 1,
                    color: colors.outlineVariant.withValues(
                      alpha: index % 4 == 0 ? .70 : .32,
                    ),
                  ),
                ),
                Positioned(
                  top: offset(index) + 4,
                  left: 0,
                  width: gutter - 4,
                  child: _periodLabel(index + 1),
                ),
              ],
              for (final (day, _) in days.indexed)
                for (final group in _groupOverlaps(
                  slots.where((slot) => slot.day == day + 1),
                ))
                  Positioned(
                    top: offset(group.first.start - 1) + 2,
                    height:
                        offset(
                          group.map((slot) => slot.end).reduce(math.max) - 1,
                        ) +
                        periodHeight -
                        offset(group.first.start - 1) -
                        4,
                    left: gutter + day * column + 2,
                    width: math.max(0.0, column - 4),
                    child: _courseBlock(group, days[day]),
                  ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _dayHeading(DateTime day, bool today) {
    final c = Theme.of(context).colorScheme;
    const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
    final foreground = today ? c.onPrimaryContainer : c.onSurfaceVariant;
    return Semantics(
      label:
          '${day.month}月${day.day}日，周${weekdays[day.weekday - 1]}${today ? '，今天' : ''}',
      child: Material(
        color: today
            ? c.primaryContainer.withValues(alpha: .78)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: widget.onDaySelected == null
              ? null
              : () => widget.onDaySelected!(day),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
            child: Column(
              children: [
                ExcludeSemantics(
                  child: Text(
                    '周${weekdays[day.weekday - 1]}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10, color: foreground),
                  ),
                ),
                ExcludeSemantics(
                  child: Text(
                    '${day.day}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: today ? foreground : c.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _periodLabel(int period) {
    final c = Theme.of(context).colorScheme;
    final start = DateCalculator.getSectionTime(period)['start']!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$period',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: c.onSurface,
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            _clock(start),
            style: TextStyle(fontSize: 10, color: c.onSurfaceVariant),
          ),
        ),
      ],
    );
  }

  List<List<TimetableSlot>> _groupOverlaps(Iterable<TimetableSlot> courses) {
    final sorted = courses.toList()..sort((a, b) => a.start.compareTo(b.start));
    final groups = <List<TimetableSlot>>[];
    var lastEnd = 0;
    for (final slot in sorted) {
      if (groups.isEmpty || slot.start > lastEnd) {
        groups.add([slot]);
        lastEnd = slot.end;
      } else {
        groups.last.add(slot);
        lastEnd = math.max(lastEnd, slot.end);
      }
    }
    return groups;
  }

  Widget _courseBlock(List<TimetableSlot> group, DateTime date) {
    final slot = group.first;
    final course = slot.course;
    final c = Theme.of(context).colorScheme;
    final accent = Color.lerp(
      CourseColorUtils.getColorForCourse(course.name),
      c.primary,
      .35,
    )!;
    final fill = Color.alphaBlend(accent.withValues(alpha: .19), c.surface);
    final title = group.length == 1 ? course.name : '${group.length} 门课';
    final subtitle = group.length > 1 ? '时间重叠' : course.classroom;
    const radius = BorderRadius.all(Radius.circular(7));
    return Semantics(
      label:
          '$title，${date.month}月${date.day}日，${_slotTime(slot)}${subtitle.isEmpty ? '' : '，$subtitle'}',
      child: Material(
        color: fill.withValues(alpha: .87),
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: AppPressable(
          borderRadius: radius,
          onTap: () => _showDetails(group, date),
          onLongPress: group.length > 1 || widget.onCourseLongPress == null
              ? null
              : () => widget.onCourseLongPress!(course, slot.sourceWeek),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ColoredBox(color: accent, child: const SizedBox(width: 2)),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(3, 4, 2, 3),
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          softWrap: true,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.15,
                            color: c.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (subtitle.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            subtitle,
                            softWrap: true,
                            style: TextStyle(
                              fontSize: 10,
                              height: 1.15,
                              color: c.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _clock(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  String _slotTime(TimetableSlot slot) {
    final start = DateCalculator.getSectionTime(slot.start)['start']!;
    final end = DateCalculator.getSectionTime(slot.end)['end']!;
    return '${_clock(start)}–${_clock(end)} · 第${slot.start == slot.end ? slot.start : '${slot.start}–${slot.end}'}节';
  }

  void _showDetails(List<TimetableSlot> group, DateTime date) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      clipBehavior: Clip.antiAlias,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (index, slot) in group.indexed) ...[
                if (index > 0)
                  Divider(
                    height: 1,
                    indent: 22,
                    endIndent: 22,
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                CourseDetailSheet(
                  course: slot.course,
                  dateLabel:
                      '${DateFormat('M月d日').format(date)} · 第${slot.sourceWeek}周',
                  timeLabel: _slotTime(slot),
                  adjustmentLabel: slot.adjustment == null
                      ? null
                      : '已调课 · 原第${slot.sourceWeek}周',
                  adjustmentNote: slot.adjustment?.note,
                  onAdjust: widget.onCourseLongPress == null
                      ? null
                      : () {
                          Navigator.pop(sheetContext);
                          widget.onCourseLongPress!(
                            slot.course,
                            slot.sourceWeek,
                          );
                        },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
