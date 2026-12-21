import 'package:chilleast_core/chilleast_core.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/campus_api_provider.dart';
import '../widgets/top_fade_scroll_view.dart';
import '../widgets/app_ui_kit.dart';
import '../widgets/campus_loading_mark.dart';

class _DueInfo {
  const _DueInfo(this.daysRemaining);

  final int daysRemaining;
}

_DueInfo? _parseDueInfo(String raw, [DateTime? now]) {
  final text = raw.trim();
  final match = RegExp(
    r'(20\d{2})\s*(?:[-/.年])\s*(\d{1,2})\s*(?:[-/.月])\s*(\d{1,2})',
  ).firstMatch(text);
  if (match == null) return null;
  final year = int.tryParse(match.group(1)!);
  final month = int.tryParse(match.group(2)!);
  final day = int.tryParse(match.group(3)!);
  if (year == null || month == null || day == null) return null;
  final date = DateTime(year, month, day);
  if (date.year != year || date.month != month || date.day != day) return null;
  final today = now ?? DateTime.now();
  final todayDate = DateTime(today.year, today.month, today.day);
  return _DueInfo(date.difference(todayDate).inDays);
}

class LibraryBorrowingPage extends ConsumerStatefulWidget {
  const LibraryBorrowingPage({super.key});

  @override
  ConsumerState<LibraryBorrowingPage> createState() =>
      _LibraryBorrowingPageState();
}

class _LibraryBorrowingPageState extends ConsumerState<LibraryBorrowingPage> {
  CancelToken? _cancelToken;
  LibraryBorrowStatus? _status;
  String? _error;
  bool _loading = true;
  int _requestId = 0;
  final Set<String> _renewing = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _requestId++;
    _cancelToken?.cancel('页面已关闭');
    super.dispose();
  }

  Future<void> _load() async {
    _cancelToken?.cancel('开始新的刷新');
    final requestId = ++_requestId;
    final token = CancelToken();
    _cancelToken = token;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final status = await ref
          .read(campusApiProvider)
          .libraryBooks
          .getBorrowingRecords(cancelToken: token);
      if (!mounted || requestId != _requestId || token.isCancelled) return;
      setState(() {
        _status = status;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || requestId != _requestId || token.isCancelled) return;
      setState(() {
        _error = '借阅记录加载失败，请确认校园账号登录状态后重试';
        _loading = false;
      });
    }
  }

  Future<void> _renew(LibraryBorrowRecord record) async {
    final status = _status;
    final id = record.barcode.isNotEmpty ? record.barcode : record.title;
    if (status == null || !record.canRenew || _renewing.contains(id)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认续借'),
        content: Text('要续借《${record.title}》吗？请以图书馆返回的结果为准。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('续借'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _renewing.add(id));
    try {
      final result = await ref
          .read(campusApiProvider)
          .libraryBooks
          .renewBook(
            sn: status.sn,
            token: status.token,
            renewParam: record.renewParam,
          );
      if (!mounted) return;
      if (result.success) {
        final records = status.records.map((item) {
          if (item != record) return item;
          return item.copyWith(
            dueDate: result.dueDate,
            renewDate: result.renewDate,
            renewCount: result.renewTimes,
            renewMsg: result.message,
          );
        }).toList();
        setState(() {
          _status = LibraryBorrowStatus(
            totalCount: status.totalCount,
            statusTitle: status.statusTitle,
            sn: status.sn,
            token: status.token,
            records: records,
          );
        });
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(result.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('续借请求失败，请稍后刷新借阅记录确认状态')));
    } finally {
      if (mounted) setState(() => _renewing.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final records = status?.records.toList() ?? <LibraryBorrowRecord>[];
    records.sort((a, b) {
      final dueA = _parseDueInfo(a.dueDate);
      final dueB = _parseDueInfo(b.dueDate);
      if (dueA == null) return dueB == null ? 0 : 1;
      if (dueB == null) return -1;
      return dueA.daysRemaining.compareTo(dueB.daysRemaining);
    });
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('我的借阅'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: TopFadeScrollView(
        topInset: topInset,
        child: RefreshIndicator(
          onRefresh: _load,
          child: _loading && status == null
              ? const Center(child: CampusLoadingMark(size: 38))
              : _error != null && status == null
              ? _statusMessage(
                  Icons.error_outline_rounded,
                  _error!,
                  TextButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('重试'),
                  ),
                )
              : status == null || records.isEmpty
              ? _statusMessage(
                  Icons.menu_book_outlined,
                  status?.statusTitle.isNotEmpty == true
                      ? status!.statusTitle
                      : '当前没有借阅中的图书',
                )
              : ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(16, topInset + 12, 16, 28),
                  children: [
                    Text(
                      status.statusTitle.isNotEmpty
                          ? status.statusTitle
                          : '当前借阅 ${status.totalCount} 本',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 12),
                    for (final record in records) ...[
                      _BorrowRecordCard(
                        record: record,
                        isRenewing: _renewing.contains(
                          record.barcode.isNotEmpty
                              ? record.barcode
                              : record.title,
                        ),
                        onRenew: () => _renew(record),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
        ),
      ),
    );
  }

  Widget _statusMessage(IconData icon, String message, [Widget? action]) =>
      ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.55,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: 44,
                      color: Theme.of(context).colorScheme.outline,
                    ),
                    const SizedBox(height: 12),
                    Text(message, textAlign: TextAlign.center),
                    if (action != null) ...[const SizedBox(height: 8), action],
                  ],
                ),
              ),
            ),
          ),
        ],
      );
}

class _DueDateBadge extends StatelessWidget {
  const _DueDateBadge({required this.info});

  final _DueInfo info;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (label, color) = switch (info.daysRemaining) {
      < 0 => ('逾期 ${-info.daysRemaining} 天', colors.error),
      0 => ('今天到期', colors.error),
      1 => ('明天到期', colors.error),
      <= 3 => ('还剩 ${info.daysRemaining} 天', colors.tertiary),
      _ => ('还剩 ${info.daysRemaining} 天', colors.primary),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _BorrowRecordCard extends StatelessWidget {
  const _BorrowRecordCard({
    required this.record,
    required this.isRenewing,
    required this.onRenew,
  });
  final LibraryBorrowRecord record;
  final bool isRenewing;
  final VoidCallback onRenew;

  @override
  Widget build(BuildContext context) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                record.title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (_parseDueInfo(record.dueDate) case final dueInfo?) ...[
              const SizedBox(width: 8),
              _DueDateBadge(info: dueInfo),
            ],
          ],
        ),
        if (record.author.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(record.author),
        ],
        const SizedBox(height: 12),
        for (final (label, value) in <(String, String)>[
          ('借阅日期', record.borrowDate),
          ('应还日期', record.dueDate),
          ('馆藏位置', record.location),
          ('续借次数', record.renewCount),
        ])
          if (value.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text('$label：$value'),
            ),
        if (record.renewMsg.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            record.renewMsg,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (record.canRenew) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonalIcon(
              onPressed: isRenewing ? null : onRenew,
              icon: isRenewing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.update_rounded),
              label: Text(isRenewing ? '正在续借' : '续借'),
            ),
          ),
        ],
      ],
    ),
  );
}
