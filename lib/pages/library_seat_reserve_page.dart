import 'dart:async';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/campus_api_provider.dart';
import 'library_reservation_status_page.dart';
import 'library_seat_picker_page.dart';
import '../widgets/top_fade_scroll_view.dart';
import '../widgets/app_ui_kit.dart';
import '../widgets/campus_loading_mark.dart';

class LibrarySeatReservePage extends ConsumerStatefulWidget {
  const LibrarySeatReservePage({super.key});

  @override
  ConsumerState<LibrarySeatReservePage> createState() =>
      _LibrarySeatReservePageState();
}

class _LibrarySeatReservePageState
    extends ConsumerState<LibrarySeatReservePage> {
  List<String> _buildings = [];
  List<String> _floors = [];
  List<String> _rooms = [];
  String? _building;
  String? _floor;
  String? _room;
  String? _day;
  String? _startTime;
  String? _endTime;
  LibraryMatchedSeatModel? _match;
  bool _loading = true;
  bool _loadingFloors = false;
  bool _loadingRooms = false;
  bool _matching = false;
  bool _openingSeatMap = false;
  bool _submitting = false;
  String? _error;
  int _configRequest = 0;
  int _floorRequest = 0;
  int _roomRequest = 0;
  int _matchCooldown = 0;
  Timer? _matchCooldownTimer;

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  @override
  void dispose() {
    _matchCooldownTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadConfig() async {
    final requestId = ++_configRequest;
    setState(() {
      _loading = true;
      _error = null;
      _match = null;
    });
    try {
      final library = ref.read(campusApiProvider).library;
      final live = await library.fetchLiveStartEndTime();
      final firstLevels = await library.fetchLevels(type: 0);
      if (!mounted || requestId != _configRequest) return;
      if (firstLevels.isEmpty) throw StateError('暂时没有可预约的图书馆区域');
      final serverDay = DateTime.tryParse(live['ymd']?.toString() ?? '');
      final day = _effectiveReserveDay(serverDay);
      final now = _beijingNow();
      final starts = _timeSlots
          .where((time) => _slotDateTime(day, time).isAfter(now))
          .where((time) => time != '22:00')
          .toList();
      final start = starts.firstOrNull;
      if (start == null) throw StateError('今天已没有可预约时段');
      final startIndex = _timeSlots.indexOf(start);
      final suggestedEndIndex = (startIndex + 4).clamp(
        0,
        _timeSlots.length - 1,
      );
      final end = _timeSlots[suggestedEndIndex];
      final floors = await library.fetchLevels(
        type: 1,
        firstLevelName: firstLevels.first,
      );
      if (!mounted || requestId != _configRequest) return;
      setState(() {
        _buildings = firstLevels;
        _building = firstLevels.first;
        _floors = floors;
        _floor = null;
        _rooms = [];
        _room = null;
        _day = day;
        _startTime = start;
        _endTime = end;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || requestId != _configRequest) return;
      setState(() {
        _loading = false;
        _error = '预约条件加载失败，请确认校园账号登录状态后重试';
      });
    }
  }

  Future<void> _selectBuilding(String? value) async {
    if (value == null || value == _building || _submitting) return;
    final requestId = ++_floorRequest;
    ++_roomRequest;
    setState(() {
      _building = value;
      _floor = null;
      _room = null;
      _rooms = [];
      _floors = [];
      _match = null;
      _loadingFloors = true;
      _error = null;
    });
    try {
      final floors = await ref
          .read(campusApiProvider)
          .library
          .fetchLevels(type: 1, firstLevelName: value);
      if (!mounted || requestId != _floorRequest) return;
      setState(() {
        _floors = floors;
        _loadingFloors = false;
      });
    } catch (_) {
      if (mounted && requestId == _floorRequest) {
        setState(() {
          _loadingFloors = false;
          _error = '楼层加载失败，请重试';
        });
      }
    }
  }

  Future<void> _selectFloor(String? value) async {
    if (_floor == value || _submitting) return;
    final requestId = ++_roomRequest;
    setState(() {
      _floor = value;
      _room = null;
      _rooms = [];
      _match = null;
      _error = null;
      _loadingRooms = value != null;
    });
    if (value == null) return;
    try {
      final rooms = await ref
          .read(campusApiProvider)
          .library
          .fetchLevels(
            type: 2,
            firstLevelName: _building ?? '',
            secondLevelName: value,
          );
      if (!mounted || requestId != _roomRequest) return;
      setState(() {
        _rooms = rooms;
        _loadingRooms = false;
      });
    } catch (_) {
      if (mounted && requestId == _roomRequest) {
        setState(() {
          _loadingRooms = false;
          _error = '阅览室加载失败，请重试';
        });
      }
    }
  }

  Future<void> _matchSeat() async {
    final day = _day;
    final start = _startTime;
    final end = _endTime;
    if (day == null ||
        start == null ||
        end == null ||
        !_validRange(day, start, end)) {
      setState(() => _error = '请选择有效的预约时间范围');
      return;
    }
    if (_matching || _submitting) return;
    setState(() {
      _matching = true;
      _match = null;
      _error = null;
    });
    try {
      final match = await ref
          .read(campusApiProvider)
          .library
          .matchSeat(
            startTime: start,
            endTime: end,
            firstLevelName: _building ?? '',
            secondLevelName: _floor ?? '',
            thirdLevelName: _room ?? '',
          );
      if (!mounted) return;
      if (match.roomId <= 0 || match.seatNum.trim().isEmpty) {
        throw StateError('图书馆没有返回有效座位，请重新匹配');
      }
      setState(() => _match = match);
      _startMatchCooldown();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error, '暂时没有符合条件的空闲座位'));
    } finally {
      if (mounted) setState(() => _matching = false);
    }
  }

  Future<void> _openSeatMap() async {
    final day = _day;
    final start = _startTime;
    final end = _endTime;
    final building = _building;
    final floor = _floor;
    final roomName = _room;
    if (day == null ||
        start == null ||
        end == null ||
        building == null ||
        floor == null ||
        roomName == null ||
        _openingSeatMap ||
        _submitting) {
      return;
    }
    setState(() {
      _openingSeatMap = true;
      _error = null;
    });
    try {
      final rooms = await ref
          .read(campusApiProvider)
          .library
          .fetchRoomList(day: day);
      final room = rooms
          .where(
            (item) =>
                item.firstLevelName == building &&
                item.secondLevelName == floor &&
                item.thirdLevelName == roomName,
          )
          .firstOrNull;
      if (room == null || room.id <= 0) {
        throw StateError('没有找到该阅览室的座位图，请刷新预约条件后重试');
      }
      if (!mounted) return;
      final reserved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => LibrarySeatPickerPage(
            room: room,
            day: day,
            startTime: start,
            endTime: end,
          ),
        ),
      );
      if (reserved == true && mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = _message(error, '座位图暂不可用，请重试'));
    } finally {
      if (mounted) setState(() => _openingSeatMap = false);
    }
  }

  void _startMatchCooldown() {
    _matchCooldownTimer?.cancel();
    setState(() => _matchCooldown = 3);
    _matchCooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
      } else if (_matchCooldown <= 1) {
        timer.cancel();
        setState(() => _matchCooldown = 0);
      } else {
        setState(() => _matchCooldown--);
      }
    });
  }

  Future<void> _submitReservation() async {
    final match = _match;
    final day = _day;
    final start = _startTime;
    final end = _endTime;
    if (match == null ||
        day == null ||
        start == null ||
        end == null ||
        _submitting) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认预约座位'),
        content: Text(
          '${match.fullRoomName}\n座位 ${match.seatNum}\n$day  $start–$end',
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
      final result = await ref
          .read(campusApiProvider)
          .library
          .submitQuickReservation(
            roomId: match.roomId,
            seatNum: match.seatNum,
            day: day,
            startTime: start,
            endTime: end,
          );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.check_circle_outline_rounded),
          title: const Text('预约成功'),
          content: Text(
            '${result.fullRoomName}\n座位 ${result.seatNum}\n${result.startTime} – ${result.endTime}',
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
      if (mounted) setState(() => _error = _message(error, '预约失败，请刷新后确认预约状态'));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('图书馆座位预约'),
        actions: [
          IconButton(
            tooltip: '刷新条件',
            onPressed: _loading || _submitting ? null : _loadConfig,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? Padding(
              padding: EdgeInsets.only(top: topInset),
              child: const Center(child: CampusLoadingMark(size: 38)),
            )
          : TopFadeScrollView(
              topInset: topInset,
              child: RefreshIndicator(
                onRefresh: _loadConfig,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(16, topInset + 14, 16, 30),
                  children: [
                    AppCard(
                      variant: AppCardVariant.filled,
                      child: const Text(
                        '按时间和位置偏好匹配一个空闲座位。系统会先展示匹配结果，确认后才提交预约。',
                      ),
                    ),
                    const SizedBox(height: 14),
                    _sectionTitle(context, '预约时间'),
                    const SizedBox(height: 8),
                    AppCard(
                      child: Column(
                        children: [
                          _readOnlyField('预约日期', _day ?? '—'),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _timeDropdown(
                                  label: '开始时间',
                                  value: _startTime,
                                  values: _availableStartTimes,
                                  onChanged: (value) => _setStart(value),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _timeDropdown(
                                  label: '结束时间',
                                  value: _endTime,
                                  values: _availableEndTimes,
                                  onChanged: (value) => setState(() {
                                    _endTime = value;
                                    _match = null;
                                  }),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    _sectionTitle(context, '位置偏好（可选）'),
                    const SizedBox(height: 8),
                    AppCard(
                      child: Column(
                        children: [
                          _choiceDropdown(
                            label: '图书馆区域',
                            value: _building,
                            values: _buildings,
                            onChanged: _selectBuilding,
                          ),
                          const SizedBox(height: 12),
                          _choiceDropdown(
                            label: '楼层',
                            value: _floor,
                            values: _floors,
                            loading: _loadingFloors,
                            allowAny: true,
                            onChanged: _selectFloor,
                          ),
                          const SizedBox(height: 12),
                          _choiceDropdown(
                            label: '阅览室',
                            value: _room,
                            values: _rooms,
                            loading: _loadingRooms,
                            allowAny: true,
                            enabled: _floor != null,
                            onChanged: (value) => setState(() {
                              _room = value;
                              _match = null;
                            }),
                          ),
                        ],
                      ),
                    ),
                    if (_room != null) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _openingSeatMap || _submitting
                              ? null
                              : _openSeatMap,
                          icon: _openingSeatMap
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.grid_view_rounded),
                          label: Text(
                            _openingSeatMap ? '正在加载座位图' : '查看座位图，自己选座',
                          ),
                        ),
                      ),
                    ],
                    if (_error case final error?) ...[
                      const SizedBox(height: 12),
                      Text(error, style: TextStyle(color: colors.error)),
                    ],
                    if (_match case final match?) ...[
                      const SizedBox(height: 18),
                      AppCard(
                        variant: AppCardVariant.elevated,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.event_seat_rounded,
                                  color: colors.primary,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '匹配到空闲座位',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Text(
                              match.fullRoomName,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '座位 ${match.seatNum} · ${match.formattedTimeRange}',
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '时长 ${match.duration} 小时 · ${match.formattedDate}',
                            ),
                            const SizedBox(height: 16),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                onPressed: _submitting
                                    ? null
                                    : _submitReservation,
                                icon: _submitting
                                    ? const SizedBox.square(
                                        dimension: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.check_rounded),
                                label: Text(_submitting ? '正在提交' : '确认预约'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        onPressed:
                            _matching ||
                                _submitting ||
                                _matchCooldown > 0 ||
                                _loadingFloors ||
                                _loadingRooms
                            ? null
                            : _matchSeat,
                        icon: _matching
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.auto_awesome_rounded),
                        label: Text(
                          _matching
                              ? '正在匹配座位'
                              : _matchCooldown > 0
                              ? '重新匹配（$_matchCooldown）'
                              : '匹配空闲座位',
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    TextButton.icon(
                      onPressed: _submitting || _openingSeatMap
                          ? null
                          : () => Navigator.of(context).push<void>(
                              MaterialPageRoute(
                                builder: (_) =>
                                    const LibraryReservationStatusPage(),
                              ),
                            ),
                      icon: const Icon(Icons.event_available_rounded, size: 18),
                      label: const Text('查看我的预约、签到或退座'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  List<String> get _availableStartTimes {
    final day = _day;
    if (day == null) return const [];
    return _timeSlots
        .where((time) => time != '22:00')
        .where((time) => _slotDateTime(day, time).isAfter(_beijingNow()))
        .toList();
  }

  List<String> get _availableEndTimes {
    final start = _startTime;
    final day = _day;
    if (start == null || day == null) return const [];
    final startIndex = _timeSlots.indexOf(start);
    if (startIndex < 0) return const [];
    return _timeSlots
        .skip(startIndex + 1)
        .where((time) => _slotDateTime(day, time).isAfter(_beijingNow()))
        .toList();
  }

  void _setStart(String? value) {
    if (value == null) return;
    final day = _day;
    final endTimes = _timeSlots.skip(_timeSlots.indexOf(value) + 1).toList();
    setState(() {
      _startTime = value;
      if (_endTime == null || !endTimes.contains(_endTime)) {
        final endIndex = (_timeSlots.indexOf(value) + 4).clamp(
          0,
          _timeSlots.length - 1,
        );
        _endTime = _timeSlots[endIndex];
      }
      _match = null;
      if (day != null && !_validRange(day, value, _endTime ?? '')) {
        _endTime = _availableEndTimes.firstOrNull;
      }
    });
  }

  Widget _sectionTitle(BuildContext context, String title) => Text(
    title,
    style: Theme.of(
      context,
    ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
  );

  Widget _readOnlyField(String label, String value) => InputDecorator(
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
    ),
    child: Text(value),
  );

  Widget _choiceDropdown({
    required String label,
    required String? value,
    required List<String> values,
    required ValueChanged<String?> onChanged,
    bool loading = false,
    bool enabled = true,
    bool allowAny = false,
  }) => DropdownButtonFormField<String>(
    initialValue: value != null && values.contains(value) ? value : null,
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
      suffixIcon: loading
          ? const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : null,
    ),
    items: [
      if (allowAny) const DropdownMenuItem(value: '', child: Text('不限')),
      ...values.map((item) => DropdownMenuItem(value: item, child: Text(item))),
    ],
    onChanged: !enabled || loading
        ? null
        : (selected) => onChanged(selected == '' ? null : selected),
  );

  Widget _timeDropdown({
    required String label,
    required String? value,
    required List<String> values,
    required ValueChanged<String?> onChanged,
  }) => DropdownButtonFormField<String>(
    initialValue: value != null && values.contains(value) ? value : null,
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
    ),
    items: values
        .map((time) => DropdownMenuItem(value: time, child: Text(time)))
        .toList(),
    onChanged: _submitting ? null : onChanged,
  );

  String _effectiveReserveDay(DateTime? serverDate) {
    final now = _beijingNow();
    final base = serverDate == null
        ? DateTime.utc(now.year, now.month, now.day)
        : DateTime.utc(serverDate.year, serverDate.month, serverDate.day);
    final today = DateTime.utc(now.year, now.month, now.day);
    final resolvedBase = base.isBefore(today) ? today : base;
    final day = _formatDate(resolvedBase);
    final hasRemainingStart = _timeSlots
        .where((time) => time != '22:00')
        .any((time) => _slotDateTime(day, time).isAfter(now));
    return now.hour >= 22 || !hasRemainingStart
        ? _formatDate(resolvedBase.add(const Duration(days: 1)))
        : day;
  }

  bool _validRange(String day, String start, String end) {
    if (!_timeSlots.contains(start) || !_timeSlots.contains(end)) return false;
    final startAt = _slotDateTime(day, start);
    final endAt = _slotDateTime(day, end);
    return startAt.isAfter(_beijingNow()) && endAt.isAfter(startAt);
  }

  String _message(Object error, String fallback) {
    if (error is CampusException && error.message.trim().isNotEmpty) {
      return error.message;
    }
    final raw = error.toString().replaceFirst('Exception:', '').trim();
    return raw.isEmpty ? fallback : raw;
  }
}

final _timeSlots = <String>[
  for (var hour = 7; hour < 22; hour++) ...[
    '${hour.toString().padLeft(2, '0')}:00',
    '${hour.toString().padLeft(2, '0')}:30',
  ],
  '22:00',
];

DateTime _beijingNow() => DateTime.now().toUtc().add(const Duration(hours: 8));

DateTime _slotDateTime(String day, String time) {
  final date = DateTime.tryParse(day) ?? DateTime.now().toUtc();
  final parts = time.split(':');
  final hour = int.tryParse(parts.first) ?? 0;
  final minute = int.tryParse(parts.last) ?? 0;
  return DateTime.utc(date.year, date.month, date.day, hour, minute);
}

String _formatDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
