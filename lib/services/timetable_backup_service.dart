import 'dart:convert';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:crypto/crypto.dart';

import '../models/timetable_adjustment.dart';

class TimetableBackupSnapshot {
  const TimetableBackupSnapshot({
    required this.courses,
    required this.adjustments,
    required this.firstWeekMonday,
    required this.semester,
    required this.createdAt,
  });

  final List<CourseModel> courses;
  final List<TimetableAdjustment> adjustments;
  final DateTime firstWeekMonday;
  final String semester;
  final DateTime createdAt;
}

/// Versioned, integrity-checked backup for this app's timetable data only.
class TimetableBackupService {
  static const format = 'smart_hunan_agri.timetable_backup';
  static const version = 1;
  static const maxBackupBytes = 5 * 1024 * 1024;

  String createBackupJson({
    required List<CourseModel> courses,
    required List<TimetableAdjustment> adjustments,
    required DateTime firstWeekMonday,
    required String? semester,
  }) {
    if (courses.isEmpty) throw const FormatException('当前没有可备份的课程');
    final monday = DateTime(
      firstWeekMonday.year,
      firstWeekMonday.month,
      firstWeekMonday.day,
    );
    if (monday.weekday != DateTime.monday) {
      throw const FormatException('课表的学期起始日期不是星期一');
    }
    final payload = <String, dynamic>{
      'semester': semester?.trim().isNotEmpty == true
          ? semester!.trim()
          : _inferSemester(monday),
      'firstWeekMonday': monday.toIso8601String(),
      'courses': courses.map((course) => course.toJson()).toList(),
      'adjustments': adjustments.map((item) => item.toJson()).toList(),
    };
    final digest = sha256.convert(utf8.encode(jsonEncode(payload))).toString();
    final envelope = <String, dynamic>{
      'format': format,
      'version': version,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'payload': payload,
      'sha256': digest,
    };
    final result = const JsonEncoder.withIndent('  ').convert(envelope);
    if (utf8.encode(result).length > maxBackupBytes) {
      throw const FormatException('课表备份超过 5 MB 限制');
    }
    return result;
  }

  TimetableBackupSnapshot parseBackup(String raw) {
    if (utf8.encode(raw).length > maxBackupBytes) {
      throw const FormatException('备份文件超过 5 MB 限制');
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map) throw const FormatException('备份文件格式无效');
    final envelope = Map<String, dynamic>.from(decoded);
    if (envelope['format'] != format) {
      throw const FormatException('这不是农大助手的课表备份文件');
    }
    if (envelope['version'] != version) {
      throw FormatException('不支持的课表备份版本：${envelope['version']}');
    }
    final payloadValue = envelope['payload'];
    if (payloadValue is! Map) throw const FormatException('备份内容缺失');
    final payload = Map<String, dynamic>.from(payloadValue);
    final expectedDigest = envelope['sha256'];
    final actualDigest = sha256
        .convert(utf8.encode(jsonEncode(payload)))
        .toString();
    if (expectedDigest is! String || expectedDigest != actualDigest) {
      throw const FormatException('备份校验失败，文件可能已损坏或被修改');
    }

    final firstWeekRaw = payload['firstWeekMonday'];
    final firstWeekMonday = firstWeekRaw is String
        ? DateTime.tryParse(firstWeekRaw)
        : null;
    if (firstWeekMonday == null || firstWeekMonday.weekday != DateTime.monday) {
      throw const FormatException('备份中的学期起始日期无效');
    }
    final semester = payload['semester'];
    if (semester is! String || semester.trim().isEmpty) {
      throw const FormatException('备份中缺少学期信息');
    }

    final courseRows = payload['courses'];
    if (courseRows is! List || courseRows.isEmpty || courseRows.length > 800) {
      throw const FormatException('备份中的课程列表无效');
    }
    final courses = <CourseModel>[];
    for (final row in courseRows) {
      if (row is! Map) throw const FormatException('课程数据格式无效');
      final course = CourseModel.fromJson(Map<String, dynamic>.from(row));
      if (course.id.trim().isEmpty ||
          course.name.trim().isEmpty ||
          course.weeks.trim().isEmpty ||
          course.dayOfWeek < 1 ||
          course.dayOfWeek > 7 ||
          course.startPeriod < 1 ||
          course.endPeriod < course.startPeriod ||
          course.endPeriod > 14) {
        throw FormatException('课程“${course.name}”包含无效的时间或编号');
      }
      courses.add(course);
    }

    final adjustmentRows = payload['adjustments'];
    if (adjustmentRows is! List || adjustmentRows.length > 2000) {
      throw const FormatException('临时调课列表无效');
    }
    final adjustments = <TimetableAdjustment>[];
    for (final row in adjustmentRows) {
      if (row is! Map) throw const FormatException('临时调课数据格式无效');
      final item = TimetableAdjustment.fromJson(
        Map<String, dynamic>.from(row),
      );
      if (item.id.isEmpty ||
          item.courseId.isEmpty ||
          item.sourceWeek < 1 ||
          item.targetWeek < 1 ||
          item.sourceDay < 1 ||
          item.sourceDay > 7 ||
          item.targetDay < 1 ||
          item.targetDay > 7 ||
          item.targetStartPeriod < 1 ||
          item.targetEndPeriod < item.targetStartPeriod ||
          item.targetEndPeriod > 14) {
        throw const FormatException('临时调课包含无效数据');
      }
      adjustments.add(item);
    }

    final createdAt = DateTime.tryParse('${envelope['createdAt']}');
    if (createdAt == null) throw const FormatException('备份创建时间无效');
    return TimetableBackupSnapshot(
      courses: List.unmodifiable(courses),
      adjustments: List.unmodifiable(adjustments),
      firstWeekMonday: DateTime(
        firstWeekMonday.year,
        firstWeekMonday.month,
        firstWeekMonday.day,
      ),
      semester: semester,
      createdAt: createdAt,
    );
  }

  String _inferSemester(DateTime firstWeekMonday) {
    final year = firstWeekMonday.year;
    final month = firstWeekMonday.month;
    if (month >= 8) return '$year-${year + 1}-1';
    if (month <= 1) return '${year - 1}-$year-1';
    return '${year - 1}-$year-2';
  }
}
