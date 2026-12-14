import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/agent_models.dart';

final agentMemoriesProvider = ChangeNotifierProvider<AgentMemoryStore>((ref) {
  final store = AgentMemoryStore();
  unawaited(store.load());
  return store;
});

class AgentMemoryItem {
  const AgentMemoryItem({
    required this.id,
    required this.content,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String content;
  final DateTime createdAt;
  final DateTime updatedAt;

  AgentMemoryItem copyWith({String? content, DateTime? updatedAt}) =>
      AgentMemoryItem(
        id: id,
        content: content ?? this.content,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  factory AgentMemoryItem.fromJson(Map<String, dynamic> json) =>
      AgentMemoryItem(
        id: json['id'] as String,
        content: json['content'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'content': content,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };
}

/// User-managed Agent notes stored locally and sent with each Agent request.
class AgentMemoryStore extends ChangeNotifier {
  AgentMemoryStore({
    Future<String?> Function()? read,
    Future<void> Function(String)? write,
    String storageKey = 'campus_agent_memories_v1',
  }) : _read =
           read ??
           (() async =>
               (await SharedPreferences.getInstance()).getString(storageKey)),
       _write =
           write ??
           ((value) async {
             if (!await (await SharedPreferences.getInstance()).setString(
               storageKey,
               value,
             )) {
               throw const AgentException('记忆保存失败');
             }
           });

  static const maxItems = 30;
  static const maxContentLength = 500;

  final Future<String?> Function() _read;
  final Future<void> Function(String) _write;
  final List<AgentMemoryItem> _items = [];
  Future<void>? _loading;
  Future<void> _writes = Future.value();
  bool loaded = false;
  String? loadError;
  String? saveError;
  bool _disposed = false;

  List<AgentMemoryItem> get items => List.unmodifiable(
    _items.toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)),
  );

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final raw = await _read();
      final decoded = raw == null ? <AgentMemoryItem>[] : _decode(raw);
      _items
        ..clear()
        ..addAll(decoded);
      loadError = null;
    } catch (_) {
      // Do not replace unreadable local memories with an empty list.
      loadError = '无法读取本机记忆，原数据未被覆盖；请重试加载';
    }
    loaded = true;
    _notify();
  }

  List<AgentMemoryItem> _decode(String raw) {
    final data = jsonDecode(raw) as Map<String, dynamic>;
    if (data['version'] != 1 || data['items'] is! List) {
      throw const FormatException('Unknown memory format');
    }
    return (data['items'] as List)
        .map(
          (row) =>
              AgentMemoryItem.fromJson(Map<String, dynamic>.from(row as Map)),
        )
        .where(
          (item) =>
              item.id.isNotEmpty &&
              item.content.trim().isNotEmpty &&
              item.content.length <= maxContentLength,
        )
        .toList();
  }

  Future<void> retryLoad() async {
    _loading = null;
    await load();
  }

  Future<void> add(String content) async {
    await load();
    _checkReadable();
    final normalized = _validate(content);
    if (_items.length >= maxItems) {
      throw const AgentException('最多保存 30 条记忆，请先删除不再需要的内容');
    }
    final now = DateTime.now();
    final id =
        '${now.microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';
    _items.add(
      AgentMemoryItem(
        id: id,
        content: normalized,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await _persist();
  }

  Future<void> update(String id, String content) async {
    await load();
    _checkReadable();
    final index = _items.indexWhere((item) => item.id == id);
    if (index < 0) return;
    _items[index] = _items[index].copyWith(
      content: _validate(content),
      updatedAt: DateTime.now(),
    );
    await _persist();
  }

  Future<void> delete(String id) async {
    await load();
    _checkReadable();
    _items.removeWhere((item) => item.id == id);
    await _persist();
  }

  Future<void> clear() async {
    await load();
    _checkReadable();
    _items.clear();
    await _persist();
  }

  Future<void> retrySave() async {
    await load();
    _checkReadable();
    await _persist();
  }

  String _validate(String content) {
    final value = content.trim();
    if (value.isEmpty) throw const AgentException('记忆内容不能为空');
    if (value.length > maxContentLength) {
      throw const AgentException('每条记忆最多 500 个字符');
    }
    return value;
  }

  void _checkReadable() {
    if (loadError != null) throw AgentException(loadError!);
  }

  Future<void> _persist() async {
    final snapshot = jsonEncode({
      'version': 1,
      'items': _items.map((item) => item.toJson()).toList(),
    });
    _notify();
    final writing = _writes.then((_) => _write(snapshot));
    _writes = writing.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    try {
      await writing;
      saveError = null;
    } catch (_) {
      saveError = '记忆尚未保存到本机，请重试';
      throw AgentException(saveError!);
    } finally {
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }
}
