import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TuitionCacheSnapshot {
  const TuitionCacheSnapshot({
    required this.unpaidItems,
    required this.paidItems,
    required this.updatedAt,
    required this.idCard,
    required this.name,
  });

  final List<Map<String, dynamic>> unpaidItems;
  final List<Map<String, dynamic>> paidItems;
  final DateTime updatedAt;
  final String idCard;
  final String name;

  double get totalUnpaidAmount {
    double sum = 0.0;
    for (final item in unpaidItems) {
      final raw =
          (item['dueAmt'] ??
                  item['jfdx'] ??
                  item['amount'] ??
                  item['sfxmje'] ??
                  '0')
              .toString()
              .replaceAll('¥', '')
              .replaceAll(',', '')
              .trim();
      final val = double.tryParse(raw);
      if (val != null) sum += val;
    }
    return sum;
  }
}

class TuitionCacheStore {
  static const _keyPrefix = 'tuition_cache_v1:';

  Future<TuitionCacheSnapshot?> read({
    required String idCard,
    String name = '',
  }) async {
    if (idCard.trim().isEmpty) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final legacyKey = '$_keyPrefix${idCard.trim()}';
      final key = _key(idCard);
      final raw = prefs.getString(key) ?? prefs.getString(legacyKey);
      if (raw == null) return null;
      final data = jsonDecode(raw);
      if (data is! Map) return null;

      final unpaid = (data['unpaid'] as List? ?? [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      final paid = (data['paid'] as List? ?? [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      final updatedAt =
          DateTime.tryParse(data['updatedAt']?.toString() ?? '') ??
          DateTime.now();

      final snapshot = TuitionCacheSnapshot(
        unpaidItems: unpaid,
        paidItems: paid,
        updatedAt: updatedAt,
        idCard: idCard.trim(),
        name: name.trim(),
      );
      if (!prefs.containsKey(key)) {
        await _store(prefs, key, snapshot);
        await prefs.remove(legacyKey);
      }
      return snapshot;
    } catch (_) {
      return null;
    }
  }

  Future<void> write({
    required String idCard,
    required String name,
    required List<Map<String, dynamic>> unpaidItems,
    required List<Map<String, dynamic>> paidItems,
  }) async {
    if (idCard.trim().isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final snapshot = TuitionCacheSnapshot(
        unpaidItems: unpaidItems,
        paidItems: paidItems,
        updatedAt: DateTime.now(),
        idCard: '',
        name: '',
      );
      await _store(prefs, _key(idCard), snapshot);
      await prefs.remove('$_keyPrefix${idCard.trim()}');
    } catch (_) {}
  }

  Future<void> clear({required String idCard}) async {
    if (idCard.trim().isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key(idCard));
      await prefs.remove('$_keyPrefix${idCard.trim()}');
    } catch (_) {}
  }

  Future<void> _store(
    SharedPreferences prefs,
    String key,
    TuitionCacheSnapshot snapshot,
  ) => prefs.setString(
    key,
    jsonEncode({
      'unpaid': snapshot.unpaidItems,
      'paid': snapshot.paidItems,
      'updatedAt': snapshot.updatedAt.toIso8601String(),
    }),
  );

  String _key(String idCard) =>
      '$_keyPrefix${sha256.convert(utf8.encode(idCard.trim()))}';
}
