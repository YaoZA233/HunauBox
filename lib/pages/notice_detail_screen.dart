import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/campus_api_provider.dart';
import '../providers/notice_provider.dart';
import '../services/app_logger.dart';
import '../widgets/campus_loading_mark.dart';
import '../widgets/top_fade_scroll_view.dart';

class NoticeDetailScreen extends ConsumerStatefulWidget {
  final String noticeId;

  const NoticeDetailScreen({super.key, required this.noticeId});

  @override
  ConsumerState<NoticeDetailScreen> createState() => _NoticeDetailScreenState();
}

class _NoticeDetailScreenState extends ConsumerState<NoticeDetailScreen> {
  final _logger = AppLogger.instance;

  bool _isLoading = true;
  Map<String, dynamic>? _detailData;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadDetail();
  }

  Future<void> _loadDetail() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final data = await ref
          .read(campusApiProvider)
          .notices
          .fetchNoticeDetail(widget.noticeId);
      if (mounted) {
        setState(() {
          _detailData = data;
          _isLoading = false;
        });

        await ref.read(noticeProvider.notifier).markAsRead(widget.noticeId);
        await ref
            .read(campusApiProvider)
            .notices
            .setNoticeRead(widget.noticeId);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString();
          _isLoading = false;
        });
      }
      _logger.e('Detail load error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('通知详情'), elevation: 0),
      body: _buildBody(topInset),
    );
  }

  Widget _buildBody(double topInset) {
    if (_isLoading) {
      return const Center(child: CampusLoadingMark(size: 36));
    }

    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline,
              size: 48,
              color: Theme.of(context).colorScheme.tertiary,
            ),
            const SizedBox(height: 16),
            Text(_errorMessage!, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            ElevatedButton(onPressed: _loadDetail, child: const Text('重试')),
          ],
        ),
      );
    }

    if (_detailData == null) {
      return const Center(child: Text('未找到详情数据'));
    }

    final String title = _detailData!['title'] ?? '无标题';
    final String sender = _detailData!['createrName'] ?? '系统';
    final String time = _detailData!['sendTime'] ?? '';

    final String rawContent = _detailData!['content'] ?? '';
    final String cleanText = rawContent.replaceAll('\r', '\n');

    return TopFadeScrollView(
      topInset: topInset,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(20, topInset + 24, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                letterSpacing: -0.5,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 16),

            Row(
              children: [
                CircleAvatar(
                  radius: 12,
                  backgroundColor: Theme.of(
                    context,
                  ).primaryColor.withValues(alpha: 0.1),
                  child: Icon(
                    Icons.person,
                    size: 14,
                    color: Theme.of(context).primaryColor,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  sender,
                  style: const TextStyle(
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                  ),
                ),
                const Spacer(),
                Text(
                  time,
                  style: TextStyle(color: Colors.grey[600], fontSize: 13),
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Divider(thickness: 1, height: 1),
            ),

            Text(
              cleanText.trim(),
              style: TextStyle(
                fontSize: 17,
                height: 1.7,
                color: Theme.of(context).brightness == Brightness.dark
                    ? Colors.white70
                    : const Color(0xFF2C3E50),
              ),
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }
}
