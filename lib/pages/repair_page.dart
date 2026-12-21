import 'dart:typed_data';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/campus_api_provider.dart';
import '../widgets/campus_loading_mark.dart';
import '../widgets/campus_records_ui.dart';
import '../widgets/top_fade_scroll_view.dart';
import 'repair_form_page.dart';
export 'repair_form_page.dart';

class RepairPage extends ConsumerStatefulWidget {
  final RepairGateway? service;
  const RepairPage({super.key, this.service});
  @override
  ConsumerState<RepairPage> createState() => _RepairPageState();
}

class _RepairPageState extends ConsumerState<RepairPage> {
  late final RepairGateway service =
      widget.service ?? ref.read(campusApiProvider).repair;
  late Future<List<RepairOrder>> future;
  int selectedTab = 0;

  Future<List<RepairOrder>> _fetchTab(int tab) =>
      service.fetchOrders(ongoing: tab == 0, isDraft: tab == 2);
  @override
  void initState() {
    super.initState();
    future = _fetchTab(0);
  }

  Future<void> _refresh() async {
    final request = _fetchTab(selectedTab);
    setState(() => future = request);
    try {
      await request;
    } catch (_) {
      /* FutureBuilder shows the failure. */
    }
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        forceMaterialTransparency: true,
        title: const Text('报修平台'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: FutureBuilder<List<RepairOrder>>(
        future: future,
        builder: (context, snapshot) {
          final list = snapshot.data ?? const <RepairOrder>[];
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
                    title: '我的工单',
                    action: FilledButton.tonal(
                      onPressed: _newRepair,
                      child: const Text('新建报修'),
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final (tab, label) in ['处理中', '已完成', '草稿'].indexed)
                        TextButton(
                          style: TextButton.styleFrom(
                            backgroundColor: tab == selectedTab
                                ? colors.secondaryContainer.withValues(
                                    alpha: .72,
                                  )
                                : null,
                            foregroundColor: tab == selectedTab
                                ? colors.onSecondaryContainer
                                : colors.onSurfaceVariant,
                          ),
                          onPressed: () {
                            if (selectedTab == tab) return;
                            setState(() {
                              selectedTab = tab;
                              future = _fetchTab(tab);
                            });
                          },
                          child: Semantics(
                            selected: tab == selectedTab,
                            child: Text(label),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (snapshot.connectionState == ConnectionState.waiting)
                    const Padding(
                      padding: EdgeInsets.all(28),
                      child: Center(child: CampusLoadingMark(size: 28)),
                    )
                  else if (snapshot.hasError)
                    CampusRecordsEmpty(
                      title: '未能加载工单',
                      description: '${snapshot.error}',
                      action: TextButton(
                        onPressed: _refresh,
                        child: const Text('重新加载'),
                      ),
                    )
                  else if (list.isEmpty)
                    CampusRecordsEmpty(
                      title: switch (selectedTab) {
                        0 => '暂无进行中的工单',
                        1 => '暂无已完成工单',
                        _ => '暂无保存的草稿',
                      },
                      description: switch (selectedTab) {
                        0 => '提交报修后，处理进度会显示在这里。',
                        1 => '处理完成的工单会显示在这里。',
                        _ => '填写表单时保存的草稿可以在此继续编辑。',
                      },
                    )
                  else
                    for (final item in list) _record(item),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  RepairCatalog? _resolveDraftCatalog(RepairOrder order) {
    for (final catalog in RepairCatalogs.catalogs) {
      if (catalog.id == order.catalogId || catalog.title == order.catalog) {
        return catalog;
      }
    }
    final process = order.raw['process'];
    if (process is Map) {
      final processId = '${process['id'] ?? ''}';
      for (final catalog in RepairCatalogs.catalogs) {
        if (catalog.processId == processId) return catalog;
      }
    }
    final details = [
      order.catalog,
      order.title,
      order.department,
      order.applicantDepartment,
      if (process is Map) '${process['display_name'] ?? ''}',
    ].join(' ');
    final title = switch (true) {
      _ when details.contains('业务') || details.contains('信息系统') => '业务系统报修',
      _ when details.contains('一校通') || details.contains('一卡通') => '一校通报修',
      _ when details.contains('网络') || details.contains('校园网') => '校园网络报修',
      _ when details.contains('后勤') => '后勤报修',
      _ => null,
    };
    for (final catalog in RepairCatalogs.catalogs) {
      if (catalog.title == title) return catalog;
    }
    return null;
  }

  Future<void> _newRepair() async {
    final catalog = await showModalBottomSheet<RepairCatalog>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            Text('选择报修类型', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 10),
            ...RepairCatalogs.catalogs.map((item) {
              final color = _catalogColor(item.id);
              final icon = _catalogIcon(item.id);
              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: color.withValues(alpha: .14),
                    child: Icon(icon, color: color),
                  ),
                  title: Text(item.title),
                  subtitle: Text(item.subtitle),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.pop(context, item),
                ),
              );
            }),
          ],
        ),
      ),
    );
    if (catalog != null && mounted) {
      final result = await Navigator.push<String>(
        context,
        MaterialPageRoute(
          builder: (_) => RepairFormPage(service: service, catalog: catalog),
        ),
      );
      if (result != null && mounted) {
        setState(() {
          selectedTab = result == 'draft' ? 2 : 0;
          future = _fetchTab(selectedTab);
        });
      }
    }
  }

  Color _catalogColor(String id) => switch (id) {
    '5bbbaf0a-b7b7-11eb-b305-4bcc6b2984af' => Colors.orange,
    'b4435ca0-99f6-11ec-bf7a-177427586306' => Colors.blue,
    'f11e3e78-9ace-11ec-9f07-f7b2f4ca88d7' => Colors.teal,
    'ffa62964-9539-11ec-a409-0f7763ad71f7' => Colors.indigo,
    _ => Theme.of(context).colorScheme.primary,
  };

  IconData _catalogIcon(String id) => switch (id) {
    '5bbbaf0a-b7b7-11eb-b305-4bcc6b2984af' => Icons.home_repair_service_rounded,
    'b4435ca0-99f6-11ec-bf7a-177427586306' => Icons.wifi_rounded,
    'f11e3e78-9ace-11ec-9f07-f7b2f4ca88d7' => Icons.credit_card_rounded,
    'ffa62964-9539-11ec-a409-0f7763ad71f7' => Icons.devices_other_rounded,
    _ => Icons.build_rounded,
  };

  Widget _record(RepairOrder e) => CampusRecordRow(
    title: e.title.isEmpty ? '未命名工单' : e.title,
    metadata: [e.catalog, e.description],
    status: CampusRecordStatus(
      selectedTab == 2
          ? '草稿'
          : (e.status.isEmpty ? (selectedTab == 1 ? '已完成' : '处理中') : e.status),
      emphasized: selectedTab == 0,
    ),
    onTap: () async {
      if (selectedTab == 2) {
        final catalog = _resolveDraftCatalog(e);
        if (catalog == null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('无法识别草稿类型，暂不能安全打开编辑表单')));
          return;
        }
        final result = await Navigator.push<String>(
          context,
          MaterialPageRoute(
            builder: (_) => RepairFormPage(
              service: service,
              catalog: catalog,
              draftOrder: e,
            ),
          ),
        );
        if (mounted) {
          setState(() {
            if (result == 'submitted') selectedTab = 0;
            future = _fetchTab(selectedTab);
          });
        }
      } else {
        await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (_) => RepairDetailPage(order: e, service: service),
          ),
        );
        if (mounted) setState(() => future = _fetchTab(selectedTab));
      }
    },
  );
}

class RepairDetailPage extends StatefulWidget {
  final RepairOrder order;
  final RepairGateway service;
  const RepairDetailPage({
    super.key,
    required this.order,
    required this.service,
  });
  @override
  State<RepairDetailPage> createState() => _RepairDetailPageState();
}

class _RepairDetailPageState extends State<RepairDetailPage> {
  late Future<RepairOrder> _future;
  bool _cancelling = false;
  final Map<String, Future<Uint8List?>> _imageRequests = {};

  @override
  void initState() {
    super.initState();
    _future = widget.service.fetchOrderDetail(widget.order);
  }

  void _refresh() {
    setState(() => _future = widget.service.fetchOrderDetail(widget.order));
  }

  Future<void> _cancelOrder(RepairOrder order) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('取消这张报修工单？'),
        content: const Text('只有服务端当前提供取消操作时才会显示此按钮。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('返回'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认取消'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _cancelling = true);
    try {
      final success = await widget.service.cancelOrder(order);
      if (!mounted) return;
      if (success) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('工单已取消')));
        Navigator.of(context).pop(true);
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('取消未成功，请刷新工单状态确认')));
        _refresh();
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('取消失败：$error')));
      _refresh();
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  String _formatLogDescription(String raw) {
    final uploads = RegExp(r'\$\$[“”"]?(.+?)[“”"]?\$\$<<.+?>>');
    var text = raw.replaceAllMapped(uploads, (match) => match.group(1) ?? '');
    final markers = RegExp(r'(\*\*(.+?)\*\*|<<(.+?)>>)');
    text = text.replaceAllMapped(markers, (match) {
      final inner = (match.group(2) ?? match.group(3) ?? '').trim();
      if (inner.contains('method=') ||
          inner.contains('://') ||
          inner.startsWith('rpc?')) {
        return '';
      }
      return inner;
    });
    return text.replaceAll(r'$$', '').trim();
  }

  bool _isPreviewableImage(RepairAttachment file) {
    final name = file.fileName.toLowerCase();
    return file.thumbnailUrl != null ||
        const [
          '.png',
          '.jpg',
          '.jpeg',
          '.webp',
          '.gif',
          '.bmp',
        ].any(name.endsWith);
  }

  Future<void> _previewAttachment(RepairAttachment file) async {
    final request = _imageRequests.putIfAbsent(
      file.id,
      () => widget.service.fetchAuthenticatedImageBytes(file.downloadUrl),
    );
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: FutureBuilder<Uint8List?>(
          future: request,
          builder: (context, snapshot) {
            final bytes = snapshot.data;
            return Stack(
              alignment: Alignment.center,
              children: [
                if (bytes != null && bytes.isNotEmpty)
                  InteractiveViewer(
                    child: Image.memory(
                      bytes,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.broken_image_outlined,
                        color: Colors.white,
                        size: 56,
                      ),
                    ),
                  )
                else if (snapshot.hasError ||
                    snapshot.connectionState == ConnectionState.done)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      '图片加载失败，请检查校园登录状态后重试',
                      style: TextStyle(color: Colors.white),
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  const CircularProgressIndicator(color: Colors.white),
                Positioned(
                  top: 0,
                  right: 0,
                  child: IconButton(
                    tooltip: '关闭预览',
                    icon: const Icon(
                      Icons.close,
                      color: Colors.white,
                      size: 28,
                    ),
                    onPressed: () => Navigator.pop(dialogContext),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  String _formatTime(DateTime? time) {
    if (time == null) return '';
    final local = time.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        forceMaterialTransparency: true,
        title: const Text('工单详情'),
        actions: [
          IconButton(
            tooltip: '刷新工单',
            onPressed: _cancelling ? null : _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: FutureBuilder<RepairOrder>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CampusLoadingMark(size: 36));
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '详情加载失败：${snapshot.error ?? '暂无工单详情'}',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _refresh,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('重新加载'),
                    ),
                  ],
                ),
              ),
            );
          }
          final order = snapshot.data!;
          return TopFadeScrollView(
            topInset: MediaQuery.paddingOf(context).top + kToolbarHeight,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                20,
                MediaQuery.paddingOf(context).top + kToolbarHeight + 16,
                20,
                32,
              ),
              children: [
                Text(
                  order.title.isEmpty ? '报修工单' : order.title,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 16),
                _item(colors, '工单编号', order.code),
                _item(colors, '当前状态', order.status),
                _item(colors, '当前环节', order.currentNode),
                _item(colors, '服务类型', order.catalog),
                _item(colors, '问题描述', order.description),
                _item(colors, '补充说明 / 地点', order.supplement),
                _item(
                  colors,
                  '处理部门',
                  order.handlerDepartment.isNotEmpty
                      ? order.handlerDepartment
                      : order.department,
                ),
                _item(colors, '处理人', order.handler),
                _item(colors, '联系电话', order.phone),
                if (order.handleResult.isNotEmpty)
                  _item(colors, '处理结果', order.handleResult),
                if (order.userResponse.isNotEmpty)
                  _item(colors, '用户反馈', order.userResponse),
                if (order.attachments.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text('附件', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 6),
                  ...order.attachments.map((file) {
                    final canPreview = _isPreviewableImage(file);
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        canPreview
                            ? Icons.image_outlined
                            : Icons.attach_file_rounded,
                      ),
                      title: Text(file.fileName),
                      trailing: canPreview
                          ? const Icon(Icons.zoom_in_rounded)
                          : null,
                      onTap: canPreview ? () => _previewAttachment(file) : null,
                    );
                  }),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.timeline_rounded, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      '处理进度',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (order.logs.isEmpty)
                  Text(
                    '服务端暂未提供流转记录',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  )
                else
                  ...List.generate(order.logs.length, (index) {
                    final log = order.logs[index];
                    final metadata = [
                      if (log.userName.isNotEmpty) log.userName,
                      if (_formatTime(log.time).isNotEmpty)
                        _formatTime(log.time),
                    ].join(' · ');
                    final description = _formatLogDescription(log.description);
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        index == 0
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        color: index == 0 ? colors.primary : colors.outline,
                      ),
                      title: Text(description.isEmpty ? '状态更新' : description),
                      subtitle: metadata.isEmpty ? null : Text(metadata),
                    );
                  }),
                if (order.canCancel) ...[
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _cancelling ? null : () => _cancelOrder(order),
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.error,
                      foregroundColor: colors.onError,
                    ),
                    icon: _cancelling
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.cancel_outlined),
                    label: const Text('取消报修'),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _item(ColorScheme colors, String title, String value) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
          ),
          const SizedBox(height: 6),
          Text(value, style: const TextStyle(fontSize: 15, height: 1.4)),
        ],
      ),
    );
  }
}
