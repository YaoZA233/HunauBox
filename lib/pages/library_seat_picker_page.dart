import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/campus_api_provider.dart';
import '../widgets/app_ui_kit.dart';
import '../widgets/campus_loading_mark.dart';

class LibrarySeatPickerPage extends ConsumerStatefulWidget {
  const LibrarySeatPickerPage({
    super.key,
    required this.room,
    required this.day,
    required this.startTime,
    required this.endTime,
  });

  final LibraryRoomModel room;
  final String day;
  final String startTime;
  final String endTime;

  @override
  ConsumerState<LibrarySeatPickerPage> createState() =>
      _LibrarySeatPickerPageState();
}

class _LibrarySeatPickerPageState extends ConsumerState<LibrarySeatPickerPage> {
  LibrarySeatGridData? _grid;
  Set<String> _usedSeats = {};
  String? _selectedSeat;
  String? _error;
  bool _loading = true;
  bool _refreshing = false;
  bool _submitting = false;
  int _loadRequest = 0;
  final TransformationController _transformController =
      TransformationController();

  @override
  void initState() {
    super.initState();
    _loadSeatMap();
  }

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  Future<void> _loadSeatMap() async {
    final request = ++_loadRequest;
    setState(() {
      _loading = _grid == null;
      _refreshing = _grid != null;
      _error = null;
    });
    try {
      final library = ref.read(campusApiProvider).library;
      final grid = await library.fetchSeatGrid(roomId: widget.room.id);
      final used = await library.fetchUsedSeats(
        roomId: widget.room.id,
        startTime: widget.startTime,
        endTime: widget.endTime,
        day: widget.day,
      );
      if (!mounted || request != _loadRequest) return;
      setState(() {
        _grid = grid;
        _usedSeats = used;
        if (_selectedSeat != null && _isOccupied(_selectedSeat!, grid, used)) {
          _selectedSeat = null;
        }
        _loading = false;
        _refreshing = false;
      });
    } catch (error) {
      if (!mounted || request != _loadRequest) return;
      setState(() {
        _loading = false;
        _refreshing = false;
        _error = _message(error, '座位图加载失败，请重试');
      });
    }
  }

  bool _isOccupied(
    String seatNum,
    LibrarySeatGridData grid,
    Set<String> used,
  ) =>
      used.contains(seatNum) ||
      (grid.seatMapByNum[seatNum]?.reserveStatus ?? 0) != 0;

  Future<void> _reserveSelectedSeat() async {
    final seatNum = _selectedSeat;
    if (seatNum == null || _submitting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认预约座位'),
        content: Text(
          '${widget.room.firstLevelName} · ${widget.room.secondLevelName} · ${widget.room.thirdLevelName}\n'
          '座位 $seatNum\n${widget.day}  ${widget.startTime}–${widget.endTime}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('再看看'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认预约'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final library = ref.read(campusApiProvider).library;
      final used = await library.fetchUsedSeats(
        roomId: widget.room.id,
        startTime: widget.startTime,
        endTime: widget.endTime,
        day: widget.day,
      );
      final grid = _grid;
      if (grid == null || _isOccupied(seatNum, grid, used)) {
        if (mounted) {
          setState(() {
            _usedSeats = used;
            _selectedSeat = null;
            _error = '这个座位刚刚被预约了，请重新选择';
          });
        }
        return;
      }
      final result = await library.submitReservation(
        roomId: widget.room.id,
        seatNum: seatNum,
        day: widget.day,
        startTime: widget.startTime,
        endTime: widget.endTime,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.check_circle_outline_rounded),
          title: const Text('预约成功'),
          content: Text(
            '${widget.room.displayName}\n座位 ${result.seatNum}\n'
            '${result.startTime} – ${result.endTime}',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('完成'),
            ),
          ],
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = _message(error, '预约失败，请刷新后重试'));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final grid = _grid;
    return Scaffold(
      appBar: AppBar(
        title: const Text('选择具体座位'),
        actions: [
          IconButton(
            tooltip: '刷新座位状态',
            onPressed: _refreshing || _submitting ? null : _loadSeatMap,
            icon: _refreshing
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: AppCard(
              variant: AppCardVariant.filled,
              child: Row(
                children: [
                  const Icon(Icons.event_seat_rounded),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.room.displayName,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${widget.day}  ${widget.startTime}–${widget.endTime}',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _legend(colors.primary, '空闲'),
                _legend(colors.tertiary, '已选'),
                _legend(colors.surfaceContainerHighest, '占用'),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(_error!, style: TextStyle(color: colors.error)),
                  ),
                  TextButton(onPressed: _loadSeatMap, child: const Text('重试')),
                ],
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CampusLoadingMark(size: 38))
                : grid == null
                ? Center(child: Text(_error ?? '座位图暂不可用'))
                : grid.seats.isEmpty || grid.cols <= 0 || grid.rows <= 0
                ? const Center(child: Text('该阅览室暂时没有可展示的座位图'))
                : InteractiveViewer(
                    transformationController: _transformController,
                    minScale: 0.35,
                    maxScale: 3.5,
                    boundaryMargin: const EdgeInsets.all(120),
                    constrained: false,
                    child: _buildGrid(grid),
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _selectedSeat == null || _submitting
                      ? null
                      : _reserveSelectedSeat,
                  icon: _submitting
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check_rounded),
                  label: Text(
                    _submitting
                        ? '正在确认座位并提交'
                        : _selectedSeat == null
                        ? '请先选择一个空闲座位'
                        : '预约座位 ${_selectedSeat!}',
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _legend(Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 5),
      Text(label, style: Theme.of(context).textTheme.labelMedium),
    ],
  );

  Widget _buildGrid(LibrarySeatGridData grid) {
    const cellSize = 40.0;
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: SizedBox(
        width: grid.cols * cellSize,
        height: grid.rows * cellSize,
        child: Stack(
          children: [
            for (final item in grid.obstacles)
              Positioned(
                left: (item.x - 1) * cellSize,
                top: (item.y - 1) * cellSize,
                width: cellSize - 3,
                height: cellSize - 3,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Center(
                    child: Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
                ),
              ),
            for (final seat in grid.seats) _buildSeat(seat, grid, cellSize),
          ],
        ),
      ),
    );
  }

  Widget _buildSeat(
    LibrarySeatItem seat,
    LibrarySeatGridData grid,
    double cellSize,
  ) {
    final occupied = _isOccupied(seat.seatNum, grid, _usedSeats);
    final selected = seat.seatNum == _selectedSeat;
    final colors = Theme.of(context).colorScheme;
    final color = occupied
        ? colors.surfaceContainerHighest
        : selected
        ? colors.tertiary
        : colors.primaryContainer;
    final foreground = occupied
        ? colors.onSurfaceVariant
        : selected
        ? colors.onTertiary
        : colors.onPrimaryContainer;
    return Positioned(
      left: (seat.x - 1) * cellSize,
      top: (seat.y - 1) * cellSize,
      width: cellSize - 3,
      height: cellSize - 3,
      child: Semantics(
        button: !occupied,
        enabled: !occupied,
        selected: selected,
        label:
            '座位 ${seat.seatNum}，${occupied
                ? '已占用'
                : selected
                ? '已选择'
                : '空闲'}',
        child: Tooltip(
          message: '座位 ${seat.seatNum}${occupied ? ' · 已占用' : ''}',
          child: Material(
            color: color,
            borderRadius: BorderRadius.circular(5),
            child: InkWell(
              borderRadius: BorderRadius.circular(5),
              onTap: occupied || _submitting
                  ? null
                  : () => setState(() {
                      _selectedSeat = selected ? null : seat.seatNum;
                      _error = null;
                    }),
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: selected ? colors.tertiary : colors.outlineVariant,
                    width: selected ? 2 : 0.8,
                  ),
                ),
                padding: const EdgeInsets.all(2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    seat.seatNum,
                    style: TextStyle(
                      color: foreground,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _message(Object error, String fallback) {
    if (error is CampusException && error.message.trim().isNotEmpty) {
      return error.message;
    }
    final raw = error.toString().replaceFirst('Exception:', '').trim();
    return raw.isEmpty ? fallback : raw;
  }
}
