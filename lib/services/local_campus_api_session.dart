import 'dart:async';

import 'local_http_api.dart';

/// Owns a single opt-in bridge and revokes pending starts on logout or close.
class LocalCampusApiSession<T> {
  LocalCampusApiSession({required Future<LocalCampusHttpApi> Function(T) start})
    : _start = start;

  final Future<LocalCampusHttpApi> Function(T) _start;
  LocalCampusHttpApi? _server;
  Future<LocalCampusHttpApi>? _pending;
  int _generation = 0;
  Future<void>? _stopping;

  Future<LocalCampusHttpApi> start(T campusApi) async {
    if (_stopping != null) throw StateError('本地接口正在关闭');
    if (_server case final server?) return server;
    if (_pending case final pending?) return pending;
    final generation = _generation;
    late final Future<LocalCampusHttpApi> pending;
    pending = () async {
      final server = await _start(campusApi);
      if (generation != _generation) {
        await server.close();
        throw StateError('本地接口已关闭');
      }
      _server = server;
      return server;
    }();
    _pending = pending;
    try {
      return await pending;
    } finally {
      if (identical(_pending, pending)) _pending = null;
    }
  }

  Future<void> stop() {
    if (_stopping case final stopping?) return stopping;
    final completer = Completer<void>();
    _stopping = completer.future;
    () async {
      try {
        await _stop();
        _stopping = null;
        completer.complete();
      } catch (error, stack) {
        _stopping = null;
        completer.completeError(error, stack);
      }
    }();
    return completer.future;
  }

  Future<void> _stop() async {
    _generation++;
    final server = _server;
    _server = null;
    if (server != null) await server.close();
    final pending = _pending;
    if (pending != null) {
      try {
        await pending;
      } catch (_) {
        // A revoked start closes itself.
      }
    }
  }
}
