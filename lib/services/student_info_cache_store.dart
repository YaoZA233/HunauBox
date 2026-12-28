import 'dart:convert';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Local snapshot of the academic profile, partitioned by student account.
class StudentInfoCacheSnapshot {
  const StudentInfoCacheSnapshot({
    required this.profile,
    required this.updatedAt,
  });

  final StudentProfile profile;
  final DateTime updatedAt;
}

class StudentInfoCacheStore {
  static const _prefix = 'student_info_cache_v1:';

  Future<StudentInfoCacheSnapshot?> read(String studentId) async {
    final id = studentId.trim();
    if (id.isEmpty) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefix${_accountKey(id)}');
      if (raw == null) return null;
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic>) return null;
      final profileJson = json['profile'];
      if (profileJson is! Map<String, dynamic>) return null;
      final profile = StudentProfile.fromJson(profileJson);
      if (profile.studentId.trim() != id) return null;
      return StudentInfoCacheSnapshot(
        profile: profile,
        updatedAt:
            DateTime.tryParse(json['updatedAt']?.toString() ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> write(StudentProfile profile) async {
    final id = profile.studentId.trim();
    if (id.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_prefix${_accountKey(id)}',
        jsonEncode({
          'profile': profile.toJson(),
          'updatedAt': DateTime.now().toIso8601String(),
        }),
      );
    } catch (_) {
      // Cache failure should never block showing the live profile.
    }
  }

  String _accountKey(String id) => sha256.convert(utf8.encode(id)).toString();
}
