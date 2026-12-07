import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../services/app_cookie_manager.dart';
import '../services/app_logger.dart';
import '../services/exam_storage.dart';
import '../services/course_notification_service.dart';
import 'campus_api_provider.dart';

final examStorageProvider = Provider((ref) => ExamStorage());

/// 考试日程全量列表提供者
final examProvider =
    StateNotifierProvider<ExamNotifier, AsyncValue<List<ExamScheduleModel>>>((
      ref,
    ) {
      return ExamNotifier(ref);
    });

/// 本学期考试日程列表提供者（本学期超星考试 + 手动添加的未过期考试）
final currentSemesterExamsProvider =
    Provider<AsyncValue<List<ExamScheduleModel>>>((ref) {
      final allAsync = ref.watch(examProvider);
      final filtered = allAsync.valueOrNull
          ?.where(
            (e) =>
                ExamStorage.isUpcomingOrToday(e) &&
                (e.isCurrentSemester() || e.isManual),
          )
          .toList();

      if (allAsync.hasError) {
        return AsyncValue<List<ExamScheduleModel>>.error(
          allAsync.error!,
          allAsync.stackTrace ?? StackTrace.current,
        ).copyWithPrevious(
          filtered != null
              ? AsyncValue.data(filtered)
              : const AsyncValue.data([]),
        );
      }

      if (allAsync.isLoading && filtered == null) {
        return const AsyncValue.loading();
      }

      return AsyncValue.data(filtered ?? []);
    });

class ExamNotifier extends StateNotifier<AsyncValue<List<ExamScheduleModel>>> {
  final Ref _ref;
  final _logger = AppLogger.instance;

  ExamNotifier(this._ref) : super(const AsyncValue.loading()) {
    _init();
  }

  Future<void> _init() async {
    final storage = _ref.read(examStorageProvider);
    final local = await storage.readExamList();

    if (local.isNotEmpty) {
      state = AsyncValue.data(local);
      _rescheduleReminders();
    }

    _silentRefresh();
  }

  /// 合并内存中的手动考试与文件存储中的手动考试，防止刷新时丢失，并清理过期手动考试
  Future<List<ExamScheduleModel>> _collectManualUnion() async {
    final fromState = (state.valueOrNull ?? [])
        .where((e) => e.isManual && !ExamStorage.isManualExamExpired(e))
        .toList();
    List<ExamScheduleModel> fromStorage = [];
    try {
      fromStorage = (await _ref.read(examStorageProvider).readExamList())
          .where((e) => e.isManual && !ExamStorage.isManualExamExpired(e))
          .toList();
    } catch (_) {}
    final storageIds = fromStorage.map((e) => e.id).toSet();
    final stateOnly = fromState
        .where((e) => !storageIds.contains(e.id))
        .toList();
    return [...fromStorage, ...stateOnly];
  }

  /// 静默刷新（不阻塞 UI）
  Future<void> _silentRefresh() async {
    try {
      try {
        await _ref
            .read(appCookieManagerProvider)
            .syncMultiDomainCookiesFromWebView(null, [
              'https://passport2.chaoxing.com',
              'https://mooc1-api.chaoxing.com',
              'https://mooc1.chaoxing.com',
            ]);
      } catch (_) {}

      final storage = _ref.read(examStorageProvider);
      final scraped = await _ref.read(campusApiProvider).exams.fetchExams();

      final manual = await _collectManualUnion();
      // 强行同步超星云端数据，仅保留用户手动创建的考试，旧的超星缓存不合入
      final merged = [...manual, ...scraped];
      merged.sort(
        (a, b) => (a.time ?? DateTime(9999)).compareTo(b.time ?? DateTime(9999)),
      );

      await storage.saveExamList(merged);
      state = AsyncValue.data(merged);
      _rescheduleReminders();
    } catch (e) {
      _logger.w('⚠️ Silent refresh exams failed: $e');
      if (state.isLoading) {
        final cached = await _ref.read(examStorageProvider).readExamList();
        state = AsyncValue.data(cached);
      }
    }
  }

  /// 手动刷新（显示 loading 状态）
  Future<void> refresh() async {
    try {
      state = const AsyncLoading<List<ExamScheduleModel>>().copyWithPrevious(
        state,
      );
      try {
        await _ref
            .read(appCookieManagerProvider)
            .syncMultiDomainCookiesFromWebView(null, [
              'https://passport2.chaoxing.com',
              'https://mooc1-api.chaoxing.com',
              'https://mooc1.chaoxing.com',
            ]);
      } catch (_) {}

      final storage = _ref.read(examStorageProvider);
      final scraped = await _ref.read(campusApiProvider).exams.fetchExams();

      final manual = await _collectManualUnion();
      final merged = [...manual, ...scraped];
      merged.sort(
        (a, b) => (a.time ?? DateTime(9999)).compareTo(b.time ?? DateTime(9999)),
      );

      await storage.saveExamList(merged);
      state = AsyncValue.data(merged);
      _rescheduleReminders();
    } catch (e, st) {
      _logger.e('❌ Refresh exams failed: $e');
      List<ExamScheduleModel>? cached = state.valueOrNull;
      if (cached == null || cached.isEmpty) {
        try {
          cached = await _ref.read(examStorageProvider).readExamList();
        } catch (_) {}
      }
      final prev = cached != null ? AsyncValue.data(cached) : state;
      state = AsyncValue<List<ExamScheduleModel>>.error(
        e,
        st,
      ).copyWithPrevious(prev);
    }
  }

  /// 手动添加一场考试
  Future<void> addManualExam({
    required String title,
    required DateTime time,
    String courseName = '',
    String location = '',
    String remarks = '',
  }) async {
    final newItem = ExamScheduleModel(
      id: 'manual_${DateTime.now().millisecondsSinceEpoch}',
      title: title.trim(),
      courseName: courseName.trim(),
      time: time,
      allTimes: [time],
      rawTimeStrs: [DateFormat('yyyy-MM-dd HH:mm').format(time)],
      status: '待考',
      isManual: true,
      location: location.trim().isNotEmpty ? location.trim() : null,
      remarks: remarks.trim().isNotEmpty ? remarks.trim() : null,
      createdAt: DateTime.now(),
    );

    final current = state.valueOrNull ?? [];
    final updated = [...current, newItem]
        .where((e) => ExamStorage.isUpcomingOrToday(e))
        .toList();
    updated.sort(
      (a, b) => (a.time ?? DateTime(9999)).compareTo(b.time ?? DateTime(9999)),
    );

    await _ref.read(examStorageProvider).saveExamList(updated);
    state = AsyncValue.data(updated);
    _rescheduleReminders();
  }

  /// 删除考试（通常针对手动添加的考试）
  Future<void> deleteExam(String id) async {
    final current = state.valueOrNull ?? [];
    final updated = current.where((e) => e.id != id).toList();
    await _ref.read(examStorageProvider).saveExamList(updated);
    state = AsyncValue.data(updated);
    _rescheduleReminders();
  }

  /// 从存储中重新加载考试日程
  Future<void> reloadFromStorage() async {
    try {
      final list = await _ref.read(examStorageProvider).readExamList();
      state = AsyncValue.data(list);
      _rescheduleReminders();
    } catch (e) {
      _logger.w('⚠️ Reload exams from storage failed: $e');
    }
  }

  /// 清理所有已过期的考试（始终只保留开始时间是今天以及今天之后日期的考试）
  Future<void> pruneExpiredManualExams() async {
    final current = state.valueOrNull;
    if (current == null) return;
    final updated =
        current.where((e) => ExamStorage.isUpcomingOrToday(e)).toList();
    if (updated.length != current.length) {
      await _ref.read(examStorageProvider).saveExamList(updated);
      state = AsyncValue.data(updated);
      _rescheduleReminders();
    }
  }

  /// 清除所有考试日程（保留手动添加的考试）
  Future<void> clearAll() async {
    final manual = await _collectManualUnion();
    await _ref.read(examStorageProvider).saveExamList(manual);
    state = AsyncValue.data(manual);
    _rescheduleReminders();
  }

  void _rescheduleReminders() {
    try {
      CourseNotificationService.instance.rescheduleIfEnabled();
    } catch (e) {
      _logger.w('⚠️ Reschedule notifications after exam change failed: $e');
    }
  }
}
