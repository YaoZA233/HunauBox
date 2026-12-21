import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/local_http_api.dart';

import '../providers/campus_api_provider.dart';
import '../services/local_campus_bridge.dart';
import '../services/secure_storage_helper.dart';
import '../widgets/top_fade_scroll_view.dart';

class LocalCampusApiPage extends ConsumerStatefulWidget {
  const LocalCampusApiPage({super.key});
  @override
  ConsumerState<LocalCampusApiPage> createState() => _LocalCampusApiPageState();
}

class _LocalCampusApiPageState extends ConsumerState<LocalCampusApiPage> {
  LocalCampusHttpApi? _api;
  bool _busy = false;

  Future<void> _start() async {
    setState(() => _busy = true);
    try {
      final username = await SecureStorageHelper().getUsername();
      if (username == null || username.isEmpty) throw StateError('请先登录校园账号');
      if (!mounted) return;
      final api = await localCampusApiSession.start(
        ref.read(campusApiProvider),
      );
      if (mounted) setState(() => _api = api);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('无法启动本地接口，请确认已登录后重试')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    setState(() {
      _busy = true;
      _api = null;
    });
    await localCampusApiSession.stop();
    if (mounted) setState(() => _busy = false);
  }

  @override
  void dispose() {
    unawaited(localCampusApiSession.stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('本地校园接口')),
      body: TopFadeScrollView(
        topInset: topInset,
        child: ListView(
          padding: EdgeInsets.fromLTRB(20, topInset + 20, 20, 20),
          children: [
            const Text(
              '这个功能让同一台设备上你信任的其他程序读取部分校园数据，例如课程、成绩、空教室和电费。其他程序不用重复实现学校登录和数据解析。',
            ),
            const SizedBox(height: 12),
            const Text('平时使用本 App 不需要开启。接口只在本机运行，关闭本页面或退出登录后会停止。'),
            const SizedBox(height: 16),
            if (_api case final api?) ...[
              const Text('本机地址'),
              SelectableText('http://127.0.0.1:${api.port}'),
              const SizedBox(height: 12),
              const Text('访问令牌（请勿分享给不可信应用）'),
              SelectableText(api.accessToken),
              const SizedBox(height: 12),
              const Text(
                '在同一设备的浏览器打开本机地址，可输入令牌试用只读查询；其他本机程序也可通过 Authorization 请求头携带令牌访问。跨站网页不可访问。',
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : (_api == null ? _start : _stop),
              child: Text(_api == null ? '启动本地接口' : '停止本地接口'),
            ),
          ],
        ),
      ),
    );
  }
}
