import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'physical_fitness_service.dart';

class FitnessCacheSnapshot {
  const FitnessCacheSnapshot({required this.result, required this.updatedAt});

  final PhysicalFitnessResult result;
  final DateTime updatedAt;
}

class FitnessCacheStore {
  static const _keyPrefix = 'fitness_cache_v1:';

  Future<FitnessCacheSnapshot?> read({required String studentId}) async {
    if (studentId.trim().isEmpty) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final legacyKey = '$_keyPrefix${studentId.trim()}';
      final key = _key(studentId);
      final raw = prefs.getString(key) ?? prefs.getString(legacyKey);
      if (raw == null) return null;
      final data = jsonDecode(raw);
      if (data is! Map) return null;
      final resultJson = data['result'];
      if (resultJson is! Map) return null;
      final result = PhysicalFitnessResult.fromJson(
        Map<String, dynamic>.from(resultJson),
      );
      final updatedAt =
          DateTime.tryParse(data['updatedAt']?.toString() ?? '') ??
          DateTime.now();
      if (!prefs.containsKey(key)) {
        await prefs.setString(key, raw);
        await prefs.remove(legacyKey);
      }
      return FitnessCacheSnapshot(result: result, updatedAt: updatedAt);
    } catch (_) {
      return null;
    }
  }

  Future<void> write({
    required String studentId,
    required PhysicalFitnessResult result,
  }) async {
    if (studentId.trim().isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final previous = await read(studentId: studentId);
      final yearsByLabel = <String, PhysicalFitnessYearResult>{
        for (final year
            in previous?.result.years ?? const <PhysicalFitnessYearResult>[])
          year.yearLabel: year,
        for (final year in result.years) year.yearLabel: year,
      };
      final optionsByValue = <String, PhysicalFitnessYearOption>{
        for (final option
            in previous?.result.yearOptions ??
                const <PhysicalFitnessYearOption>[])
          option.value: option,
        for (final option in result.yearOptions) option.value: option,
      };
      final mergedResult = PhysicalFitnessResult(
        title: result.title,
        message: result.message,
        years: yearsByLabel.values.toList()
          ..sort((a, b) => b.yearLabel.compareTo(a.yearLabel)),
        yearOptions: optionsByValue.values.toList()
          ..sort((a, b) => b.value.compareTo(a.value)),
      );
      await prefs.setString(
        _key(studentId),
        jsonEncode({
          'result': mergedResult.toJson(),
          'updatedAt': DateTime.now().toIso8601String(),
        }),
      );
    } catch (_) {}
  }

  Future<void> clear({required String studentId}) async {
    if (studentId.trim().isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key(studentId));
      await prefs.remove('$_keyPrefix${studentId.trim()}');
    } catch (_) {}
  }

  String _key(String studentId) =>
      '$_keyPrefix${sha256.convert(utf8.encode(studentId.trim()))}';
}
