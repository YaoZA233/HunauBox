import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_hunan_agri/services/local_legacy_classroom_service.dart';
import 'support/session_http_adapter.dart';

void main() {
  test('空教室客户端从选项页解析条件，再带条件查询结果', () async {
    final adapter = SessionHttpAdapter((request) {
      if (request.uri.path.endsWith('kxClassRoomIndex')) {
        return sessionResponse(
          '''<div id="jxlCondition"><a>八教</a></div><div id="jcCondition"><a>1-2</a></div><div id="zcCondition"><a>第1周</a></div><div id="weekCondition"><a data-value="1">周一</a></div>''',
        );
      }
      return ResponseBody.fromString(
        jsonEncode({
          'data': [
            {'JSMC': '101', 'ZWS': 45},
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    });
    final dio = Dio()..httpClientAdapter = adapter;
    final api = LocalLegacyClassroomService(getClient: () async => dio);
    final options = await api.fetchOptions();
    expect(options.buildings, ['八教']);
    expect(options.days.single['value'], '1');
    final rooms = await api.queryClassrooms(
      building: '八教',
      week: '第1周',
      jc: '1-2',
      day: '1',
    );
    expect(rooms.single.jsmc, '101');
    expect(rooms.single.zws, '45');
    expect(adapter.requests.last.queryParameters, {
      'jxl': '八教',
      'zc': '第1周',
      'jc': '1-2',
      'week': '1',
    });
    expect(adapter.requests.last.headers['X-Requested-With'], 'XMLHttpRequest');
  });
}
