import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ScheduleEntry {
  const ScheduleEntry({
    required this.title,
    required this.date,
    required this.start,
    required this.type,
    this.end,
    this.description,
  });
  final String title, date, start, type;
  final String? end, description;

  Map<String, dynamic> toJson() => {
    'title': title,
    'date': date,
    'start': start,
    'type': type,
    if (end != null) 'end': end,
    if (description != null) 'description': description,
  };

  static ScheduleEntry? decode(String value, String date) {
    try {
      if (value.startsWith('{')) {
        final json = jsonDecode(value) as Map<String, dynamic>;
        return ScheduleEntry(
          title: json['title'] as String,
          date: date,
          start: json['start'] as String,
          type: json['type'] as String,
          end: json['end'] as String?,
          description: json['description'] as String?,
        );
      }
      final parts = value.split('|');
      if (parts.length != 3) return null;
      return ScheduleEntry(
        title: parts[2],
        date: date,
        start: parts[0],
        type: parts[1],
      );
    } catch (_) {
      return null;
    }
  }
}

class ScheduleRepository extends ChangeNotifier {
  ScheduleRepository._();
  static final instance = ScheduleRepository._();
  Future<void> _pending = Future.value();

  static String dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  Future<List<ScheduleEntry>> read(DateTime date) async {
    final key = dateKey(date);
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList('personal_schedule_$key') ?? [])
        .map((v) => ScheduleEntry.decode(v, key))
        .whereType<ScheduleEntry>()
        .toList();
  }

  Future<void> add(ScheduleEntry entry) {
    final operation = _pending.then((_) async {
      final prefs = await SharedPreferences.getInstance();
      final key = 'personal_schedule_${entry.date}';
      final values = prefs.getStringList(key) ?? <String>[];
      if (!await prefs.setStringList(key, [
        ...values,
        jsonEncode(entry.toJson()),
      ])) {
        throw StateError('保存日程失败');
      }
      notifyListeners();
    });
    _pending = operation.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );
    return operation;
  }

  /// Removes one matching entry while preserving legacy string records.
  Future<void> remove(ScheduleEntry entry) {
    final operation = _pending.then((_) async {
      final prefs = await SharedPreferences.getInstance();
      final key = 'personal_schedule_${entry.date}';
      final values = prefs.getStringList(key) ?? <String>[];
      final target = jsonEncode(entry.toJson());
      var removed = false;
      final remaining = <String>[];
      for (final value in values) {
        final decoded = value.startsWith('{')
            ? null
            : ScheduleEntry.decode(value, entry.date);
        if (!removed &&
            (value == target || (decoded != null && _same(decoded, entry)))) {
          removed = true;
          continue;
        }
        remaining.add(value);
      }
      if (removed && !await prefs.setStringList(key, remaining)) {
        throw StateError('删除日程失败');
      }
      if (removed) notifyListeners();
    });
    _pending = operation.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );
    return operation;
  }

  static bool _same(ScheduleEntry a, ScheduleEntry b) =>
      a.title == b.title &&
      a.date == b.date &&
      a.start == b.start &&
      a.end == b.end &&
      a.type == b.type &&
      a.description == b.description;
}
