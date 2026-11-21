import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/secure_storage_helper.dart';
import '../services/tuition_payment_service.dart';
import '../widgets/campus_loading_mark.dart';

class TuitionPaymentPage extends StatefulWidget {
  const TuitionPaymentPage({super.key});

  @override
  State<TuitionPaymentPage> createState() => _TuitionPaymentPageState();
}

class _TuitionPaymentPageState extends State<TuitionPaymentPage> {
  final _idCard = TextEditingController();
  final _name = TextEditingController();
  final _captcha = TextEditingController();
  final _service = TuitionPaymentService();
  Uint8List? _captchaImage;
  String? _captchaId;
  String? _error;
  bool _loading = false;
  bool _captchaLoading = false;
  bool _queried = false;
  List<Map<String, dynamic>> _items = const [];

  @override
  void initState() {
    super.initState();
    _loadIdentity();
    _refreshCaptcha();
  }

  Future<void> _loadIdentity() async {
    final storage = SecureStorageHelper();
    final idCard = await storage.getTuitionIdCard();
    final name = await storage.getTuitionName();
    if (!mounted) return;
    if (idCard != null) _idCard.text = idCard;
    if (name != null) _name.text = name;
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
      if (id == null || id.isEmpty) throw Exception('验证码标识缺失，请稍后重试');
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
    if (_idCard.text.trim().isEmpty ||
        _name.text.trim().isEmpty ||
        _captcha.text.trim().isEmpty ||
        _captchaId == null) {
      setState(() => _error = '请填写身份证号、姓名和图片验证码');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _loading = true;
      _error = null;
      _queried = false;
      _items = const [];
    });
    try {
      final storage = SecureStorageHelper();
      await storage.saveTuitionIdCard(_idCard.text.trim());
      await storage.saveTuitionName(_name.text.trim());
      final response = await _service.queryStudent(
        idCard: _idCard.text,
        name: _name.text,
        captchaId: _captchaId!,
        captchaCode: _captcha.text,
      );
      if (!mounted) return;
      setState(() => _queried = true);
      try {
        final items = await _service.getMyNotices(status: 'unpaid');
        if (mounted) setState(() => _items = items);
      } catch (error) {
        final fallback = _itemsFromResponse(response);
        if (mounted) {
          setState(() {
            _items = fallback;
            _error = '身份核验成功，但待缴项目暂时无法读取：${_message(error)}';
          });
        }
      }
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
      if (_isSessionError(error)) await _refreshCaptcha();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  static List<Map<String, dynamic>> _itemsFromResponse(
    Map<String, dynamic> response,
  ) {
    for (final key in const ['data', 'noticeList', 'myNoticeList', 'list']) {
      final value = response[key];
      if (value is List) {
        return value.whereType<Map>().map(Map<String, dynamic>.from).toList();
      }
    }
    return const [];
  }

  static bool _isSessionError(Object error) {
    final text = error.toString();
    return text.contains('会话') ||
        text.contains('200411') ||
        text.contains('验证码');
  }

  static String _message(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  @override
  void dispose() {
    _idCard.dispose();
    _name.dispose();
    _captcha.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('学费与学杂费')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
        children: [
          Text(
            '费用查询',
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 7),
          Text(
            '使用身份证、姓名和图片验证码连接湖南农业大学财务平台。',
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 24),
          TextField(
            controller: _idCard,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: '身份证号',
              prefixIcon: Icon(Icons.badge_outlined),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            decoration: const InputDecoration(
              labelText: '姓名',
              prefixIcon: Icon(Icons.person_outline),
            ),
          ),
          const SizedBox(height: 12),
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
                tooltip: '刷新验证码',
                onPressed: _captchaLoading ? null : _refreshCaptcha,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (_error != null) ...[
            _ErrorBanner(message: _error!, onRefresh: _refreshCaptcha),
            const SizedBox(height: 14),
          ],
          FilledButton.icon(
            onPressed: _loading ? null : _query,
            icon: _loading
                ? const CampusLoadingMark(size: 18, color: Colors.white)
                : const Icon(Icons.search_rounded),
            label: Text(_loading ? '正在查询学校平台' : '查询应缴费用'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
          ),
          const SizedBox(height: 28),
          Row(
            children: [
              Text(
                '待缴项目',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              if (_queried)
                Text(
                  _items.isEmpty ? '暂无待缴' : '${_items.length} 项',
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CampusLoadingMark(size: 32),
              ),
            )
          else if (!_queried)
            Text(
              '完成身份核验后，这里会显示学校返回的待缴项目。',
              style: TextStyle(color: colors.onSurfaceVariant),
            )
          else if (_items.isEmpty)
            Text(
              '学校平台已完成身份核验，当前没有待缴项目。',
              style: TextStyle(color: colors.onSurfaceVariant),
            )
          else
            ..._items.map((item) => _FeeItem(item: item)),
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
              tooltip: '刷新验证码',
              onPressed: onRefresh,
              icon: Icon(Icons.refresh_rounded, color: colors.onErrorContainer),
            ),
        ],
      ),
    );
  }
}

class _FeeItem extends StatelessWidget {
  const _FeeItem({required this.item});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final title =
        (item['sflxmc'] ??
                item['sfxmmc'] ??
                item['sfxmMc'] ??
                item['name'] ??
                '缴费项目')
            .toString();
    final amount =
        (item['dueAmt'] ??
                item['jfdx'] ??
                item['amount'] ??
                item['sfxmje'] ??
                '')
            .toString();
    final subtitle = (item['sfndmc'] ?? item['sfxmdm'] ?? '学校财务平台').toString();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(15, 13, 15, 13),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(Icons.receipt_long_outlined, color: colors.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (amount.isNotEmpty)
            Text(
              '¥$amount',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
        ],
      ),
    );
  }
}
