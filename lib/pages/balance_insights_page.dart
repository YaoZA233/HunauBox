import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/campus_api_provider.dart';
import '../services/balance_insights_service.dart';

class BalanceInsightsPage extends ConsumerStatefulWidget {
  const BalanceInsightsPage({super.key});
  @override
  ConsumerState<BalanceInsightsPage> createState() =>
      _BalanceInsightsPageState();
}

class _BalanceInsightsPageState extends ConsumerState<BalanceInsightsPage> {
  final service = BalanceInsightsService.instance;
  String? user;
  bool loading = true;
  String? loadError;
  Map<String, List<BalancePoint>> series = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        loading = true;
        loadError = null;
      });
    }
    try {
      final account = await service.account();
      if (account == null) {
        if (mounted) {
          setState(() {
            user = null;
            series = {};
            loading = false;
          });
        }
        return;
      }
      final values = <String, List<BalancePoint>>{
        '校园卡': await service.history(account, 'card'),
      };
      final electricity = ref.read(campusApiProvider).electricity;
      for (var slot = 0; slot < 2; slot++) {
        final room = await electricity.getSavedRoom(slot: slot);
        if (room == null) continue;
        final key = service.roomKey(
          room.areaName,
          room.buildingName,
          room.roomId,
          room.mertype,
        );
        values['宿舍${slot + 1} · ${room.roomName}'] = await service.history(
          account,
          'electricity_$key',
        );
      }
      if (!mounted) return;
      if (await service.account() != account) {
        setState(() {
          user = null;
          series = {};
          loading = false;
          loadError = '账号已切换，请重试';
        });
        return;
      }
      setState(() {
        user = account;
        series = values;
        loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          loadError = '余额记录加载失败，请重试';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('校园卡与电费记录')),
    body: loading
        ? const Center(child: CircularProgressIndicator())
        : loadError != null
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 40,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 12),
                Text(loadError!, textAlign: TextAlign.center),
                TextButton.icon(
                  onPressed: _load,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('重试'),
                ),
              ],
            ),
          )
        : user == null
        ? const Center(child: Text('请先登录校园账号'))
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const SizedBox(height: 24),
              Text('余额趋势', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text('数据来自本机成功刷新的余额快照，每天保留最新一次；余额变化不等同于消费。'),
              for (final entry in series.entries) ...[
                const SizedBox(height: 20),
                Text(entry.key, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                if (entry.value.isEmpty)
                  const Text('暂无记录，刷新余额后开始积累')
                else ...[
                  Text(
                    '最近余额 ¥${entry.value.last.amount.toStringAsFixed(2)} · ${entry.value.length} 天记录\n范围 ¥${entry.value.map((p) => p.amount).reduce(math.min).toStringAsFixed(2)} – ¥${entry.value.map((p) => p.amount).reduce(math.max).toStringAsFixed(2)}',
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 150,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _ChartPainter(
                        entry.value,
                        Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${entry.value.first.time.month}/${entry.value.first.time.day}',
                      ),
                      Text(
                        '${entry.value.last.time.month}/${entry.value.last.time.day}',
                      ),
                    ],
                  ),
                ],
              ],
            ],
          ),
  );
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(this.points, this.color);
  final List<BalancePoint> points;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final values = points.map((p) => p.amount).toList();
    final min = values.reduce(math.min), max = values.reduce(math.max);
    final range = max - min;
    final first = points.first.time.millisecondsSinceEpoch;
    final span = points.last.time.millisecondsSinceEpoch - first;
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final x = span == 0
          ? size.width / 2
          : (points[i].time.millisecondsSinceEpoch - first) / span * size.width;
      final y = range == 0
          ? size.height / 2
          : size.height -
                8 -
                (points[i].amount - min) / range * (size.height - 16);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
      canvas.drawCircle(Offset(x, y), 3, Paint()..color = color);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _ChartPainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.color != color;
}
