import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
    required this.lowestScore,
    required this.highestScore,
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
  final double? lowestScore;
  final double? highestScore;
}

class SemesterRecapPage extends ConsumerStatefulWidget {
  const SemesterRecapPage({super.key});
  @override
  ConsumerState<SemesterRecapPage> createState() => _SemesterRecapPageState();
}

class _SemesterRecapPageState extends ConsumerState<SemesterRecapPage>
    with SingleTickerProviderStateMixin {
  _SemesterRecap? _recap;
  bool _loading = true;
  String? _error;
  int _requestId = 0;
  late final PageController _pageController = PageController();
  late final AnimationController _ambientController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 7200),
  );
  int _page = 0;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _ambientController.repeat(reverse: true);
    _load();
  }

  @override
  void dispose() {
    _requestId++;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _ambientController.dispose();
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
      final stats = _courseStats(
        timetable.courses,
        firstWeekMonday: timetable.firstWeekMonday,
      );
      setState(() {
        _recap = _SemesterRecap(
          semester: active.name,
          courses: timetable.courses.length,
          firstWeekMonday: timetable.firstWeekMonday,
          currentWeek: stats.week,
          sessions: stats.sessions,
          periods: stats.periods,
          earlyClasses: stats.early,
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
          lowestScore: scoreValues.isEmpty
              ? null
              : scoreValues.reduce((a, b) => a < b ? a : b),
          highestScore: scoreValues.isEmpty
              ? null
              : scoreValues.reduce((a, b) => a > b ? a : b),
        );
        _page = 0;
        if (_pageController.hasClients) {
          _pageController.jumpToPage(0);
        }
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
    final courses = await storage.readCourseList();
    final metadata = await storage.readMetadata();
    final monday = DateTime.tryParse(
      metadata?['firstWeekMonday']?.toString() ?? '',
    );
    if (courses.isNotEmpty &&
        metadata?['semester']?.toString() == expectedSemester) {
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

  @override
  Widget build(BuildContext context) {
    final recap = _recap;
    return Scaffold(
      backgroundColor: const Color(0xFF12151C),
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
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final pages = <_StoryChapter>[
      _StoryChapter(
        eyebrow: recap.semester,
        title: '这一学期，\n学习与成长都留下了轨迹',
        metric: '${recap.currentWeek}',
        unit: '周',
        note: recap.firstWeekMonday == null
            ? '尚未记录本学期第一周日期，周数按第 1 周显示'
            : '课程数据来自本机课表与教务系统',
      ),
      _StoryChapter(
        eyebrow: '课程计划',
        title: '日历上安排的学习时光',
        metric: '${recap.sessions}',
        unit: '次计划课程',
        note: recap.courses == 0
            ? '暂时没有可用课表数据。刷新课表后可以补全课程统计。'
            : '${recap.courses} 门课程 · ${recap.periods} 节 · 早八 ${recap.earlyClasses} 次\n这是课表排课统计，不代表实际出勤。',
      ),
      _StoryChapter(
        eyebrow: '学业成绩',
        title: recap.average == null ? '等待成绩更新' : '成绩记录与阶段回望',
        metric: recap.average?.toStringAsFixed(1) ?? '—',
        unit: recap.average == null ? '' : '平均分',
        note: recap.average == null
            ? '该学期目前没有可统计的数字成绩。成绩发布后，平均分与通过情况会在这里呈现。'
            : '已出分 ${recap.scoredCourses} 门；通过率 ${recap.passRate!.toStringAsFixed(1)}%。${recap.weightedAverage == null ? '' : '按学分加权平均为 ${recap.weightedAverage!.toStringAsFixed(1)}。'}${recap.lowestScore == null ? '' : '当前成绩范围为 ${recap.lowestScore!.toStringAsFixed(1)} 至 ${recap.highestScore!.toStringAsFixed(1)} 分。'}',
      ),
      const _StoryChapter(
        eyebrow: '这一段旅程',
        title: '把计划与成绩放在一起看',
        metric: '',
        unit: '',
        note:
            '这份回顾汇总了当前学期可读取的课表与教务成绩。课表统计反映安排的课程次数与节数，不代表实际出勤；成绩统计仅纳入可解析的百分制数字成绩。数据可能随教务系统更新而变化。',
      ),
    ];
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: _RecapAmbientPainter(
              reduceMotion
                  ? const AlwaysStoppedAnimation(0.5)
                  : _ambientController,
            ),
          ),
        ),
        PageView.builder(
          controller: _pageController,
          itemCount: pages.length,
          onPageChanged: (page) => setState(() => _page = page),
          itemBuilder: (context, index) => AnimatedBuilder(
            animation: _pageController,
            child: _ChapterView(
              key: ValueKey('$index-$_page'),
              chapter: pages[index],
              index: index,
              reduceMotion: reduceMotion || index != _page,
              accent: const Color(0xFF9DE4F3),
              foreground: Colors.white,
              background: Colors.transparent,
            ),
            builder: (context, child) {
              final position =
                  _pageController.hasClients &&
                      _pageController.position.haveDimensions
                  ? (_pageController.page ?? _page.toDouble()) - index
                  : (_page - index).toDouble();
              final offset = position.clamp(-1.0, 1.0);
              if (reduceMotion) return child!;
              return Opacity(
                opacity: (1 - offset.abs() * .35).clamp(0.0, 1.0),
                child: Transform(
                  alignment: offset > 0
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, .001)
                    ..rotateY(offset * .20),
                  child: child,
                ),
              );
            },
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

class _StoryChapter {
  const _StoryChapter({
    required this.eyebrow,
    required this.title,
    required this.metric,
    required this.unit,
    required this.note,
  });
  final String eyebrow;
  final String title;
  final String metric;
  final String unit;
  final String note;
}

class _RecapAmbientPainter extends CustomPainter {
  const _RecapAmbientPainter(this.animation) : super(repaint: animation);
  final Animation<double> animation;
  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    canvas.drawColor(const Color(0xFF11151D), BlendMode.src);
    final blobs = [
      (
        Offset(size.width * (.18 + .18 * t), size.height * (.92 - .10 * t)),
        size.width * 1.02,
        const Color(0xFF54C8FF),
        .30,
      ),
      (
        Offset(size.width * (.88 - .20 * t), size.height * (.83 - .12 * t)),
        size.width * .78,
        const Color(0xFF9C7BFF),
        .27,
      ),
      (
        Offset(size.width * (.48 - .10 * t), size.height * (.68 + .06 * t)),
        size.width * .58,
        const Color(0xFFFF8DAA),
        .20,
      ),
      (
        Offset(size.width * (.12 + .13 * t), size.height * (.75 - .08 * t)),
        size.width * .50,
        const Color(0xFF77E4C5),
        .16,
      ),
    ];
    for (final (center, radius, color, alpha) in blobs) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha * (.82 + .36 * t)),
            color.withValues(alpha: alpha * .48),
            Colors.transparent,
          ],
          stops: const [0, .45, 1],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }
    final wash = Paint()
      ..shader = LinearGradient(
        begin: Alignment(-1 + t * .45, -.8),
        end: Alignment(1 - t * .4, 1),
        colors: [
          const Color(0xFF211B3D).withValues(alpha: .42),
          const Color(0xFF102B36).withValues(alpha: .32),
          const Color(0xFF321F2A).withValues(alpha: .30),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, wash);
  }

  @override
  bool shouldRepaint(covariant _RecapAmbientPainter oldDelegate) =>
      oldDelegate.animation != animation;
}

class _ChapterView extends StatelessWidget {
  const _ChapterView({
    super.key,
    required this.chapter,
    required this.index,
    required this.reduceMotion,
    required this.accent,
    required this.foreground,
    required this.background,
  });
  final _StoryChapter chapter;
  final int index;
  final bool reduceMotion;
  final Color accent;
  final Color foreground;
  final Color background;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth > 700;
      final inset = wide ? 72.0 : 28.0;
      final content = SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(inset, 38, inset, 42),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight - 80),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _Reveal(
                    delay: Duration(milliseconds: 80),
                    reduceMotion: reduceMotion,
                    child: Row(
                      children: [
                        Container(width: 28, height: 2, color: accent),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            chapter.eyebrow,
                            style: Theme.of(context).textTheme.labelLarge
                                ?.copyWith(
                                  color: accent,
                                  letterSpacing: 1.4,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                  _Reveal(
                    delay: const Duration(milliseconds: 180),
                    reduceMotion: reduceMotion,
                    child: Text(
                      chapter.title,
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(
                            color: foreground,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            fontSize: wide ? 42 : 34,
                          ),
                    ),
                  ),
                  if (chapter.metric.isNotEmpty) ...[
                    const SizedBox(height: 38),
                    _Reveal(
                      delay: const Duration(milliseconds: 320),
                      reduceMotion: reduceMotion,
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.end,
                        spacing: 12,
                        children: [
                          Text(
                            chapter.metric,
                            style: Theme.of(context).textTheme.displayLarge
                                ?.copyWith(
                                  color: accent,
                                  fontWeight: FontWeight.w800,
                                  height: 1,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                          ),
                          if (chapter.unit.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                chapter.unit,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(
                                      color: foreground,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  _Reveal(
                    delay: const Duration(milliseconds: 440),
                    reduceMotion: reduceMotion,
                    child: Text(
                      chapter.note,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: Colors.white.withValues(alpha: .84),
                        height: 1.65,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      return ColoredBox(color: background, child: content);
    },
  );
}

class _Reveal extends StatelessWidget {
  const _Reveal({
    required this.delay,
    required this.reduceMotion,
    required this.child,
  });
  final Duration delay;
  final bool reduceMotion;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (reduceMotion) return child;
    return TweenAnimationBuilder<double>(
      key: ValueKey('${delay.inMilliseconds}-${identityHashCode(child)}'),
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 440 + delay.inMilliseconds),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 18 * (1 - value)),
          child: child,
        ),
      ),
      child: child,
    );
  }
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
