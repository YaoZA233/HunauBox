import 'package:chilleast_core/chilleast_core.dart';

import 'local_card_bill_query.dart';
import 'local_http_api.dart';

/// Maps validated public query parameters to local school clients.
Map<String, LocalCampusQueryRoute> buildCampusQueryRoutes({
  required Future<List<ClassroomModel>> Function({
    required String building,
    required String week,
    required String jc,
    required String day,
  })
  classrooms,
  required Future<List<ElectricityBuilding>> Function(String) buildings,
  required Future<List<ElectricityRoom>> Function(String, String) rooms,
  required Future<ElectricityBalanceInfo> Function({
    required String areaName,
    required String buildingName,
    required String roomId,
    required String mertype,
  })
  electricityBalance,
  required Future<List<CampusCardBill>> Function(CampusCardBillQuery) cardBills,
  required Future<NoticeResult> Function({String? lastValue}) notices,
  required Future<Map<String, dynamic>> Function(String) noticeDetail,
  DateTime Function()? now,
}) {
  return {
    '/v1/notices': LocalCampusQueryRoute(
      requiredParameters: {},
      optionalParameters: {'cursor'},
      handle: (q) async {
        final result = await notices(lastValue: q['cursor']);
        return {
          'hasMore': result.hasMore,
          'nextCursor': result.nextLastValue,
          'messages': result.messages
              .map(
                (row) => {
                  'id': row.idCode,
                  'uuid': row.uuid,
                  'title': row.title,
                  'sender': row.createrName,
                  'sentAt': row.sendTime,
                  'isRead': row.isRead,
                },
              )
              .toList(),
        };
      },
    ),
    '/v1/notice-detail': LocalCampusQueryRoute(
      requiredParameters: {'uuid'},
      handle: (q) async {
        final uuid = q['uuid']!;
        if (!RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(uuid)) {
          throw const LocalCampusBadRequest();
        }
        return noticeDetail(uuid);
      },
    ),
    '/v1/classrooms': LocalCampusQueryRoute(
      requiredParameters: {'building', 'week', 'section', 'day'},
      handle: (q) async => (await classrooms(
        building: q['building']!,
        week: q['week']!,
        jc: q['section']!,
        day: q['day']!,
      )).map((row) => {'name': row.jsmc, 'seats': row.zws}).toList(),
    ),
    '/v1/electricity-buildings': LocalCampusQueryRoute(
      requiredParameters: {'area'},
      handle: (q) async => (await buildings(
        q['area']!,
      )).map((row) => {'id': row.id, 'name': row.name}).toList(),
    ),
    '/v1/electricity-rooms': LocalCampusQueryRoute(
      requiredParameters: {'area', 'building'},
      handle: (q) async => (await rooms(q['area']!, q['building']!))
          .map(
            (row) => {'id': row.id, 'name': row.name, 'meterType': row.mertype},
          )
          .toList(),
    ),
    '/v1/electricity-balance': LocalCampusQueryRoute(
      requiredParameters: {'area', 'building', 'room', 'meter_type'},
      handle: (q) async {
        final row = await electricityBalance(
          areaName: q['area']!,
          buildingName: q['building']!,
          roomId: q['room']!,
          mertype: q['meter_type']!,
        );
        return {
          'balance': row.balance,
          'detail': row.detail,
          'accountName': row.accname,
          'status': row.elestatus,
        };
      },
    ),
    '/v1/card-bill-query': LocalCampusQueryRoute(
      requiredParameters: {'begin', 'end'},
      optionalParameters: {'type'},
      handle: (q) async {
        DateTime parseDate(String value) {
          if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
            throw const LocalCampusBadRequest();
          }
          final parsed = DateTime.tryParse(value);
          if (parsed == null ||
              CampusCardBillQuery.formatDate(parsed) != value) {
            throw const LocalCampusBadRequest();
          }
          return parsed;
        }

        final typeName = q['type'] ?? 'all';
        final types = CampusCardTradeType.values.where(
          (item) => item.name == typeName,
        );
        if (types.isEmpty) throw const LocalCampusBadRequest();
        final query = CampusCardBillQuery(
          beginDate: parseDate(q['begin']!),
          endDate: parseDate(q['end']!),
          type: types.single,
        );
        if (query.validate(now: now?.call()) != null) {
          throw const LocalCampusBadRequest();
        }
        return (await cardBills(query))
            .map(
              (row) => {
                'merchantName': row.merchantName,
                'amount': row.amount,
                'time': row.time,
                'tradeType': row.tradeType,
              },
            )
            .toList();
      },
    ),
  };
}
