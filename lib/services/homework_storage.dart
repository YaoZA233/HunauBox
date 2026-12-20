import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:chilleast_core/chilleast_core.dart';
import '../services/app_logger.dart';
import '../utils/atomic_storage_helper.dart';

class HomeworkStorage {
  HomeworkStorage({this.baseDirectory});

  final Directory? baseDirectory;
  final _logger = AppLogger.instance;
  static const String _fileName = 'homework_list.json';

  Future<File> _getFile() async {
    final directory = baseDirectory ?? await getApplicationDocumentsDirectory();
    return File('${directory.path}/$_fileName');
  }

  Future<void> saveHomeworkList(
    List<HomeworkModel> list, {
    bool throwOnError = false,
  }) async {
    try {
      final file = await _getFile();
      final jsonString = jsonEncode(list.map((e) => e.toJson()).toList());
      await AtomicStorageHelper.atomicWriteString(file, jsonString);
      _logger.d('💾 Saved ${list.length} homework items to local storage.');
    } catch (e) {
      _logger.e('❌ Failed to save homework list: $e');
      if (throwOnError) rethrow;
    }
  }

  Future<List<HomeworkModel>?> readHomeworkList() async {
    try {
      final file = await _getFile();
      if (!await file.exists()) {
        return null; // Return null to indicate no local data
      }

      final jsonString = await file.readAsString();
      final List<dynamic> jsonList = jsonDecode(jsonString);

      _logger.d(
        '📖 Read ${jsonList.length} homework items from local storage.',
      );
      return jsonList.map((e) => HomeworkModel.fromJson(e)).toList();
    } catch (_) {
      _logger.e('❌ Failed to read homework list; original file retained.');
      throw const FormatException('无法读取本地作业，原文件已保留');
    }
  }

  Future<void> deleteHomeworkList() async {
    try {
      final file = await _getFile();
      await AtomicStorageHelper.deleteWithBackups(file);
      _logger.d('🗑️ Deleted homework list from local storage.');
    } catch (e) {
      _logger.e('❌ Failed to delete homework list: $e');
    }
  }
}
