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
import '../widgets/campus_card_payment_sheet.dart';
import '../widgets/campus_loading_mark.dart';
import 'campus_card_bill_page.dart';

class CampusCardRechargePage extends ConsumerStatefulWidget {
  const CampusCardRechargePage({super.key});

  @override
  ConsumerState<CampusCardRechargePage> createState() =>
      _CampusCardRechargePageState();
}

class _CampusCardRechargePageState
    extends ConsumerState<CampusCardRechargePage> {
  final _logger = AppLogger.instance;
  final TextEditingController _amountController = TextEditingController();

  CampusCardInfo? _info;
  bool _isLoading = true;
  bool _isRefreshing = false;
  String? _refreshError;
  DateTime? _updatedAt;
  String? _error;

  double? _selectedAmount;
  final List<double> _presetAmounts = [10, 30, 50, 100, 200, 500];
  PaymentMethod _paymentMethod = PaymentMethod.wechat;

  @override
  void initState() {
    super.initState();
    _restoreAndRefresh();
  }

  Future<void> _restoreAndRefresh() async {
    final card = ref.read(campusApiProvider).campusCard;
    final cached = card.cachedInfo ?? await card.getStoredCardInfo();
    if (!mounted) return;
    if (cached != null) {
      setState(() {
        _info = cached;
        _isLoading = false;
      });
    }
    if (mounted) await _loadInfo();
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _loadInfo() async {
    if (_isRefreshing) return;
    setState(() {
      _isLoading = _info == null;
      _isRefreshing = true;
      _error = null;
      _refreshError = null;
    });
    try {
      final card = ref.read(campusApiProvider).campusCard;
      final insights = BalanceInsightsService.instance;
      final accountSnapshot = insights.account();
      final info = await card.fetchRechargeInfo(forceRefresh: true);
      unawaited(
        insights
            .recordCard(info.balance, accountSnapshot: accountSnapshot)
            .catchError((Object _) {}),
      );
      if (mounted) {
        setState(() {
          _info = info;
          _updatedAt = DateTime.now();
          _isLoading = false;
        });
      }
    } catch (e) {
      _logger.e('Failed to load recharge info: $e');
      if (mounted) {
        setState(() {
          if (_info == null) _error = e.toString();
          _refreshError = '更新失败，显示上次余额';
          _isLoading = false;
        });
      }
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  void _handlePresetAmountSelect(double amount) {
    setState(() {
      _selectedAmount = amount;
      _amountController.text = amount.toStringAsFixed(0);
    });
  }

  Future<void> _handleRecharge(PaymentMethod method) async {
    final amountText = _amountController.text.trim();
    final amount = int.tryParse(amountText);

    if (amount == null || amount < 1 || amount > 1000) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请输入 1–1000 元的整数金额')));
      return;
    }

    if (_info == null) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => CampusCardPaymentSheet(
        amount: amountText,
        merchantName: '校园卡充值',
        info: _info!,
        paymentMethod: method,
      ),
    ).then((_) {
      if (mounted) _loadInfo();
    });
  }

  @override
  Widget build(BuildContext context) {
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
        _info != null && amount != null && amount >= 1 && amount <= 1000;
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
            title: const Text('校园卡充值'),
            backgroundColor: Colors.transparent,
            scrolledUnderElevation: 0,
            actions: [
              IconButton(
                tooltip: '刷新余额',
                onPressed: _isRefreshing ? null : _loadInfo,
                icon: const Icon(Icons.refresh_rounded),
              ),
              IconButton(
                tooltip: '校园卡账单',
                icon: const Icon(Icons.receipt_long_outlined),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const CampusCardBillPage()),
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: _isLoading
              ? const Center(child: CampusLoadingMark(size: 36))
              : _error != null
              ? _RechargeError(message: _error!, onRetry: _loadInfo)
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.credit_card_outlined,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _info?.name ?? '校园卡',
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w600),
                                ),
                                Text(
                                  '卡号 ${_info?.idserial ?? '---'}',
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: colors.onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      Text(
                        '当前可用余额',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '¥ ${_info?.balance ?? '0.00'}',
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
                              _refreshError ??
                                  (_updatedAt == null
                                      ? '余额尚未更新'
                                      : '更新于 ${_updatedAt!.month}/${_updatedAt!.day} ${_updatedAt!.hour.toString().padLeft(2, '0')}:${_updatedAt!.minute.toString().padLeft(2, '0')}'),
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: colors.onSurfaceVariant),
                            ),
                          ),
                          if (_isRefreshing)
                            const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      Divider(
                        color: colors.outlineVariant.withValues(alpha: .75),
                      ),
                      const SizedBox(height: 18),
                      _SectionHeading(title: '充值金额', trailing: '单次 1–1000 元'),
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
                        itemBuilder: (context, index) {
                          final value = _presetAmounts[index];
                          return _AmountOption(
                            amount: value,
                            selected: _selectedAmount == value,
                            onTap: () => _handlePresetAmountSelect(value),
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _amountController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: _rechargeInputDecoration(
                          context,
                          label: '自定义金额',
                          hint: '输入整数金额',
                        ),
                        onChanged: (_) =>
                            setState(() => _selectedAmount = null),
                      ),
                      const SizedBox(height: 24),
                      Divider(
                        color: colors.outlineVariant.withValues(alpha: .75),
                      ),
                      const SizedBox(height: 18),
                      _SectionHeading(title: '支付方式'),
                      const SizedBox(height: 8),
                      _PaymentMethodCard(
                        selected: _paymentMethod == PaymentMethod.wechat,
                        icon: SvgPicture.string(
                          kWechatSvg,
                          width: 21,
                          height: 21,
                        ),
                        title: '微信支付',
                        subtitle: '使用微信完成付款',
                        onTap: () => setState(
                          () => _paymentMethod = PaymentMethod.wechat,
                        ),
                      ),
                      _PaymentMethodCard(
                        selected: _paymentMethod == PaymentMethod.alipay,
                        icon: SvgPicture.string(
                          kAlipaySvg,
                          width: 21,
                          height: 21,
                        ),
                        title: '支付宝',
                        subtitle: '使用支付宝完成付款',
                        onTap: () => setState(
                          () => _paymentMethod = PaymentMethod.alipay,
                        ),
                      ),
                    ],
                  ),
                ),
          bottomNavigationBar: _info == null || _error != null
              ? null
              : SafeArea(
                  top: false,
                  child: Container(
                    color: colors.surface.withValues(alpha: .72),
                    padding: const EdgeInsets.fromLTRB(24, 10, 24, 12),
                    child: FilledButton(
                      onPressed: canRecharge
                          ? () => _handleRecharge(_paymentMethod)
                          : null,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: Text(
                        canRecharge ? '确认充值  ¥${amount.toString()}' : '选择充值金额',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  InputDecoration _rechargeInputDecoration(
    BuildContext context, {
    required String label,
    required String hint,
  }) {
    final colors = Theme.of(context).colorScheme;
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixText: '¥ ',
      suffixText: '元',
      filled: true,
      fillColor: colors.surfaceContainerLow,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: colors.primary, width: 2),
      ),
    );
  }
}

class _AmountOption extends StatelessWidget {
  const _AmountOption({
    required this.amount,
    required this.selected,
    required this.onTap,
  });
  final double amount;
  final bool selected;
  final VoidCallback onTap;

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

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, this.trailing});
  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const Spacer(),
        if (trailing != null)
          Text(
            trailing!,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
      ],
    );
  }
}

class _PaymentMethodCard extends StatelessWidget {
  const _PaymentMethodCard({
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
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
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

class _RechargeError extends StatelessWidget {
  const _RechargeError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.credit_card_off_outlined, size: 36, color: colors.error),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }
}
