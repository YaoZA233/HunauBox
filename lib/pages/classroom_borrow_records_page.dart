import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/campus_api_provider.dart';
import '../widgets/top_fade_scroll_view.dart';
import '../widgets/app_ui_kit.dart';
import '../widgets/campus_loading_mark.dart';

class ClassroomBorrowRecordsPage extends ConsumerStatefulWidget {
  const ClassroomBorrowRecordsPage({super.key});

  @override
  ConsumerState<ClassroomBorrowRecordsPage> createState() =>
      _ClassroomBorrowRecordsPageState();
}

class _ClassroomBorrowRecordsPageState
    extends ConsumerState<ClassroomBorrowRecordsPage> {
  List<ClassroomBorrowRecord> _records = const [];
  bool _loading = true;
  String? _error;
  String? _revokingId;

  @override
  void initState() {
    super.initState();
    _loadRecords();
  }

  Future<void> _loadRecords() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final records = await ref
          .read(campusApiProvider)
          .classrooms
          .fetchBorrowRecords();
      if (!mounted) return;
      setState(() {
        _records = records;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _message(error);
        _loading = false;
      });
    }
  }

  Future<void> _revoke(ClassroomBorrowRecord record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('撤回教室借用申请？'),
        content: Text(
          '申请教室：${record.classroomName.isEmpty ? '未提供' : record.classroomName}\n'
          '状态：${record.state}\n\n撤回后如仍需使用教室，需要重新提交申请。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('暂不撤回'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认撤回'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _revokingId = record.ywInstanceId;
      _error = null;
    });
    try {
      await ref
          .read(campusApiProvider)
          .classrooms
          .revokeBorrowApplication(
            shid: record.ywInstanceId,
            jyid: record.jsjyId,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('申请已撤回')));
      await _loadRecords();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _revokingId = null);
    }
  }

  Color _stateColor(String state, ColorScheme colors) => switch (state) {
    '审核通过' => colors.primary,
    '申请失败' => colors.error,
    '待审核' => colors.tertiary,
    '待送审' => colors.secondary,
    _ => colors.outline,
  };

  void _showDetails(ClassroomBorrowRecord record) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          children: [
            Text(
              record.classroomName.isNotEmpty
                  ? record.classroomName
                  : record.courseName.isNotEmpty
                  ? record.courseName
                  : '教室借用申请',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            _detail('审核状态', record.state),
            if (record.courseName.isNotEmpty)
              _detail('课程/活动', record.courseName),
            if (record.campus.isNotEmpty) _detail('校区', record.campus),
            if (record.building.isNotEmpty) _detail('教学楼', record.building),
            if (record.weekly.isNotEmpty || record.dayOfWeek.isNotEmpty)
              _detail('借用时间', '第${record.weekly}周 ${record.dayOfWeek}'.trim()),
            if (record.node.isNotEmpty) _detail('节次', record.node),
            if (record.classroomCapacity.isNotEmpty)
              _detail('教室容量', '${record.classroomCapacity} 人'),
            if (record.phone.isNotEmpty) _detail('联系电话', record.phone),
            if (record.remarks.isNotEmpty) _detail('备注', record.remarks),
          ],
        ),
      ),
    );
  }

  Widget _detail(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 84,
          child: Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(child: Text(value)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('教室借用记录'),
        actions: [
          IconButton(
            tooltip: '刷新记录',
            onPressed: _loading || _revokingId != null ? null : _loadRecords,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading && _records.isEmpty
          ? Padding(
              padding: EdgeInsets.only(top: topInset),
              child: const Center(child: CampusLoadingMark(size: 38)),
            )
          : TopFadeScrollView(
              topInset: topInset,
              child: RefreshIndicator(
                onRefresh: _loadRecords,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(16, topInset + 14, 16, 28),
                  children: [
                    if (_loading) const LinearProgressIndicator(),
                    AppCard(
                      variant: AppCardVariant.filled,
                      child: const Text('查看借用申请进度。待审核的申请可以在这里确认后撤回。'),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      AppCard(
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _error!,
                                style: TextStyle(color: colors.error),
                              ),
                            ),
                            TextButton(
                              onPressed: _loading ? null : _loadRecords,
                              child: const Text('重试'),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    if (!_loading && _records.isEmpty && _error == null)
                      const AppCard(
                        variant: AppCardVariant.filled,
                        child: Text('暂时没有教室借用记录'),
                      ),
                    ..._records.map((record) => _recordCard(record, colors)),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _recordCard(ClassroomBorrowRecord record, ColorScheme colors) {
    final title = record.classroomName.isNotEmpty
        ? record.classroomName
        : record.courseName.isNotEmpty
        ? record.courseName
        : '教室借用申请';
    final stateColor = _stateColor(record.state, colors);
    final isRevoking = _revokingId == record.ywInstanceId;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        variant: AppCardVariant.elevated,
        onTap: () => _showDetails(record),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: stateColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    record.state.isEmpty ? '状态未知' : record.state,
                    style: TextStyle(
                      color: stateColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            if (record.campus.isNotEmpty || record.building.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                [
                  record.campus,
                  record.building,
                ].where((item) => item.isNotEmpty).join(' · '),
              ),
            ],
            if (record.weekly.isNotEmpty ||
                record.dayOfWeek.isNotEmpty ||
                record.node.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(
                ['第${record.weekly}周', record.dayOfWeek, record.node]
                    .where((item) => item.trim() != '第周' && item.isNotEmpty)
                    .join(' · '),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (record.canRevoke) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _revokingId != null ? null : () => _revoke(record),
                  icon: isRevoking
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.undo_rounded, size: 18),
                  label: Text(isRevoking ? '正在撤回' : '撤回申请'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _message(Object error) {
    if (error is CampusException && error.message.trim().isNotEmpty) {
      return error.message;
    }
    final message = error.toString().replaceFirst('Exception:', '').trim();
    return message.isEmpty ? '请求失败，请稍后重试' : message;
  }
}
