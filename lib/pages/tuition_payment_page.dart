import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/app_constants.dart';
import '../services/secure_storage_helper.dart';
import '../services/tuition_cache_store.dart';
import '../services/tuition_payment_service.dart';
import '../widgets/app_ui_kit.dart';
import '../widgets/campus_loading_mark.dart';

class TuitionPaymentPage extends StatefulWidget {
  const TuitionPaymentPage({super.key});

  @override
  State<TuitionPaymentPage> createState() => _TuitionPaymentPageState();
}

class _TuitionPaymentPageState extends State<TuitionPaymentPage>
    with SingleTickerProviderStateMixin {
  final _idCard = TextEditingController();
  final _name = TextEditingController();
  final _captcha = TextEditingController();
  final _service = TuitionPaymentService();
  final _cacheStore = TuitionCacheStore();
  final _storage = SecureStorageHelper();

  Uint8List? _captchaImage;
  String? _captchaId;
  String? _error;
  bool _loading = false;
  bool _captchaLoading = false;
  bool _rememberCredentials = true;

  TuitionCacheSnapshot? _snapshot;
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _initData();
  }

  Future<void> _initData() async {
    final idCard = await _storage.getTuitionIdCard();
    final name = await _storage.getTuitionName();
    if (!mounted) return;

    if (idCard != null && idCard.isNotEmpty) _idCard.text = idCard;
    if (name != null && name.isNotEmpty) _name.text = name;

    if (idCard != null && idCard.isNotEmpty) {
      final cached = await _cacheStore.read(idCard: idCard, name: name ?? '');
      if (mounted && cached != null) {
        setState(() => _snapshot = cached);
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
      final data = await _service.fetchCaptcha();
      final id = data['data']?['id']?.toString() ?? data['id']?.toString();
      if (id == null || id.isEmpty) throw Exception('验证码标识获取失败，请稍后重试');
      final image = await _service.fetchCaptchaImage(id);
      if (!mounted) return;
      setState(() {
        _captchaId = id;
        _captchaImage = image;
        _captcha.clear();
      });
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _captchaLoading = false);
    }
  }

  Future<void> _query() async {
    final idVal = _idCard.text.trim();
    final nameVal = _name.text.trim();
    final capVal = _captcha.text.trim();

    if (idVal.isEmpty ||
        nameVal.isEmpty ||
        capVal.isEmpty ||
        _captchaId == null) {
      const msg = '请填写身份证号、姓名和图片验证码';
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
      final queryResult = await _service.queryStudent(
        idCard: idVal,
        name: nameVal,
        captchaId: _captchaId!,
        captchaCode: capVal,
      );

      final accountList = (queryResult['studentLoginRespList'] as List? ?? [])
          .whereType<Map>()
          .map(Map<String, dynamic>.from)
          .toList();
      if (accountList.length > 1) {
        final selected = await _chooseStudentAccount(accountList);
        if (selected == null) return;
        await _service.selectStudent(selected);
      }

      final unpaid = await _service.getMyNotices(status: 'unpaid');
      final paid = await _service.getAllPaidNotices();

      if (_rememberCredentials) {
        await _storage.saveTuitionIdCard(idVal);
        await _storage.saveTuitionName(nameVal);
      } else {
        await _storage.clearTuitionCredentials();
      }

      await _cacheStore.write(
        idCard: idVal,
        name: nameVal,
        unpaidItems: unpaid,
        paidItems: paid,
      );

      final newSnapshot = TuitionCacheSnapshot(
        unpaidItems: unpaid,
        paidItems: paid,
        updatedAt: DateTime.now(),
        idCard: idVal,
        name: nameVal,
      );

      if (!mounted) return;
      setState(() => _snapshot = newSnapshot);
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('学费账单查询成功'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 2),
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

  Future<Map<String, dynamic>?> _chooseStudentAccount(
    List<Map<String, dynamic>> accounts,
  ) => showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: Text(
              '选择查询账号',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: accounts.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final account = accounts[index];
                final name = account['xm']?.toString() ?? '学生';
                final number = account['xh']?.toString() ?? '';
                final details = [
                  account['zymc']?.toString(),
                  account['bjmc']?.toString(),
                  if (account['rxnd'] != null) '${account['rxnd']}级',
                ].whereType<String>().where((value) => value.isNotEmpty);
                return ListTile(
                  title: Text(name),
                  subtitle: Text(
                    [
                      if (number.isNotEmpty) '学号 $number',
                      ...details,
                    ].join('  ·  '),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).pop(account),
                );
              },
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    ),
  );

  void _showReauthSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _TuitionReauthSheet(
        idCard: _idCard.text.trim(),
        name: _name.text.trim(),
        service: _service,
        onSuccess: (unpaid, paid) async {
          final idVal = _idCard.text.trim();
          final nameVal = _name.text.trim();
          await _cacheStore.write(
            idCard: idVal,
            name: nameVal,
            unpaidItems: unpaid,
            paidItems: paid,
          );
          if (mounted) {
            setState(() {
              _snapshot = TuitionCacheSnapshot(
                unpaidItems: unpaid,
                paidItems: paid,
                updatedAt: DateTime.now(),
                idCard: idVal,
                name: nameVal,
              );
            });
          }
        },
      ),
    );
  }

  Future<void> _clearAccountAndSwitch() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('切换缴费账号'),
        content: const Text('是否清除当前已记住的身份证号与姓名并重新查询？'),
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
      final idVal = _idCard.text.trim();
      await _storage.clearTuitionCredentials();
      if (idVal.isNotEmpty) {
        await _cacheStore.clear(idCard: idVal);
      }
      if (!mounted) return;
      setState(() {
        _idCard.clear();
        _name.clear();
        _captcha.clear();
        _snapshot = null;
      });
      await _refreshCaptcha();
    }
  }

  static String _message(Object error) {
    final raw = error.toString();
    if (error is DioException) {
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
          return '连接学校缴费平台超时，请检查网络后重试';
        case DioExceptionType.receiveTimeout:
          return '等待学校缴费平台响应超时，请稍后重试';
        case DioExceptionType.connectionError:
          return '无法连接学校缴费平台，请检查网络连接';
        default:
          final msg = error.response?.statusCode;
          return msg != null ? '学校缴费平台请求失败（HTTP $msg）' : '网络请求异常，请稍后重试';
      }
    }
    return raw
        .replaceFirst('Exception: ', '')
        .replaceFirst(RegExp(r'DioException\s*\[.*?\]:\s*'), '网络错误：');
  }

  @override
  void dispose() {
    _idCard.dispose();
    _name.dispose();
    _captcha.dispose();
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    if (_snapshot != null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('学费与学杂费'),
          actions: [
            IconButton(
              tooltip: '刷新账单',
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
                  setState(() => _snapshot = null);
                  _refreshCaptcha();
                }
              },
              itemBuilder: (ctx) => [
                const PopupMenuItem(
                  value: 'relogin',
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded, size: 20),
                      SizedBox(width: 10),
                      Text('重新查询'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'switch',
                  child: Row(
                    children: [
                      Icon(Icons.switch_account_outlined, size: 20),
                      SizedBox(width: 10),
                      Text('切换账号并清除信息'),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
        body: Column(
          children: [
            _FinancialHeader(snapshot: _snapshot!, onRefresh: _showReauthSheet),
            TabBar(
              controller: _tabController,
              labelColor: colors.primary,
              unselectedLabelColor: colors.onSurfaceVariant,
              indicatorColor: colors.primary,
              tabs: [
                Tab(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text('待缴项目'),
                      if (_snapshot!.unpaidItems.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: colors.error,
                            borderRadius: AppRadius.roundedFull,
                          ),
                          child: Text(
                            '${_snapshot!.unpaidItems.length}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Tab(text: '已缴记录 (${_snapshot!.paidItems.length})'),
              ],
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _UnpaidListView(
                    items: _snapshot!.unpaidItems,
                    onPayNotice: _showPaymentGuideSheet,
                  ),
                  _PaidListView(items: _snapshot!.paidItems),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('学费与学杂费'),
        actions: [
          if (_idCard.text.isNotEmpty || _name.text.isNotEmpty)
            IconButton(
              tooltip: '清空已存凭据',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: () async {
                await _storage.clearTuitionCredentials();
                setState(() {
                  _idCard.clear();
                  _name.clear();
                });
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('已清除已保存的身份证号与姓名')),
                  );
                }
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          AppCard(
            variant: AppCardVariant.filled,
            color: colors.primaryContainer.withValues(alpha: 0.25),
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.shield_outlined, size: 20, color: colors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '湖南农业大学财务平台官方接口。请输入身份证号、姓名和图片验证码查询应缴学杂费。信息将在本机加密记住，下次无需再次输入。',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.onSurface,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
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
                        Icons.account_balance_wallet_rounded,
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '学生身份核验',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '核验成功后获取实时待缴账单',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: _idCard,
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '身份证号',
                    hintText: '请输入18位身份证号',
                    prefixIcon: Icon(Icons.badge_outlined),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _name,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '姓名',
                    hintText: '请输入学生真实姓名',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _captcha,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _loading ? null : _query(),
                        decoration: const InputDecoration(
                          labelText: '图片验证码',
                          hintText: '输入图形验证码',
                          prefixIcon: Icon(Icons.shield_outlined),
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
                          '记住身份证号与姓名（本地安全加密）',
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
                  onPressed: _loading ? null : _query,
                  icon: _loading
                      ? const CampusLoadingMark(size: 18, color: Colors.white)
                      : const Icon(Icons.search_rounded),
                  label: Text(_loading ? '正在查询财务平台...' : '查询应缴费用'),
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
                final uri = Uri.parse(AppConstants.tuitionPaymentUrl);
                if (await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
              icon: const Icon(Icons.open_in_browser_rounded, size: 16),
              label: const Text(
                '备用通道：在浏览器中打开学校官方缴费平台',
                style: TextStyle(fontSize: 12.5),
              ),
            ),
          ),
          Center(
            child: Text(
              '湖南农业大学财务处计划财务收费平台直连',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.outline),
            ),
          ),
        ],
      ),
    );
  }

  void _showPaymentGuideSheet(Map<String, dynamic> item) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _PaymentGuideSheet(item: item),
    );
  }
}

class _FinancialHeader extends StatelessWidget {
  const _FinancialHeader({required this.snapshot, required this.onRefresh});

  final TuitionCacheSnapshot snapshot;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final total = snapshot.totalUnpaidAmount;
    final isClear = total <= 0;

    final maskedName = _maskName(snapshot.name);
    final maskedId = _maskId(snapshot.idCard);

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
      child: AppCard(
        variant: AppCardVariant.elevated,
        borderRadius: AppRadius.roundedXl,
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      maskedName,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      maskedId,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                if (isClear)
                  const AppBadge(
                    label: '已全部结清',
                    variant: AppBadgeVariant.success,
                    hasDot: true,
                  )
                else
                  const AppBadge(
                    label: '存在待缴费用',
                    variant: AppBadgeVariant.warning,
                    hasDot: true,
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              '待缴总额',
              style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '¥',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: isClear
                        ? const Color(0xFF07C160)
                        : const Color(0xFFFA8C16),
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  total.toStringAsFixed(2),
                  style: TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                    height: 1,
                    color: isClear
                        ? const Color(0xFF07C160)
                        : const Color(0xFFFA8C16),
                  ),
                ),
                const Spacer(),
                Text(
                  '更新于 ${_formatTime(snapshot.updatedAt)}',
                  style: TextStyle(fontSize: 11.5, color: colors.outline),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _formatTime(DateTime time) {
    return '${time.month}月${time.day}日 ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }

  String _maskName(String name) {
    if (name.isEmpty) return '学生本人';
    if (name.length <= 2) return '*${name.substring(1)}';
    return '${name[0]}*${name.substring(name.length - 1)}';
  }

  String _maskId(String id) {
    if (id.length < 10) return id;
    return '${id.substring(0, 6)}********${id.substring(id.length - 4)}';
  }
}

class _UnpaidListView extends StatelessWidget {
  const _UnpaidListView({required this.items, required this.onPayNotice});

  final List<Map<String, dynamic>> items;
  final ValueChanged<Map<String, dynamic>> onPayNotice;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF07C160).withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_circle_outline_rounded,
                  size: 48,
                  color: Color(0xFF07C160),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                '暂无待缴费用',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                '学校财务平台暂无待缴学费、学杂费或书籍费记录。',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      itemCount: items.length,
      itemBuilder: (ctx, index) {
        final item = items[index];
        return _FeeCard(
          item: item,
          isPaid: false,
          onTap: () => onPayNotice(item),
        );
      },
    );
  }
}

class _PaidListView extends StatelessWidget {
  const _PaidListView({required this.items});

  final List<Map<String, dynamic>> items;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.history_rounded,
                size: 48,
                color: colors.outlineVariant,
              ),
              const SizedBox(height: 12),
              Text(
                '暂无已缴费历史记录',
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      itemCount: items.length,
      itemBuilder: (ctx, index) {
        final item = items[index];
        return _FeeCard(item: item, isPaid: true);
      },
    );
  }
}

class _FeeCard extends StatelessWidget {
  const _FeeCard({required this.item, required this.isPaid, this.onTap});

  final Map<String, dynamic> item;
  final bool isPaid;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final title =
        (item['sflxmc'] ??
                item['sfxmmc'] ??
                item['sfxmMc'] ??
                item['name'] ??
                item['sfmc'] ??
                '学杂费项目')
            .toString();

    final amount =
        (item['dueAmt'] ??
                item['jfdx'] ??
                item['amount'] ??
                item['sfxmje'] ??
                item['payAmt'] ??
                item['paidAmt'] ??
                '0.00')
            .toString();

    final batch =
        (item['sfndmc'] ?? item['sfpc'] ?? item['sfxmdm'] ?? '湖南农业大学财务处')
            .toString();

    final date =
        (item['payTime'] ?? item['createTime'] ?? item['endDate'] ?? '')
            .toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        variant: AppCardVariant.outlined,
        padding: const EdgeInsets.all(AppSpacing.lg),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        batch,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '¥$amount',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: isPaid
                            ? colors.onSurface
                            : const Color(0xFFFA8C16),
                      ),
                    ),
                    const SizedBox(height: 4),
                    AppBadge(
                      label: isPaid ? '已结清' : '待缴费',
                      variant: isPaid
                          ? AppBadgeVariant.success
                          : AppBadgeVariant.warning,
                    ),
                  ],
                ),
              ],
            ),
            if (date.isNotEmpty) ...[
              const SizedBox(height: 10),
              Divider(
                height: 1,
                color: colors.outlineVariant.withValues(alpha: 0.3),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.schedule_rounded, size: 13, color: colors.outline),
                  const SizedBox(width: 4),
                  Text(
                    isPaid ? '缴费时间：$date' : '截止时间：$date',
                    style: TextStyle(fontSize: 11.5, color: colors.outline),
                  ),
                  const Spacer(),
                  if (!isPaid)
                    Row(
                      children: [
                        Text(
                          '查看指引',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.primary,
                          ),
                        ),
                        Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 11,
                          color: colors.primary,
                        ),
                      ],
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PaymentGuideSheet extends StatelessWidget {
  const _PaymentGuideSheet({required this.item});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final title =
        (item['sflxmc'] ??
                item['sfxmmc'] ??
                item['sfxmMc'] ??
                item['name'] ??
                '待缴项目')
            .toString();

    final amount =
        (item['dueAmt'] ??
                item['jfdx'] ??
                item['amount'] ??
                item['sfxmje'] ??
                '0.00')
            .toString();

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
                '缴费详情与指引',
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
          const SizedBox(height: 12),
          AppCard(
            variant: AppCardVariant.filled,
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '湖南农业大学学杂费在线代缴',
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  '¥$amount',
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFFA8C16),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '官方缴费途径说明',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: colors.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          _GuideItem(
            step: '1',
            title: '校园官方收银台',
            desc: '通过湖南农业大学官方收费平台进行线上扫码支付（支持微信、支付宝、银联）。',
          ),
          _GuideItem(
            step: '2',
            title: '银行批量代扣',
            desc: '若已绑定学杂费代扣银行卡，学校会在每学期开学统一批扣，请确保卡内余额充足以免扣款失败。',
          ),
          _GuideItem(
            step: '3',
            title: '生源地助学贷款',
            desc: '办理生源地助学贷款的同学，贷款资金到账后学校将统一冲抵对应学费与住宿费。',
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: () async {
              Navigator.of(context).pop();
              final uri = Uri.parse(AppConstants.tuitionPaymentUrl);
              if (await canLaunchUrl(uri)) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
            icon: const Icon(Icons.open_in_browser_rounded),
            label: const Text('前往学校官方缴费收银台'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(borderRadius: AppRadius.roundedLg),
            ),
          ),
        ],
      ),
    );
  }
}

class _GuideItem extends StatelessWidget {
  const _GuideItem({
    required this.step,
    required this.title,
    required this.desc,
  });

  final String step;
  final String title;
  final String desc;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 18,
            height: 18,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Text(
              step,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: colors.primary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: TextStyle(
                  fontSize: 12,
                  color: colors.onSurfaceVariant,
                  height: 1.4,
                ),
                children: [
                  TextSpan(
                    text: '$title：',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
                  ),
                  TextSpan(text: desc),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TuitionReauthSheet extends StatefulWidget {
  const _TuitionReauthSheet({
    required this.idCard,
    required this.name,
    required this.service,
    required this.onSuccess,
  });

  final String idCard;
  final String name;
  final TuitionPaymentService service;
  final Function(
    List<Map<String, dynamic>> unpaid,
    List<Map<String, dynamic>> paid,
  )
  onSuccess;

  @override
  State<_TuitionReauthSheet> createState() => _TuitionReauthSheetState();
}

class _TuitionReauthSheetState extends State<_TuitionReauthSheet> {
  final _captcha = TextEditingController();
  Uint8List? _captchaImage;
  String? _captchaId;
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
      final data = await widget.service.fetchCaptcha();
      final id = data['data']?['id']?.toString() ?? data['id']?.toString();
      if (id == null || id.isEmpty) throw Exception('验证码标识缺失');
      final img = await widget.service.fetchCaptchaImage(id);
      if (!mounted) return;
      setState(() {
        _captchaId = id;
        _captchaImage = img;
        _captcha.clear();
      });
    } catch (_) {
      if (mounted) setState(() => _error = '验证码加载失败，请重试');
    } finally {
      if (mounted) setState(() => _captchaLoading = false);
    }
  }

  Future<void> _submit() async {
    final cap = _captcha.text.trim();
    if (cap.isEmpty || _captchaId == null) {
      setState(() => _error = '请输入验证码');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final queryRes = await widget.service.queryStudent(
        idCard: widget.idCard,
        name: widget.name,
        captchaId: _captchaId!,
        captchaCode: cap,
      );
      if (!mounted) return;

      final accounts = (queryRes['studentLoginRespList'] as List? ?? [])
          .whereType<Map>()
          .map(Map<String, dynamic>.from)
          .toList();
      if (accounts.length > 1) {
        final selected = await showModalBottomSheet<Map<String, dynamic>>(
          context: context,
          showDragHandle: true,
          builder: (context) => SafeArea(
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 20),
              itemCount: accounts.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final account = accounts[index];
                return ListTile(
                  title: Text(account['xm']?.toString() ?? '学生'),
                  subtitle: Text(
                    [
                      if (account['xh'] != null) '学号 ${account['xh']}',
                      if (account['zymc'] != null) account['zymc'].toString(),
                      if (account['bjmc'] != null) account['bjmc'].toString(),
                    ].join('  ·  '),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).pop(account),
                );
              },
            ),
          ),
        );
        if (!mounted || selected == null) return;
        await widget.service.selectStudent(selected);
      }

      final unpaid = await widget.service.getMyNotices(status: 'unpaid');
      final paid = await widget.service.getAllPaidNotices();

      if (!mounted) return;
      widget.onSuccess(unpaid, paid);
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('学费账单已刷新'),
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
                '刷新财务账单',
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
            '姓名：${widget.name}，请输入图片验证码快速刷新应缴与已缴数据。',
            style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _captcha,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  onSubmitted: (_) => _loading ? null : _submit(),
                  decoration: const InputDecoration(
                    labelText: '验证码',
                    hintText: '输入图形验证码',
                    prefixIcon: Icon(Icons.shield_outlined),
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
