import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/app_cookie_manager.dart';
import '../services/app_logger.dart';
import '../services/course_notification_service.dart';
import '../services/homework_storage.dart';
import '../services/secure_storage_helper.dart';
import '../services/unified_capsule_service.dart';
import 'campus_api_provider.dart';

final homeworkStorageProvider = Provider((ref) => HomeworkStorage());

/// Returns null when no campus account is signed in.
final homeworkRemoteLoaderProvider =
    Provider<Future<List<HomeworkModel>?> Function()>((ref) {
      return () async {
        final username = await SecureStorageHelper().getUsername();
        if (username == null || username.trim().isEmpty) return null;
        await ref
            .read(appCookieManagerProvider)
            .syncMultiDomainCookiesFromWebView(null, [
              'https://passport2.chaoxing.com',
              'https://mooc1-api.chaoxing.com',
              'https://mooc1.chaoxing.com',
            ]);
        return ref
            .read(campusApiProvider)
            .homework
            .fetchHomeworkList(studentId: username);
      };
    });

final homeworkProvider =
    StateNotifierProvider<HomeworkNotifier, AsyncValue<List<HomeworkModel>>>((
      ref,
    ) {
      return HomeworkNotifier(ref);
    });

class HomeworkNotifier extends StateNotifier<AsyncValue<List<HomeworkModel>>> {
  final Ref _ref;
  late Future<void> _initialization;
  Future<void> _operations = Future.value();
  Future<void>? _refreshing;

  HomeworkNotifier(this._ref) : super(const AsyncValue.loading()) {
    _initialization = _init();
  }

  Future<void> _init() async {
    try {
      final cached = await _ref
          .read(homeworkStorageProvider)
          .readHomeworkList();
      if (mounted) state = AsyncValue.data(cached ?? []);
    } catch (error, stackTrace) {
      if (mounted) state = AsyncValue.error(error, stackTrace);
    }
  }

  /// Serializes changes so each operation observes the last committed list.
  Future<T> _enqueue<T>(Future<T> Function() operation) {
    final result = _operations.then((_) async {
      await _initialization;
      if (!mounted) throw StateError('作业页面已关闭');
      return operation();
    });
    _operations = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<void> retryLocalLoad() => _enqueue(() async {
    if (state.valueOrNull != null) return;
    state = const AsyncValue.loading();
    _initialization = _init();
    await _initialization;
  });

  Future<void> refresh() {
    final running = _refreshing;
    if (running != null) return running;
    late final Future<void> operation;
    operation = _enqueue(_refresh)
        .catchError((Object error, StackTrace stack) {
          if (mounted) Error.throwWithStackTrace(error, stack);
        })
        .whenComplete(() {
          if (identical(_refreshing, operation)) _refreshing = null;
        });
    _refreshing = operation;
    return operation;
  }

  Future<void> _refresh() async {
    final previous = state.valueOrNull;
    // An unreadable local list must not be replaced with remote data.
    if (previous == null) return;
    state = const AsyncValue<List<HomeworkModel>>.loading().copyWithPrevious(
      AsyncValue.data(previous),
    );
    List<HomeworkModel>? scraped;
    try {
      scraped = await _ref.read(homeworkRemoteLoaderProvider)();
      if (!mounted) return;
      if (scraped == null) {
        state = AsyncValue.data(previous);
        return;
      }
      final combined = [...scraped, ...previous.where((item) => item.isManual)];
      await _ref
          .read(homeworkStorageProvider)
          .saveHomeworkList(combined, throwOnError: true);
      if (!mounted) return;
      state = AsyncValue.data(combined);
      await _updateRefreshNotifications(scraped, combined);
    } catch (error, stackTrace) {
      if (!mounted) return;
      state = AsyncValue<List<HomeworkModel>>.error(
        error,
        stackTrace,
      ).copyWithPrevious(AsyncValue.data(previous));
    }
  }

  Future<void> _updateRefreshNotifications(
    List<HomeworkModel> scraped,
    List<HomeworkModel> combined,
  ) async {
    try {
      await CourseNotificationService.instance.notifyNewHomework(
        scraped.where((item) => item.status == HomeworkStatus.pending).toList(),
      );
      final capsule = UnifiedCapsuleService.instance;
      await capsule.patch(
        enabledTypes: await capsule.loadEnabledTypes(),
        homework: combined
            .where(
              (item) =>
                  item.status == HomeworkStatus.pending && item.endTime != null,
            )
            .map(
              (item) => HomeworkData(
                id: item.id,
                title: item.title,
                course: item.courseName,
                deadline: item.endTime!.millisecondsSinceEpoch,
              ),
            )
            .toList(),
      );
      await CourseNotificationService.instance.rescheduleIfEnabled();
    } catch (error) {
      AppLogger.instance.w('作业已同步，但通知更新失败: $error');
    }
  }

  Future<void> toggleStatus(String id) => _enqueue(() async {
    final current = state.valueOrNull;
    if (current == null) return;
    final list = current.map((item) {
      if (item.id != id) return item;
      final next = item.status == HomeworkStatus.completed
          ? HomeworkStatus.pending
          : HomeworkStatus.completed;
      return item.copyWith(status: next);
    }).toList();
    await _ref
        .read(homeworkStorageProvider)
        .saveHomeworkList(list, throwOnError: true);
    if (mounted) state = AsyncValue.data(list);
    await _reschedule();
  });

  /// Agent 修改只适用于手动作业；持久化成功后才更新 UI。
  Future<void> addManualHomework(
    HomeworkModel item, {
    void Function()? checkActive,
  }) => _enqueue(() async {
    checkActive?.call();
    final current = state.valueOrNull;
    if (current == null) throw StateError('作业数据不可用');
    if (!item.isManual) throw ArgumentError('仅支持手动作业');
    final list = [...current, item];
    await _ref
        .read(homeworkStorageProvider)
        .saveHomeworkList(list, throwOnError: true);
    if (mounted) state = AsyncValue.data(list);
    await _reschedule();
  });

  Future<void> completeManualHomework(
    String id, {
    void Function()? checkActive,
  }) => _enqueue(() async {
    checkActive?.call();
    final current = state.valueOrNull;
    if (current == null) throw StateError('作业数据不可用');
    final item = current.firstWhere((h) => h.id == id);
    if (!item.isManual) throw ArgumentError('学习通作业必须在学习通完成');
    final list = current
        .map(
          (h) => h.id == id ? h.copyWith(status: HomeworkStatus.completed) : h,
        )
        .toList();
    await _ref
        .read(homeworkStorageProvider)
        .saveHomeworkList(list, throwOnError: true);
    if (mounted) state = AsyncValue.data(list);
    await _reschedule();
  });

  Future<void> clearAll() => _enqueue(() async {
    await _ref.read(homeworkStorageProvider).deleteHomeworkList();
    if (mounted) state = const AsyncValue.data([]);
    await _reschedule();
  });

  Future<void> _reschedule() async {
    try {
      await CourseNotificationService.instance.rescheduleIfEnabled();
    } catch (error) {
      AppLogger.instance.w('作业已保存，但提醒更新失败: $error');
    }
  }
}
