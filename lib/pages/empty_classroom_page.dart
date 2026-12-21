import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../widgets/top_fade_scroll_view.dart';
import '../providers/campus_api_provider.dart';
import '../widgets/campus_loading_mark.dart';

class EmptyClassroomPage extends ConsumerStatefulWidget {
  const EmptyClassroomPage({super.key});

  @override
  ConsumerState<EmptyClassroomPage> createState() => _EmptyClassroomPageState();
}

class _EmptyClassroomPageState extends ConsumerState<EmptyClassroomPage> {
  ClassroomInquiryOptions? _options;
  bool _loadingOptions = true;
  bool _loadingBuildings = false;
  bool _searching = false;
  bool _hasSearched = false;
  String? _errorMessage;
  List<ClassroomModel> _classrooms = [];

  ClassroomBuilding? _selectedBuilding;
  ClassroomNode? _selectedNode;
  ClassroomCampus? _selectedCampus;
  ClassroomTypeOption? _selectedRoomType;
  List<ClassroomBuilding> _buildings = [];
  DateTime _selectedDate = DateTime.now();
  int _buildingRequest = 0;

  String _formatDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    _loadOptions();
  }

  Future<void> _loadOptions() async {
    setState(() {
      _loadingOptions = true;
      _errorMessage = null;
    });

    try {
      final options = await ref
          .read(campusApiProvider)
          .classrooms
          .fetchOptions();
      if (!mounted) return;

      setState(() {
        _options = options;
        _buildings = options.buildings;
        _loadingOptions = false;
        _selectedBuilding = options.buildings.isNotEmpty
            ? options.buildings.first
            : null;
        _selectedNode = options.nodes.isNotEmpty ? options.nodes.first : null;
        final range = options.dateRange;
        final now = DateUtils.dateOnly(DateTime.now());
        if (range != null) {
          if (now.isBefore(range.startDate)) {
            _selectedDate = range.startDate;
          } else if (now.isAfter(range.endDate)) {
            _selectedDate = range.endDate;
          } else {
            _selectedDate = now;
          }
        } else {
          _selectedDate = now;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingOptions = false;
        _errorMessage = '加载查询条件失败，请稍后重试';
      });
    }
  }

  Future<void> _search() async {
    if (_selectedBuilding == null || _selectedNode == null) {
      return;
    }

    setState(() {
      _searching = true;
      _errorMessage = null;
    });

    try {
      final results = await ref
          .read(campusApiProvider)
          .classrooms
          .queryClassrooms(
            date: _formatDate(_selectedDate),
            nodeId: _selectedNode!.nodeId,
            buildingId: _selectedBuilding!.buildingId,
            roomTypeCode: _selectedRoomType?.code ?? '',
          );

      if (!mounted) return;
      setState(() {
        _classrooms = results;
        _searching = false;
        _hasSearched = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _errorMessage = '查询失败，请检查登录状态后重试';
      });
    }
  }

  Future<void> _selectCampus(ClassroomCampus? campus) async {
    if (campus?.campusId == _selectedCampus?.campusId) return;
    final request = ++_buildingRequest;
    setState(() {
      _selectedCampus = campus;
      _selectedBuilding = null;
      _buildings = [];
      _selectedRoomType = null;
      _classrooms = [];
      _hasSearched = false;
      _errorMessage = null;
      _loadingBuildings = true;
    });
    try {
      final buildings = await ref
          .read(campusApiProvider)
          .classrooms
          .fetchBuildings(campusId: campus?.campusId ?? '');
      if (!mounted || request != _buildingRequest) return;
      setState(() {
        _buildings = buildings;
        _selectedBuilding = buildings.firstOrNull;
        _loadingBuildings = false;
      });
    } catch (error) {
      if (!mounted || request != _buildingRequest) return;
      setState(() {
        _loadingBuildings = false;
        _errorMessage = '校区教学楼加载失败，请重试';
      });
    }
  }

  void _updateSelection(VoidCallback update) {
    setState(() {
      update();
      _classrooms = [];
      _hasSearched = false;
      _errorMessage = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('空教室查询'),
        actions: [
          IconButton(
            onPressed: _loadingOptions ? null : _loadOptions,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: '重新加载',
          ),
        ],
      ),
      body: _loadingOptions
          ? Padding(
              padding: EdgeInsets.only(top: topInset),
              child: const Center(child: CampusLoadingMark(size: 38)),
            )
          : TopFadeScrollView(
              topInset: topInset,
              child: RefreshIndicator(
                onRefresh: _loadOptions,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(20, topInset + 18, 20, 32),
                  children: [
                    _buildIntroCard(),
                    const SizedBox(height: 18),
                    _buildSearchPanel(),
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 16),
                      _buildErrorBanner(_errorMessage!),
                    ],
                    const SizedBox(height: 16),
                    _buildResultSection(),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildIntroCard() {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(Icons.meeting_room_outlined, color: colors.primary, size: 22),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            '按教学时段查找可用教室',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _buildSearchPanel() {
    final options = _options;
    if (options == null) {
      return const SizedBox.shrink();
    }

    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '查询条件',
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 14),
          if (options.campuses.isNotEmpty) ...[
            _buildDropdownField(
              label: '校区',
              items: options.campuses.map((item) => item.campusName).toList(),
              value: _selectedCampus?.campusName,
              onChanged: _searching || _loadingBuildings
                  ? null
                  : (name) => _selectCampus(
                      name == null || name.isEmpty
                          ? null
                          : options.campuses
                                .where((item) => item.campusName == name)
                                .firstOrNull,
                    ),
              hint: '全部校区',
              allowAny: true,
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Expanded(
                child: _buildDropdownField(
                  label: '教学楼',
                  items: _buildings.map((b) => b.buildingName).toList(),
                  value: _selectedBuilding?.buildingName,
                  onChanged: _searching || _loadingBuildings
                      ? null
                      : (name) {
                          final matched = _buildings
                              .where((b) => b.buildingName == name)
                              .firstOrNull;
                          _updateSelection(() => _selectedBuilding = matched);
                        },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildDropdownField(
                  label: '节次',
                  items: options.nodes.map((n) => n.nodeName).toList(),
                  value: _selectedNode?.nodeName,
                  onChanged: _searching
                      ? null
                      : (name) {
                          final matched = options.nodes
                              .where((n) => n.nodeName == name)
                              .firstOrNull;
                          _updateSelection(() => _selectedNode = matched);
                        },
                ),
              ),
            ],
          ),
          if (options.roomTypes.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildDropdownField(
              label: '教室类型（可选）',
              items: options.roomTypes.map((item) => item.name).toList(),
              value: _selectedRoomType?.name,
              hint: '不限类型',
              onChanged: _searching
                  ? null
                  : (name) {
                      final matched = name == null || name.isEmpty
                          ? null
                          : options.roomTypes
                                .where((item) => item.name == name)
                                .firstOrNull;
                      _updateSelection(() => _selectedRoomType = matched);
                    },
              allowAny: true,
            ),
          ],
          const SizedBox(height: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '日期',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: _searching
                    ? null
                    : () async {
                        final range = options.dateRange;
                        final first = range?.startDate ?? DateTime(2020);
                        final last = range?.endDate ?? DateTime(2035);
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _selectedDate,
                          firstDate: first,
                          lastDate: last,
                        );
                        if (picked != null) {
                          _updateSelection(() => _selectedDate = picked);
                        }
                      },
                child: InputDecorator(
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: colors.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: colors.outlineVariant),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: colors.outlineVariant),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(_formatDate(_selectedDate)),
                      Icon(
                        Icons.calendar_today_rounded,
                        size: 16,
                        color: colors.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton.icon(
              onPressed: _searching ? null : _search,
              icon: _searching
                  ? const CampusLoadingMark(size: 20, color: Colors.white)
                  : const Icon(Icons.search_rounded, size: 20),
              label: Text(
                _searching ? '查询中' : '查询空教室',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDropdownField({
    required String label,
    required List<String> items,
    required String? value,
    required ValueChanged<String?>? onChanged,
    String? hint,
    bool allowAny = false,
  }) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: value ?? (allowAny ? '' : null),
          icon: Icon(
            Icons.expand_more_rounded,
            size: 20,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.3,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 14,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: BorderSide(
                color: theme.colorScheme.primary,
                width: 1.4,
              ),
            ),
          ),
          dropdownColor: theme.colorScheme.surface,
          items: [
            if (allowAny)
              DropdownMenuItem<String>(value: '', child: Text(hint ?? '不限')),
            ...items.map(
              (item) => DropdownMenuItem<String>(
                value: item,
                child: Text(
                  item,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
          onChanged: onChanged,
        ),
      ],
    );
  }

  Widget _buildErrorBanner(String message) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.errorContainer.withValues(alpha: .45),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 18, color: colors.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: colors.error, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResultSection() {
    if (_searching) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 36),
        child: Center(child: CampusLoadingMark(size: 34)),
      );
    }

    if (_classrooms.isEmpty) {
      final colors = Theme.of(context).colorScheme;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 38),
        child: Column(
          children: [
            Icon(
              _hasSearched ? Icons.search_off : Icons.tune,
              size: 30,
              color: colors.outline,
            ),
            const SizedBox(height: 10),
            Text(
              _hasSearched ? '这个时段没有空教室' : '选择条件后开始查询',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colors.onSurfaceVariant,
              ),
            ),
            if (_hasSearched) ...[
              const SizedBox(height: 5),
              Text(
                '试试更换教学楼或时段',
                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
              ),
            ],
          ],
        ),
      );
    }

    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8, top: 2),
          child: Row(
            children: [
              Text(
                '可用教室',
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              Text(
                '${_classrooms.length} 间',
                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
        for (var i = 0; i < _classrooms.length; i++) ...[
          _ClassroomRow(room: _classrooms[i]),
          if (i < _classrooms.length - 1)
            Divider(height: 1, color: colors.outlineVariant),
        ],
      ],
    );
  }
}

class _ClassroomRow extends StatelessWidget {
  const _ClassroomRow({required this.room});

  final ClassroomModel room;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          Icon(Icons.meeting_room_outlined, size: 20, color: colors.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              room.jsmc,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${room.zws} 座',
            style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
