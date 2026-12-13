import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html_parser;

import 'package:chilleast_core/chilleast_core.dart' show ClassroomModel;

class LegacyClassroomOptions {
  const LegacyClassroomOptions({
    required this.buildings,
    required this.sections,
    required this.weeks,
    required this.days,
  });
  final List<String> buildings, sections, weeks;
  final List<Map<String, String>> days;
}

class LocalLegacyClassroomService {
  LocalLegacyClassroomService({required Future<Dio> Function() getClient})
    : _getClient = getClient;
  final Future<Dio> Function() _getClient;

  static const String _indexUrl =
      'https://portal.hunau.edu.cn/pc/view/kxClassRoomIndex';
  static const String _queryUrl =
      'https://portal.hunau.edu.cn/pc/view/refreshKxClassRoom';

  Future<LegacyClassroomOptions> fetchOptions() async {
    try {
      final client = await _getClient();
      final response = await client.get(_indexUrl);
      final html = response.data.toString();
      if (html.contains('统一登录门户') || html.contains('cas/login')) {
        throw Exception('会话已失效，请重新登录');
      }

      final document = html_parser.parse(html);

      final buildings = document
          .querySelectorAll('#jxlCondition a')
          .map((e) => e.text.trim())
          .where((value) => value.isNotEmpty)
          .toList();

      final sections = document
          .querySelectorAll('#jcCondition a')
          .map((e) => e.text.trim())
          .where((value) => value.isNotEmpty)
          .toList();

      final weeks = document
          .querySelectorAll('#zcCondition a')
          .map((e) => e.text.trim())
          .where((value) => value.isNotEmpty)
          .toList();

      final days = document
          .querySelectorAll('#weekCondition a')
          .map((e) {
            return {
              'label': e.text.trim(),
              'value': e.attributes['data-value'] ?? '',
            };
          })
          .where(
            (item) =>
                item['label']?.isNotEmpty == true &&
                item['value']?.isNotEmpty == true,
          )
          .toList();

      return LegacyClassroomOptions(
        buildings: buildings,
        sections: sections,
        weeks: weeks,
        days: days,
      );
    } catch (_) {
      rethrow;
    }
  }

  Future<List<ClassroomModel>> queryClassrooms({
    required String building,
    required String week,
    required String jc,
    required String day,
  }) async {
    try {
      final client = await _getClient();
      final response = await client.get(
        _queryUrl,
        queryParameters: {'jxl': building, 'week': day, 'jc': jc, 'zc': week},
        options: Options(
          headers: {'Referer': _indexUrl, 'X-Requested-With': 'XMLHttpRequest'},
        ),
      );

      final data = response.data;
      if (data is String &&
          (data.contains('统一登录门户') || data.contains('cas/login'))) {
        throw Exception('会话已失效，请重新登录');
      }

      List<dynamic> classroomList = const [];
      if (data is Map<String, dynamic> && data['data'] is List) {
        classroomList = data['data'] as List<dynamic>;
      } else if (data is Map<String, dynamic> && data['resultData'] is List) {
        classroomList = data['resultData'] as List<dynamic>;
      } else if (data is Map<String, dynamic> && data['rows'] is List) {
        classroomList = data['rows'] as List<dynamic>;
      } else if (data is List) {
        classroomList = data;
      }

      return classroomList
          .whereType<Map>()
          .map(
            (json) => ClassroomModel.fromJson(Map<String, dynamic>.from(json)),
          )
          .toList();
    } catch (_) {
      rethrow;
    }
  }
}
