import 'dart:convert';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/chaoxing_cache_store.dart';
import '../services/app_logger.dart';
import '../services/course_notification_service.dart';
import '../services/unified_capsule_service.dart';
import 'campus_api_provider.dart';

class NoticeState {
  final List<MessageModel> messages;
  final bool isLoading;
  final bool isLoadingMore;
  final bool hasMore;
  final String? nextLastValue;
  final String? errorMessage;
  final Set<String> savedNoticeIds;

  NoticeState({
    this.messages = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.hasMore = true,
    this.nextLastValue,
    this.errorMessage,
    this.savedNoticeIds = const {},
  });

  NoticeState copyWith({
    List<MessageModel>? messages,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasMore,
    String? nextLastValue,
    String? errorMessage,
    Set<String>? savedNoticeIds,
  }) {
    return NoticeState(
      messages: messages ?? this.messages,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
      nextLastValue: nextLastValue ?? this.nextLastValue,
      errorMessage: errorMessage ?? this.errorMessage,
      savedNoticeIds: savedNoticeIds ?? this.savedNoticeIds,
    );
  }
}

class NoticeNotifier extends StateNotifier<NoticeState> {
  final Ref _ref;
  final _logger = AppLogger.instance;
  final _cache = ChaoxingCacheStore();
  Set<String> _readOverrides = {};
  String? _readOwner;

  NoticeNotifier(this._ref) : super(NoticeState()) {
    // 可以在初始化时自动拉取
    refresh();
  }

  NoticeGateway get _notices => _ref.read(campusApiProvider).notices;

  Future<void> refresh() async {
    if (state.isLoading) return;

    state = state.copyWith(
      isLoading: true,
      errorMessage: null,
      nextLastValue: null,
      hasMore: true,
    );

    try {
      final owner = await _cache.account();
      final prefs = await SharedPreferences.getInstance();
      if (owner != null && owner.isNotEmpty) {
        final key =
            'notice_read_overrides_v1:${sha256.convert(utf8.encode(owner))}';
        if (_readOwner != owner) {
          _readOwner = owner;
          _readOverrides = prefs.getStringList(key)?.toSet() ?? {};
        }
      } else {
        _readOwner = null;
        _readOverrides = {};
      }
      final savedIds = owner == null || owner.isEmpty
          ? <String>{}
          : (prefs.getStringList(_savedNoticeKey(owner)) ?? <String>[]).toSet();
      if (owner == await _cache.account()) {
        state = state.copyWith(savedNoticeIds: savedIds);
      }
      final allMessages = <MessageModel>[];
      String? lastValue;
      var hasMore = true;
      var page = 0;
      while (hasMore && page < 20) {
        final batch = await _notices.fetchMessageList(lastValue: lastValue);
        allMessages.addAll(batch.messages);
        hasMore = batch.hasMore;
        lastValue = batch.nextLastValue;
        page++;
        if (batch.messages.isEmpty || lastValue == null) break;
      }
      final result = NoticeResult(
        messages: allMessages,
        hasMore: hasMore,
        nextLastValue: lastValue,
      );
      final messages = result.messages.map(_applyReadOverride).toList();
      state = state.copyWith(
        messages: messages,
        nextLastValue: result.nextLastValue,
        hasMore: result.hasMore,
        isLoading: false,
      );
      await CourseNotificationService.instance.notifyNewMessages(messages);
      final capsule = UnifiedCapsuleService.instance;
      final enabled = await capsule.loadEnabledTypes();
      await capsule.patch(
        enabledTypes: enabled,
        messages: messages
            .map(
              (m) => MessageData(
                id: m.uuid.isNotEmpty ? m.uuid : m.idCode,
                title: m.title,
                sender: m.createrName,
                content: m.content,
                time:
                    DateTime.tryParse(m.sendTime)?.millisecondsSinceEpoch ??
                    DateTime.now().millisecondsSinceEpoch,
                read: m.isRead,
              ),
            )
            .toList(),
      );
      _logger.i('Notice refreshed: ${result.messages.length} messages');
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
      _logger.e('Failed to refresh notices: $e');
    }
  }

  Future<void> loadMore() async {
    if (state.isLoadingMore || !state.hasMore) return;

    state = state.copyWith(isLoadingMore: true);

    try {
      final result = await _notices.fetchMessageList(
        lastValue: state.nextLastValue,
      );
      state = state.copyWith(
        messages: [
          ...state.messages,
          ...result.messages.map(_applyReadOverride),
        ],
        nextLastValue: result.nextLastValue,
        hasMore: result.hasMore,
        isLoadingMore: false,
      );
      _logger.i('Notice loaded more: ${result.messages.length} messages');
    } catch (e) {
      state = state.copyWith(isLoadingMore: false);
      _logger.e('Failed to load more notices: $e');
    }
  }

  /// Marks every notice currently loaded in the list as read.
  ///
  /// Read state is kept in the same per-account override store as the single
  /// notice action, so it survives refreshes even when the campus API returns
  /// the original unread flags again.
  Future<int> markAllAsRead() async {
    final unread = state.messages
        .where((message) => !message.isRead || message.hasRedDot)
        .toList();
    if (unread.isEmpty) return 0;

    final ids = unread
        .expand((message) => [message.idCode, message.uuid])
        .where((id) => id.isNotEmpty)
        .toSet();
    _readOverrides.addAll(ids);
    state = state.copyWith(
      messages: state.messages.map(_markMessageRead).toList(),
    );
    await _persistReadOverrides();
    return unread.length;
  }

  Future<void> markAsRead(String idCode) async {
    final matched = state.messages.where(
      (m) => m.idCode == idCode || m.uuid == idCode,
    );
    final ids =
        matched
            .expand((m) => [m.idCode, m.uuid])
            .where((id) => id.isNotEmpty)
            .toSet()
          ..add(idCode);
    _readOverrides.addAll(ids);
    state = state.copyWith(
      messages: state.messages.map((m) {
        if (m.idCode == idCode || m.uuid == idCode) {
          return _markMessageRead(m);
        }
        return m;
      }).toList(),
    );
    await _persistReadOverrides();
  }

  Future<bool> toggleSaved(MessageModel message) async {
    final ids = [
      message.idCode,
      message.uuid,
    ].where((id) => id.isNotEmpty).toSet();
    if (ids.isEmpty) return false;
    final previous = Set<String>.from(state.savedNoticeIds);
    final updated = Set<String>.from(state.savedNoticeIds);
    if (ids.every(updated.contains)) {
      updated.removeAll(ids);
    } else {
      updated.addAll(ids);
    }
    state = state.copyWith(savedNoticeIds: updated);

    final owner = await _cache.account();
    if (owner == null || owner.isEmpty || owner != _readOwner) {
      state = state.copyWith(savedNoticeIds: previous);
      return false;
    }
    try {
      if (owner != await _cache.account()) {
        state = state.copyWith(savedNoticeIds: previous);
        return false;
      }
      final prefs = await SharedPreferences.getInstance();
      if (owner != await _cache.account()) {
        state = state.copyWith(savedNoticeIds: previous);
        return false;
      }
      await prefs.setStringList(_savedNoticeKey(owner), updated.toList());
      return true;
    } catch (_) {
      state = state.copyWith(savedNoticeIds: previous);
      return false;
    }
  }

  String _savedNoticeKey(String owner) =>
      'notice_saved_ids_v1:${sha256.convert(utf8.encode(owner))}';

  MessageModel _applyReadOverride(MessageModel message) {
    if (_readOverrides.contains(message.idCode) ||
        _readOverrides.contains(message.uuid)) {
      return _markMessageRead(message);
    }
    return message;
  }

  MessageModel _markMessageRead(MessageModel m) => MessageModel(
    idCode: m.idCode,
    title: m.title,
    content: m.content,
    createrName: m.createrName,
    sendTime: m.sendTime,
    isRead: true,
    hasRedDot: false,
    countAll: m.countAll,
    countRead: m.countRead,
    uuid: m.uuid,
  );

  Future<void> _persistReadOverrides() async {
    final owner = _readOwner ?? await _cache.account();
    if (owner == null || owner.isEmpty || owner != await _cache.account()) {
      return;
    }
    final key =
        'notice_read_overrides_v1:${sha256.convert(utf8.encode(owner))}';
    final prefs = await SharedPreferences.getInstance();
    if (owner == await _cache.account()) {
      await prefs.setStringList(key, _readOverrides.toList());
    }
  }

  void clear() {
    state = NoticeState();
  }
}

final noticeProvider = StateNotifierProvider<NoticeNotifier, NoticeState>((
  ref,
) {
  return NoticeNotifier(ref);
});
