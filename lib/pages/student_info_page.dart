import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/campus_api_provider.dart';

class StudentInfoPage extends ConsumerStatefulWidget {
  const StudentInfoPage({super.key, this.realName, this.studentId});
  final String? realName;
  final String? studentId;
  @override
  ConsumerState<StudentInfoPage> createState() => _StudentInfoPageState();
}

class _StudentInfoPageState extends ConsumerState<StudentInfoPage> {
  StudentProfile? _profile;
  bool _loading = true;
  bool _failed = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_load);
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _failed = false;
      _profile = null;
    });
    try {
      final profile = await ref
          .read(campusApiProvider)
          .studentProfile
          .fetchStudentProfile();
      if (!mounted || request != _request) return;
      final expectedId = widget.studentId?.trim();
      final expectedName = widget.realName?.trim();
      if (expectedId == null ||
          expectedId.isEmpty ||
          profile.studentId.trim() != expectedId ||
          (expectedName != null &&
              expectedName.isNotEmpty &&
              profile.name.trim().isNotEmpty &&
              profile.name.trim() != expectedName)) {
        setState(() {
          _failed = true;
          _loading = false;
        });
        return;
      }
      setState(() {
        _profile = profile;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  String _value(String? value) =>
      value == null || value.trim().isEmpty ? '暂无' : value.trim();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final p = _profile;
    final rows = <MapEntry<String, String?>>[
      MapEntry('学号', p?.studentId),
      MapEntry('姓名', p?.name),
      MapEntry('性别', p?.gender),
      MapEntry('出生日期', p?.dateBirth),
      MapEntry('班级', p?.className),
      MapEntry('专业', p?.majorName),
      MapEntry('学院', p?.academy),
      MapEntry('学历层次', p?.trainingLevel),
      MapEntry('年级', p?.inGrade),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('学籍个人信息'),
        actions: [
          IconButton(
            key: const ValueKey('student-info-refresh'),
            tooltip: '刷新',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _failed
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('学籍信息暂时无法加载，请稍后重试。'),
                  const SizedBox(height: 12),
                  FilledButton(
                    key: const ValueKey('student-info-retry'),
                    onPressed: _load,
                    child: const Text('重试'),
                  ),
                ],
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                children: [
                  for (final row in rows)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 16,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerLowest,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: colors.outlineVariant),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 72,
                              child: Text(
                                row.key,
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Text(
                                _value(row.value),
                                textAlign: TextAlign.end,
                                style: TextStyle(
                                  color: colors.onSurface,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
