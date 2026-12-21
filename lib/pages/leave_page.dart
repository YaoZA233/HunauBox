import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/campus_api_provider.dart';
import '../widgets/campus_loading_mark.dart';
import '../widgets/campus_records_ui.dart';
import '../widgets/top_fade_scroll_view.dart';
import 'leave_apply_page.dart';
export 'leave_apply_page.dart';

class LeavePage extends ConsumerStatefulWidget {
  final LeaveGateway? service;
  const LeavePage({super.key, this.service});
  @override
  ConsumerState<LeavePage> createState() => _LeavePageState();
}

class _LeavePageState extends ConsumerState<LeavePage> {
  late final LeaveGateway service =
      widget.service ?? ref.read(campusApiProvider).leave;
  late Future<List<LeaveRecord>> future;
  @override
  void initState() {
    super.initState();
    future = service.fetchList();
  }

  Future<void> _refresh() async {
    final request = service.fetchList();
    setState(() => future = request);
    try {
      await request;
    } catch (_) {
      /* FutureBuilder shows the failure. */
    }
  }

  Future<void> _apply() async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => LeaveApplyPage(service: service)),
    );
    if (changed == true && mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        forceMaterialTransparency: true,
        title: const Text('请假申请'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: FutureBuilder<List<LeaveRecord>>(
        future: future,
        builder: (context, snapshot) {
          final records = snapshot.data ?? const <LeaveRecord>[];
          final waiting = snapshot.connectionState == ConnectionState.waiting;
          return RefreshIndicator(
            edgeOffset: topInset,
            onRefresh: _refresh,
            child: TopFadeScrollView(
              topInset: topInset,
              fadeExtent: 20,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  20,
                  topInset + 22,
                  20,
                  24 + bottom,
                ),
                children: [
                  CampusRecordsHeading(
                    title: '申请记录',
                    caption: !waiting && !snapshot.hasError
                        ? '${records.length} 条'
                        : null,
                    action: FilledButton.tonal(
                      onPressed: _apply,
                      child: const Text('申请请假'),
                    ),
                  ),
                  if (waiting)
                    const Padding(
                      padding: EdgeInsets.all(28),
                      child: Center(child: CampusLoadingMark(size: 28)),
                    )
                  else if (snapshot.hasError)
                    CampusRecordsEmpty(
                      title: '未能加载申请记录',
                      description: '${snapshot.error}',
                      action: TextButton(
                        onPressed: _refresh,
                        child: const Text('重新加载'),
                      ),
                    )
                  else if (records.isEmpty)
                    const CampusRecordsEmpty(
                      title: '暂无请假记录',
                      description: '提交后可在此查看审核进度。',
                    )
                  else
                    for (final record in records) _record(record),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _record(LeaveRecord record) => CampusRecordRow(
    title: record.typeName.isEmpty ? '请假记录' : record.typeName,
    metadata: [
      '开始 · ${record.startTime}',
      '结束 · ${record.endTime}',
      record.reason,
    ],
    status: CampusRecordStatus(record.statusLabel),
    onTap: () async {
      final changed = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => LeaveDetailPage(record: record, service: service),
        ),
      );
      if (changed == true && mounted) await _refresh();
    },
  );
}

class LeaveDetailPage extends StatefulWidget {
  final LeaveRecord record;
  final LeaveGateway service;
  const LeaveDetailPage({
    super.key,
    required this.record,
    required this.service,
  });
  @override
  State<LeaveDetailPage> createState() => _LeaveDetailPageState();
}

class _LeaveDetailPageState extends State<LeaveDetailPage> {
  late Future<LeaveDetail> _future;
  bool _deleting = false;
  @override
  void initState() {
    super.initState();
    _future = widget.service.fetchRecord(widget.record.id);
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final record = widget.record;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        forceMaterialTransparency: true,
        title: const Text('请假详情'),
        actions: [
          if (record.canDelete)
            IconButton(
              tooltip: '撤销申请',
              onPressed: _deleting ? null : _delete,
              icon: const Icon(Icons.delete_outline_rounded),
            ),
        ],
      ),
      body: FutureBuilder<LeaveDetail>(
        future: _future,
        builder: (context, s) {
          if (s.connectionState == ConnectionState.waiting) {
            return const Center(child: CampusLoadingMark(size: 36));
          }
          if (s.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('详情加载失败：${s.error}'),
                    TextButton(
                      onPressed: () => setState(
                        () => _future = widget.service.fetchRecord(record.id),
                      ),
                      child: const Text('重新加载'),
                    ),
                  ],
                ),
              ),
            );
          }
          final detail = s.data!;
          String value(String key, [String fallback = '']) {
            final v = detail[key];
            return v.isEmpty ? fallback : v;
          }

          final rows = <String, String>{
            '审核状态': record.statusLabel,
            '请假类型': value('qjlx', record.typeName),
            '开始时间': value('kssj', record.startTime),
            '结束时间': value('jssj', record.endTime),
            '请假时长':
                '${value('ts', '${record.days}')}天 ${value('hour', '${record.hours}')}小时',
            '请假事由': value('qjsy', record.reason),
            '紧急联系人': value('lxr'),
            '紧急联系人电话': value('lxrdh'),
            '同行人员': value('txry'),
            '是否离校': value('lxInd') == '1' ? '是' : '否',
            '离校去向': value('lxqx', value('lxqx1')),
            '离校详细地址': value('lxMdd'),
            '是否返宿': value('huisusheInd') == '1' ? '是' : '否',
            '离校备注': value('lxBz'),
            '是否出市': value('chushiInd') == '1' ? '是' : '否',
            '是否出省': value('chushengInd') == '1' ? '是' : '否',
            '实践指导老师': value('sjhdlsM'),
            '证明附件': value('fileList'),
          };
          return TopFadeScrollView(
            topInset: MediaQuery.paddingOf(context).top + kToolbarHeight,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                20,
                MediaQuery.paddingOf(context).top + kToolbarHeight + 20,
                20,
                20,
              ),
              children: [
                for (final row in rows.entries)
                  if (row.value.isNotEmpty) _item(c, row.key, row.value),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('撤销申请？'),
        content: const Text('撤销后将无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('保留'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('撤销'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted || _deleting) return;
    setState(() => _deleting = true);
    try {
      await widget.service.delete(widget.record.id);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Widget _item(ColorScheme c, String t, String v) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: c.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(t, style: TextStyle(color: c.onSurfaceVariant, fontSize: 12)),
        const SizedBox(height: 6),
        Text(v, style: const TextStyle(fontSize: 15, height: 1.4)),
      ],
    ),
  );
}
