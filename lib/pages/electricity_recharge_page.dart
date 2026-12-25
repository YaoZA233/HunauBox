import 'dart:async';
import 'dart:io';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../providers/background_provider.dart';
import '../providers/campus_api_provider.dart';
import '../services/app_logger.dart';
import '../services/balance_insights_service.dart';
import '../services/electricity_balance_cache_coordinator.dart';
import '../widgets/campus_card_payment_sheet.dart';
import '../widgets/payment_result_sheet.dart';
import '../widgets/campus_loading_mark.dart';

enum _ElectricityPaymentMethod { campusCard, wechat, alipay }

class ElectricityRechargePage extends ConsumerStatefulWidget {
  const ElectricityRechargePage({super.key, this.roomSlot = 0, this.service})
    : assert(roomSlot >= 0 && roomSlot <= 1);

  final int roomSlot;
  final ElectricityGateway? service;

  @override
  ConsumerState<ElectricityRechargePage> createState() =>
      _ElectricityRechargePageState();
}

class _ElectricityRechargePageState
    extends ConsumerState<ElectricityRechargePage> {
  final _logger = AppLogger.instance;
  final TextEditingController _amountController = TextEditingController();

  bool _isLoading = true;
  String? _error;
  bool _editingRoom = false;
  String? _balanceError;
  DateTime? _balanceUpdatedAt;

  List<ElectricityArea> _areas = [];
  List<ElectricityBuilding> _buildings = [];
  List<ElectricityRoom> _rooms = [];

  ElectricityArea? _selectedArea;
  ElectricityBuilding? _selectedBuilding;
  ElectricityRoom? _selectedRoom;
  ElectricityBalanceInfo? _balance;
  bool _isBalanceLoading = false;
  bool _isLoadingBuildings = false;
  bool _isLoadingRooms = false;
  String? _buildingError;
  String? _roomError;
  int _buildingRequestId = 0;
  int _roomRequestId = 0;
  int _balanceRequestId = 0;
  Future<void> _selectionSave = Future<void>.value();
  bool _isSavingSelection = false;
  bool _isReturning = false;

  double? _selectedAmount;
  final List<double> _presetAmounts = [10, 20, 50, 100];
  bool _isPaying = false;
  _ElectricityPaymentMethod _paymentMethod =
      _ElectricityPaymentMethod.campusCard;

  ElectricityGateway get _service =>
      widget.service ?? ref.read(campusApiProvider).electricity;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _initData({bool editRoom = false}) async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final service = _service;
      final savedRoom = await service.getSavedRoom(slot: widget.roomSlot);
      if (!mounted || _isReturning) return;
      if (savedRoom != null && !editRoom) {
        final cachedBalance = await service.getSavedBalance(
          slot: widget.roomSlot,
        );
        if (!mounted || _isReturning) return;
        setState(() {
          _selectedArea = ElectricityArea(
            id: savedRoom.areaName,
            name: savedRoom.areaName,
          );
          _selectedBuilding = ElectricityBuilding(
            id: savedRoom.buildingName,
            name: savedRoom.buildingName,
          );
          _selectedRoom = ElectricityRoom(
            id: savedRoom.roomId,
            name: savedRoom.roomName,
            mertype: savedRoom.mertype,
          );
          _balance = cachedBalance;
          _balanceUpdatedAt = null;
          _isLoading = false;
          _editingRoom = false;
        });
        await _loadBalance();
        return;
      }
      _editingRoom = true;
      _areas = await service.getAreas();

      if (_areas.isNotEmpty) {
        final savedArea = savedRoom == null
            ? null
            : _areas
                  .where((area) => area.name == savedRoom.areaName)
                  .firstOrNull;
        _selectedArea = savedArea ?? _areas.first;

        _buildings = await service.getBuildings(_selectedArea!.name);
        final savedBuilding = savedRoom != null && savedArea != null
            ? _buildings
                  .where((building) => building.name == savedRoom.buildingName)
                  .firstOrNull
            : null;
        _selectedBuilding =
            savedBuilding ?? (_buildings.isNotEmpty ? _buildings.first : null);

        if (_selectedBuilding != null) {
          _rooms = await service.getRooms(
            _selectedArea!.name,
            _selectedBuilding!.name,
          );
          final savedRoomMatch = savedRoom != null && savedBuilding != null
              ? _rooms
                    .where(
                      (room) =>
                          room.id == savedRoom.roomId ||
                          room.name == savedRoom.roomName,
                    )
                    .firstOrNull
              : null;
          _selectedRoom =
              savedRoomMatch ?? (_rooms.isNotEmpty ? _rooms.first : null);
        }

        await _saveCurrentSelection();
        if (mounted && !_isReturning) _loadBalance();
      }

      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    } catch (e) {
      _logger.e('Failed to init electricity data: $e');
      if (mounted) {
        setState(() {
          _error = '加载列表失败，请重试';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadBuildings(String areaName) async {
    final requestId = ++_buildingRequestId;
    _roomRequestId++;
    if (mounted) {
      setState(() {
        _isLoadingBuildings = true;
        _isLoadingRooms = false;
        _buildingError = null;
        _roomError = null;
        _buildings = [];
        _rooms = [];
        _selectedBuilding = null;
        _selectedRoom = null;
        _balance = null;
        _balanceError = null;
        _isBalanceLoading = false;
        _balanceRequestId++;
      });
    }

    try {
      final buildings = await _service.getBuildings(areaName);
      if (!mounted ||
          _isReturning ||
          requestId != _buildingRequestId ||
          _selectedArea?.name != areaName) {
        return;
      }
      final selectedBuilding = buildings.firstOrNull;
      setState(() {
        _buildings = buildings;
        _selectedBuilding = selectedBuilding;
        _isLoadingBuildings = false;
        _isLoadingRooms = selectedBuilding != null;
        _buildingError = buildings.isEmpty ? '未找到楼栋' : null;
      });
      if (selectedBuilding != null) {
        await _loadRooms(areaName, selectedBuilding.name);
      }
    } catch (e) {
      _logger.w('Failed to load buildings: $e');
      if (mounted &&
          !_isReturning &&
          requestId == _buildingRequestId &&
          _selectedArea?.name == areaName) {
        setState(() {
          _isLoadingBuildings = false;
          _isLoadingRooms = false;
          _buildingError = '楼栋加载失败，请重试';
        });
      }
    }
  }

  Future<void> _loadRooms(String areaName, String buildingName) async {
    final requestId = ++_roomRequestId;
    if (mounted) {
      setState(() {
        _isLoadingRooms = true;
        _roomError = null;
        _rooms = [];
        _selectedRoom = null;
        _balance = null;
        _balanceError = null;
        _isBalanceLoading = false;
        _balanceRequestId++;
      });
    }

    try {
      final rooms = await _service.getRooms(areaName, buildingName);
      if (!mounted ||
          _isReturning ||
          requestId != _roomRequestId ||
          _selectedArea?.name != areaName ||
          _selectedBuilding?.name != buildingName) {
        return;
      }
      final selectedRoom = rooms.firstOrNull;
      setState(() {
        _rooms = rooms;
        _selectedRoom = selectedRoom;
        _isLoadingRooms = false;
        _roomError = rooms.isEmpty ? '未找到房间' : null;
      });
      if (selectedRoom != null) {
        await _saveCurrentSelection();
        if (mounted &&
            requestId == _roomRequestId &&
            _selectedArea?.name == areaName &&
            _selectedBuilding?.name == buildingName &&
            _selectedRoom?.id == selectedRoom.id) {
          await _loadBalance();
        }
      }
    } catch (e) {
      _logger.w('Failed to load rooms: $e');
      if (mounted &&
          !_isReturning &&
          requestId == _roomRequestId &&
          _selectedArea?.name == areaName &&
          _selectedBuilding?.name == buildingName) {
        setState(() {
          _isLoadingRooms = false;
          _roomError = '房间加载失败，请重试';
        });
      }
    }
  }

  Future<void> _saveCurrentSelection() async {
    if (!mounted ||
        _isReturning ||
        _selectedArea == null ||
        _selectedBuilding == null ||
        _selectedRoom == null) {
      return;
    }
    final room = SavedElectricityRoom(
      areaName: _selectedArea!.name,
      buildingName: _selectedBuilding!.name,
      roomId: _selectedRoom!.id,
      roomName: _selectedRoom!.name,
      mertype: _selectedRoom!.mertype,
    );
    // A failed write must not poison the queue; the newest selection gets a retry.
    final save = _selectionSave
        .catchError((Object error) {
          _logger.w(
            'Retrying after an earlier room selection save failed: $error',
          );
        })
        .then(
          (_) =>
              ElectricityBalanceCacheCoordinator.run(widget.roomSlot, () async {
                final previousRoom = await _service.getSavedRoom(
                  slot: widget.roomSlot,
                );
                if (previousRoom != room) {
                  await _service.clearSavedBalance(slot: widget.roomSlot);
                }
                await _service.saveSavedRoom(room, slot: widget.roomSlot);
              }),
        );
    _selectionSave = save;
    if (mounted) setState(() => _isSavingSelection = true);
    try {
      await save;
    } catch (error) {
      _logger.w('Failed to save selected electricity room: $error');
      if (mounted && !_isReturning) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('房间设置暂未保存，之后可重新选择并重试')));
      }
    } finally {
      if (mounted && identical(_selectionSave, save)) {
        setState(() => _isSavingSelection = false);
      }
    }
  }

  Future<void> _handleBackNavigation(bool didPop, Object? result) async {
    if (didPop) {
      _isReturning = true;
      return;
    }
    if (_isReturning) return;
    _isReturning = true;
    // The overview must read the completed write when this route returns.
    while (mounted && _isSavingSelection) {
      try {
        await _selectionSave;
      } catch (error) {
        _logger.w('Room selection save failed while leaving the page: $error');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('房间设置保存失败，下次使用电费功能时请重新选择')),
          );
        }
        break;
      }
    }
    if (mounted) Navigator.of(context).pop(result);
  }

  Future<void> _loadBalance() async {
    final area = _selectedArea;
    final building = _selectedBuilding;
    final room = _selectedRoom;
    if (area == null || building == null || room == null) return;

    final requestId = ++_balanceRequestId;
    if (mounted) {
      setState(() {
        _isBalanceLoading = true;
        _balanceError = null;
      });
    }
    try {
      final insights = BalanceInsightsService.instance;
      final accountSnapshot = insights.account();
      final balance = await _service.getBalance(
        areaName: area.name,
        buildingName: building.name,
        roomId: room.id,
        mertype: room.mertype,
      );
      if (!mounted || requestId != _balanceRequestId) return;
      final cacheSaved = await ElectricityBalanceCacheCoordinator.run(
        widget.roomSlot,
        () async {
          final savedRoom = await _service.getSavedRoom(slot: widget.roomSlot);
          if (!mounted ||
              requestId != _balanceRequestId ||
              savedRoom !=
                  SavedElectricityRoom(
                    areaName: area.name,
                    buildingName: building.name,
                    roomId: room.id,
                    roomName: room.name,
                    mertype: room.mertype,
                  )) {
            return false;
          }
          await _service.saveSavedBalance(balance, slot: widget.roomSlot);
          return true;
        },
      );
      if (!cacheSaved) return;
      if (!mounted || requestId != _balanceRequestId) return;
      final key = insights.roomKey(
        area.name,
        building.name,
        room.id,
        room.mertype,
      );
      unawaited(
        insights
            .recordElectricity(
              key,
              balance.balance,
              accountSnapshot: accountSnapshot,
            )
            .catchError((Object _) {}),
      );
      setState(() {
        _balance = balance;
        _balanceUpdatedAt = DateTime.now();
      });
    } catch (e) {
      _logger.w('Failed to load electricity balance: $e');
      if (mounted && requestId == _balanceRequestId) {
        setState(
          () => _balanceError = _balance == null ? '余额查询失败，请重试' : '更新失败，显示上次余额',
        );
      }
    } finally {
      if (mounted && requestId == _balanceRequestId) {
        setState(() => _isBalanceLoading = false);
      }
    }
  }

  void _handlePresetAmountSelect(double amount) {
    setState(() {
      _selectedAmount = amount;
      _amountController.text = amount.toStringAsFixed(0);
    });
  }

  Future<void> _handleRecharge() async {
    if (_isPaying ||
        _isLoadingBuildings ||
        _isLoadingRooms ||
        _selectedArea == null ||
        _selectedBuilding == null ||
        _selectedRoom == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请选择完整的房间信息')));
      return;
    }

    final amountText = _amountController.text.trim();
    final amount = int.tryParse(amountText);

    if (amount == null || amount < 1 || amount > 1000) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请输入 1–1000 元的整数金额')));
      return;
    }

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => PaymentResultSheet(
        type: PaymentResultType.confirm,
        merchantName: '缴电费 (校园卡支付)',
        amount: amountText,
        onConfirm: () => Navigator.pop(context, true),
      ),
    );

    if (!mounted || confirmed != true) return;

    setState(() => _isPaying = true);

    try {
      final service = _service;
      final success = await service.recharge(
        areaName: _selectedArea!.name,
        buildingName: _selectedBuilding!.name,
        roomId: _selectedRoom!.id,
        roomName: _selectedRoom!.name,
        mertype: _selectedRoom!.mertype,
        amount: amount.toDouble(),
      );

      if (mounted) {
        setState(() => _isPaying = false);
        if (success) {
          showModalBottomSheet(
            context: context,
            backgroundColor: Colors.transparent,
            isScrollControlled: true,
            builder: (context) => PaymentResultSheet(
              type: PaymentResultType.success,
              merchantName: '缴电费',
              amount: amountText,
            ),
          );
          try {
            await ref
                .read(campusApiProvider)
                .campusCard
                .fetchRechargeInfo(forceRefresh: true);
          } catch (e) {
            _logger.w('电费充值成功后刷新校园卡余额失败: $e');
          }
          await _loadBalance();
        } else {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('充值失败，请重试')));
        }
      }
    } catch (e) {
      _logger.e('Recharge failed: $e');
      if (mounted) {
        setState(() => _isPaying = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('充值失败: $e')));
      }
    }
  }

  Future<void> _handleThirdPartyRecharge(PaymentMethod method) async {
    if (_isPaying || _isLoadingBuildings || _isLoadingRooms) return;
    final area = _selectedArea;
    final building = _selectedBuilding;
    final room = _selectedRoom;
    if (area == null || building == null || room == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请选择完整的房间信息')));
      return;
    }

    final amountText = _amountController.text.trim();
    final amount = int.tryParse(amountText);
    if (amount == null || amount < 1 || amount > 1000) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请输入 1–1000 元的整数金额')));
      return;
    }

    late final CampusCardInfo cardInfo;
    setState(() => _isPaying = true);
    try {
      // 支付结果通过校园卡余额增长确认，因此必须以本次下单前的实时余额为基线。
      cardInfo = await ref
          .read(campusApiProvider)
          .campusCard
          .fetchRechargeInfo(forceRefresh: true);
    } catch (e) {
      _logger.e('Failed to fetch card info for electricity recharge: $e');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('获取校园卡信息失败: $e')));
      }
      return;
    } finally {
      if (mounted) setState(() => _isPaying = false);
    }
    if (!mounted) return;

    final roomDescription = '${area.name} ${building.name} ${room.name}';
    await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => CampusCardPaymentSheet(
        amount: amountText,
        merchantName: '缴电费·$roomDescription',
        info: cardInfo,
        paymentMethod: method,
        successTitle: '电费充值成功',
        onCardRechargeSuccess: () async {
          final success = await _service.recharge(
            areaName: area.name,
            buildingName: building.name,
            roomId: room.id,
            roomName: room.name,
            mertype: room.mertype,
            amount: amount.toDouble(),
          );
          if (!success) throw Exception('电费充值失败');
        },
      ),
    );

    if (!mounted) return;
    try {
      await ref
          .read(campusApiProvider)
          .campusCard
          .fetchRechargeInfo(forceRefresh: true);
    } catch (e) {
      _logger.w('Failed to refresh card info after payment: $e');
    }
    await _loadBalance();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: !_isSavingSelection,
      onPopInvokedWithResult: _handleBackNavigation,
      child: _buildPage(context),
    );
  }

  Widget _buildPage(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    late final AppBackgroundSettings background;
    try {
      background = ref.watch(appBackgroundProvider);
    } on StateError {
      // Keep this page usable in lightweight widget tests without ProviderScope.
      background = const AppBackgroundSettings();
    }
    final amount = int.tryParse(_amountController.text.trim());
    final canRecharge =
        _selectedArea != null &&
        _selectedBuilding != null &&
        _selectedRoom != null &&
        !_isLoadingBuildings &&
        !_isLoadingRooms &&
        amount != null &&
        amount >= 1 &&
        amount <= 1000 &&
        !_isPaying;
    final wallpaper = background.imagePath;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (wallpaper != null && File(wallpaper).existsSync())
          Image.file(File(wallpaper), fit: BoxFit.cover)
        else
          ColoredBox(color: colors.surface),
        ColoredBox(color: colors.surface.withValues(alpha: .48)),
        Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            title: const Text('电费充值'),
            backgroundColor: Colors.transparent,
            scrolledUnderElevation: 0,
            actions: [
              IconButton(
                tooltip: '刷新电费余额',
                onPressed: _isBalanceLoading || _selectedRoom == null
                    ? null
                    : _loadBalance,
                icon: const Icon(Icons.refresh_rounded),
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: _isLoading
              ? const Center(child: CampusLoadingMark(size: 36))
              : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.bolt_rounded, size: 40, color: colors.error),
                        const SizedBox(height: 12),
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _initData,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!_editingRoom) ...[
                        Text(
                          '当前电费余额',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _balance == null
                              ? (_isBalanceLoading ? '查询中…' : '—')
                              : '${_balance!.balance} 元',
                          style: Theme.of(context).textTheme.displaySmall
                              ?.copyWith(
                                fontWeight: FontWeight.w600,
                                letterSpacing: -1,
                              ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _balanceError ??
                                    (_balanceUpdatedAt == null
                                        ? '余额尚未更新'
                                        : '更新于 ${_balanceUpdatedAt!.month}/${_balanceUpdatedAt!.day} ${_balanceUpdatedAt!.hour.toString().padLeft(2, '0')}:${_balanceUpdatedAt!.minute.toString().padLeft(2, '0')}'),
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: colors.onSurfaceVariant),
                              ),
                            ),
                            if (_isBalanceLoading)
                              const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 18),
                      ],
                      Divider(
                        color: colors.outlineVariant.withValues(alpha: .75),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            Icon(
                              Icons.location_on_outlined,
                              color: colors.primary,
                              size: 20,
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '缴费房间',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelMedium
                                        ?.copyWith(
                                          color: colors.onSurfaceVariant,
                                        ),
                                  ),
                                  if (!_editingRoom)
                                    Text(
                                      _selectedRoom == null
                                          ? '尚未选择房间'
                                          : '${_selectedArea?.name} · ${_selectedBuilding?.name} · ${_selectedRoom?.name}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w500,
                                          ),
                                    ),
                                ],
                              ),
                            ),
                            if (!_editingRoom)
                              TextButton(
                                onPressed: () => _initData(editRoom: true),
                                child: const Text('更换房间'),
                              ),
                          ],
                        ),
                      ),
                      if (_editingRoom) ...[
                        const SizedBox(height: 8),
                        _buildRoomSelectionBox(
                          '校区',
                          _areas.map((e) => e.name).toList(),
                          _selectedArea?.name,
                          (val) {
                            if (val == null || _isPaying) return;
                            final area = _areas.firstWhere(
                              (e) => e.name == val,
                            );
                            setState(() {
                              _selectedArea = area;
                              _selectedBuilding = null;
                              _selectedRoom = null;
                              _buildings = [];
                              _rooms = [];
                              _balance = null;
                            });
                            _loadBuildings(area.name);
                          },
                          enabled: !_isPaying,
                        ),
                        const SizedBox(height: 10),
                        _buildRoomSelectionBox(
                          '楼栋',
                          _buildings.map((e) => e.name).toList(),
                          _selectedBuilding?.name,
                          (val) {
                            if (val == null ||
                                _isPaying ||
                                _selectedArea == null) {
                              return;
                            }
                            final building = _buildings.firstWhere(
                              (e) => e.name == val,
                            );
                            setState(() {
                              _selectedBuilding = building;
                              _selectedRoom = null;
                              _rooms = [];
                              _balance = null;
                            });
                            _loadRooms(_selectedArea!.name, building.name);
                          },
                          enabled: !_isPaying,
                          isLoading: _isLoadingBuildings,
                          errorText: _buildingError,
                          onRetry: _selectedArea == null
                              ? null
                              : () => _loadBuildings(_selectedArea!.name),
                        ),
                        const SizedBox(height: 10),
                        _buildRoomSelectionBox(
                          '房间',
                          _rooms.map((e) => e.name).toList(),
                          _selectedRoom?.name,
                          (val) async {
                            if (val == null ||
                                _isPaying ||
                                _selectedArea == null ||
                                _selectedBuilding == null) {
                              return;
                            }
                            final room = _rooms.firstWhere(
                              (e) => e.name == val,
                            );
                            setState(() {
                              _selectedRoom = room;
                              _balance = null;
                              _balanceError = null;
                              _balanceUpdatedAt = null;
                              _balanceRequestId++;
                            });
                            await _saveCurrentSelection();
                            if (mounted && _selectedRoom?.id == room.id) {
                              await _loadBalance();
                            }
                          },
                          enabled: !_isPaying,
                          isLoading: _isLoadingRooms,
                          errorText: _roomError,
                          onRetry:
                              _selectedArea == null || _selectedBuilding == null
                              ? null
                              : () => _loadRooms(
                                  _selectedArea!.name,
                                  _selectedBuilding!.name,
                                ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Divider(
                        color: colors.outlineVariant.withValues(alpha: .75),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Text(
                            '充值金额',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const Spacer(),
                          Text(
                            '单次 1–1000 元',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              crossAxisSpacing: 9,
                              mainAxisSpacing: 9,
                              childAspectRatio: 2.05,
                            ),
                        itemCount: _presetAmounts.length,
                        itemBuilder: (context, index) =>
                            _ElectricityAmountOption(
                              amount: _presetAmounts[index],
                              selected:
                                  _selectedAmount == _presetAmounts[index],
                              onTap: _isPaying
                                  ? null
                                  : () => _handlePresetAmountSelect(
                                      _presetAmounts[index],
                                    ),
                            ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _amountController,
                        enabled: !_isPaying,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: InputDecoration(
                          labelText: '自定义金额',
                          hintText: '输入整数金额',
                          prefixText: '¥ ',
                          suffixText: '元',
                          filled: true,
                          fillColor: colors.surface.withValues(alpha: .38),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(5),
                            borderSide: BorderSide(
                              color: colors.outlineVariant,
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(5),
                            borderSide: BorderSide(
                              color: colors.outlineVariant,
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(5),
                            borderSide: BorderSide(
                              color: colors.primary,
                              width: 1.5,
                            ),
                          ),
                        ),
                        onChanged: (value) => setState(
                          () => _selectedAmount = double.tryParse(value),
                        ),
                      ),
                      const SizedBox(height: 22),
                      Divider(
                        color: colors.outlineVariant.withValues(alpha: .75),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '支付方式',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      _ElectricityPaymentCard(
                        selected:
                            _paymentMethod ==
                            _ElectricityPaymentMethod.campusCard,
                        icon: Icon(
                          Icons.credit_card_outlined,
                          color: colors.primary,
                        ),
                        title: '校园卡余额',
                        subtitle: '使用校园卡完成缴费',
                        onTap: _isPaying
                            ? null
                            : () => setState(
                                () => _paymentMethod =
                                    _ElectricityPaymentMethod.campusCard,
                              ),
                      ),
                      _ElectricityPaymentCard(
                        selected:
                            _paymentMethod == _ElectricityPaymentMethod.wechat,
                        icon: SvgPicture.string(
                          kWechatSvg,
                          width: 21,
                          height: 21,
                        ),
                        title: '微信支付',
                        subtitle: '使用微信完成付款',
                        onTap: _isPaying
                            ? null
                            : () => setState(
                                () => _paymentMethod =
                                    _ElectricityPaymentMethod.wechat,
                              ),
                      ),
                      _ElectricityPaymentCard(
                        selected:
                            _paymentMethod == _ElectricityPaymentMethod.alipay,
                        icon: SvgPicture.string(
                          kAlipaySvg,
                          width: 21,
                          height: 21,
                        ),
                        title: '支付宝',
                        subtitle: '使用支付宝完成付款',
                        onTap: _isPaying
                            ? null
                            : () => setState(
                                () => _paymentMethod =
                                    _ElectricityPaymentMethod.alipay,
                              ),
                      ),
                    ],
                  ),
                ),
          bottomNavigationBar: _isLoading || _error != null
              ? null
              : SafeArea(
                  top: false,
                  child: Container(
                    color: colors.surface.withValues(alpha: .72),
                    padding: const EdgeInsets.fromLTRB(24, 10, 24, 12),
                    child: FilledButton(
                      onPressed: canRecharge
                          ? () {
                              switch (_paymentMethod) {
                                case _ElectricityPaymentMethod.campusCard:
                                  _handleRecharge();
                                  break;
                                case _ElectricityPaymentMethod.wechat:
                                  _handleThirdPartyRecharge(
                                    PaymentMethod.wechat,
                                  );
                                  break;
                                case _ElectricityPaymentMethod.alipay:
                                  _handleThirdPartyRecharge(
                                    PaymentMethod.alipay,
                                  );
                                  break;
                              }
                            }
                          : null,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: _isPaying
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CampusLoadingMark(
                                size: 16,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              canRecharge
                                  ? '确认充值  ¥${amount.toString()}'
                                  : '选择充值金额',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildRoomSelectionBox(
    String label,
    List<String> items,
    String? current,
    Function(String?) onChanged, {
    bool enabled = true,
    bool isLoading = false,
    String? errorText,
    VoidCallback? onRetry,
  }) {
    return DropdownButtonFormField<String>(
      key: ValueKey('$label:$current'),
      initialValue: items.contains(current) ? current : null,
      decoration: InputDecoration(
        labelText: label,
        errorText: errorText,
        suffixIcon: isLoading
            ? const Padding(
                padding: EdgeInsets.all(12),
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            : errorText != null && onRetry != null
            ? IconButton(
                tooltip: '重试',
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
              )
            : null,
        filled: true,
        fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(
            color: Theme.of(context).colorScheme.primary,
            width: 1.5,
          ),
        ),
      ),
      items: items
          .map((item) => DropdownMenuItem(value: item, child: Text(item)))
          .toList(),
      onChanged: !enabled || isLoading || errorText != null ? null : onChanged,
    );
  }
}

class _ElectricityAmountOption extends StatelessWidget {
  const _ElectricityAmountOption({
    required this.amount,
    required this.selected,
    required this.onTap,
  });
  final double amount;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? colors.primary.withValues(alpha: .12)
          : colors.surface.withValues(alpha: .34),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(5),
        side: BorderSide(
          color: selected
              ? colors.primary
              : colors.outlineVariant.withValues(alpha: .8),
          width: selected ? 1.4 : .8,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        child: Center(
          child: Text(
            '¥ ${amount.toStringAsFixed(0)}',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: selected ? colors.primary : colors.onSurface,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _ElectricityPaymentCard extends StatelessWidget {
  const _ElectricityPaymentCard({
    required this.selected,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final bool selected;
  final Widget icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            icon,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              selected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              size: 20,
              color: selected ? colors.primary : colors.outline,
            ),
          ],
        ),
      ),
    );
  }
}
