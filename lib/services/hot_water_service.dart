import 'dart:convert';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/campus_api_provider.dart';

final hotWaterServiceProvider = Provider<HotWaterService>((ref) {
  return HotWaterService(
    ref,
    gateway: ref.watch(campusApiProvider).hotWater,
  );
});

/// 宿舍热水控制与记录服务；设备码只保存在本机偏好设置中。
class HotWaterService {
  HotWaterService(this._ref, {required HotWaterGateway gateway})
    : _gateway = gateway;

  static const _lastPoscodeKey = 'hot_water_last_poscode';
  static const _poscodeHistoryKey = 'hot_water_poscode_history';
  static const _historyLimit = 6;

  final Ref _ref;
  final HotWaterGateway _gateway;

  Future<HotWaterValveResult> start(String poscode) async {
    final code = poscode.trim();
    final result = await _gateway.start(code);
    try {
      await savePoscode(result.poscode.isNotEmpty ? result.poscode : code);
    } catch (_) {
      // 本机历史记录写入失败不能掩盖已成功的开阀结果。
    }
    return result;
  }

  Future<void> stop(String poscode) => _gateway.stop(poscode.trim());

  Future<List<HotWaterRecord>> getRecords() => _gateway.getRecords();

  Future<String?> loadSavedPoscode() async {
    final value = await _ref
        .read(keyValueStoreProvider)
        .getString(_lastPoscodeKey);
    return value == null || value.trim().isEmpty ? null : value.trim();
  }

  Future<List<String>> loadPoscodeHistory() async {
    final raw = await _ref
        .read(keyValueStoreProvider)
        .getString(_poscodeHistoryKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .map((value) => value.toString().trim())
          .where((value) => value.isNotEmpty)
          .toSet()
          .take(_historyLimit)
          .toList();
    } on FormatException {
      return const [];
    }
  }

  Future<void> savePoscode(String poscode) async {
    final code = poscode.trim();
    if (code.isEmpty) return;
    final store = _ref.read(keyValueStoreProvider);
    final history = await loadPoscodeHistory();
    await store.setString(_lastPoscodeKey, code);
    await store.setString(
      _poscodeHistoryKey,
      jsonEncode([code, ...history.where((item) => item != code).take(_historyLimit - 1)]),
    );
  }
}
