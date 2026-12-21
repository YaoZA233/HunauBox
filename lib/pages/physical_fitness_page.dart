import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/top_fade_scroll_view.dart';
import '../models/app_constants.dart';
import '../services/fitness_cache_store.dart';
import '../services/physical_fitness_service.dart';
import '../services/secure_storage_helper.dart';
import 'physical_fitness_portal_page.dart';
import '../widgets/app_ui_kit.dart';
import '../widgets/campus_loading_mark.dart';

class PhysicalFitnessPage extends StatefulWidget {
  const PhysicalFitnessPage({super.key, this.service});

  final PhysicalFitnessService? service;

  @override
  State<PhysicalFitnessPage> createState() => _PhysicalFitnessPageState();
}

class _PhysicalFitnessPageState extends State<PhysicalFitnessPage> {
  final _student = TextEditingController();
  final _password = TextEditingController();
  final _captcha = TextEditingController();
  late final _service = widget.service ?? PhysicalFitnessService();
  final _cacheStore = FitnessCacheStore();
  final _storage = SecureStorageHelper();

  Uint8List? _captchaImage;
  String? _error;
  bool _loading = false;
  bool _captchaLoading = false;
  bool _obscurePassword = true;
  bool _rememberCredentials = true;

  PhysicalFitnessResult? _result;
  DateTime? _cachedUpdatedAt;
  String? _selectedYear;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  Future<void> _initData() async {
    final studentId = await _storage.getFitnessStudentId();
    final password = await _storage.getFitnessPassword();
    if (!mounted) return;

    if (studentId != null && studentId.isNotEmpty) {
      _student.text = studentId;
    }
    if (password != null && password.isNotEmpty) {
      _password.text = password;
    }

    if (studentId != null && studentId.isNotEmpty) {
      final snapshot = await _cacheStore.read(studentId: studentId);
      if (mounted && snapshot != null) {
        setState(() {
          _result = snapshot.result;
          _cachedUpdatedAt = snapshot.updatedAt;
          _selectedYear = _initialFitnessYear(snapshot.result);
        });
        return;
      }
    }

    _refreshCaptcha();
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
    final stuId = _student.text.trim();
    final pwd = _password.text;
    final cap = _captcha.text.trim();

    if (stuId.isEmpty || pwd.isEmpty || cap.isEmpty) {
      const msg = '请填写学号、密码和图片验证码';
      setState(() => _error = msg);
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
      );
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _service.login(
        studentId: stuId,
        password: pwd,
        captcha: cap,
      );

      if (_rememberCredentials) {
        await _storage.saveFitnessStudentId(stuId);
        await _storage.saveFitnessPassword(pwd);
      } else {
        await _storage.clearFitnessCredentials();
      }

      await _cacheStore.write(studentId: stuId, result: result);

      if (!mounted) return;
      setState(() {
        _result = result;
        _cachedUpdatedAt = DateTime.now();
        _selectedYear = _initialFitnessYear(result);
      });
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.years.isEmpty ? '已登录体测系统' : '体测成绩获取成功'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (error) {
      if (mounted) {
        final errorMsg = _message(error);
        setState(() => _error = errorMsg);
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errorMsg),
            backgroundColor: Theme.of(context).colorScheme.error,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
          ),
        );
        _refreshCaptcha(); // fire-and-forget, don't block error display
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _changeYear(String value) async {
    if (_loading || value == _selectedYear) return;
    if (value.isEmpty || _result?.yearFor(value) != null) {
      setState(() {
        _selectedYear = value.isEmpty ? null : value;
        _error = null;
      });
      return;
    }
    if (!_service.hasActiveSession) {
      _showReauthSheet(
        afterSuccess: () {
          final exact = _result?.yearOptions
              .where((option) => option.value == value)
              .firstOrNull;
          final named = RegExp(r'^20\d{2}$').hasMatch(value)
              ? _result?.yearOptions
                    .where((option) => option.label.startsWith(value))
                    .firstOrNull
              : null;
          _changeYear(exact?.value ?? named?.value ?? value);
        },
      );
      return;
    }
    setState(() {
      _selectedYear = value;
      _loading = true;
      _error = null;
    });
    try {
      final result = await _service.loadYear(value);
      if (mounted) {
        final yearsByLabel = <String, PhysicalFitnessYearResult>{
          for (final year
              in _result?.years ?? const <PhysicalFitnessYearResult>[])
            year.yearLabel: year,
          for (final year in result.years) year.yearLabel: year,
        };
        final optionsByValue = <String, PhysicalFitnessYearOption>{
          for (final option
              in _result?.yearOptions ?? const <PhysicalFitnessYearOption>[])
            option.value: option,
          for (final option in result.yearOptions) option.value: option,
        };
        setState(() {
          _result = PhysicalFitnessResult(
            title: result.title,
            message: result.message,
            years: yearsByLabel.values.toList()
              ..sort((a, b) => b.yearLabel.compareTo(a.yearLabel)),
            yearOptions: optionsByValue.values.toList()
              ..sort((a, b) => b.label.compareTo(a.label)),
          );
          if (result.years.isNotEmpty) _cachedUpdatedAt = DateTime.now();
        });
        final stuId = _student.text.trim();
        if (stuId.isNotEmpty && result.years.isNotEmpty) {
          await _cacheStore.write(studentId: stuId, result: result);
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = _message(error);
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showReauthSheet({VoidCallback? afterSuccess}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _QuickReauthSheet(
        studentId: _student.text,
        password: _password.text,
        service: _service,
        onSuccess: (newResult) async {
          final stuId = _student.text.trim();
          FitnessCacheSnapshot? snapshot;
          if (stuId.isNotEmpty) {
            await _cacheStore.write(studentId: stuId, result: newResult);
            snapshot = await _cacheStore.read(studentId: stuId);
          }
          if (mounted) {
            final result = snapshot?.result ?? newResult;
            setState(() {
              _result = result;
              _cachedUpdatedAt = snapshot?.updatedAt ?? DateTime.now();
              _selectedYear = _initialFitnessYear(result);
            });
            afterSuccess?.call();
          }
        },
      ),
    );
  }

  void _openFitnessServices() {
    if (!_service.hasActiveSession) {
      _showReauthSheet(
        afterSuccess: () {
          if (!mounted) return;
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => PhysicalFitnessPortalPage(service: _service),
            ),
          );
        },
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhysicalFitnessPortalPage(service: _service),
      ),
    );
  }

  Future<void> _clearAccountAndSwitch() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('切换体测账号'),
        content: const Text('是否清除当前已记住的学号与体测密码并重新登录？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('清除并切换'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final stuId = _student.text.trim();
      await _storage.clearFitnessCredentials();
      if (stuId.isNotEmpty) {
        await _cacheStore.clear(studentId: stuId);
      }
      if (!mounted) return;
      setState(() {
        _student.clear();
        _password.clear();
        _captcha.clear();
        _result = null;
        _cachedUpdatedAt = null;
      });
      await _refreshCaptcha();
    }
  }

  Future<void> _logout() async {
    try {
      await _service.logout();
      if (!mounted) return;
      setState(() {
        _result = null;
        _selectedYear = null;
        _captchaImage = null;
      });
      await _refreshCaptcha();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    }
  }

  static String _message(Object error) {
    if (error is DioException) {
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
          return '连接学校体测系统超时，请检查网络后重试';
        case DioExceptionType.receiveTimeout:
          return '等待学校体测系统响应超时，请稍后重试';
        case DioExceptionType.connectionError:
          return '无法连接学校体测系统，请检查网络连接';
        default:
          final msg = error.response?.statusCode;
          return msg != null ? '体测系统请求失败（HTTP $msg）' : '网络请求异常，请稍后重试';
      }
    }
    return error
        .toString()
        .replaceFirst('Exception: ', '')
        .replaceFirst(RegExp(r'DioException\s*\[.*?\]:\s*'), '网络错误：');
  }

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
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;

    if (_result != null) {
      return Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          title: const Text('体测成绩'),
          actions: [
            IconButton(
              tooltip: '更新成绩',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _showReauthSheet,
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded),
              tooltip: '更多选项',
              onSelected: (val) {
                if (val == 'switch') {
                  _clearAccountAndSwitch();
                } else if (val == 'relogin') {
                  setState(() => _result = null);
                  _refreshCaptcha();
                } else if (val == 'services') {
                  _openFitnessServices();
                } else if (val == 'logout') {
                  _logout();
                }
              },
              itemBuilder: (ctx) => [
                const PopupMenuItem(
                  value: 'services',
                  child: Row(
                    children: [
                      Icon(Icons.grid_view_rounded, size: 20),
                      SizedBox(width: 10),
                      Text('体测服务'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'relogin',
                  child: Row(
                    children: [
                      Icon(Icons.login_rounded, size: 20),
                      SizedBox(width: 10),
                      Text('重新登录'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'switch',
                  child: Row(
                    children: [
                      Icon(Icons.switch_account_outlined, size: 20),
                      SizedBox(width: 10),
                      Text('切换账号并清除密码'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'logout',
                  child: Row(
                    children: [
                      Icon(Icons.logout_rounded, size: 20),
                      SizedBox(width: 10),
                      Text('注销登录'),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
        body: _loading
            ? Padding(
                padding: EdgeInsets.only(top: topInset),
                child: const Center(child: CampusLoadingMark(size: 42)),
              )
            : TopFadeScrollView(
                topInset: topInset,
                child: RefreshIndicator(
                  onRefresh: () async => _showReauthSheet(),
                  child: _FitnessResultView(
                    result: _result!,
                    studentId: _student.text.trim(),
                    selectedYear: _selectedYear,
                    updatedAt: _cachedUpdatedAt,
                    errorMessage: _error,
                    onYearChanged: _changeYear,
                    topInset: topInset,
                  ),
                ),
              ),
      );
    }

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('大学生体测查询'),
        actions: [
          if (_student.text.isNotEmpty || _password.text.isNotEmpty)
            IconButton(
              tooltip: '清空已存凭据',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: () async {
                await _storage.clearFitnessCredentials();
                setState(() {
                  _student.clear();
                  _password.clear();
                });
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('已清除已保存的学号与密码')));
                }
              },
            ),
        ],
      ),
      body: TopFadeScrollView(
        topInset: topInset,
        child: ListView(
          padding: EdgeInsets.fromLTRB(20, topInset + 16, 20, 32),
          children: [
            _NoticeCard(colors: colors),
            const SizedBox(height: 20),
            AppCard(
              variant: AppCardVariant.outlined,
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: colors.primaryContainer.withValues(alpha: 0.5),
                          borderRadius: AppRadius.roundedMd,
                        ),
                        child: Icon(
                          Icons.directions_run_rounded,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '体测系统身份验证',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            '使用学号及体测独立密码登录',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _student,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: '学号',
                      hintText: '请输入您的学号',
                      prefixIcon: Icon(Icons.badge_outlined),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _password,
                    obscureText: _obscurePassword,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: '体测系统密码',
                      hintText: '体测专用密码（非学习通密码）',
                      prefixIcon: const Icon(Icons.lock_outline_rounded),
                      suffixIcon: IconButton(
                        tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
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
                            hintText: '输入图形码',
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
                                : Image.memory(
                                    _captchaImage!,
                                    fit: BoxFit.fill,
                                  ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '换一张',
                        onPressed: _captchaLoading ? null : _refreshCaptcha,
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Checkbox(
                        value: _rememberCredentials,
                        onChanged: (val) {
                          setState(() => _rememberCredentials = val ?? true);
                        },
                      ),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(
                            () => _rememberCredentials = !_rememberCredentials,
                          ),
                          child: Text(
                            '记住学号与密码（本地安全加密）',
                            style: TextStyle(
                              fontSize: 13,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    _ErrorBanner(message: _error!, onRefresh: _refreshCaptcha),
                  ],
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: _loading ? null : _login,
                    icon: _loading
                        ? const CampusLoadingMark(size: 18, color: Colors.white)
                        : const Icon(Icons.arrow_forward_rounded),
                    label: Text(_loading ? '正在连接学校体测系统...' : '查询体测成绩'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      shape: RoundedRectangleBorder(
                        borderRadius: AppRadius.roundedLg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Center(
              child: TextButton.icon(
                onPressed: () async {
                  final uri = Uri.parse(AppConstants.physicalFitnessScoreUrl);
                  if (await canLaunchUrl(uri)) {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                },
                icon: const Icon(Icons.open_in_browser_rounded, size: 16),
                label: const Text(
                  '备用通道：在浏览器中打开学校体测系统',
                  style: TextStyle(fontSize: 12.5),
                ),
              ),
            ),
            Center(
              child: Text(
                '湖南农业大学体育艺术学院体测系统接口直连',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.outline),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard({required this.colors});

  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      variant: AppCardVariant.filled,
      color: colors.primaryContainer.withValues(alpha: 0.25),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 20, color: colors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '体测系统独立于学校统一身份认证，使用的密码通常为体测平台初始密码或自行修改的密码（非学习通密码）。凭据仅存储在本地，下次使用将自动回填。',
              style: TextStyle(
                fontSize: 12.5,
                color: colors.onSurface,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String? _initialFitnessYear(PhysicalFitnessResult result) {
  final firstYear = result.years.firstOrNull;
  return result.yearOptions
      .where(
        (option) =>
            identical(result.yearFor(option.value), firstYear) &&
            firstYear != null,
      )
      .firstOrNull
      ?.value;
}

List<PhysicalFitnessYearOption> _fitnessYearChoices(
  PhysicalFitnessResult result,
  String studentId,
) {
  if (result.yearOptions.isNotEmpty) return result.yearOptions;
  final current = DateTime.now().year;
  final admissionYear = int.tryParse(
    RegExp(r'^20\d{2}').stringMatch(studentId) ?? '',
  );
  final earliest = admissionYear != null && admissionYear <= current
      ? admissionYear
      : current - 5;
  final choices = <String, PhysicalFitnessYearOption>{
    for (final option in result.yearOptions) option.value: option,
    for (var year = current; year >= earliest; year--)
      if (!result.yearOptions.any(
        (option) => option.value == '$year' || option.label.startsWith('$year'),
      ))
        '$year': PhysicalFitnessYearOption(value: '$year', label: '$year年'),
  };
  return choices.values.toList()..sort((a, b) => b.label.compareTo(a.label));
}

class _FitnessResultView extends StatelessWidget {
  const _FitnessResultView({
    required this.result,
    required this.studentId,
    required this.selectedYear,
    required this.updatedAt,
    required this.errorMessage,
    required this.onYearChanged,
    required this.topInset,
  });

  final PhysicalFitnessResult result;
  final String studentId;
  final String? selectedYear;
  final DateTime? updatedAt;
  final String? errorMessage;
  final ValueChanged<String> onYearChanged;
  final double topInset;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final options = _fitnessYearChoices(result, studentId);
    final defaultYear = result.years
        .where((year) => year.yearLabel == '本学年')
        .firstOrNull;
    final year = selectedYear == null
        ? defaultYear ?? result.years.firstOrNull
        : result.yearFor(selectedYear!);
    final yearOptions = [
      if (defaultYear != null || _initialFitnessYear(result) == null)
        const PhysicalFitnessYearOption(value: '', label: '平台默认成绩'),
      ...options,
      if (selectedYear != null &&
          !options.any((option) => option.value == selectedYear))
        PhysicalFitnessYearOption(
          value: selectedYear!,
          label: '$selectedYear 年',
        ),
    ];
    final selectedOption = selectedYear ?? '';

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(20, topInset + 12, 20, 32),
      children: [
        Row(
          children: [
            Icon(
              Icons.badge_outlined,
              size: 18,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Text(
              '学号 $studentId',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const Spacer(),
            if (updatedAt != null)
              Text(
                '更新于 ${_formatTime(updatedAt!)}',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        if (errorMessage != null && errorMessage!.isNotEmpty) ...[
          Text(errorMessage!, style: TextStyle(color: colors.error)),
          const SizedBox(height: 12),
        ],
        if (yearOptions.isNotEmpty) ...[
          Row(
            children: [
              Text('查询学年', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(width: 16),
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey(selectedOption),
                  initialValue:
                      yearOptions.any(
                        (option) => option.value == selectedOption,
                      )
                      ? selectedOption
                      : null,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    isDense: true,
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  items: yearOptions
                      .map(
                        (option) => DropdownMenuItem(
                          value: option.value,
                          child: Text(option.label),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) onYearChanged(value);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
        ],
        if (year != null) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      year.yearLabel,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          year.totalScore,
                          style: Theme.of(context).textTheme.displaySmall
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                height: 1,
                                color: colors.primary,
                              ),
                        ),
                        const Padding(
                          padding: EdgeInsets.only(left: 6, bottom: 5),
                          child: Text('分'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (year.level.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    year.level,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: _scoreRatio(year.totalScore)),
              duration: const Duration(milliseconds: 550),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 4,
                backgroundColor: colors.surfaceContainerHighest,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _ScoreFact(label: '标准分', value: year.standardScore),
              ),
              _factDivider(colors),
              Expanded(
                child: _ScoreFact(label: '附加分', value: year.bonusScore),
              ),
              _factDivider(colors),
              Expanded(
                child: _ScoreFact(label: '学年总分', value: year.totalScore),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Text('测试项目', style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              Text(
                '${year.metrics.length} 项',
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Divider(height: 1),
          if (year.metrics.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: Text('暂无单项明细数据')),
            )
          else
            ...year.metrics.map((metric) => _FitnessMetricRow(metric: metric)),
        ] else ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Center(
              child: Text(
                errorMessage?.isNotEmpty == true
                    ? '未能加载所选学年的成绩'
                    : selectedYear != null
                    ? '该学年暂无可核对的体测成绩'
                    : '学校系统暂未返回体测成绩，可切换学年查询',
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            ),
          ),
        ],
      ],
    );
  }

  double _scoreRatio(String value) {
    final score = double.tryParse(value.replaceAll(',', '').trim());
    if (score == null) return 0;
    return (score / 100).clamp(0, 1);
  }

  Widget _factDivider(ColorScheme colors) => Container(
    width: 1,
    height: 32,
    margin: const EdgeInsets.symmetric(horizontal: 10),
    color: colors.outlineVariant,
  );

  String _formatTime(DateTime time) {
    return '${time.month}月${time.day}日 ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }
}

class _ScoreFact extends StatelessWidget {
  const _ScoreFact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 5),
      Text(value, style: Theme.of(context).textTheme.titleMedium),
    ],
  );
}

class _FitnessMetricRow extends StatelessWidget {
  const _FitnessMetricRow({required this.metric});

  final PhysicalFitnessMetric metric;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final measurement = [
      metric.value,
      metric.unit,
    ].where((part) => part.trim().isNotEmpty).join(' ');
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 13),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      metric.name,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    if (measurement.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        measurement,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (metric.level.isNotEmpty) ...[
                Text(
                  metric.level,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 16),
              ],
              SizedBox(
                width: 44,
                child: Text(
                  metric.score,
                  textAlign: TextAlign.end,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }
}

class FitnessIdentityStrip extends StatelessWidget {
  const FitnessIdentityStrip({
    super.key,
    required this.studentId,
    required this.yearLabel,
  });

  final String studentId;
  final String? yearLabel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AppCard(
      variant: AppCardVariant.filled,
      color: colors.primary.withValues(alpha: 0.08),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: [
          CircleAvatar(
            radius: 19,
            backgroundColor: colors.primary,
            child: Icon(Icons.directions_run_rounded, color: colors.onPrimary),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '学号：${studentId.isEmpty ? '--' : studentId}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Text(
                  yearLabel?.isNotEmpty == true ? yearLabel! : '当前学年',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.verified_rounded, size: 20, color: colors.primary),
        ],
      ),
    );
  }
}

class ScoreSummaryStrip extends StatelessWidget {
  const ScoreSummaryStrip({super.key, required this.result});

  final PhysicalFitnessYearResult result;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _ScoreSummaryItem(label: '标准分', value: result.standardScore),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ScoreSummaryItem(label: '附加分', value: result.bonusScore),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ScoreSummaryItem(label: '学年总分', value: result.totalScore),
        ),
      ],
    );
  }
}

class _ScoreSummaryItem extends StatelessWidget {
  const _ScoreSummaryItem({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AppCard(
      variant: AppCardVariant.outlined,
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 5),
          Text(
            value,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class YearCapsulePicker extends StatelessWidget {
  const YearCapsulePicker({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final List<PhysicalFitnessYearOption> options;
  final String? selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: options.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (ctx, index) {
          final item = options[index];
          final isSelected =
              item.value == selected || (selected == null && index == 0);
          return ChoiceChip(
            label: Text(item.label),
            selected: isSelected,
            onSelected: (_) => onChanged(item.value),
            selectedColor: colors.primary,
            labelStyle: TextStyle(
              color: isSelected ? colors.onPrimary : colors.onSurface,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
              fontSize: 13,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: AppRadius.roundedFull,
              side: BorderSide(
                color: isSelected
                    ? colors.primary
                    : colors.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
          );
        },
      ),
    );
  }
}

class ScoreHeroCard extends StatelessWidget {
  const ScoreHeroCard({super.key, required this.result});

  final PhysicalFitnessYearResult result;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final level = result.level.trim();

    Color levelColor;
    Color levelBg;
    switch (level) {
      case '优秀':
        levelColor = const Color(0xFF07C160);
        levelBg = const Color(0xFF07C160).withValues(alpha: 0.15);
        break;
      case '良好':
        levelColor = const Color(0xFF1677FF);
        levelBg = const Color(0xFF1677FF).withValues(alpha: 0.15);
        break;
      case '及格':
        levelColor = const Color(0xFFFA8C16);
        levelBg = const Color(0xFFFA8C16).withValues(alpha: 0.15);
        break;
      case '不及格':
        levelColor = const Color(0xFFF5222D);
        levelBg = const Color(0xFFF5222D).withValues(alpha: 0.15);
        break;
      default:
        levelColor = colors.primary;
        levelBg = colors.primary.withValues(alpha: 0.15);
    }

    return AppCard(
      variant: AppCardVariant.elevated,
      padding: const EdgeInsets.all(AppSpacing.xl),
      borderRadius: AppRadius.roundedXl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: colors.primaryContainer.withValues(alpha: 0.4),
                  borderRadius: AppRadius.roundedSm,
                ),
                child: Text(
                  result.yearLabel,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.primary,
                  ),
                ),
              ),
              const Spacer(),
              if (level.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: levelBg,
                    borderRadius: AppRadius.roundedSm,
                    border: Border.all(
                      color: levelColor.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    level,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: levelColor,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                result.totalScore,
                style: const TextStyle(
                  fontSize: 44,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1,
                  height: 1,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '分',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '标准分：${result.standardScore}',
                    style: TextStyle(
                      fontSize: 13,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '附加分：${result.bonusScore}',
                    style: TextStyle(
                      fontSize: 13,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class BmiSummaryCard extends StatelessWidget {
  const BmiSummaryCard({super.key, required this.metrics});

  final List<PhysicalFitnessMetric> metrics;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    PhysicalFitnessMetric? heightMetric;
    PhysicalFitnessMetric? weightMetric;

    for (final m in metrics) {
      if (m.name.contains('身高')) heightMetric = m;
      if (m.name.contains('体重')) weightMetric = m;
    }

    if (heightMetric == null || weightMetric == null) {
      return const SizedBox.shrink();
    }

    final h = double.tryParse(heightMetric.value) ?? 0;
    final w = double.tryParse(weightMetric.value) ?? 0;

    double? bmi;
    String bmiCategory = '正常';
    Color bmiColor = const Color(0xFF07C160);

    if (h > 50 && w > 20) {
      final hm = h / 100.0;
      bmi = w / (hm * hm);
      if (bmi < 18.5) {
        bmiCategory = '偏瘦';
        bmiColor = const Color(0xFF1677FF);
      } else if (bmi <= 23.9) {
        bmiCategory = '正常';
        bmiColor = const Color(0xFF07C160);
      } else if (bmi <= 27.9) {
        bmiCategory = '超重';
        bmiColor = const Color(0xFFFA8C16);
      } else {
        bmiCategory = '肥胖';
        bmiColor = const Color(0xFFF5222D);
      }
    }

    return AppCard(
      variant: AppCardVariant.outlined,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: bmiColor.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.accessibility_new_rounded,
              color: bmiColor,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '身体形态 (BMI)',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: bmiColor.withValues(alpha: 0.15),
                        borderRadius: AppRadius.roundedSm,
                      ),
                      child: Text(
                        bmiCategory,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: bmiColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '身高 ${heightMetric.value}${heightMetric.unit} · 体重 ${weightMetric.value}${weightMetric.unit}',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (bmi != null)
            Text(
              bmi.toStringAsFixed(1),
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: bmiColor,
              ),
            ),
        ],
      ),
    );
  }
}

class MetricCard extends StatelessWidget {
  const MetricCard({super.key, required this.metric});

  final PhysicalFitnessMetric metric;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final iconData = _getMetricIcon(metric.name);

    final scoreVal = double.tryParse(metric.score) ?? 0.0;
    final progress = (scoreVal / 100.0).clamp(0.0, 1.0);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        variant: AppCardVariant.outlined,
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: colors.primaryContainer.withValues(alpha: 0.35),
                    borderRadius: AppRadius.roundedMd,
                  ),
                  child: Icon(iconData, size: 18, color: colors.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        metric.name,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '实测：${metric.value} ${metric.unit}'.trim(),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          metric.score,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: colors.primary,
                          ),
                        ),
                        Text(
                          ' 分',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    if (metric.level.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      _buildLevelTag(metric.level),
                    ],
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 5,
                backgroundColor: colors.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation(
                  _getProgressColor(metric.level, colors.primary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLevelTag(String level) {
    AppBadgeVariant variant;
    switch (level) {
      case '优秀':
        variant = AppBadgeVariant.success;
        break;
      case '良好':
        variant = AppBadgeVariant.primary;
        break;
      case '及格':
        variant = AppBadgeVariant.warning;
        break;
      case '不及格':
        variant = AppBadgeVariant.error;
        break;
      default:
        variant = AppBadgeVariant.neutral;
    }
    return AppBadge(label: level, variant: variant);
  }

  Color _getProgressColor(String level, Color defaultColor) {
    switch (level) {
      case '优秀':
        return const Color(0xFF07C160);
      case '良好':
        return const Color(0xFF1677FF);
      case '及格':
        return const Color(0xFFFA8C16);
      case '不及格':
        return const Color(0xFFF5222D);
      default:
        return defaultColor;
    }
  }

  IconData _getMetricIcon(String name) {
    if (name.contains('肺活量')) return Icons.air_rounded;
    if (name.contains('50米')) return Icons.directions_run_rounded;
    if (name.contains('跳远')) return Icons.nordic_walking_rounded;
    if (name.contains('前屈')) return Icons.accessibility_new_rounded;
    if (name.contains('引体') || name.contains('仰卧')) {
      return Icons.fitness_center_rounded;
    }
    if (name.contains('1000') || name.contains('800')) {
      return Icons.timer_outlined;
    }
    if (name.contains('身高') || name.contains('体重')) {
      return Icons.straighten_rounded;
    }
    return Icons.sports_score_rounded;
  }
}

class StandardTipsCard extends StatelessWidget {
  const StandardTipsCard({super.key, required this.colors});

  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      variant: AppCardVariant.filled,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.rule_rounded,
                size: 16,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                '大学生国家体质健康测试等级说明',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '• 90.0分及以上为优秀；80.0~89.9分为良好；60.0~79.9分为及格；59.9分以下为不及格。\n'
            '• 学生体测成绩达到及格以上方可参加评优评奖，毕业时体测总评成绩达到及格方准予毕业。',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.5,
              color: colors.outline,
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickReauthSheet extends StatefulWidget {
  const _QuickReauthSheet({
    required this.studentId,
    required this.password,
    required this.service,
    required this.onSuccess,
  });

  final String studentId;
  final String password;
  final PhysicalFitnessService service;
  final ValueChanged<PhysicalFitnessResult> onSuccess;

  @override
  State<_QuickReauthSheet> createState() => _QuickReauthSheetState();
}

class _QuickReauthSheetState extends State<_QuickReauthSheet> {
  final _captcha = TextEditingController();
  Uint8List? _captchaImage;
  bool _loading = false;
  bool _captchaLoading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refreshCaptcha();
  }

  Future<void> _refreshCaptcha() async {
    if (_captchaLoading) return;
    setState(() {
      _captchaLoading = true;
      _error = null;
    });
    try {
      final img = await widget.service.fetchCaptcha();
      if (!mounted) return;
      setState(() {
        _captchaImage = img;
        _captcha.clear();
      });
    } catch (e) {
      if (mounted) setState(() => _error = '验证码加载失败，请点击重试');
    } finally {
      if (mounted) setState(() => _captchaLoading = false);
    }
  }

  Future<void> _submit() async {
    final cap = _captcha.text.trim();
    if (cap.isEmpty) {
      setState(() => _error = '请输入验证码');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.service.login(
        studentId: widget.studentId,
        password: widget.password,
        captcha: cap,
      );
      if (!mounted) return;
      widget.onSuccess(res);
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('体测成绩已刷新'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (mounted) {
        final errText = e.toString().replaceFirst('Exception: ', '');
        setState(() => _error = errText);
        _refreshCaptcha();
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _captcha.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '更新体测成绩',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '当前学号：${widget.studentId}，请输入图片验证码快速刷新最新成绩。',
            style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _captcha,
                  autofocus: true,
                  textCapitalization: TextCapitalization.characters,
                  onSubmitted: (_) => _loading ? null : _submit(),
                  decoration: const InputDecoration(
                    labelText: '验证码',
                    hintText: '输入图形验证码',
                    prefixIcon: Icon(Icons.verified_user_outlined),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 110,
                height: 54,
                child: Material(
                  color: colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _captchaLoading ? null : _refreshCaptcha,
                    child: _captchaLoading || _captchaImage == null
                        ? Center(
                            child: _captchaLoading
                                ? const CampusLoadingMark(size: 20)
                                : const Icon(Icons.refresh_rounded),
                          )
                        : Image.memory(_captchaImage!, fit: BoxFit.fill),
                  ),
                ),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: colors.error, fontSize: 12)),
          ],
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _loading ? null : _submit,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(borderRadius: AppRadius.roundedLg),
            ),
            child: _loading
                ? const CampusLoadingMark(size: 18, color: Colors.white)
                : const Text('验证并刷新'),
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
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline_rounded,
            color: colors.onErrorContainer,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: colors.onErrorContainer, fontSize: 13),
            ),
          ),
          if (onRefresh != null)
            IconButton(
              tooltip: '刷新',
              onPressed: onRefresh,
              icon: Icon(
                Icons.refresh_rounded,
                color: colors.onErrorContainer,
                size: 20,
              ),
            ),
        ],
      ),
    );
  }
}

extension<T> on List<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
