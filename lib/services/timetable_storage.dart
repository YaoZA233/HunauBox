import 'dart:convert';
import 'dart:io';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:path_provider/path_provider.dart';

import '../models/timetable_adjustment.dart';
import '../utils/ics_generator.dart';
import 'app_logger.dart';
import 'course_notification_service.dart';

class TimetableStorage {
  static const String _fileName = 'current_timetable.ics';
  static const String _metaFileName = 'timetable_meta.json';
  static const String _courseListFileName = 'courses.json';
  static const String _adjustmentFileName = 'timetable_adjustments.json';

  Future<File> _getFile() async {
    final directory = await getApplicationDocumentsDirectory();
    return File('${directory.path}/$_fileName');
  }

  Future<bool> hasLocalTimetable() async {
    try {
      final file = await _getFile();
      return await file.exists();
    } catch (e) {
      return false;
    }
  }

  Future<void> saveTimetable(String icsContent) async {
    try {
      final file = await _getFile();
      await file.writeAsString(icsContent);
    } catch (e) {
      throw Exception('保存课表失败: $e');
    }
  }

  Future<String?> readTimetable() async {
    try {
      final file = await _getFile();
      if (await file.exists()) {
        return await file.readAsString();
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  Future<void> deleteTimetable() async {
    try {
      final file = await _getFile();
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      return;
    }
  }

  Future<String?> getTimetableFilePath() async {
    try {
      final file = await _getFile();
      if (await file.exists()) {
        return file.path;
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  Future<void> saveMetadata({
    required String semester,
    required DateTime firstWeekMonday,
  }) async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final metaFile = File('${directory.path}/$_metaFileName');

      final metadata = {
        'semester': semester,
        'firstWeekMonday': firstWeekMonday.toIso8601String(),
        'savedAt': DateTime.now().toIso8601String(),
      };

      await metaFile.writeAsString(jsonEncode(metadata));
    } catch (e) {
      throw Exception('保存课表元数据失败: $e');
    }
  }

  Future<Map<String, dynamic>?> readMetadata() async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final metaFile = File('${directory.path}/$_metaFileName');

      if (await metaFile.exists()) {
        final content = await metaFile.readAsString();
        return jsonDecode(content) as Map<String, dynamic>;
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  Future<void> deleteMetadata() async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final metaFile = File('${directory.path}/$_metaFileName');

      if (await metaFile.exists()) {
        await metaFile.delete();
      }
    } catch (e) {
      return;
    }
  }

  Future<void> saveCourseList(List<CourseModel> courses) async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/$_courseListFileName');
      final jsonList = courses.map((c) => c.toJson()).toList();
      await file.writeAsString(jsonEncode(jsonList));
    } catch (e) {
      throw Exception('保存课程列表失败: $e');
    }
  }

  Future<List<CourseModel>> readCourseList() async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/$_courseListFileName');
      if (await file.exists()) {
        final content = await file.readAsString();
        final List<dynamic> jsonList = jsonDecode(content);
        return jsonList
            .map((j) => CourseModel.fromJson(j as Map<String, dynamic>))
            .toList();
      }
      return [];
    } catch (e) {
      return [];
    }
  }

  Future<void> deleteCourseList() async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/$_courseListFileName');
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      return;
    }
  }

  Future<void> saveAdjustments(List<TimetableAdjustment> adjustments) async {
    final directory = await getApplicationDocumentsDirectory();
    final file = File('${directory.path}/$_adjustmentFileName');
    await file.writeAsString(jsonEncode(adjustments.map((e) => e.toJson()).toList()));
  }

  Future<List<TimetableAdjustment>> readAdjustments() async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/$_adjustmentFileName');
      if (!await file.exists()) return [];
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((item) => TimetableAdjustment.fromJson(Map<String, dynamic>.from(item)))
          .where((item) => item.courseId.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> deleteAdjustments() async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/$_adjustmentFileName');
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// Atomically persists a synced [TimetableFetchResult] and reschedules
  /// course notifications.
  Future<void> saveSyncedTimetable(
    TimetableFetchResult result, {
    String? semester,
  }) async {
    final firstWeekMonday = result.firstWeekMonday;
    if (firstWeekMonday == null) {
      throw Exception('移动教务未返回本学期日期，暂时无法生成课表');
    }
    final resolvedSemester = semester ?? _inferSemesterId(firstWeekMonday);
    final icsContent = IcsGenerator.generate(
      result.courses,
      firstWeekMonday,
    );
    final previousIcs = await readTimetable();
    final previousMetadata = await readMetadata();
    final previousCourses = await readCourseList();
    final previousAdjustments = await readAdjustments();

    try {
      await saveTimetable(icsContent);
      await saveCourseList(result.courses);
      await deleteAdjustments();
      await saveMetadata(
        semester: resolvedSemester,
        firstWeekMonday: firstWeekMonday,
      );
    } catch (_) {
      try {
        if (previousIcs == null) {
          await deleteTimetable();
        } else {
          await saveTimetable(previousIcs);
        }
        final sem = previousMetadata?['semester'];
        final mon = previousMetadata?['firstWeekMonday'];
        if (sem is String && mon is String) {
          await saveMetadata(
            semester: sem,
            firstWeekMonday: DateTime.parse(mon),
          );
        } else {
          await deleteMetadata();
        }
        if (previousCourses.isEmpty) {
          await deleteCourseList();
        } else {
          await saveCourseList(previousCourses);
        }
        await saveAdjustments(previousAdjustments);
      } catch (e) {
        AppLogger.instance.e('恢复旧课表失败: $e');
      }
      rethrow;
    }

    try {
      await CourseNotificationService.instance.rescheduleIfEnabled();
    } catch (e) {
      AppLogger.instance.w('课表同步成功，但课程通知重排失败: $e');
    }
  }

  /// Replaces the local timetable files from an already validated backup.
  /// Existing bytes are retained so failed writes can restore the prior state.
  Future<void> restoreBackup({
    required List<CourseModel> courses,
    required List<TimetableAdjustment> adjustments,
    required DateTime firstWeekMonday,
    required String semester,
  }) async {
    final directory = await getApplicationDocumentsDirectory();
    const fileNames = [
      _fileName,
      _metaFileName,
      _courseListFileName,
      _adjustmentFileName,
    ];
    final previous = <String, List<int>?>{};
    for (final name in fileNames) {
      final file = File('${directory.path}/$name');
      previous[name] = await file.exists() ? await file.readAsBytes() : null;
    }

    try {
      final ics = IcsGenerator.generate(courses, firstWeekMonday);
      await saveTimetable(ics);
      await saveCourseList(courses);
      await saveMetadata(
        semester: semester,
        firstWeekMonday: firstWeekMonday,
      );
      await saveAdjustments(adjustments);
    } catch (error) {
      Object? rollbackError;
      for (final name in fileNames.reversed) {
        final file = File('${directory.path}/$name');
        try {
          final bytes = previous[name];
          if (bytes == null) {
            if (await file.exists()) await file.delete();
          } else {
            await file.writeAsBytes(bytes, flush: true);
          }
        } catch (restoreError) {
          rollbackError ??= restoreError;
        }
      }
      if (rollbackError != null) {
        AppLogger.instance.e('课表备份恢复失败，回滚原课表时也发生错误: $rollbackError');
        throw Exception('恢复失败，原课表回滚未能完整完成：$error');
      }
      rethrow;
    }

    try {
      await CourseNotificationService.instance.rescheduleIfEnabled();
    } catch (error) {
      AppLogger.instance.w('课表备份恢复成功，但课程通知重排失败: $error');
    }
  }

  static String _inferSemesterId(DateTime firstWeekMonday) {
    final year = firstWeekMonday.year;
    final month = firstWeekMonday.month;
    if (month >= 8) {
      return '$year-${year + 1}-1';
    }
    if (month <= 1) {
      return '${year - 1}-$year-1';
    }
    return '${year - 1}-$year-2';
  }
}
