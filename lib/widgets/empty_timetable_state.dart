import 'package:flutter/material.dart';

import 'campus_records_ui.dart';
import 'top_fade_scroll_view.dart';

class EmptyTimetableState extends StatelessWidget {
  const EmptyTimetableState({
    super.key,
    required this.onDownload,
    required this.onRestoreBackup,
    this.topInset = 0,
  });

  final VoidCallback onDownload;
  final VoidCallback onRestoreBackup;
  final double topInset;

  @override
  Widget build(BuildContext context) {
    final content = ListView(
      padding: EdgeInsets.fromLTRB(
        20,
        topInset + 22,
        20,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        CampusRecordsEmpty(
          title: '暂无本地课表',
          description: '导入教务课表后，即可按周或按天查看课程安排。',
          action: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FilledButton.tonalIcon(
                onPressed: onDownload,
                icon: const Icon(Icons.download_rounded),
                label: const Text('立即导入'),
              ),
              TextButton.icon(
                onPressed: onRestoreBackup,
                icon: const Icon(Icons.settings_backup_restore_outlined),
                label: const Text('从备份恢复'),
              ),
            ],
          ),
        ),
      ],
    );
    return topInset == 0
        ? content
        : TopFadeScrollView(topInset: topInset, fadeExtent: 20, child: content);
  }
}
