import 'package:flutter/material.dart';

import '../widgets/top_fade_scroll_view.dart';

import '../services/physical_fitness_service.dart';
import '../widgets/campus_loading_mark.dart';

class PhysicalFitnessPortalPage extends StatefulWidget {
  const PhysicalFitnessPortalPage({super.key, required this.service});

  final PhysicalFitnessService service;

  @override
  State<PhysicalFitnessPortalPage> createState() =>
      _PhysicalFitnessPortalPageState();
}

class _PhysicalFitnessPortalPageState extends State<PhysicalFitnessPortalPage> {
  FitnessPortalDocument? _document;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load([String? url]) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final document = url == null
          ? await widget.service.loadPortalMenu()
          : await widget.service.openPortalLink(url);
      if (mounted) setState(() => _document = document);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open(FitnessPortalLink link) async {
    final uri = Uri.tryParse(link.url);
    if (link.label.contains('注销') ||
        link.label.contains('退出') ||
        uri?.queryParameters['method'] == 'logout') {
      try {
        await widget.service.logout();
      } catch (error) {
        if (mounted) setState(() => _error = error.toString());
        return;
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('体测系统已注销登录')));
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _FitnessPortalDetailPage(
          service: widget.service,
          initialUrl: link.url,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final document = _document;
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(document?.title ?? '体测服务'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? Padding(
              padding: EdgeInsets.only(top: topInset),
              child: const Center(child: CampusLoadingMark(size: 36)),
            )
          : _error != null
          ? _PortalError(message: _error.toString(), onRetry: _load)
          : document == null
          ? const SizedBox.shrink()
          : TopFadeScrollView(
              topInset: topInset,
              child: ListView(
                padding: EdgeInsets.fromLTRB(20, topInset + 8, 20, 32),
                children: [
                  if (document.summary.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 20),
                      child: Text(
                        document.summary,
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          height: 1.45,
                        ),
                      ),
                    ),
                  if (document.links.isNotEmpty) ...[
                    for (final section in _groupFitnessLinks(
                      document.links,
                    )) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 12, bottom: 4),
                        child: Text(
                          section.title,
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ),
                      for (final link in section.links)
                        _FitnessServiceTile(
                          link: link,
                          onTap: () => _open(link),
                        ),
                      const Divider(height: 1),
                    ],
                  ],
                  for (final form in document.forms)
                    _FitnessPortalFormSection(
                      key: ValueKey('${form.action}:${form.submitLabel}'),
                      service: widget.service,
                      form: form,
                      onResult: (result) => setState(() => _document = result),
                    ),
                  for (final table in document.tables)
                    _FitnessPortalTableView(table: table),
                  if (document.links.isEmpty &&
                      document.forms.isEmpty &&
                      document.tables.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 36),
                      child: Text(
                        document.summary.isEmpty
                            ? '该页面没有可展示的内容。'
                            : '此页面暂未提供可识别的原生操作。',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

List<_FitnessLinkSection> _groupFitnessLinks(List<FitnessPortalLink> links) {
  const sections = [
    ('成绩与计算', ['成绩', '计算']),
    ('预约服务', ['预约', '测试']),
    ('申请与公告', ['免试', '申请', '公告']),
    ('账户服务', ['个人信息', '我的信息', '密码', '注销', '退出', '登录']),
  ];
  final grouped = <String, List<FitnessPortalLink>>{
    for (final section in sections) section.$1: <FitnessPortalLink>[],
    '其他服务': <FitnessPortalLink>[],
  };
  for (final link in links) {
    final section = sections
        .where((section) => section.$2.any(link.label.contains))
        .firstOrNull;
    grouped[section?.$1 ?? '其他服务']!.add(link);
  }
  return [
    for (final entry in grouped.entries)
      if (entry.value.isNotEmpty)
        _FitnessLinkSection(title: entry.key, links: entry.value),
  ];
}

class _FitnessLinkSection {
  const _FitnessLinkSection({required this.title, required this.links});

  final String title;
  final List<FitnessPortalLink> links;
}

class _FitnessServiceTile extends StatelessWidget {
  const _FitnessServiceTile({required this.link, required this.onTap});

  final FitnessPortalLink link;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = link.label;
    final icon = label.contains('预约')
        ? Icons.event_available_outlined
        : label.contains('成绩')
        ? Icons.monitor_heart_outlined
        : label.contains('公告')
        ? Icons.campaign_outlined
        : label.contains('免试') || label.contains('申请')
        ? Icons.assignment_outlined
        : label.contains('密码') || label.contains('登录') || label.contains('退出')
        ? Icons.manage_accounts_outlined
        : Icons.query_stats_outlined;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      minVerticalPadding: 8,
      leading: Icon(icon, size: 22),
      title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: const Icon(Icons.chevron_right_rounded, size: 20),
      onTap: onTap,
    );
  }
}

class _FitnessPortalDetailPage extends StatefulWidget {
  const _FitnessPortalDetailPage({
    required this.service,
    required this.initialUrl,
  });

  final PhysicalFitnessService service;
  final String initialUrl;

  @override
  State<_FitnessPortalDetailPage> createState() =>
      _FitnessPortalDetailPageState();
}

class _FitnessPortalDetailPageState extends State<_FitnessPortalDetailPage> {
  FitnessPortalDocument? _document;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load(widget.initialUrl);
  }

  Future<void> _load(String url) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final document = await widget.service.openPortalLink(url);
      if (mounted) setState(() => _document = document);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final document = _document;
    return Scaffold(
      appBar: AppBar(
        title: Text(document?.title ?? '体测服务'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : () => _load(widget.initialUrl),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CampusLoadingMark(size: 36))
          : _error != null
          ? _PortalError(
              message: _error.toString(),
              onRetry: () => _load(widget.initialUrl),
            )
          : document == null
          ? const SizedBox.shrink()
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                if (document.summary.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      document.summary,
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                  ),
                for (final link in document.links)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(link.label),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _load(link.url),
                  ),
                for (final form in document.forms)
                  _FitnessPortalFormSection(
                    key: ValueKey('${form.action}:${form.submitLabel}'),
                    service: widget.service,
                    form: form,
                    onResult: (result) => setState(() => _document = result),
                  ),
                for (final table in document.tables)
                  _FitnessPortalTableView(table: table),
                if (document.links.isEmpty &&
                    document.forms.isEmpty &&
                    document.tables.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 36),
                    child: Text(
                      document.summary.isEmpty
                          ? '该页面没有可展示的内容。'
                          : '此页面暂未提供可识别的原生操作。',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _FitnessPortalFormSection extends StatefulWidget {
  const _FitnessPortalFormSection({
    super.key,
    required this.service,
    required this.form,
    required this.onResult,
  });

  final PhysicalFitnessService service;
  final FitnessPortalForm form;
  final ValueChanged<FitnessPortalDocument> onResult;

  @override
  State<_FitnessPortalFormSection> createState() =>
      _FitnessPortalFormSectionState();
}

class _FitnessPortalFormSectionState extends State<_FitnessPortalFormSection> {
  late final Map<String, TextEditingController> _controllers = {
    for (final field in widget.form.fields)
      if (!{'select', 'radio', 'checkbox'}.contains(field.type))
        field.name: TextEditingController(text: field.value),
  };
  late final Map<String, String> _selected = {
    for (final field in widget.form.fields)
      if (field.type == 'select' || field.type == 'radio')
        field.name: field.value.isNotEmpty
            ? field.value
            : field.options.firstOrNull?.value ?? '',
  };
  late final Map<String, bool> _checks = {
    for (final field in widget.form.fields)
      if (field.type == 'checkbox') field.name: field.checked,
  };
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final values = Map<String, String>.from(widget.form.hiddenFields);
    for (final field in widget.form.fields) {
      if (field.type == 'checkbox') {
        if (_checks[field.name] == true) values[field.name] = field.value;
        continue;
      }
      final selected = _selected[field.name];
      final value = selected ?? _controllers[field.name]?.text ?? field.value;
      if (field.required && value.trim().isEmpty) {
        setState(() => _error = '请填写${field.label}');
        return;
      }
      values[field.name] = value;
    }
    if (widget.form.action.contains('updatePassword')) {
      final oldPassword = values['oldPassword'] ?? '';
      final newPassword = values['newPassword'] ?? '';
      final confirmation = values['newPassword2'] ?? '';
      final hasPasswordClasses =
          RegExp(r'[A-Za-z]').hasMatch(newPassword) &&
          RegExp(r'\d').hasMatch(newPassword) &&
          RegExp(r'[!@#$]').hasMatch(newPassword);
      final passwordError = newPassword.length < 8 || newPassword.length > 16
          ? '新密码长度需为 8-16 位'
          : !hasPasswordClasses
          ? '新密码需包含英文、数字和 !@#\$ 中的特殊符号'
          : newPassword != confirmation
          ? '两次输入的新密码不一致'
          : newPassword == oldPassword
          ? '新密码不能与旧密码相同'
          : null;
      if (passwordError != null) {
        setState(() => _error = passwordError);
        return;
      }
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final result = await widget.service.submitPortalForm(
        action: widget.form.action,
        method: widget.form.method,
        values: values,
      );
      widget.onResult(result);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final field in widget.form.fields) ...[
          if (field.type == 'select' && field.options.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: _selected[field.name],
              decoration: InputDecoration(labelText: field.label),
              items: field.options
                  .map(
                    (option) => DropdownMenuItem(
                      value: option.value,
                      child: Text(option.label),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) {
                  setState(() => _selected[field.name] = value);
                }
              },
            )
          else if (field.type == 'radio' && field.options.isNotEmpty)
            RadioGroup<String>(
              groupValue: _selected[field.name],
              onChanged: (value) {
                if (value != null) {
                  setState(() => _selected[field.name] = value);
                }
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(field.label),
                  ),
                  for (final option in field.options)
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(option.label),
                      value: option.value,
                    ),
                ],
              ),
            )
          else if (field.type == 'checkbox')
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(field.label),
              value: _checks[field.name] ?? false,
              onChanged: (value) =>
                  setState(() => _checks[field.name] = value ?? false),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextField(
                controller: _controllers[field.name],
                obscureText: field.type == 'password',
                keyboardType: switch (field.type) {
                  'number' => TextInputType.number,
                  'textarea' => TextInputType.multiline,
                  _ => TextInputType.text,
                },
                minLines: field.type == 'textarea' ? 3 : 1,
                maxLines: field.type == 'textarea' ? 6 : 1,
                readOnly: field.type == 'date',
                onTap: field.type == 'date' ? () => _selectDate(field) : null,
                decoration: InputDecoration(
                  labelText: field.required ? '${field.label} *' : field.label,
                  suffixIcon: field.type == 'date'
                      ? const Icon(Icons.calendar_today_outlined)
                      : null,
                ),
              ),
            ),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_error!, style: TextStyle(color: colors.error)),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: _submitting ? null : _submit,
            icon: _submitting
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.arrow_forward_rounded),
            label: Text(widget.form.submitLabel),
          ),
        ),
        const Divider(height: 24),
      ],
    );
  }

  Future<void> _selectDate(FitnessPortalField field) async {
    final initial = DateTime.tryParse(_controllers[field.name]?.text ?? '');
    final selected = await showDatePicker(
      context: context,
      initialDate: initial ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (selected != null && mounted) {
      _controllers[field.name]?.text =
          '${selected.year.toString().padLeft(4, '0')}-'
          '${selected.month.toString().padLeft(2, '0')}-'
          '${selected.day.toString().padLeft(2, '0')}';
      setState(() {});
    }
  }
}

class _FitnessPortalTableView extends StatelessWidget {
  const _FitnessPortalTableView({required this.table});

  final FitnessPortalTable table;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        for (final row in table.rows)
          Column(
            children: [
              for (var index = 0; index < row.length; index++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 112,
                        child: Text(
                          index < table.headers.length
                              ? table.headers[index]
                              : '项目',
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      ),
                      Expanded(child: Text(row[index])),
                    ],
                  ),
                ),
              const Divider(height: 18),
            ],
          ),
      ],
    );
  }
}

class _PortalError extends StatelessWidget {
  const _PortalError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('重试'),
          ),
        ],
      ),
    ),
  );
}
