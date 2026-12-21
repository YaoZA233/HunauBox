import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/campus_api_provider.dart';
import '../widgets/top_fade_scroll_view.dart';
import '../widgets/app_ui_kit.dart';
import '../widgets/campus_loading_mark.dart';

class LibraryReservationStatusPage extends ConsumerStatefulWidget {
  const LibraryReservationStatusPage({super.key});

  @override
  ConsumerState<LibraryReservationStatusPage> createState() =>
      _LibraryReservationStatusPageState();
}

class _LibraryReservationStatusPageState
    extends ConsumerState<LibraryReservationStatusPage> {
  LibraryIndexData? _data;
  String? _error;
  bool _loading = true;
  int? _processingId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ref.read(campusApiProvider).library.fetchIndexData();
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _message(error, '预约信息加载失败，请重试');
        _loading = false;
      });
    }
  }

  Future<void> _performAction(
    LibraryReserveModel reserve, {
    required String action,
    required Future<bool> Function() run,
    String? confirmTitle,
    String? confirmMessage,
  }) async {
    if (_processingId != null) return;
    if (confirmTitle != null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(confirmTitle),
          content: Text(confirmMessage ?? '确定继续吗？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('再想想'),
            ),
            FilledButton.tonal(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('确认'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() {
      _processingId = reserve.id;
      _error = null;
    });
    try {
      final success = await run();
      if (!mounted) return;
      if (!success) throw StateError('$action未成功，请刷新后确认预约状态');
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$action成功')));
      await _load();
    } catch (error) {
      if (mounted) {
        setState(() => _error = _message(error, '$action失败，请稍后重试'));
      }
    } finally {
      if (mounted) setState(() => _processingId = null);
    }
  }

  Future<void> _cancel(LibraryReserveModel reserve) => _performAction(
    reserve,
    action: '取消预约',
    run: () =>
        ref.read(campusApiProvider).library.cancelReservation(reserve.id),
    confirmTitle: '确认取消预约？',
    confirmMessage:
        '${reserve.fullRoomName}\n座位 ${reserve.seatNum}\n'
        '${_date(reserve.startTime)} ${_time(reserve.startTime)}–${_time(reserve.endTime)}',
  );

  Future<void> _signIn(LibraryReserveModel reserve) => _performAction(
    reserve,
    action: '签到',
    run: () => ref.read(campusApiProvider).library.signInSeat(reserve),
  );

  Future<void> _signBack(LibraryReserveModel reserve) => _performAction(
    reserve,
    action: '退座',
    run: () => ref.read(campusApiProvider).library.signBackSeat(reserve),
    confirmTitle: '确认退座？',
    confirmMessage: '退座后该座位会释放给其他同学使用。',
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final current = _data?.curReserves ?? const <LibraryReserveModel>[];
    final currentIds = current.map((item) => item.id).toSet();
    final upcoming = (_data?.nearReserves ?? const <LibraryReserveModel>[])
        .where((item) => !currentIds.contains(item.id))
        .toList();
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('我的座位预约'),
        actions: [
          IconButton(
            tooltip: '刷新预约',
            onPressed: _loading || _processingId != null ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading && _data == null
          ? Padding(
              padding: EdgeInsets.only(top: topInset),
              child: const Center(child: CampusLoadingMark(size: 38)),
            )
          : TopFadeScrollView(
              topInset: topInset,
              child: RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(16, topInset + 14, 16, 28),
                  children: [
                    if (_loading) const LinearProgressIndicator(),
                    if (_error != null) ...[
                      AppCard(
                        variant: AppCardVariant.filled,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _error!,
                                style: TextStyle(color: colors.error),
                              ),
                            ),
                            TextButton(
                              onPressed: _loading ? null : _load,
                              child: const Text('重试'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    _sectionTitle('当前预约'),
                    const SizedBox(height: 8),
                    if (current.isEmpty)
                      const AppCard(
                        variant: AppCardVariant.filled,
                        child: Text('当前没有进行中的座位预约'),
                      )
                    else
                      ...current.map(
                        (item) => _reservationCard(item, upcoming: false),
                      ),
                    const SizedBox(height: 20),
                    _sectionTitle('即将开始'),
                    const SizedBox(height: 8),
                    if (upcoming.isEmpty)
                      const AppCard(
                        variant: AppCardVariant.filled,
                        child: Text('暂无即将开始的预约'),
                      )
                    else
                      ...upcoming.map(
                        (item) => _reservationCard(item, upcoming: true),
                      ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _sectionTitle(String title) => Text(
    title,
    style: Theme.of(
      context,
    ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
  );

  Widget _reservationCard(
    LibraryReserveModel reserve, {
    required bool upcoming,
  }) {
    final colors = Theme.of(context).colorScheme;
    final status = reserve.reserveStatus;
    final processing = _processingId == reserve.id;
    final canSignBack = status.canSignBack;
    final canManage =
        status != ReserveStatus.completed &&
        status != ReserveStatus.cancelled &&
        status != ReserveStatus.unknown;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        variant: AppCardVariant.elevated,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.event_seat_rounded, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    reserve.fullRoomName,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Chip(
                  label: Text(status.label),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('座位 ${reserve.seatNum}'),
            const SizedBox(height: 4),
            Text(
              '${_date(reserve.startTime)}  ${_time(reserve.startTime)}–${_time(reserve.endTime)}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (canManage) ...[
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (!canSignBack)
                    TextButton(
                      onPressed: processing || _processingId != null
                          ? null
                          : () => _cancel(reserve),
                      child: const Text('取消预约'),
                    ),
                  if (upcoming || !canSignBack)
                    FilledButton.tonalIcon(
                      onPressed: processing || _processingId != null
                          ? null
                          : () => _signIn(reserve),
                      icon: const Icon(Icons.login_rounded, size: 18),
                      label: const Text('签到'),
                    )
                  else
                    FilledButton.tonalIcon(
                      onPressed: processing || _processingId != null
                          ? null
                          : () => _signBack(reserve),
                      icon: const Icon(Icons.logout_rounded, size: 18),
                      label: const Text('退座'),
                    ),
                  if (processing)
                    const Padding(
                      padding: EdgeInsets.all(8),
                      child: SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _date(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  String _time(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}';

  String _message(Object error, String fallback) {
    if (error is CampusException && error.message.trim().isNotEmpty) {
      return error.message;
    }
    final raw = error.toString().replaceFirst('Exception:', '').trim();
    return raw.isEmpty ? fallback : raw;
  }
}
