import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../providers/campus_api_provider.dart';
import '../services/timetable_storage.dart';
import '../widgets/campus_loading_mark.dart';

class _SemesterRecap {
  const _SemesterRecap({
    required this.semester,
    required this.courses,
    required this.firstWeekMonday,
    required this.currentWeek,
    required this.sessions,
    required this.periods,
    required this.earlyClasses,
    required this.average,
    required this.weightedAverage,
    required this.passRate,
    required this.scoredCourses,
  });

  final String semester;
  final int courses;
  final DateTime? firstWeekMonday;
  final int currentWeek;
  final int sessions;
  final int periods;
  final int earlyClasses;
  final double? average;
  final double? weightedAverage;
  final double? passRate;
  final int scoredCourses;
}

class SemesterRecapPage extends ConsumerStatefulWidget {
  const SemesterRecapPage({super.key});

  @override
  ConsumerState<SemesterRecapPage> createState() => _SemesterRecapPageState();
}

class _SemesterRecapPageState extends ConsumerState<SemesterRecapPage> {
  _SemesterRecap? _recap;
  bool _loading = true;
  String? _error;
  int _requestId = 0;
  final _pageController = PageController();
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _requestId++;
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final requestId = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(campusApiProvider);
      final semesters = await api.scores.fetchSemesterList();
      final active =
          semesters.where((semester) => semester.isActive).firstOrNull ??
          semesters.firstOrNull;
      if (active == null) throw StateError('暂时没有可用的学期信息');

      final results = await Future.wait([
        api.scores.fetchScores(semester: active.value),
        _loadCourses(
          api,
          active.value,
        ).catchError((_) => const _TimetableSnapshot([], null)),
      ]);
      if (!mounted || requestId != _requestId) return;
      final scores = results[0] as List<ScoreModel>;
      final timetable = results[1] as _TimetableSnapshot;
      final scoreValues = scores
          .map((item) => double.tryParse(item.score.trim()))
          .whereType<double>()
          .where((score) => score.isFinite && score >= 0 && score <= 100)
          .toList();
      final weighted = <(double score, double credit)>[];
      for (final item in scores) {
        final score = double.tryParse(item.score.trim());
        final credit = double.tryParse(item.credit?.trim() ?? '');
        if (score != null &&
            score.isFinite &&
            score >= 0 &&
            score <= 100 &&
            credit != null &&
            credit.isFinite &&
            credit > 0) {
          weighted.add((score, credit));
        }
      }
      final courseStats = _courseStats(
        timetable.courses,
        firstWeekMonday: timetable.firstWeekMonday,
      );
      setState(() {
        _recap = _SemesterRecap(
          semester: active.name,
          courses: timetable.courses.length,
          firstWeekMonday: timetable.firstWeekMonday,
          currentWeek: courseStats.week,
          sessions: courseStats.sessions,
          periods: courseStats.periods,
          earlyClasses: courseStats.early,
          average: scoreValues.isEmpty
              ? null
              : scoreValues.reduce((a, b) => a + b) / scoreValues.length,
          weightedAverage: weighted.isEmpty
              ? null
              : weighted.fold<double>(
                      0,
                      (sum, item) => sum + item.$1 * item.$2,
                    ) /
                    weighted.fold<double>(0, (sum, item) => sum + item.$2),
          passRate: scoreValues.isEmpty
              ? null
              : scoreValues.where((score) => score >= 60).length *
                    100 /
                    scoreValues.length,
          scoredCourses: scoreValues.length,
        );
        _page = 0;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _loading = false;
        _error = '学期回顾加载失败，请检查校园账号登录状态后重试';
      });
    }
  }

  Future<_TimetableSnapshot> _loadCourses(
    CampusApi api,
    String expectedSemester,
  ) async {
    final storage = TimetableStorage();
    var courses = await storage.readCourseList();
    final metadata = await storage.readMetadata();
    final monday = DateTime.tryParse(
      metadata?['firstWeekMonday']?.toString() ?? '',
    );
    final cachedSemester = metadata?['semester']?.toString();
    if (courses.isNotEmpty && cachedSemester == expectedSemester) {
      return _TimetableSnapshot(courses, monday);
    }
    final fetched = await api.timetable.fetchSemesterTimetable(
      firstWeekMonday: monday,
    );
    return _TimetableSnapshot(fetched.courses, fetched.firstWeekMonday);
  }

  ({int week, int sessions, int periods, int early}) _courseStats(
    List<CourseModel> courses, {
    required DateTime? firstWeekMonday,
  }) {
    final now = DateUtils.dateOnly(DateTime.now());
    final first = firstWeekMonday == null
        ? now
        : DateUtils.dateOnly(firstWeekMonday);
    final week = firstWeekMonday == null
        ? 1
        : (now.difference(first).inDays ~/ 7 + 1).clamp(1, 25);
    var sessions = 0;
    var periods = 0;
    var early = 0;
    for (final course in courses) {
      final raw = course.weeks
          .replaceAll(RegExp(r'\([^)]*\)|（[^）]*）|周'), '')
          .trim();
      final odd = course.weeks.contains('单');
      final even = course.weeks.contains('双');
      final weeks = <int>{};
      for (final segment in raw.split(RegExp(r'[,，、\s]+'))) {
        if (segment.isEmpty) continue;
        final range = segment.split('-');
        if (range.length == 1) {
          final value = int.tryParse(range.first);
          if (value != null && value > 0 && value <= week) weeks.add(value);
        } else if (range.length == 2) {
          final start = int.tryParse(range.first);
          final end = int.tryParse(range.last);
          if (start == null || end == null || start > end) continue;
          for (var value = start; value <= end && value <= week; value++) {
            if (value > 0 && (!odd || value.isOdd) && (!even || value.isEven)) {
              weeks.add(value);
            }
          }
        }
      }
      final span = (course.endPeriod - course.startPeriod + 1).clamp(1, 12);
      sessions += weeks.length;
      periods += weeks.length * span;
      if (course.startPeriod == 1) early += weeks.length;
    }
    return (week: week, sessions: sessions, periods: periods, early: early);
  }

  Future<void> _share(_SemesterRecap recap) async {
    final text = [
      '${recap.semester} 学期回顾',
      if (recap.courses > 0) '课表包含 ${recap.courses} 门课程',
      if (recap.sessions > 0)
        '截至第 ${recap.currentWeek} 周，计划上课 ${recap.sessions} 次、共 ${recap.periods} 节',
      if (recap.average != null)
        '已出分课程 ${recap.scoredCourses} 门，平均分 ${recap.average!.toStringAsFixed(1)}',
      if (recap.weightedAverage != null)
        '按学分加权平均 ${recap.weightedAverage!.toStringAsFixed(1)}',
      if (recap.passRate != null)
        '已出分课程通过率 ${recap.passRate!.toStringAsFixed(1)}%',
      '课程数据来自课表，成绩来自教务系统；排课统计不代表实际出勤。',
    ].join('\n');
    await SharePlus.instance.share(ShareParams(text: text, subject: '学期回顾'));
  }

  @override
  Widget build(BuildContext context) {
    final recap = _recap;
    return Scaffold(
      appBar: AppBar(
        title: const Text('学期回顾'),
        actions: [
          IconButton(
            tooltip: '分享文字摘要',
            onPressed: recap == null ? null : () => _share(recap),
            icon: const Icon(Icons.ios_share_rounded),
          ),
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading && recap == null
          ? const Center(child: CampusLoadingMark(size: 38))
          : _error != null && recap == null
          ? _LoadError(message: _error!, onRetry: _load)
          : recap == null
          ? const SizedBox.shrink()
          : _buildStory(recap),
    );
  }

  Widget _buildStory(_SemesterRecap recap) {
    final pages = <Widget>[
      _StoryCard(
        color: const Color(0xFF3D5AFE),
        eyebrow: recap.semester,
        title: '这一学期，\n学习与成长都留下了轨迹',
        metric: '${recap.currentWeek}',
        unit: '周',
        note: recap.firstWeekMonday == null
            ? '尚未记录本学期第一周日期，周数按第 1 周显示'
            : '课程数据来自本机课表与教务系统',
      ),
      _StoryCard(
        color: const Color(0xFF00897B),
        eyebrow: '课程计划',
        title: '日历上安排的学习时光',
        metric: '${recap.sessions}',
        unit: '次计划课程',
        note: recap.courses == 0
            ? '暂时没有可用课表数据。刷新课表后可以补全课程统计。'
            : '${recap.courses} 门课程 · ${recap.periods} 节 · 早八 ${recap.earlyClasses} 次\n这是课表排课统计，不代表实际出勤。',
      ),
      _StoryCard(
        color: const Color(0xFF8E24AA),
        eyebrow: '学业成绩',
        title: recap.average == null ? '等待成绩更新' : '每一份努力都有回响',
        metric: recap.average?.toStringAsFixed(1) ?? '—',
        unit: recap.average == null ? '' : '平均分',
        note: recap.average == null
            ? '该学期目前没有可统计的数字成绩。'
            : '已出分 ${recap.scoredCourses} 门 · 通过率 ${recap.passRate!.toStringAsFixed(1)}%${recap.weightedAverage == null ? '' : ' · 学分加权 ${recap.weightedAverage!.toStringAsFixed(1)}'}',
      ),
    ];
    return Column(
      children: [
        Expanded(
          child: PageView.builder(
            controller: _pageController,
            itemCount: pages.length,
            onPageChanged: (page) => setState(() => _page = page),
            itemBuilder: (context, index) => pages[index],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: '上一页',
                onPressed: _page == 0
                    ? null
                    : () => _pageController.previousPage(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOut,
                      ),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Text('${_page + 1} / ${pages.length}'),
              IconButton(
                tooltip: '下一页',
                onPressed: _page == pages.length - 1
                    ? null
                    : () => _pageController.nextPage(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOut,
                      ),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TimetableSnapshot {
  const _TimetableSnapshot(this.courses, this.firstWeekMonday);
  final List<CourseModel> courses;
  final DateTime? firstWeekMonday;
}

class _StoryCard extends StatelessWidget {
  const _StoryCard({
    required this.color,
    required this.eyebrow,
    required this.title,
    required this.metric,
    required this.unit,
    required this.note,
  });
  final Color color;
  final String eyebrow;
  final String title;
  final String metric;
  final String unit;
  final String note;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.fromLTRB(18, 18, 18, 0),
    padding: const EdgeInsets.fromLTRB(28, 38, 28, 32),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(28),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          eyebrow,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.76),
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 24),
        Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 28,
            height: 1.25,
            fontWeight: FontWeight.w800,
          ),
        ),
        const Spacer(),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Flexible(
              child: Text(
                metric,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 76,
                  height: 1,
                  fontWeight: FontWeight.w900,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            if (unit.isNotEmpty) ...[
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  unit,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 18),
        Text(
          note,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.86),
            fontSize: 15,
            height: 1.55,
          ),
        ),
      ],
    ),
  );
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_outlined, size: 44),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('重试'),
          ),
        ],
      ),
    ),
  );
}
