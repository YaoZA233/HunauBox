import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../models/app_version.dart';
import '../widgets/campus_records_ui.dart';
import '../widgets/top_fade_scroll_view.dart';

class HelpFeedbackPage extends StatefulWidget {
  const HelpFeedbackPage({super.key});

  @override
  State<HelpFeedbackPage> createState() => _HelpFeedbackPageState();
}

typedef _Question = ({String title, String answer});

class _HelpFeedbackPageState extends State<HelpFeedbackPage> {
  static const _email = 'yaozhengan7@gmail.com';
  static const Map<String, List<_Question>> _topics = {
    '账号与同步': [
      (title: '在哪里登录校园账号？', answer: '点击首页右上角头像。课表、成绩、作业、通知和校园服务登录后才能同步。'),
      (
        title: '课表或作业同步失败怎么办？',
        answer: '先确认账号仍处于登录状态，再检查网络。作业和通知可以下拉刷新；课表可从右上角菜单重新导入。教务系统繁忙时稍后再试。',
      ),
      (title: '怎么调整首页的常用入口？', answer: '在设置的快捷入口中调整常用服务。首页的课程、余额等内容也可点击进入对应功能。'),
    ],
    '课表与提醒': [
      (
        title: '怎样切换周次或查找课程？',
        answer: '周视图可左右滑动或点箭头换周；日视图可点日期或打开日历。右上角菜单中的「本学期课程」可按课程、老师或教室搜索。',
      ),
      (
        title: '怎样临时调课或停课？',
        answer:
            '长按课程可带入该课程与来源周次，也可从「课表功能」打开临时调课。支持按日期、单周、批量周次或多门课程调整。勾选不上课只隐藏对应安排，不会删除原始课表。',
      ),
      (
        title: '怎样导出或备份课表？',
        answer: '在「课表功能」选择「导出 ICS」用于日历，或选择「备份课表（可恢复）」保存可重新导入本应用的备份。',
      ),
      (
        title: '为什么首页和课表显示不同？',
        answer: '首页显示当前时间附近的课程，周视图显示整周。临时调课后两处都会按新安排计算；课程提醒也会按新时间重新安排。',
      ),
      (title: '在哪里开启课程提醒？', answer: '在通知页或设置中打开课程提醒，按系统提示授予通知权限。'),
    ],
    '作业与 Agent': [
      (
        title: '怎样查看待做和已完成的作业？',
        answer: '作业页按待处理和已完成分类，也能按课程、标题、备注搜索。点学习通作业可打开详情，手动添加的作业保存在本地。',
      ),
      (
        title: '怎样开启和使用 Agent？',
        answer:
            '在设置 → Agent 中填写兼容 Chat Completions 的 API 地址、密钥和模型名。配置保存在本机。可以问「今天还有哪几节课？分别在哪间教室？」',
      ),
      (
        title: 'Agent 没有回复或提示配置错误？',
        answer: '核对 API 地址的协议与路径、模型名及密钥是否有效。修改后重新进入 Agent 再试；反馈时不要附上任何密钥。',
      ),
    ],
  };

  final _search = TextEditingController();
  late final Future<PackageInfo> _package = PackageInfo.fromPlatform();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final matches = {
      for (final entry in _topics.entries)
        entry.key: entry.value
            .where(
              (item) => '${entry.key} ${item.title} ${item.answer}'
                  .toLowerCase()
                  .contains(_query),
            )
            .toList(),
    };
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('帮助与反馈'),
        forceMaterialTransparency: true,
      ),
      body: TopFadeScrollView(
        topInset: topInset,
        fadeExtent: 20,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            20,
            topInset + 22,
            20,
            32 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
              decoration: InputDecoration(
                hintText: '搜索帮助，例如「调课」',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清除搜索',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _search.clear();
                          setState(() => _query = '');
                        },
                      ),
                filled: true,
                fillColor: c.surfaceContainerHigh.withValues(alpha: .62),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (matches.values.every((items) => items.isEmpty))
              const CampusRecordsEmpty(
                title: '未找到相关问题',
                description: '试试更短的关键词，或通过下方邮箱反馈。',
              ),
            for (final entry in matches.entries)
              if (entry.value.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 3),
                  child: Semantics(
                    header: true,
                    child: Text(
                      entry.key,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: c.onSecondaryContainer,
                      ),
                    ),
                  ),
                ),
                for (final item in entry.value) ...[
                  ExpansionTile(
                    key: ValueKey(item.title),
                    title: Text(item.title, style: theme.textTheme.bodyLarge),
                    tilePadding: EdgeInsets.zero,
                    shape: const Border(),
                    collapsedShape: const Border(),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    expandedAlignment: AlignmentDirectional.centerStart,
                    childrenPadding: const EdgeInsets.only(bottom: 14),
                    children: [
                      Text(
                        item.answer,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: c.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  Divider(
                    height: 1,
                    color: c.outlineVariant.withValues(alpha: .40),
                  ),
                ],
              ],
            const SizedBox(height: 22),
            CampusRecordsHeading(
              title: '联系开发者',
              caption: '钟会 ZhongHui.',
              action: IconButton(
                tooltip: '复制反馈邮箱',
                icon: const Icon(Icons.copy_rounded),
                onPressed: () async {
                  await Clipboard.setData(const ClipboardData(text: _email));
                  if (context.mounted) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(const SnackBar(content: Text('已复制反馈邮箱')));
                  }
                },
              ),
            ),
            const SelectableText(_email),
            const SizedBox(height: 8),
            FutureBuilder<PackageInfo>(
              future: _package,
              builder: (context, snapshot) {
                final version = snapshot.data?.version;
                return Text(
                  '反馈请附设备型号、页面和复现步骤。当前版本 ${version == null || version.isEmpty ? fallbackAppVersion : version}。请勿附上密码、验证码、Cookie 或 API Key。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: c.onSurfaceVariant,
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
