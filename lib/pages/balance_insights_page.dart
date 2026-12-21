import 'dart:math' as math;

import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import '../widgets/top_fade_scroll_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/campus_api_provider.dart';
import '../services/balance_insights_service.dart';
import '../widgets/app_ui_kit.dart';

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
  int? _rangeDays = 30;
  List<TransactionRecord> _cardTransactions = const [];
  bool _transactionsLoading = false;
  String? _transactionsError;
  int _transactionRequest = 0;

  @override
  void initState() {
    super.initState();
    _load();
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
            _cardTransactions = const [];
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
      await _loadCardTransactions(account);
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          loadError = '余额记录加载失败，请重试';
        });
      }
    }
  }

  Future<void> _loadCardTransactions(String account) async {
    if (!mounted) return;
    final request = ++_transactionRequest;
    setState(() {
      _transactionsLoading = true;
      _transactionsError = null;
    });
    final end = DateUtils.dateOnly(DateTime.now());
    final days = _rangeDays ?? 90;
    final begin = end.subtract(Duration(days: days - 1));
    String date(DateTime value) =>
        '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
    try {
      final records = await ref
          .read(campusApiProvider)
          .transactions
          .queryTransactions(
            beginDate: date(begin),
            endDate: date(end),
            tradeType: TransactionType.all.value,
          );
      if (!mounted) return;
      if (request != _transactionRequest) return;
      if (await service.account() != account) {
        setState(() {
          _cardTransactions = const [];
          _transactionsLoading = false;
          _transactionsError = '账号已切换，请重新加载';
        });
        return;
      }
      setState(() {
        _cardTransactions = records;
        _transactionsLoading = false;
      });
    } catch (_) {
      if (!mounted || request != _transactionRequest) return;
      setState(() {
        _cardTransactions = const [];
        _transactionsLoading = false;
        _transactionsError = '校园卡流水暂时无法加载';
      });
    }
  }

  List<BalancePoint> _pointsInRange(List<BalancePoint> points) {
    if (points.isEmpty || _rangeDays == null) return points;
    final now = DateTime.now();
    final cutoff = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: _rangeDays! - 1));
    return points.where((point) => !point.time.isBefore(cutoff)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('校园卡与电费记录'),
        actions: [
          IconButton(
            tooltip: '重新读取本地记录',
            onPressed: loading ? null : _load,
            icon: loading
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: loading && series.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : loadError != null && series.isEmpty
          ? _LoadError(message: loadError!, onRetry: _load)
          : user == null
          ? const _EmptyState(
              icon: Icons.account_circle_outlined,
              title: '请先登录校园账号',
              message: '登录后会在每次成功查询余额时记录快照。',
            )
          : TopFadeScrollView(
              topInset: topInset,
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, topInset + 8, 16, 32),
                children: [
                  _IntroCard(hasError: loadError != null),
                  const SizedBox(height: 18),
                  _RangePicker(
                    value: _rangeDays,
                    onChanged: (days) {
                      setState(() => _rangeDays = days);
                      final currentUser = user;
                      if (currentUser != null) {
                        _loadCardTransactions(currentUser);
                      }
                    },
                  ),
                  const SizedBox(height: 14),
                  _CardSpendingSummary(
                    records: _cardTransactions,
                    loading: _transactionsLoading,
                    error: _transactionsError,
                    rangeLabel: _rangeDays == null
                        ? '近90天流水（接口上限）'
                        : '近 $_rangeDays 天流水',
                    parseAmount: service.parseAmount,
                    onRetry: () {
                      final currentUser = user;
                      if (currentUser != null) {
                        _loadCardTransactions(currentUser);
                      }
                    },
                  ),
                  const SizedBox(height: 14),
                  for (final entry in series.entries) ...[
                    _BalanceHistoryCard(
                      key: ValueKey('${entry.key}_$_rangeDays'),
                      title: entry.key,
                      points: _pointsInRange(entry.value),
                      rangeLabel: _rangeDays == null
                          ? '全部记录'
                          : '近 $_rangeDays 天',
                      isCampusCard: entry.key == '校园卡',
                    ),
                    const SizedBox(height: 14),
                  ],
                  const Padding(
                    padding: EdgeInsets.fromLTRB(4, 2, 4, 8),
                    child: Text(
                      '余额变化仅根据本机保存的查询快照计算。余额减少可能来自消费或用电，余额增加可能来自充值、退款等；记录不完整时，统计也会不完整。',
                      style: TextStyle(fontSize: 12, height: 1.45),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _IntroCard extends StatelessWidget {
  const _IntroCard({required this.hasError});

  final bool hasError;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AppCard(
      variant: AppCardVariant.elevated,
      padding: const EdgeInsets.all(18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(Icons.insights_rounded, color: colors.primary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '余额变化，一眼看清',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  hasError ? '上次读取失败，点击顶部按钮重试。' : '查看期初余额、余额减少与增加，以及每次记录的变化。',
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CardSpendingSummary extends StatelessWidget {
  const _CardSpendingSummary({
    required this.records,
    required this.loading,
    required this.error,
    required this.rangeLabel,
    required this.parseAmount,
    required this.onRetry,
  });

  final List<TransactionRecord> records;
  final bool loading;
  final String? error;
  final String rangeLabel;
  final double? Function(String) parseAmount;
  final VoidCallback onRetry;

  double _total(Iterable<TransactionRecord> items) => items.fold(
    0,
    (sum, record) => sum + (parseAmount(record.amount)?.abs() ?? 0),
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final consumes = records
        .where((record) => record.tradeType == '1')
        .toList();
    final recharges = records.where((record) => record.tradeType == '2');
    final subsidies = records.where((record) => record.tradeType == '3');
    final spendTotal = _total(consumes);
    final parsedSpendCount = consumes
        .where((record) => parseAmount(record.amount) != null)
        .length;
    final merchantTotals = <String, double>{};
    for (final record in consumes) {
      final amount = parseAmount(record.amount)?.abs();
      if (amount == null) continue;
      final merchant = record.merchantName.trim().isEmpty
          ? '未标注商户'
          : record.merchantName.trim();
      merchantTotals.update(
        merchant,
        (value) => value + amount,
        ifAbsent: () => amount,
      );
    }
    final topMerchants = merchantTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return AppCard(
      variant: AppCardVariant.elevated,
      padding: const EdgeInsets.fromLTRB(18, 17, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: colors.tertiary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(Icons.receipt_long_rounded, color: colors.tertiary),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '校园卡消费',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      rangeLabel,
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (loading)
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else if (error != null)
                IconButton(
                  tooltip: '重新加载流水',
                  onPressed: onRetry,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.refresh_rounded),
                )
              else
                Text(
                  '${records.length} 笔',
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 15),
          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Center(child: Text('正在读取校园卡流水…')),
            )
          else if (error != null)
            _InlineNotice(
              message: error!,
              actionLabel: '重试',
              onPressed: onRetry,
            )
          else if (records.isEmpty)
            const _InlineNotice(message: '这个时段没有查到校园卡流水。')
          else ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
              decoration: BoxDecoration(
                color: colors.primaryContainer.withValues(alpha: 0.42),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '消费流水合计',
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _money(spendTotal),
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(
                                color: colors.onSurface,
                                fontWeight: FontWeight.w800,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${consumes.length} 笔消费',
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _FlowMetric(
                    label: '充值',
                    count: recharges.length,
                    amount: _total(recharges),
                    color: colors.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _FlowMetric(
                    label: '补助',
                    count: subsidies.length,
                    amount: _total(subsidies),
                    color: colors.tertiary,
                  ),
                ),
              ],
            ),
            if (topMerchants.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                '消费去向',
                style: TextStyle(
                  color: colors.onSurfaceVariant,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 7),
              for (final merchant in topMerchants.take(3))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              merchant.key,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            _money(merchant.value),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: spendTotal == 0
                              ? 0
                              : merchant.value / spendTotal,
                          minHeight: 4,
                          backgroundColor: colors.surfaceContainerHighest,
                          color: colors.tertiary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            if (parsedSpendCount < consumes.length) ...[
              const SizedBox(height: 8),
              Text(
                '${consumes.length - parsedSpendCount} 笔消费金额格式无法识别，未计入合计。',
                style: TextStyle(
                  color: colors.onSurfaceVariant,
                  fontSize: 11,
                  height: 1.4,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _FlowMetric extends StatelessWidget {
  const _FlowMetric({
    required this.label,
    required this.count,
    required this.amount,
    required this.color,
  });

  final String label;
  final int count;
  final double amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                '$label · $count 笔',
                style: TextStyle(color: colors.onSurfaceVariant, fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            _money(amount),
            style: TextStyle(
              color: colors.onSurface,
              fontWeight: FontWeight.w700,
              fontSize: 14,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineNotice extends StatelessWidget {
  const _InlineNotice({
    required this.message,
    this.actionLabel,
    this.onPressed,
  });

  final String message;
  final String? actionLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            message,
            style: TextStyle(
              color: colors.onSurfaceVariant,
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ),
        if (actionLabel != null)
          TextButton(onPressed: onPressed, child: Text(actionLabel!)),
      ],
    );
  }
}

class _RangePicker extends StatelessWidget {
  const _RangePicker({required this.value, required this.onChanged});

  final int? value;
  final ValueChanged<int?> onChanged;

  static const _options = <(int?, String)>[
    (7, '7天'),
    (30, '30天'),
    (90, '90天'),
    (null, '全部'),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          for (final option in _options)
            Expanded(
              child: _RangeOption(
                label: option.$2,
                selected: value == option.$1,
                onTap: () => onChanged(option.$1),
              ),
            ),
        ],
      ),
    );
  }
}

class _RangeOption extends StatelessWidget {
  const _RangeOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: selected ? colors.surface : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        boxShadow: selected
            ? [
                BoxShadow(
                  color: colors.shadow.withValues(alpha: 0.08),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: selected ? colors.primary : colors.onSurfaceVariant,
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BalanceHistoryCard extends StatelessWidget {
  const _BalanceHistoryCard({
    super.key,
    required this.title,
    required this.points,
    required this.rangeLabel,
    required this.isCampusCard,
  });

  final String title;
  final List<BalancePoint> points;
  final String rangeLabel;
  final bool isCampusCard;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final icon = isCampusCard ? Icons.credit_card_rounded : Icons.bolt_rounded;

    return AppCard(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, size: 20, color: colors.primary),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      rangeLabel,
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (points.isNotEmpty)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '截至 ${_shortDate(points.last.time)}',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 10,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      _money(points.last.amount),
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (points.isEmpty)
            const _NoHistory()
          else ...[
            _BalanceMetrics(points: points),
            const SizedBox(height: 16),
            _BalanceChart(points: points),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 15,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${points.length} 条余额快照 · 点击图表查看日期和金额',
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _BalanceMetrics extends StatelessWidget {
  const _BalanceMetrics({required this.points});

  final List<BalancePoint> points;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    var decreases = 0.0;
    var increases = 0.0;
    for (var i = 1; i < points.length; i++) {
      final change = points[i].amount - points[i - 1].amount;
      if (change < 0) decreases += change.abs();
      if (change > 0) increases += change;
    }
    final net = points.last.amount - points.first.amount;
    final netColor = net < 0
        ? colors.error
        : net > 0
        ? colors.tertiary
        : colors.onSurfaceVariant;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: netColor.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(
                net < 0
                    ? Icons.trending_down_rounded
                    : net > 0
                    ? Icons.trending_up_rounded
                    : Icons.trending_flat_rounded,
                size: 18,
                color: netColor,
              ),
              const SizedBox(width: 7),
              Text(
                '期内净变化',
                style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
              ),
              const Spacer(),
              Text(
                points.length < 2
                    ? '需要更多记录'
                    : '${net > 0
                          ? '+'
                          : net < 0
                          ? '−'
                          : ''}${_money(net.abs())}',
                style: TextStyle(
                  color: netColor,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _MetricTile(
                label: '期初余额',
                value: _money(points.first.amount),
                icon: Icons.flag_outlined,
                color: colors.primary,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _MetricTile(
                label: '累计减少',
                value: points.length < 2 ? '—' : _money(decreases),
                icon: Icons.south_rounded,
                color: colors.error,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _MetricTile(
                label: '累计增加',
                value: points.length < 2 ? '—' : _money(increases),
                icon: Icons.north_rounded,
                color: colors.tertiary,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 9, 6, 9),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 10,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                color: colors.onSurface,
                fontSize: 14,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BalanceChart extends StatefulWidget {
  const _BalanceChart({required this.points});

  final List<BalancePoint> points;

  @override
  State<_BalanceChart> createState() => _BalanceChartState();
}

class _BalanceChartState extends State<_BalanceChart> {
  late int _selectedIndex;

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.points.length - 1;
  }

  @override
  void didUpdateWidget(covariant _BalanceChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    _selectedIndex = widget.points.length - 1;
  }

  void _stepSelection(int delta) {
    if (widget.points.length < 2) return;
    setState(() {
      _selectedIndex = (_selectedIndex + delta).clamp(
        0,
        widget.points.length - 1,
      );
    });
  }

  void _selectAt(double dx, double width) {
    if (widget.points.length < 2) return;
    const left = _BalanceChartPainter.leftInset;
    const right = _BalanceChartPainter.rightInset;
    final plotWidth = width - left - right;
    if (plotWidth <= 0) return;
    final x = (dx - left).clamp(0.0, plotWidth);
    var closestIndex = 0;
    var closestDistance = double.infinity;
    for (var i = 0; i < widget.points.length; i++) {
      final pointX = _BalanceChartPainter.xForIndex(
        widget.points,
        i,
        plotWidth,
      );
      final distance = (pointX - x).abs();
      if (distance < closestDistance) {
        closestDistance = distance;
        closestIndex = i;
      }
    }
    if (closestIndex != _selectedIndex) {
      setState(() => _selectedIndex = closestIndex);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedIndex = _selectedIndex
        .clamp(0, widget.points.length - 1)
        .toInt();
    final selected = widget.points[selectedIndex];
    final previous = selectedIndex == 0
        ? null
        : widget.points[selectedIndex - 1];
    final change = previous == null ? null : selected.amount - previous.amount;
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(
            color: colors.primary.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(Icons.touch_app_outlined, size: 16, color: colors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _dateLabel(selected.time),
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _money(selected.amount),
                    style: TextStyle(
                      color: colors.primary,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (change != null)
                    Text(
                      '${change < 0
                          ? '较上次减少'
                          : change > 0
                          ? '较上次增加'
                          : '与上次相同'} ${_money(change.abs())}',
                      style: TextStyle(
                        color: change < 0
                            ? colors.error
                            : change > 0
                            ? colors.tertiary
                            : colors.onSurfaceVariant,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 7),
        SizedBox(
          height: 196,
          width: double.infinity,
          child: LayoutBuilder(
            builder: (context, constraints) {
              return Semantics(
                container: true,
                label: '余额趋势图',
                value:
                    '${_dateLabel(selected.time)}，余额 ${_money(selected.amount)}${change == null ? '' : '，${change < 0
                              ? '较上次减少'
                              : change > 0
                              ? '较上次增加'
                              : '与上次相同'} ${_money(change.abs())}'}',
                hint: '左右滑动查看记录，也可用增加和减少操作切换记录',
                onIncrease: () => _stepSelection(1),
                onDecrease: () => _stepSelection(-1),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (details) =>
                      _selectAt(details.localPosition.dx, constraints.maxWidth),
                  onHorizontalDragUpdate: (details) =>
                      _selectAt(details.localPosition.dx, constraints.maxWidth),
                  child: CustomPaint(
                    painter: _BalanceChartPainter(
                      points: widget.points,
                      selectedIndex: selectedIndex,
                      color: colors.primary,
                      labelColor: colors.onSurfaceVariant,
                      gridColor: colors.outlineVariant.withValues(alpha: 0.58),
                      surfaceColor: colors.surface,
                    ),
                    size: Size.infinite,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _BalanceChartPainter extends CustomPainter {
  const _BalanceChartPainter({
    required this.points,
    required this.selectedIndex,
    required this.color,
    required this.labelColor,
    required this.gridColor,
    required this.surfaceColor,
  });

  static const leftInset = 57.0;
  static const rightInset = 12.0;
  static const topInset = 10.0;
  static const bottomInset = 29.0;

  final List<BalancePoint> points;
  final int selectedIndex;
  final Color color;
  final Color labelColor;
  final Color gridColor;
  final Color surfaceColor;

  static double xForIndex(
    List<BalancePoint> points,
    int index,
    double plotWidth,
  ) {
    if (points.length <= 1) return plotWidth / 2;
    final first = points.first.time.millisecondsSinceEpoch;
    final span = points.last.time.millisecondsSinceEpoch - first;
    if (span <= 0) return index / (points.length - 1) * plotWidth;
    return (points[index].time.millisecondsSinceEpoch - first) /
        span *
        plotWidth;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || size.width <= leftInset + rightInset) return;
    final plotLeft = leftInset;
    final plotRight = size.width - rightInset;
    final plotTop = topInset;
    final plotBottom = size.height - bottomInset;
    final plotWidth = plotRight - plotLeft;
    final plotHeight = plotBottom - plotTop;
    if (plotHeight <= 0) return;

    final values = points.map((point) => point.amount).toList();
    final dataMin = values.reduce(math.min);
    final dataMax = values.reduce(math.max);
    final rawRange = dataMax - dataMin;
    final padding = rawRange == 0
        ? math.max(1.0, dataMax.abs() * 0.08)
        : rawRange * 0.12;
    final step = _niceStep((rawRange + padding * 2) / 4);
    final minY = ((dataMin - padding) / step).floorToDouble() * step;
    final maxY = ((dataMax + padding) / step).ceilToDouble() * step;
    final range = maxY - minY;
    if (range <= 0) return;

    double yFor(double value) =>
        plotBottom - (value - minY) / range * plotHeight;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.8;
    final textStyle = TextStyle(
      color: labelColor,
      fontSize: 10,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    for (var tick = minY; tick <= maxY + step * 0.01; tick += step) {
      final y = yFor(tick);
      canvas.drawLine(Offset(plotLeft, y), Offset(plotRight, y), gridPaint);
      _drawText(
        canvas,
        _axisMoney(tick, step),
        Offset(0, y - 7),
        textStyle,
        width: leftInset - 8,
        align: TextAlign.right,
      );
    }

    final positions = <Offset>[];
    for (var i = 0; i < points.length; i++) {
      positions.add(
        Offset(
          plotLeft + xForIndex(points, i, plotWidth),
          yFor(points[i].amount),
        ),
      );
    }

    final linePath = Path()..moveTo(positions.first.dx, positions.first.dy);
    for (var i = 1; i < positions.length; i++) {
      linePath.lineTo(positions[i].dx, positions[i].dy);
    }
    final areaPath = Path.from(linePath)
      ..lineTo(positions.last.dx, plotBottom)
      ..lineTo(positions.first.dx, plotBottom)
      ..close();
    canvas.drawPath(
      areaPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0.20),
            color.withValues(alpha: 0.01),
          ],
        ).createShader(Rect.fromLTRB(plotLeft, plotTop, plotRight, plotBottom)),
    );
    canvas.drawPath(
      linePath,
      Paint()
        ..color = color
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );

    for (var i = 0; i < positions.length; i++) {
      if (i == 0 || i == positions.length - 1 || i == selectedIndex) {
        canvas.drawCircle(
          positions[i],
          i == selectedIndex ? 5 : 3,
          Paint()..color = surfaceColor,
        );
        canvas.drawCircle(
          positions[i],
          i == selectedIndex ? 5 : 3,
          Paint()
            ..color = color
            ..strokeWidth = i == selectedIndex ? 2.5 : 1.8
            ..style = PaintingStyle.stroke,
        );
      }
    }

    if (positions.length > 1) {
      final selected =
          positions[selectedIndex.clamp(0, positions.length - 1).toInt()];
      final dashPaint = Paint()
        ..color = color.withValues(alpha: 0.26)
        ..strokeWidth = 1;
      const dashLength = 4.0;
      const gapLength = 4.0;
      var y = selected.dy + 7;
      while (y < plotBottom) {
        canvas.drawLine(
          Offset(selected.dx, y),
          Offset(selected.dx, math.min(y + dashLength, plotBottom)),
          dashPaint,
        );
        y += dashLength + gapLength;
      }
    }

    final labelIndices = <int>{0, points.length ~/ 2, points.length - 1};
    for (final index in labelIndices) {
      final x = positions[index].dx;
      final align = index == 0
          ? TextAlign.left
          : index == points.length - 1
          ? TextAlign.right
          : TextAlign.center;
      final textWidth = index == 0 || index == points.length - 1
          ? math.min(52.0, plotWidth / 2)
          : math.min(64.0, plotWidth / 2);
      final left = index == 0
          ? x
          : index == points.length - 1
          ? x - textWidth
          : x - textWidth / 2;
      _drawText(
        canvas,
        '${points[index].time.month}/${points[index].time.day}',
        Offset(left, plotBottom + 8),
        textStyle,
        width: textWidth,
        align: align,
      );
    }
  }

  double _niceStep(double raw) {
    if (raw <= 0 || !raw.isFinite) return 1;
    final exponent = math
        .pow(10, (math.log(raw) / math.ln10).floor())
        .toDouble();
    final fraction = raw / exponent;
    final niceFraction = fraction <= 1
        ? 1.0
        : fraction <= 2
        ? 2.0
        : fraction <= 2.5
        ? 2.5
        : fraction <= 5
        ? 5.0
        : 10.0;
    return niceFraction * exponent;
  }

  String _axisMoney(double value, double step) => step < 1
      ? '¥${value.toStringAsFixed(2)}'
      : '¥${value.toStringAsFixed(0)}';

  void _drawText(
    Canvas canvas,
    String text,
    Offset offset,
    TextStyle style, {
    required double width,
    required TextAlign align,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textAlign: align,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: width);
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _BalanceChartPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.color != color ||
      oldDelegate.labelColor != labelColor ||
      oldDelegate.gridColor != gridColor ||
      oldDelegate.surfaceColor != surfaceColor;
}

class _NoHistory extends StatelessWidget {
  const _NoHistory();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 18),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Icon(Icons.hourglass_empty_rounded, size: 30, color: colors.primary),
          const SizedBox(height: 9),
          Text(
            '暂无余额记录',
            style: TextStyle(
              color: colors.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '每次成功查询余额后会保存一条快照。',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 42, color: colors.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.onSurfaceVariant, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 42, color: colors.error),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }
}

String _money(double value) => '¥${value.toStringAsFixed(2)}';

String _dateLabel(DateTime value) =>
    '${value.year}年${value.month}月${value.day}日';

String _shortDate(DateTime value) =>
    '${value.year}/${value.month.toString().padLeft(2, '0')}/${value.day.toString().padLeft(2, '0')}';
