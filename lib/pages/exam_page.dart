import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import '../widgets/top_fade_scroll_view.dart';
import '../models/app_constants.dart';
import 'package:chilleast_core/chilleast_core.dart';
import '../providers/exam_provider.dart';
import '../widgets/campus_loading_mark.dart';
import '../widgets/campus_records_ui.dart';
import 'webview_detail_page.dart';

class ExamPage extends ConsumerStatefulWidget {
  const ExamPage({super.key});

  @override
  ConsumerState<ExamPage> createState() => _ExamPageState();
}

class _ExamPageState extends ConsumerState<ExamPage> {
  Object? _dismissedError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(examProvider.notifier).pruneExpiredManualExams();
    });
  }

  @override
  Widget build(BuildContext context) {
    final examsAsync = ref.watch(currentSemesterExamsProvider);
    final error = examsAsync.hasError ? examsAsync.error : null;
    final exams = [...?examsAsync.valueOrNull]
      ..sort((a, b) {
        final left = a.time;
        final right = b.time;
        if (left == null) return right == null ? 0 : 1;
        return right == null ? -1 : left.compareTo(right);
      });
    final sections = <DateTime?, List<ExamScheduleModel>>{};
    for (final exam in exams) {
      final day = exam.time == null ? null : DateUtils.dateOnly(exam.time!);
      sections.putIfAbsent(day, () => []).add(exam);
    }
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final bool showErrorCard = error != null && _dismissedError != error;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('考试安排'),
        forceMaterialTransparency: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.ios_share_rounded),
            tooltip: '分享考试安排',
            onPressed: exams.isEmpty ? null : () => _shareExams(exams),
          ),
          IconButton(
            icon: const Icon(Icons.add_rounded),
            tooltip: '添加考试',
            onPressed: () => _showAddExamSheet(context),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, size: 22),
            tooltip: '刷新',
            onPressed: () {
              setState(() {
                _dismissedError = null;
              });
              ref.read(examProvider.notifier).refresh();
            },
          ),
        ],
      ),
      body: TopFadeScrollView(
        topInset: topInset,
        fadeExtent: 20,
        child: RefreshIndicator(
          edgeOffset: topInset,
          onRefresh: () async {
            setState(() {
              _dismissedError = null;
            });
            await ref.read(examProvider.notifier).refresh();
          },
          child: (examsAsync.isLoading && !examsAsync.hasValue)
              ? Padding(
                  padding: EdgeInsets.only(top: topInset),
                  child: const Center(child: CampusLoadingMark(size: 36)),
                )
              : ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    20,
                    topInset + 22,
                    20,
                    24 + MediaQuery.paddingOf(context).bottom,
                  ),
                  children: [
                    if (showErrorCard) _buildError(context, error),
                    if (exams.isEmpty && !examsAsync.hasError)
                      CampusRecordsEmpty(
                        title: '暂无本学期考试安排',
                        description: '已同步的考试和手动添加的考程会显示在这里。',
                        action: FilledButton.tonal(
                          onPressed: () => _showAddExamSheet(context),
                          child: const Text('添加考试'),
                        ),
                      )
                    else
                      for (final entry in sections.entries) ...[
                        CampusRecordsHeading(
                          title: _dateLabel(entry.key),
                          caption: '${entry.value.length} 场',
                        ),
                        for (final exam in entry.value)
                          _buildExamRow(context, exam),
                        const SizedBox(height: 14),
                      ],
                  ],
                ),
        ),
      ),
    );
  }

  Future<void> _shareExams(List<ExamScheduleModel> exams) async {
    final dateTimeFormat = DateFormat('yyyy-MM-dd HH:mm');
    final lines = <String>['考试安排', ''];
    for (var index = 0; index < exams.length; index++) {
      final exam = exams[index];
      final title = exam.courseName.trim().isNotEmpty
          ? '${exam.courseName.trim()} · ${exam.title.trim()}'
          : exam.title.trim();
      final times = exam.allTimes.isNotEmpty
          ? exam.allTimes
          : exam.time == null
          ? const <DateTime>[]
          : <DateTime>[exam.time!];

      lines.add('${index + 1}. ${title.isEmpty ? '未命名考试' : title}');
      if (times.isEmpty) {
        lines.add('时间：待定');
      } else {
        for (var timeIndex = 0; timeIndex < times.length; timeIndex++) {
          final time = times[timeIndex];
          final isPrimaryTime = exam.time == null
              ? timeIndex == 0
              : time == exam.time;
          final endTime = isPrimaryTime ? exam.endTime : null;
          final timeText = endTime != null && endTime.isAfter(time)
              ? '${dateTimeFormat.format(time)}–${dateTimeFormat.format(endTime)}'
              : dateTimeFormat.format(time);
          lines.add('时间：$timeText');
        }
      }
      final location = exam.location?.trim();
      if (location != null && location.isNotEmpty) {
        lines.add('地点：$location');
      }
      final remarks = exam.remarks?.trim();
      if (remarks != null && remarks.isNotEmpty) {
        lines.add('备注：$remarks');
      }
      if (index != exams.length - 1) lines.add('');
    }

    try {
      await SharePlus.instance.share(
        ShareParams(text: lines.join('\n'), subject: '考试安排'),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('分享考试安排失败，请稍后重试')));
    }
  }

  String _dateLabel(DateTime? date) {
    if (date == null) return '日期待定';
    const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
    final year = date.year == DateTime.now().year ? '' : '${date.year}年';
    return '$year${date.month}月${date.day}日 · 周${weekdays[date.weekday - 1]}';
  }

  Widget _buildError(BuildContext context, Object error) {
    var message = error.toString().replaceFirst('Exception: ', '');
    if (message.contains('超星') && ['验证', '反爬', '202'].any(message.contains)) {
      message = '触发了超星安全验证';
    }
    return CampusRecordsHeading(
      title: '同步未完成',
      caption: message,
      action: IconButton(
        tooltip: '关闭提示',
        icon: const Icon(Icons.close_rounded),
        onPressed: () => setState(() => _dismissedError = error),
      ),
    );
  }

  Widget _buildExamRow(BuildContext context, ExamScheduleModel exam) {
    final start = exam.time;
    final end = exam.endTime;
    final title = exam.courseName.trim().isEmpty ? exam.title : exam.courseName;
    final isPast = (end ?? start)?.isBefore(DateTime.now()) ?? false;
    final time = start == null ? '时间待定' : DateFormat('HH:mm').format(start);
    final timeLabel = start == null || end == null
        ? time
        : '$time – ${DateFormat(DateUtils.isSameDay(start, end) ? 'HH:mm' : (start.year == end.year ? 'M月d日 HH:mm' : 'yyyy年M月d日 HH:mm')).format(end)}';
    final status = exam.status.isNotEmpty
        ? exam.status
        : (isPast ? '已结束' : '待考');
    return CampusRecordRow(
      title: title,
      metadata: [
        timeLabel,
        if (exam.title.trim() != title.trim()) exam.title,
        ?exam.location,
        ?exam.remarks,
        if (exam.detailUrl.isNotEmpty) '在学习通中查看',
      ],
      status: CampusRecordStatus(
        status,
        emphasized: !isPast && status != '已完成',
      ),
      action: exam.isManual
          ? IconButton(
              tooltip: '删除',
              icon: const Icon(Icons.delete_outline_rounded, size: 20),
              onPressed: () => _confirmDeleteExam(context, exam),
            )
          : null,
      onTap: exam.detailUrl.isEmpty
          ? null
          : () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => WebViewDetailPage(
                  title: exam.title,
                  url: exam.detailUrl,
                  userAgent: AppConstants.campusCardUA,
                ),
              ),
            ),
    );
  }

  void _confirmDeleteExam(BuildContext context, ExamScheduleModel exam) {
    final messenger = ScaffoldMessenger.of(context);

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('删除考试'),
        content: const Text('确定要删除这场手动添加的考试日程吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(dialogCtx);
              await ref.read(examProvider.notifier).deleteExam(exam.id);
              if (!mounted) return;
              messenger.showSnackBar(const SnackBar(content: Text('已删除考试')));
            },
            child: const Text('删除', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  void _showAddExamSheet(BuildContext context) {
    String title = '';
    String course = '';
    DateTime? selectedTime;
    String location = '';
    String remarks = '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final timeStr = selectedTime != null
              ? DateFormat('yyyy-MM-dd HH:mm').format(selectedTime!)
              : null;

          return Container(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom,
            ),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF242424) : Colors.white,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(20),
              ),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        '添加考试',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // 所属课程（必填）
                  TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: '所属课程 *',
                      hintText: '如：高等数学、大学英语',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.school_outlined),
                    ),
                    onChanged: (v) => course = v,
                  ),
                  const SizedBox(height: 12),
                  // 考试名称（选填）
                  TextField(
                    decoration: const InputDecoration(
                      labelText: '考试名称',
                      hintText: '如：期末考试、期中测验',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.quiz_outlined),
                    ),
                    onChanged: (v) => title = v,
                  ),
                  const SizedBox(height: 12),
                  // 考试时间（必填）
                  InkWell(
                    borderRadius: BorderRadius.circular(4),
                    onTap: () async {
                      final now = DateTime.now();
                      final today = DateTime(now.year, now.month, now.day);
                      final date = await showDatePicker(
                        context: context,
                        initialDate:
                            selectedTime != null &&
                                !selectedTime!.isBefore(today)
                            ? selectedTime!
                            : today,
                        firstDate: today,
                        lastDate: now.add(const Duration(days: 365)),
                      );
                      if (date != null && context.mounted) {
                        final time = await showTimePicker(
                          context: context,
                          initialTime: selectedTime != null
                              ? TimeOfDay(
                                  hour: selectedTime!.hour,
                                  minute: selectedTime!.minute,
                                )
                              : TimeOfDay.now(),
                        );
                        if (time != null) {
                          setSheetState(() {
                            selectedTime = DateTime(
                              date.year,
                              date.month,
                              date.day,
                              time.hour,
                              time.minute,
                            );
                          });
                        }
                      }
                    },
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: '考试时间 *',
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.access_time_rounded),
                        suffixIcon: selectedTime != null
                            ? IconButton(
                                icon: const Icon(Icons.clear_rounded, size: 20),
                                onPressed: () {
                                  setSheetState(() => selectedTime = null);
                                },
                              )
                            : null,
                      ),
                      child: Text(
                        timeStr ?? '点击选择考试时间',
                        style: TextStyle(
                          color: timeStr != null
                              ? (isDark ? Colors.white : Colors.black87)
                              : Colors.grey[500],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // 考场地点（可选）
                  TextField(
                    decoration: const InputDecoration(
                      labelText: '考场地点',
                      hintText: '如：第十教学楼南204',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.location_on_outlined),
                    ),
                    onChanged: (v) => location = v,
                  ),
                  const SizedBox(height: 12),
                  // 备注（可选）
                  TextField(
                    decoration: const InputDecoration(
                      labelText: '备注',
                      hintText: '如：需带2B铅笔、计算器',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.notes_rounded),
                    ),
                    onChanged: (v) => remarks = v,
                  ),
                  const SizedBox(height: 20),
                  // 保存按钮
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF09C489),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () async {
                        final effCourse = course.trim();
                        final effTitle = title.trim();
                        if (effCourse.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('请输入课程名称')),
                          );
                          return;
                        }
                        if (selectedTime == null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('请选择考试时间')),
                          );
                          return;
                        }

                        final messenger = ScaffoldMessenger.of(context);
                        final navigator = Navigator.of(context);

                        await ref
                            .read(examProvider.notifier)
                            .addManualExam(
                              title: effTitle,
                              courseName: effCourse,
                              time: selectedTime!,
                              location: location,
                              remarks: remarks,
                            );

                        if (!mounted) return;
                        navigator.pop();
                        messenger.showSnackBar(
                          const SnackBar(content: Text('已添加考试')),
                        );
                      },
                      child: const Text(
                        '保存',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
