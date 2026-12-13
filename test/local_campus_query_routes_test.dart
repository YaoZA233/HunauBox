import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:chilleast_core/chilleast_core.dart';
import 'package:smart_hunan_agri/services/local_card_bill_query.dart';
import 'package:smart_hunan_agri/services/local_http_api.dart';
import 'package:smart_hunan_agri/services/local_campus_query_routes.dart';

void main() {
  test('参数化校园接口校验输入并传递正确参数', () async {
    final calls = <String>[];
    final routes = buildCampusQueryRoutes(
      classrooms:
          ({
            required building,
            required week,
            required jc,
            required day,
          }) async {
            calls.add('class:$building:$week:$jc:$day');
            return [ClassroomModel(jsmc: '教室A', zws: '60')];
          },
      buildings: (area) async {
        calls.add('building:$area');
        return [ElectricityBuilding(id: 'b', name: '楼栋')];
      },
      rooms: (area, building) async {
        calls.add('room:$area:$building');
        return [ElectricityRoom(id: 'r', name: '101', mertype: 'yk')];
      },
      electricityBalance:
          ({
            required areaName,
            required buildingName,
            required roomId,
            required mertype,
          }) async {
            calls.add('balance:$areaName:$buildingName:$roomId:$mertype');
            return ElectricityBalanceInfo(balance: '18.5');
          },
      cardBills: (query) async {
        calls.add('bill:${query.type.name}');
        return [
          const CampusCardBill(
            merchantName: '测试',
            amount: '1',
            time: '2026-01-01',
          ),
        ];
      },
      notices: ({lastValue}) async {
        calls.add('notices:$lastValue');
        return NoticeResult(messages: [], hasMore: true, nextLastValue: 'next');
      },
      noticeDetail: (uuid) async {
        calls.add('detail:$uuid');
        return {'title': '通知测试'};
      },
      now: () => DateTime(2026, 11, 26),
    );
    final api = await LocalCampusHttpApi.start(
      handlers: {},
      queryHandlers: routes,
    );
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    Future<(int, dynamic)> get(String path, {bool auth = true}) async {
      final request = await client.getUrl(
        Uri.parse('http://127.0.0.1:${api.port}$path'),
      );
      if (auth) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${api.accessToken}',
        );
      }
      final response = await request.close();
      return (
        response.statusCode,
        jsonDecode(await utf8.decoder.bind(response).join()),
      );
    }

    try {
      expect(
        (await get(
          '/v1/classrooms?building=A&week=2&section=1&day=3',
          auth: false,
        )).$1,
        401,
      );
      for (final path in [
        '/v1/classrooms?building=A&week=2&section=1',
        '/v1/classrooms?building=A&week=2&section=1&day=3&day=4',
        '/v1/classrooms?building=A&week=2&section=1&day=3&extra=x',
        '/v1/electricity-rooms?area=&building=B',
        '/v1/card-bill-query?begin=2026-02-30&end=2026-03-01',
        '/v1/card-bill-query?begin=2026-01-01&end=2026-03-01',
        '/v1/card-bill-query?begin=2026-01-01&end=2026-01-03&type=other',
        '/v1/notice-detail?uuid=..%2Fsecret',
      ]) {
        expect((await get(path)).$1, 400, reason: path);
      }
      expect(calls, isEmpty);
      final classrooms = await get(
        '/v1/classrooms?building=A&week=2&section=1&day=3',
      );
      expect(classrooms.$1, 200);
      expect(classrooms.$2['data'][0]['name'], '教室A');
      expect(
        (await get('/v1/electricity-buildings?area=A')).$2['data'][0]['id'],
        'b',
      );
      expect(
        (await get(
          '/v1/electricity-rooms?area=A&building=B',
        )).$2['data'][0]['meterType'],
        'yk',
      );
      expect(
        (await get(
          '/v1/electricity-balance?area=A&building=B&room=R&meter_type=yk',
        )).$2['data']['balance'],
        '18.5',
      );
      expect(
        (await get(
          '/v1/card-bill-query?begin=2026-01-01&end=2026-01-03&type=consume',
        )).$1,
        200,
      );
      final notices = await get('/v1/notices?cursor=page2');
      expect(notices.$2['data']['nextCursor'], 'next');
      final notice = await get('/v1/notice-detail?uuid=notice-123');
      expect(notice.$2['data']['title'], '通知测试');
      expect(calls, [
        'class:A:2:1:3',
        'building:A',
        'room:A:B',
        'balance:A:B:R:yk',
        'bill:consume',
        'notices:page2',
        'detail:notice-123',
      ]);
    } finally {
      client.close(force: true);
      await api.close();
    }
  });
}
