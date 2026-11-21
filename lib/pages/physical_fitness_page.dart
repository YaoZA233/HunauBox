import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/physical_fitness_service.dart';
import '../services/secure_storage_helper.dart';
import '../widgets/campus_loading_mark.dart';

class PhysicalFitnessPage extends StatefulWidget {
  const PhysicalFitnessPage({super.key});

  @override
  State<PhysicalFitnessPage> createState() => _PhysicalFitnessPageState();
}

class _PhysicalFitnessPageState extends State<PhysicalFitnessPage> {
  final _student = TextEditingController();
  final _password = TextEditingController();
  final _captcha = TextEditingController();
  final _service = PhysicalFitnessService();
  Uint8List? _captchaImage;
  String? _error;
  bool _loading = false;
  bool _captchaLoading = false;
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    _loadStudent();
    _refreshCaptcha();
  }

  Future<void> _loadStudent() async {
    final storage = SecureStorageHelper();
    final studentId = await storage.getFitnessStudentId();
    final password = await storage.getFitnessPassword();
    if (!mounted) return;
    if (studentId != null) _student.text = studentId;
    if (password != null) _password.text = password;
  }

  Future<void> _refreshCaptcha() async {
    if (_captchaLoading) return;
    setState(() {
      _captchaLoading = true;
      _error = null;
    });
    try {
      final image = await _service.fetchCaptcha();
      if (!mounted) return;
      setState(() {
        _captchaImage = image;
        _captcha.clear();
      });
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _captchaLoading = false);
    }
  }

  Future<void> _login() async {
    if (_student.text.trim().isEmpty ||
        _password.text.isEmpty ||
        _captcha.text.trim().isEmpty) {
      setState(() => _error = '请填写学号、密码和验证码');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final storage = SecureStorageHelper();
      await storage.saveFitnessStudentId(_student.text.trim());
      await storage.saveFitnessPassword(_password.text);
      final result = await _service.login(
        studentId: _student.text,
        password: _password.text,
        captcha: _captcha.text,
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PhysicalFitnessResultPage(
            service: _service,
            initialResult: result,
          ),
        ),
      );
      if (mounted) await _refreshCaptcha();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  static String _message(Object error) => error
      .toString()
      .replaceFirst('Exception: ', '')
      .replaceFirst('DioException [bad response]: ', '请求失败：');

  @override
  void dispose() {
    _student.dispose();
    _password.dispose();
    _captcha.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('体测成绩')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
        children: [
          _LoginHeader(colors: colors),
          const SizedBox(height: 26),
          TextField(
            controller: _student,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '学号',
              prefixIcon: Icon(Icons.badge_outlined),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            obscureText: _obscurePassword,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: '体测系统密码',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              suffixIcon: IconButton(
                tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _captcha,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _loading ? null : _login(),
                  decoration: const InputDecoration(
                    labelText: '图片验证码',
                    prefixIcon: Icon(Icons.verified_user_outlined),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 116,
                height: 56,
                child: Material(
                  color: colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _captchaLoading ? null : _refreshCaptcha,
                    child: _captchaLoading || _captchaImage == null
                        ? Center(
                            child: _captchaLoading
                                ? const CampusLoadingMark(size: 22)
                                : const Icon(
                                    Icons.image_not_supported_outlined,
                                  ),
                          )
                        : Image.memory(_captchaImage!, fit: BoxFit.fill),
                  ),
                ),
              ),
              IconButton(
                tooltip: '刷新验证码',
                onPressed: _captchaLoading ? null : _refreshCaptcha,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (_error != null)
            _ErrorBanner(message: _error!, onRefresh: _refreshCaptcha),
          if (_error != null) const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _loading ? null : _login,
            icon: _loading
                ? const CampusLoadingMark(size: 18, color: Colors.white)
                : const Icon(Icons.arrow_forward_rounded),
            label: Text(_loading ? '正在连接学校系统' : '进入成绩页'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '体测系统密码与学习通密码独立保存，只在本机安全存储。',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class PhysicalFitnessResultPage extends StatefulWidget {
  const PhysicalFitnessResultPage({
    super.key,
    required this.service,
    required this.initialResult,
  });

  final PhysicalFitnessService service;
  final PhysicalFitnessResult initialResult;

  @override
  State<PhysicalFitnessResultPage> createState() =>
      _PhysicalFitnessResultPageState();
}

class _PhysicalFitnessResultPageState extends State<PhysicalFitnessResultPage> {
  late PhysicalFitnessResult _result = widget.initialResult;
  String? _selectedYear;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _selectedYear = widget.initialResult.yearOptions.firstOrNull?.value;
  }

  Future<void> _changeYear(String value) async {
    if (_loading || value == _selectedYear) return;
    setState(() {
      _selectedYear = value;
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.service.loadYear(value);
      if (mounted) setState(() => _result = result);
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  static String _message(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  @override
  Widget build(BuildContext context) {
    final year = _result.years.firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: const Text('体测成绩'),
        actions: [
          IconButton(
            tooltip: '重新查询',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.login_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CampusLoadingMark(size: 42))
          : RefreshIndicator(
              onRefresh: () async {
                if (_selectedYear != null) await _changeYear(_selectedYear!);
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
                children: [
                  _ResultHeading(result: _result),
                  if (_result.yearOptions.length > 1) ...[
                    const SizedBox(height: 18),
                    _YearPicker(
                      options: _result.yearOptions,
                      selected: _selectedYear,
                      onChanged: _changeYear,
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 14),
                    _ErrorBanner(message: _error!),
                  ],
                  if (year == null) ...[
                    const SizedBox(height: 34),
                    _EmptyResult(message: _result.message),
                  ] else ...[
                    const SizedBox(height: 20),
                    _ScoreHero(result: year),
                    const SizedBox(height: 18),
                    _ScoreSummary(result: year),
                    const SizedBox(height: 26),
                    Text(
                      '项目明细',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (year.metrics.isEmpty)
                      _EmptyResult(message: '学校没有返回项目明细')
                    else
                      ...year.metrics.map(
                        (metric) => _MetricTile(metric: metric),
                      ),
                  ],
                ],
              ),
            ),
    );
  }
}

class _LoginHeader extends StatelessWidget {
  const _LoginHeader({required this.colors});

  final ColorScheme colors;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '大学生体质健康测试',
        style: Theme.of(
          context,
        ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 7),
      Text(
        '登录学校体测系统，查看本学年与历年成绩。',
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
      ),
    ],
  );
}

class _ResultHeading extends StatelessWidget {
  const _ResultHeading({required this.result});

  final PhysicalFitnessResult result;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '成绩概览',
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          result.years.length > 1
              ? '已加载 ${result.years.length} 个学年，选择年份查看完整记录。'
              : '成绩来自学校体测系统，可下拉刷新或重新查询。',
          style: TextStyle(color: colors.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _YearPicker extends StatelessWidget {
  const _YearPicker({
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final List<PhysicalFitnessYearOption> options;
  final String? selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    initialValue: options.any((option) => option.value == selected)
        ? selected
        : options.first.value,
    decoration: const InputDecoration(
      labelText: '选择学年',
      prefixIcon: Icon(Icons.history_rounded),
    ),
    items: options
        .map(
          (option) => DropdownMenuItem<String>(
            value: option.value,
            child: Text(option.label),
          ),
        )
        .toList(),
    onChanged: (value) {
      if (value != null) onChanged(value);
    },
  );
}

class _ScoreHero extends StatelessWidget {
  const _ScoreHero({required this.result});

  final PhysicalFitnessYearResult result;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      decoration: BoxDecoration(
        color: colors.primary,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  result.yearLabel,
                  style: TextStyle(
                    color: colors.onPrimary.withValues(alpha: .82),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '学年总分',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: colors.onPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          Text(
            result.totalScore,
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
              color: colors.onPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (result.level.isNotEmpty) ...[
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: colors.onPrimary.withValues(alpha: .16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                result.level,
                style: TextStyle(
                  color: colors.onPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ScoreSummary extends StatelessWidget {
  const _ScoreSummary({required this.result});

  final PhysicalFitnessYearResult result;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      _SummaryValue(label: '标准分', value: result.standardScore),
      _SummaryValue(label: '附加分', value: result.bonusScore),
      _SummaryValue(label: '项目数', value: '${result.metrics.length} 项'),
    ],
  );
}

class _SummaryValue extends StatelessWidget {
  const _SummaryValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: colors.onSurfaceVariant)),
          const SizedBox(height: 6),
          Text(
            value,
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.metric});

  final PhysicalFitnessMetric metric;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final measurement = [
      metric.value,
      metric.unit,
    ].where((value) => value.isNotEmpty).join(' ');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  metric.name,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (measurement.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    measurement,
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                metric.score,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (metric.level.isNotEmpty)
                Text(
                  metric.level,
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, this.onRefresh});

  final String message;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, color: colors.onErrorContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: colors.onErrorContainer),
            ),
          ),
          if (onRefresh != null)
            IconButton(
              tooltip: '刷新',
              onPressed: onRefresh,
              icon: Icon(Icons.refresh_rounded, color: colors.onErrorContainer),
            ),
        ],
      ),
    );
  }
}

class _EmptyResult extends StatelessWidget {
  const _EmptyResult({this.message = '暂时没有成绩记录'});

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ),
  );
}

extension<T> on List<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
