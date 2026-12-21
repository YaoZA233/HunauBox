import 'dart:async';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../widgets/top_fade_scroll_view.dart';
import '../services/hot_water_service.dart';
import 'qr_scanner_page.dart';

class DormitoryHotWaterPage extends ConsumerStatefulWidget {
  const DormitoryHotWaterPage({super.key});

  @override
  ConsumerState<DormitoryHotWaterPage> createState() =>
      _DormitoryHotWaterPageState();
}

class _DormitoryHotWaterPageState extends ConsumerState<DormitoryHotWaterPage> {
  final _poscodeController = TextEditingController();
  List<HotWaterRecord> _records = const [];
  List<String> _historyPoscodes = const [];
  HotWaterValveResult? _activeValve;
  Timer? _timer;
  DateTime? _startedAt;
  Duration _elapsed = Duration.zero;
  bool _loading = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _poscodeController.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final service = ref.read(hotWaterServiceProvider);
    final saved = await service.loadSavedPoscode();
    final history = await service.loadPoscodeHistory();
    if (!mounted) return;
    if (saved != null) _poscodeController.text = saved;
    setState(() => _historyPoscodes = history);
    await _loadRecords();
  }

  Future<void> _loadRecords() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final records = await ref.read(hotWaterServiceProvider).getRecords();
      if (mounted) {
        final seen = <String>{..._historyPoscodes};
        for (final record in records) {
          if (record.poscode.trim().isNotEmpty) seen.add(record.poscode.trim());
        }
        setState(() {
          _records = records;
          _historyPoscodes = seen.take(6).toList();
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _message(Object error) {
    if (error is HotWaterValveException) {
      return switch (error.type) {
        HotWaterValveError.busy => '设备正在使用中，请稍后再试',
        HotWaterValveError.offline => '设备暂时离线，请稍后再试',
        HotWaterValveError.unknown =>
          error.message.isNotEmpty ? error.message : '热水设备操作失败',
      };
    }
    if (error is CampusException) return error.message;
    return '请求失败，请检查校园网络后重试';
  }

  String? _extractPoscode(String raw) {
    final value = raw.trim();
    final uri = Uri.tryParse(value);
    final queryCode = uri?.queryParameters['poscode']?.trim();
    if (queryCode != null && RegExp(r'^\d{6}$').hasMatch(queryCode)) {
      return queryCode;
    }
    return RegExp(r'(?<!\d)(\d{6})(?!\d)').firstMatch(value)?.group(1);
  }

  Future<void> _scanDeviceCode() async {
    final raw = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const QrScannerPage()));
    if (!mounted || raw == null) return;
    final code = _extractPoscode(raw);
    setState(() {
      if (code == null) {
        _error = '二维码中未找到有效的 6 位设备码';
      } else {
        _poscodeController.text = code;
        _error = null;
      }
    });
  }

  Future<void> _start() async {
    final code = _poscodeController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _error = '请输入 6 位热水设备码');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref.read(hotWaterServiceProvider).start(code);
      if (!mounted) return;
      setState(() {
        _activeValve = result;
        _startedAt = DateTime.now();
        _elapsed = Duration.zero;
        _poscodeController.text = result.poscode.isEmpty
            ? code
            : result.poscode;
      });
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        final startedAt = _startedAt;
        if (mounted && startedAt != null) {
          setState(() => _elapsed = DateTime.now().difference(startedAt));
        }
      });
      try {
        final history = await ref
            .read(hotWaterServiceProvider)
            .loadPoscodeHistory();
        if (mounted) setState(() => _historyPoscodes = history);
      } catch (_) {
        // 用水控制已成功；本机历史加载失败不应影响控制状态。
      }
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    final valve = _activeValve;
    if (valve == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('结束本次用水？'),
        content: const Text('关阀后将提交本次用水结算。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('继续用水'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('关阀结算'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(hotWaterServiceProvider).stop(valve.poscode);
      _timer?.cancel();
      if (!mounted) return;
      setState(() {
        _activeValve = null;
        _startedAt = null;
        _elapsed = Duration.zero;
      });
      await _loadRecords();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _formatDuration(Duration duration) {
    final hours = duration.inHours.toString().padLeft(2, '0');
    final minutes = (duration.inMinutes % 60).toString().padLeft(2, '0');
    final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
    return '$hours:$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final active = _activeValve;
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('宿舍热水'),
        actions: [
          IconButton(
            tooltip: '刷新记录',
            onPressed: _loading ? null : _loadRecords,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: TopFadeScrollView(
        topInset: topInset,
        child: RefreshIndicator(
          onRefresh: _loadRecords,
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, topInset + 8, 16, 16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.water_drop_outlined),
                          const SizedBox(width: 8),
                          Text(active == null ? '连接热水设备' : '正在用水'),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (active == null) ...[
                        TextField(
                          controller: _poscodeController,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          enabled: !_busy,
                          decoration: InputDecoration(
                            labelText: '设备码',
                            hintText: '输入设备上的 6 位编号',
                            border: OutlineInputBorder(),
                            counterText: '',
                            suffixIcon: IconButton(
                              tooltip: '扫描设备码',
                              onPressed: _busy ? null : _scanDeviceCode,
                              icon: const Icon(Icons.qr_code_scanner),
                            ),
                          ),
                        ),
                        if (_historyPoscodes.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: _historyPoscodes.map((code) {
                              return ChoiceChip(
                                label: Text(code),
                                selected: _poscodeController.text == code,
                                onSelected: _busy
                                    ? null
                                    : (_) => setState(() {
                                        _poscodeController.text = code;
                                        _error = null;
                                      }),
                              );
                            }).toList(),
                          ),
                        ],
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _busy ? null : _start,
                          icon: _busy
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.play_arrow),
                          label: const Text('开始用水'),
                        ),
                      ] else ...[
                        Text(
                          active.posname.isEmpty
                              ? '设备 ${active.poscode}'
                              : active.posname,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _formatDuration(_elapsed),
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _busy ? null : _stop,
                          icon: const Icon(Icons.stop),
                          label: const Text('关阀并结算'),
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text('近期消费', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              if (_loading && _records.isEmpty)
                const Center(child: CircularProgressIndicator())
              else if (_records.isEmpty && _error == null)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(18),
                    child: Text('暂无热水消费记录'),
                  ),
                )
              else
                ..._records.map(
                  (record) => Card(
                    child: ListTile(
                      leading: const Icon(Icons.receipt_long_outlined),
                      title: Text(
                        record.beginTime.isEmpty ? '用水记录' : record.beginTime,
                      ),
                      subtitle: Text(
                        '设备 ${record.poscode} · ${record.duration}',
                      ),
                      trailing: Text('¥${record.amount}'),
                    ),
                  ),
                ),
              if (_error != null && _records.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(_error!),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
