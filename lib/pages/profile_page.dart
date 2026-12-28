import '../services/local_campus_bridge.dart';
import '../services/local_avatar_store.dart';
import 'dart:io';

import 'package:image_picker/image_picker.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/campus_api_provider.dart';
import '../services/app_cookie_manager.dart';
import '../services/agent_settings_store.dart';
import '../services/agent_conversation_store.dart';
import '../services/agent_memory_store.dart';
import '../services/secure_storage_helper.dart';
import 'about_page.dart';
import 'avatar_crop_page.dart';
import '../widgets/top_fade_scroll_view.dart';
import 'help_feedback_page.dart';
import 'settings_page.dart';
import 'student_info_page.dart';

class ProfilePage extends StatefulWidget {
  final String? realName;
  final String? avatarUrl;
  final String? localAvatarPath;
  final String? studentId;
  final VoidCallback onLogout;
  final bool isLoggedIn;
  final VoidCallback? onLogin;

  const ProfilePage({
    super.key,
    this.realName,
    this.avatarUrl,
    this.localAvatarPath,
    this.studentId,
    required this.onLogout,
    this.isLoggedIn = true,
    this.onLogin,
  });

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _avatarPicker = ImagePicker();
  final _localAvatarStore = LocalAvatarStore();
  String? _localAvatarPath;
  @override
  void initState() {
    super.initState();
    _localAvatarPath = widget.localAvatarPath;
  }

  Future<void> _pickLocalAvatar() async {
    try {
      final image = await _avatarPicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 96,
      );
      if (image == null || !mounted) return;
      final bytes = await Navigator.of(context).push<List<int>>(
        MaterialPageRoute(
          builder: (_) => AvatarCropPage(imagePath: image.path),
        ),
      );
      if (bytes == null || !mounted) return;
      final path = await _localAvatarStore.saveBytes(bytes);
      if (mounted) setState(() => _localAvatarPath = path);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法设置头像，请检查图片权限或更换图片')));
    }
  }

  Future<void> _restoreDefaultAvatar() async {
    await _localAvatarStore.clear();
    if (mounted) setState(() => _localAvatarPath = null);
  }

  Future<void> _handleLogout(BuildContext context) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final agentSettings = container.read(agentSettingsProvider);
    final conversations = container.read(agentConversationsProvider);
    final memories = container.read(agentMemoriesProvider);
    final api = container.read(campusApiProvider);
    await localCampusApiSession.stop();
    await api.logout(clearCredentials: true);
    await api.campusCard.clearSession();
    try {
      await agentSettings.clear();
    } catch (_) {
      // 内存中已关闭 Agent；后续 clearAll 再清理设备凭据。
    }
    final storage = SecureStorageHelper();
    try {
      await conversations.clear();
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('聊天记录清除失败，请在 Agent 历史中重试删除')),
        );
      }
    }
    try {
      await memories.clear();
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Agent 记忆清除失败，请在设置中重试')));
      }
    }
    await storage.clearAll();
    await container.read(campusApiProvider).electricity.clearAllSavedRooms();
    try {
      await container.read(appCookieManagerProvider).clearAllCookies();
    } catch (_) {}
    widget.onLogout();
    if (context.mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final displayAvatarPath = _localAvatarPath?.isNotEmpty == true
        ? _localAvatarPath
        : widget.avatarUrl;
    final hasAvatar = displayAvatarPath != null && displayAvatarPath.isNotEmpty;
    final displayName = !widget.isLoggedIn
        ? '未登录'
        : widget.realName?.trim().isNotEmpty == true
        ? widget.realName!
        : '校园用户';
    final displayStudentId = widget.studentId?.trim().isNotEmpty == true
        ? widget.studentId!
        : '暂未获取';

    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(title: const Text('个人中心'), centerTitle: false),
      body: TopFadeScrollView(
        topInset: topInset,
        child: ListView(
          padding: EdgeInsets.fromLTRB(20, topInset + 12, 20, 28),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: colors.outlineVariant),
              ),
              child: Semantics(
                button: widget.isLoggedIn,
                label: '查看学籍个人信息',
                child: InkWell(
                  key: const ValueKey('profile-student-info-card'),
                  borderRadius: BorderRadius.circular(24),
                  onTap: widget.isLoggedIn
                      ? () {
                          Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => StudentInfoPage(
                                realName: widget.realName,
                                studentId: widget.studentId,
                              ),
                            ),
                          );
                        }
                      : null,
                  child: Row(
                    children: [
                      Semantics(
                        button: true,
                        label: '更换本地头像',
                        child: InkWell(
                          key: const ValueKey('profile-avatar-button'),
                          customBorder: const CircleBorder(),
                          onTap: _pickLocalAvatar,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              CircleAvatar(
                                radius: 30,
                                backgroundColor: colors.primaryContainer,
                                backgroundImage: hasAvatar
                                    ? FileImage(File(displayAvatarPath))
                                    : null,
                                child: hasAvatar
                                    ? null
                                    : Icon(
                                        Icons.person_outline_rounded,
                                        size: 30,
                                        color: colors.onPrimaryContainer,
                                      ),
                              ),
                              Positioned(
                                right: -2,
                                bottom: -2,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: colors.primary,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: colors.surfaceContainerLowest,
                                      width: 2,
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(4),
                                    child: Icon(
                                      Icons.edit_rounded,
                                      size: 12,
                                      color: colors.onPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              displayName,
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: colors.onSurface,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              widget.isLoggedIn
                                  ? '学号 $displayStudentId'
                                  : '登录后使用校园服务，设置无需登录',
                              style: TextStyle(
                                fontSize: 14,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            if (_localAvatarPath != null) ...[
                              Text(
                                '本地头像正在覆盖学习通头像',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                              TextButton.icon(
                                onPressed: _restoreDefaultAvatar,
                                icon: const Icon(
                                  Icons.restart_alt_rounded,
                                  size: 17,
                                ),
                                label: Text(
                                  widget.avatarUrl?.isNotEmpty == true
                                      ? '使用学习通头像'
                                      : '移除本地头像',
                                ),
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 28),
            Text(
              '账户与服务',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: colors.onSurface,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: colors.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: colors.outlineVariant),
              ),
              child: Column(
                children: [
                  _ProfileMenuItem(
                    icon: Icons.settings_outlined,
                    title: '设置',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const SettingsPage(),
                        ),
                      );
                    },
                  ),
                  Divider(height: 1, indent: 60, color: colors.outlineVariant),
                  _ProfileMenuItem(
                    icon: Icons.info_outline_rounded,
                    title: '关于应用',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const AboutPage()),
                      );
                    },
                  ),
                  Divider(height: 1, indent: 60, color: colors.outlineVariant),
                  _ProfileMenuItem(
                    icon: Icons.help_outline_rounded,
                    title: '帮助与反馈',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const HelpFeedbackPage(),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 36),
            OutlinedButton.icon(
              onPressed: widget.isLoggedIn
                  ? () => _handleLogout(context)
                  : widget.onLogin,
              icon: Icon(
                widget.isLoggedIn ? Icons.logout_rounded : Icons.login_rounded,
                size: 19,
              ),
              label: Text(widget.isLoggedIn ? '退出登录' : '登录校园账号'),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.error,
                side: BorderSide(color: colors.error.withValues(alpha: 0.45)),
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

class _ProfileMenuItem extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  const _ProfileMenuItem({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        leading: Icon(icon, color: colors.onSurfaceVariant, size: 22),
        title: Text(
          title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: colors.onSurface,
          ),
        ),
        trailing: Icon(
          Icons.chevron_right_rounded,
          size: 20,
          color: colors.onSurfaceVariant,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 3),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        onTap: onTap,
      ),
    );
  }
}
