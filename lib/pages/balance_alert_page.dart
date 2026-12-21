import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../widgets/top_fade_scroll_view.dart';
import '../services/balance_insights_service.dart';

class BalanceAlertPage extends StatefulWidget {
  const BalanceAlertPage({super.key});

  @override
  State<BalanceAlertPage> createState() => _BalanceAlertPageState();
}

class _BalanceAlertPageState extends State<BalanceAlertPage> {
  final _service = BalanceInsightsService.instance;
  final _threshold = TextEditingController();
  String? _user;
  bool _enabled = false;
  bool _loading = true;
  bool _saving = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _threshold.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final account = await _service.account();
      if (account == null) {
        if (mounted) {
          setState(() {
            _user = null;
            _loading = false;
          });
        }
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final currentAccount = await _service.account();
      if (!mounted) return;
      if (currentAccount != account) {
        setState(() {
          _loading = false;
          _loadError = '账号已切换，请重试';
        });
        return;
      }
      setState(() {
        _user = account;
        _enabled = prefs.getBool('balance_alert_${account}_enabled') ?? false;
        _threshold.text =
            (prefs.getDouble('balance_alert_${account}_threshold') ?? 20)
                .toStringAsFixed(2);
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = '余额预警设置读取失败，请重试';
        });
      }
    }
  }

  Future<void> _save(bool value) async {
    if (_saving || _user == null) return;
    final amount = _service.parseAmount(_threshold.text);
    if (amount == null || amount < 0 || amount > 1000000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请输入有效的预警金额（0–1000000 元，最多两位小数）')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final currentAccount = await _service.account();
      if (!mounted) return;
      if (currentAccount != _user) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('账号已切换，请重新打开余额预警页面')));
        return;
      }
      if (value && !_enabled) {
        var granted = false;
        try {
          granted = await _service.requestPermission();
        } catch (_) {}
        if (!mounted) return;
        if (!granted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('未获得通知权限，请在系统设置中允许通知')));
          return;
        }
      }

      final accountBeforeSave = await _service.account();
      if (!mounted) return;
      if (accountBeforeSave != _user) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('账号已切换，请重新打开余额预警页面')));
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      final oldThreshold =
          prefs.getDouble('balance_alert_${_user}_threshold') ?? 20;
      final settingsSaved =
          await prefs.setDouble('balance_alert_${_user}_threshold', amount) &&
          await prefs.setBool('balance_alert_${_user}_enabled', value);
      if (!settingsSaved) throw StateError('Could not persist alert settings');
      if (oldThreshold != amount || _enabled != value) {
        final reset = await prefs.setBool('balance_alert_${_user}_sent', false);
        if (!reset) throw StateError('Could not reset alert state');
      }
      if (!mounted) return;
      setState(() => _enabled = value);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('预警设置已保存，下次刷新余额时检查')));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('保存失败，请检查存储空间后重试')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('校园卡余额预警')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 40,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(height: 12),
                  Text(_loadError!, textAlign: TextAlign.center),
                  TextButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('重试'),
                  ),
                ],
              ),
            )
          : _user == null
          ? const Center(child: Text('请先登录校园账号'))
          : TopFadeScrollView(
              topInset: topInset,
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, topInset + 8, 16, 16),
                children: [
                  SwitchListTile(
                    title: const Text('开启余额预警'),
                    subtitle: const Text('打开概览或刷新校园卡时检查，不会在后台自动查询'),
                    value: _enabled,
                    onChanged: _saving ? null : _save,
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _threshold,
                          readOnly: _saving,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: '预警额度（元）',
                            helperText: '余额小于或等于该额度时提醒',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      FilledButton(
                        onPressed: _saving ? null : () => _save(_enabled),
                        child: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('保存'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
    );
  }
}
