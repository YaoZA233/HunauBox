import 'dart:convert';
import 'dart:io';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_hunan_agri/services/local_campus_http_api.dart';

class FakeElectricity implements ElectricityGateway {
  @override
  Future<ElectricityBalance> getBalance({
    required String areaName,
    required String buildingName,
    required String roomId,
    required String mertype,
    int? slot,
  }) async => const ElectricityBalance(
    balance: '18.5',
    detail: '详情',
    accname: '101',
    elestatus: 1,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeNotices implements NoticeGateway {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeTransactions implements TransactionGateway {
  String? received;
  @override
  Future<List<TransactionRecord>> queryTransactions({
    required String beginDate,
    required String endDate,
    required String tradeType,
  }) async {
    received = '$beginDate:$endDate:$tradeType';
    return [
      const TransactionRecord(merchantName: '食堂', amount: '5', time: '今天'),
    ];
  }
}

class FakeExams implements ExamGateway {
  @override
  Future<List<ExamScheduleModel>> fetchExams({DateTime? now}) async => [
    ExamScheduleModel(id: 'exam-1', title: '测试考试'),
  ];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeCampus implements CampusApi {
  final events = <String>[];
  final fakeTransactions = FakeTransactions();
  @override
  Future<void> ensureAuthenticated({bool force = false}) async =>
      events.add('auth');
  @override
  ElectricityGateway get electricity => FakeElectricity();
  @override
  NoticeGateway get notices => FakeNotices();
  @override
  TransactionGateway get transactions => fakeTransactions;
  @override
  ExamGateway get exams => FakeExams();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('校园接口复用统一校园会话并保持查询响应格式', () async {
    final campus = FakeCampus();
    final api = await startLocalCampusApi(campus);
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    Future<(int, Map)> get(String path, {bool authorized = true}) async {
      final request = await client.getUrl(
        Uri.parse('http://127.0.0.1:${api.port}$path'),
      );
      if (authorized) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${api.accessToken}',
        );
      }
      final response = await request.close();
      return (
        response.statusCode,
        jsonDecode(await utf8.decoder.bind(response).join()) as Map,
      );
    }

    try {
      expect(campus.events, ['auth']);
      expect(
        (await get('/v1/exams', authorized: false)).$1,
        HttpStatus.unauthorized,
      );
      final exam = await get('/v1/exams');
      expect(exam.$1, HttpStatus.ok);
      expect(exam.$2['data'][0]['id'], 'exam-1');
      final balance = await get(
        '/v1/electricity-balance?area=A&building=B&room=R&meter_type=M',
      );
      expect(balance.$2['data'], {
        'balance': '18.5',
        'detail': '详情',
        'accountName': '101',
        'status': 1,
      });
      final bill = await get(
        '/v1/card-bill-query?begin=2026-01-01&end=2026-01-03&type=consume',
      );
      expect(bill.$1, HttpStatus.ok);
      expect(bill.$2['data'][0]['merchantName'], '食堂');
      expect(campus.fakeTransactions.received, '2026-01-01:2026-01-03:1');
    } finally {
      client.close(force: true);
      await api.close();
    }
  });
}
