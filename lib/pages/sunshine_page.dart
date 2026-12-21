import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/campus_api_provider.dart';
import '../widgets/campus_loading_mark.dart';
import '../widgets/campus_records_ui.dart';
import '../widgets/top_fade_scroll_view.dart';

class SunshinePage extends ConsumerStatefulWidget {
  final SunshineGateway? service;
  const SunshinePage({super.key, this.service});
  @override
  ConsumerState<SunshinePage> createState() => _SunshinePageState();
}

class _SunshinePageState extends ConsumerState<SunshinePage> {
  late final SunshineGateway service =
      widget.service ?? ref.read(campusApiProvider).sunshine;
  late Future<List<SunshineLetter>> future;
  SunshineStatistics? stats;
  @override
  void initState() {
    super.initState();
    future = _load();
  }

  Future<List<SunshineLetter>> _load() async {
    stats = null;
    try {
      stats = await service.fetchStatistics();
    } catch (_) {}
    return service.fetchLetters();
  }

  Future<void> _refresh() async {
    final next = _load();
    setState(() {
      future = next;
    });
    try {
      await next;
    } catch (_) {}
  }

  Future<void> _compose() async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => SunshineFormPage(service: service)),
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
        title: const Text('阳光服务'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: FutureBuilder<List<SunshineLetter>>(
        future: future,
        builder: (context, snapshot) {
          final list = snapshot.data ?? const <SunshineLetter>[];
          final waiting = snapshot.connectionState == ConnectionState.waiting;
          final overview = stats;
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
                    title: '我的诉求',
                    caption: !waiting && !snapshot.hasError
                        ? '${list.length} 条'
                        : null,
                    action: FilledButton.tonal(
                      onPressed: _compose,
                      child: const Text('提交诉求'),
                    ),
                  ),
                  if (overview != null && !waiting && !snapshot.hasError)
                    ExpansionTile(
                      title: const Text('平台办理概况'),
                      tilePadding: EdgeInsets.zero,
                      childrenPadding: const EdgeInsets.only(bottom: 12),
                      shape: const Border(),
                      collapsedShape: const Border(),
                      children: [
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Wrap(
                            spacing: 18,
                            runSpacing: 8,
                            children: [
                              Text('全部 ${overview.total}'),
                              Text('办理中 ${overview.processing}'),
                              Text('已办结 ${overview.completed}'),
                            ],
                          ),
                        ),
                      ],
                    ),
                  if (waiting)
                    const Padding(
                      padding: EdgeInsets.all(28),
                      child: Center(child: CampusLoadingMark(size: 28)),
                    )
                  else if (snapshot.hasError)
                    _SunshineLoadError(
                      error: snapshot.error!,
                      onRetry: _refresh,
                    )
                  else if (list.isEmpty)
                    const CampusRecordsEmpty(
                      title: '还没有诉求记录',
                      description: '提交后可在此查看办理进度和回复。',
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

  Widget _record(SunshineLetter item) => CampusRecordRow(
    title: item.title.isEmpty ? '未命名诉求' : item.title,
    metadata: [
      [
        item.department,
        item.date,
      ].where((value) => value.isNotEmpty).join(' · '),
    ],
    status: CampusRecordStatus(
      item.statusLabel,
      emphasized: item.status != '2',
    ),
    onTap: () => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SunshineDetailPage(service: service, letter: item),
      ),
    ),
  );
}

class SunshineDetailPage extends StatelessWidget {
  final SunshineGateway service;
  final SunshineLetter letter;
  const SunshineDetailPage({
    super.key,
    required this.service,
    required this.letter,
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    extendBodyBehindAppBar: true,
    appBar: AppBar(forceMaterialTransparency: true, title: const Text('诉求详情')),
    body: FutureBuilder<SunshineTicketDetail>(
      future: service.fetchTicketDetail(letter.id),
      builder: (context, s) {
        if (!s.hasData) {
          return s.hasError
              ? const Center(child: Text('详情加载失败'))
              : const Center(child: CampusLoadingMark(size: 36));
        }
        final d = s.data!;
        final c = Theme.of(context).colorScheme;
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
              Text(d.title, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 16),
              _info(c, '当前状态', d.statusLabel),
              _info(
                c,
                '受理单位',
                d.handlingDepartment.isEmpty
                    ? d.expectedDepartment
                    : d.handlingDepartment,
              ),
              _info(c, '提交人', d.submitter),
              _info(c, '内容', d.content),
              if (d.remark.isNotEmpty) _info(c, '处理备注', d.remark),
            ],
          ),
        );
      },
    ),
  );
  Widget _info(ColorScheme c, String title, String value) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: c.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: TextStyle(color: c.onSurfaceVariant, fontSize: 12)),
        const SizedBox(height: 6),
        Text(
          value.isEmpty ? '—' : value,
          style: const TextStyle(fontSize: 15, height: 1.4),
        ),
      ],
    ),
  );
}

class SunshineFormPage extends StatefulWidget {
  final SunshineGateway service;
  const SunshineFormPage({super.key, required this.service});
  @override
  State<SunshineFormPage> createState() => _SunshineFormPageState();
}

class _SunshineFormPageState extends State<SunshineFormPage> {
  final title = TextEditingController(),
      content = TextEditingController(),
      phone = TextEditingController(),
      email = TextEditingController();
  SunshineFormData? form;
  SunshineDepartment? department;
  bool busy = false;
  Object? loadError;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => loadError = null);
    try {
      final f = await widget.service.fetchForm();
      if (mounted) {
        setState(() {
          form = f;
          department = f.departments.first;
          phone.text = f.identity.phone;
          email.text = f.identity.email;
        });
      }
    } catch (e) {
      if (mounted) setState(() => loadError = e);
    }
  }

  @override
  void dispose() {
    title.dispose();
    content.dispose();
    phone.dispose();
    email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    if (form == null) {
      return Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          forceMaterialTransparency: true,
          title: const Text('提交诉求'),
        ),
        body: loadError == null
            ? const Center(child: CampusLoadingMark(size: 36))
            : _SunshineLoadError(error: loadError!, onRetry: _load),
      );
    }
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        forceMaterialTransparency: true,
        title: const Text('提交诉求'),
      ),
      body: TopFadeScrollView(
        topInset: MediaQuery.paddingOf(context).top + kToolbarHeight,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            20,
            MediaQuery.paddingOf(context).top + kToolbarHeight + 20,
            20,
            20,
          ),
          children: [
            Text('写下你想推动的改变', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 6),
            Text(
              '我们会将诉求转交给对应单位处理',
              style: TextStyle(color: c.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            TextField(
              controller: title,
              decoration: const InputDecoration(labelText: '诉求标题'),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<SunshineDepartment>(
              initialValue: department,
              decoration: const InputDecoration(labelText: '受理单位'),
              items: form!.departments
                  .map((e) => DropdownMenuItem(value: e, child: Text(e.name)))
                  .toList(),
              onChanged: (v) => setState(() => department = v),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: content,
              minLines: 5,
              maxLines: 8,
              decoration: const InputDecoration(labelText: '具体内容'),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: '联系电话'),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: email,
              decoration: const InputDecoration(labelText: '电子邮箱（选填）'),
            ),
            const SizedBox(height: 26),
            FilledButton.icon(
              onPressed: busy ? null : _submit,
              icon: busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CampusLoadingMark(size: 16),
                    )
                  : const Icon(Icons.send_rounded),
              label: Text(busy ? '正在提交…' : '确认提交'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (title.text.trim().isEmpty || content.text.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请填写标题和具体内容')));
      return;
    }
    setState(() => busy = true);
    try {
      final result = await widget.service.submit(
        identity: form!.identity,
        department: department!,
        type: '2',
        title: title.text,
        content: content.text,
        phone: phone.text,
        email: email.text,
        finishTime: '',
      );
      if (mounted) {
        final message = switch (result) {
          '1' => '诉求提交成功',
          '2' => '手机号或验证码校验失败，请检查后重试',
          'errer' => '检测到重复诉求，请在列表核对已有记录',
          _ => '提交结果尚未确认，请在列表核对状态，避免重复提交',
        };
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
        if (result != '2') Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e is CampusException ? e.message : '连接失败，请稍后重试'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

class _SunshineLoadError extends StatelessWidget {
  const _SunshineLoadError({required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            error is CampusException
                ? (error as CampusException).message
                : '阳光服务连接失败，请稍后重试',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: onRetry, child: const Text('重新加载')),
        ],
      ),
    ),
  );
}
