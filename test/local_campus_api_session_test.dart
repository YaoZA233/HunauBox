import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_hunan_agri/services/local_http_api.dart';
import 'package:smart_hunan_agri/services/local_campus_api_session.dart';

void main() {
  final campusApi = Object();
  test('停止会撤销启动中的接口并关闭监听', () async {
    final gate = Completer<LocalCampusHttpApi>();
    final session = LocalCampusApiSession<Object>(start: (_) => gate.future);
    final starting = session.start(campusApi);
    final startFailure = expectLater(starting, throwsStateError);
    final stopping = session.stop();
    final api = await LocalCampusHttpApi.start(
      handlers: {'/v1/test': () async => 'ok'},
    );
    final port = api.port;
    gate.complete(api);
    await stopping;
    await startFailure;
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      await expectLater(
        client.getUrl(Uri.parse('http://127.0.0.1:$port/v1/test')),
        throwsA(isA<SocketException>()),
      );
    } finally {
      client.close(force: true);
    }
  });

  test('多次启动共享会话，停止后重新生成令牌', () async {
    final session = LocalCampusApiSession<Object>(
      start: (_) =>
          LocalCampusHttpApi.start(handlers: {'/v1/test': () async => 'ok'}),
    );
    final first = await session.start(campusApi);
    expect(identical(first, await session.start(campusApi)), isTrue);
    await session.stop();
    final next = await session.start(campusApi);
    expect(next.accessToken, isNot(first.accessToken));
    await session.stop();
  });
  test('关闭等待已启动请求，重复关闭和重新启动不能绕过等待', () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    final session = LocalCampusApiSession<Object>(
      start: (_) => LocalCampusHttpApi.start(
        handlers: {
          '/v1/test': () async {
            entered.complete();
            await release.future;
            return 'done';
          },
        },
      ),
    );
    final api = await session.start(campusApi);
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    final request = await client.getUrl(
      Uri.parse('http://127.0.0.1:${api.port}/v1/test'),
    );
    request.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer ${api.accessToken}',
    );
    final response = request.close();
    response.ignore();
    await entered.future;
    var stopped = false;
    final firstStop = session.stop().then((_) => stopped = true);
    final secondStop = session.stop();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(stopped, isFalse);
    await expectLater(session.start(campusApi), throwsStateError);
    release.complete();
    await Future.wait([firstStop, secondStop]);
    expect(stopped, isTrue);
    client.close(force: true);
    final next = await session.start(campusApi);
    expect(next.accessToken, isNot(api.accessToken));
    await session.stop();
  });
}
