import 'dart:io';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/campus_api_provider.dart';
import '../services/student_info_cache_store.dart';

class StudentInfoPage extends ConsumerStatefulWidget {
  const StudentInfoPage({
    super.key,
    this.realName,
    this.studentId,
    this.avatarUrl,
    this.localAvatarPath,
  });

  final String? realName;
  final String? studentId;
  final String? avatarUrl;
  final String? localAvatarPath;

  @override
  ConsumerState<StudentInfoPage> createState() => _StudentInfoPageState();
}

class _StudentInfoPageState extends ConsumerState<StudentInfoPage> {
  final _cache = StudentInfoCacheStore();
  StudentProfile? _profile;
  bool _loading = true;
  bool _refreshing = false;
  bool _failed = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_loadCachedOrFetch);
  }

  Future<void> _loadCachedOrFetch() async {
    final expectedId = widget.studentId?.trim() ?? '';
    final cached = await _cache.read(expectedId);
    if (!mounted) return;
    if (cached != null && _matchesAccount(cached.profile)) {
      setState(() {
        _profile = cached.profile;
        _loading = false;
        _failed = false;
      });
      return;
    }
    await _fetchProfile();
  }

  bool _matchesAccount(StudentProfile profile) {
    final expectedId = widget.studentId?.trim();
    final expectedName = widget.realName?.trim();
    return expectedId != null &&
        expectedId.isNotEmpty &&
        profile.studentId.trim() == expectedId &&
        (expectedName == null ||
            expectedName.isEmpty ||
            profile.name.trim().isEmpty ||
            profile.name.trim() == expectedName);
  }

  Future<void> _fetchProfile() async {
    final request = ++_request;
    setState(() {
      _loading = _profile == null;
      _refreshing = _profile != null;
      _failed = false;
    });
    try {
      final profile = await ref
          .read(campusApiProvider)
          .studentProfile
          .fetchStudentProfile();
      if (!mounted || request != _request) return;
      if (!_matchesAccount(profile)) {
        setState(() {
          _failed = true;
          _loading = false;
          _refreshing = false;
        });
        return;
      }
      setState(() {
        _profile = profile;
        _loading = false;
        _refreshing = false;
        _failed = false;
      });
      await _cache.write(profile);
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _failed = true;
        _loading = false;
        _refreshing = false;
      });
    }
  }

  String _value(String? value) =>
      value == null || value.trim().isEmpty ? '暂无' : value.trim();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final profile = _profile;
    return Scaffold(
      appBar: AppBar(
        title: const Text('学籍个人信息'),
        actions: [
          IconButton(
            key: const ValueKey('student-info-refresh'),
            tooltip: '刷新',
            onPressed: _refreshing || _loading ? null : _fetchProfile,
            icon: _refreshing
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? _buildLoading(colors)
          : profile == null
          ? _buildError(colors)
          : RefreshIndicator(
              onRefresh: _fetchProfile,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 36),
                children: [
                  _buildIdentity(profile, colors),
                  if (_refreshing) ...[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(minHeight: 2),
                  ],
                  if (_failed) ...[
                    const SizedBox(height: 12),
                    _buildUpdateNotice(colors),
                  ],
                  const SizedBox(height: 32),
                  _buildSection(
                    context,
                    title: '基本信息',
                    fields: [
                      ('学号', profile.studentId),
                      ('性别', profile.gender),
                      ('出生日期', profile.dateBirth),
                    ],
                  ),
                  const SizedBox(height: 28),
                  _buildSection(
                    context,
                    title: '培养信息',
                    fields: [
                      ('学院', profile.academy),
                      ('专业', profile.majorName),
                      ('班级', profile.className),
                      ('学历层次', profile.trainingLevel),
                      ('年级', profile.inGrade),
                    ],
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildIdentity(StudentProfile profile, ColorScheme colors) {
    final avatarPath = widget.localAvatarPath?.isNotEmpty == true
        ? widget.localAvatarPath
        : widget.avatarUrl;
    final hasAvatar = avatarPath?.isNotEmpty == true;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 24),
      child: Row(
        children: [
          Semantics(
            image: true,
            label: '${_value(profile.name)}头像',
            child: CircleAvatar(
              radius: 30,
              backgroundColor: colors.primaryContainer,
              backgroundImage: hasAvatar ? FileImage(File(avatarPath!)) : null,
              child: hasAvatar
                  ? null
                  : Icon(
                      Icons.person_outline_rounded,
                      size: 30,
                      color: colors.onPrimaryContainer,
                    ),
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _value(profile.name),
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSection(
    BuildContext context, {
    required String title,
    required List<(String, String?)> fields,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(child: Divider(color: colors.outlineVariant)),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 520 ? 2 : 1;
            const gap = 20.0;
            final itemWidth =
                (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: 4,
              children: [
                for (final field in fields)
                  SizedBox(
                    width: itemWidth,
                    child: _buildField(field.$1, field.$2, colors),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildField(String label, String? value, ColorScheme colors) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _value(value),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.onSurface,
                fontSize: 16,
                height: 1.35,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 11),
            Divider(
              height: 1,
              color: colors.outlineVariant.withValues(alpha: .6),
            ),
          ],
        ),
      );

  Widget _buildLoading(ColorScheme colors) => ListView(
    physics: const NeverScrollableScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
    children: [
      const LinearProgressIndicator(minHeight: 2),
      const SizedBox(height: 24),
      _skeleton(colors, height: 76),
      const SizedBox(height: 34),
      _skeleton(colors, height: 28),
      const SizedBox(height: 14),
      _skeleton(colors, height: 58),
      const SizedBox(height: 8),
      _skeleton(colors, height: 58),
      const SizedBox(height: 8),
      _skeleton(colors, height: 58),
    ],
  );

  Widget _skeleton(ColorScheme colors, {required double height}) => Container(
    height: height,
    decoration: BoxDecoration(
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(4),
    ),
  );

  Widget _buildUpdateNotice(ColorScheme colors) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
    decoration: BoxDecoration(
      color: colors.errorContainer.withValues(alpha: .55),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      children: [
        Icon(
          Icons.cloud_off_outlined,
          size: 17,
          color: colors.onErrorContainer,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '暂时无法连接学校系统，显示的是本机保存的信息。',
            style: TextStyle(fontSize: 12, color: colors.onErrorContainer),
          ),
        ),
      ],
    ),
  );

  Widget _buildError(ColorScheme colors) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.cloud_off_outlined,
            size: 36,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(height: 14),
          Text(
            '学籍信息暂时无法加载，请检查网络后重试。',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('student-info-retry'),
            onPressed: _fetchProfile,
            child: const Text('重试'),
          ),
        ],
      ),
    ),
  );
}
