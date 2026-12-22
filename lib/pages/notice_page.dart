import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:chilleast_core/chilleast_core.dart';
import '../providers/notice_provider.dart';
import '../widgets/campus_loading_mark.dart';
import 'notice_detail_screen.dart';

class NoticePage extends ConsumerStatefulWidget {
  const NoticePage({super.key});

  @override
  ConsumerState<NoticePage> createState() => _NoticePageState();
}

class _NoticePageState extends ConsumerState<NoticePage>
    with AutomaticKeepAliveClientMixin {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  int _selectedFilter = 0;
  String _searchQuery = '';
  bool _markingAllRead = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients ||
        _scrollController.position.pixels <
            _scrollController.position.maxScrollExtent - 200) {
      return;
    }
    final noticeState = ref.read(noticeProvider);
    if (!noticeState.isLoading &&
        !noticeState.isLoadingMore &&
        noticeState.hasMore) {
      ref.read(noticeProvider.notifier).loadMore();
    }
  }

  Future<void> _refresh() => ref.read(noticeProvider.notifier).refresh();

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final noticeState = ref.watch(noticeProvider);
    final theme = Theme.of(context);
    final overlayStyle =
        theme.appBarTheme.systemOverlayStyle ??
        (theme.brightness == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('通知'),
        forceMaterialTransparency: true,
        systemOverlayStyle: overlayStyle.copyWith(
          statusBarColor: Colors.transparent,
        ),
      ),
      body: Builder(
        // Scaffold exposes the full bar height, including the status bar.
        builder: (context) =>
            _buildBody(noticeState, MediaQuery.paddingOf(context).top),
      ),
    );
  }

  Widget _buildBody(NoticeState noticeState, double headerHeight) {
    if (noticeState.isLoading && noticeState.messages.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(top: headerHeight),
        child: const Center(child: CampusLoadingMark(size: 38)),
      );
    }
    if (noticeState.errorMessage != null && noticeState.messages.isEmpty) {
      return _buildErrorState(headerHeight);
    }

    final filteredMessages = _filterMessages(noticeState.messages);
    final allUnread = noticeState.messages.where(_isUnread).toList();
    final filteredUnread = filteredMessages.where(_isUnread).toList();
    final savedIds = noticeState.savedNoticeIds;
    final saved = filteredMessages.where((message) {
      return savedIds.contains(message.idCode) ||
          savedIds.contains(message.uuid);
    }).toList();
    final visibleMessages = switch (_selectedFilter) {
      1 => filteredUnread,
      2 => saved,
      _ => filteredMessages,
    };

    return _buildRefreshable(
      headerHeight: headerHeight,
      child: CustomScrollView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(20, headerHeight + 22, 20, 8),
            sliver: SliverToBoxAdapter(
              child: _buildOverview(
                unreadCount: allUnread.length,
                totalCount: noticeState.messages.length,
                matchingCount: filteredMessages.length,
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            sliver: SliverToBoxAdapter(child: _buildSearchField()),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
            sliver: SliverToBoxAdapter(child: _buildFilterControl()),
          ),
          if (noticeState.isLoading)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 5),
                child: Center(child: CampusLoadingMark(size: 24)),
              ),
            ),
          if (visibleMessages.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _buildEmptyState(
                showUnreadOnly: _selectedFilter == 1,
                showSavedOnly: _selectedFilter == 2,
                hasSearch: _searchQuery.trim().isNotEmpty,
              ),
            )
          else ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _NoticeItem(
                    message: visibleMessages[index],
                    isSaved:
                        savedIds.contains(visibleMessages[index].idCode) ||
                        savedIds.contains(visibleMessages[index].uuid),
                    onTap: () => _openNotice(visibleMessages[index]),
                    onToggleSaved: () => _toggleSaved(visibleMessages[index]),
                  ),
                  childCount: visibleMessages.length,
                ),
              ),
            ),
            SliverToBoxAdapter(child: _buildLoadMoreState(noticeState)),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 92)),
        ],
      ),
    );
  }

  Widget _buildRefreshable({
    required double headerHeight,
    required Widget child,
  }) {
    return RefreshIndicator(
      onRefresh: _refresh,
      edgeOffset: headerHeight,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) {
          const transition = 22.0;
          final fadeHeight = headerHeight + transition;
          return LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [
              Colors.transparent,
              Color(0x03000000),
              Color(0x38000000),
              Color(0xBA000000),
              Colors.black,
            ],
            stops: [
              0,
              (headerHeight - 32) / fadeHeight,
              headerHeight / fadeHeight,
              (headerHeight + transition / 2) / fadeHeight,
              1,
            ],
          ).createShader(Rect.fromLTWH(0, 0, bounds.width, fadeHeight));
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            child,
            // Blur inside the mask's isolated layer so the wallpaper is not
            // sampled. The clip ends where the scrolling content is faint.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: headerHeight - 6,
              child: IgnorePointer(
                child: ClipRect(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
                    blendMode: BlendMode.src,
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchField() {
    final colors = Theme.of(context).colorScheme;
    return TextField(
      controller: _searchController,
      onChanged: (value) => setState(() => _searchQuery = value),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: '搜索通知标题、正文或发布人',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: _searchQuery.isEmpty
            ? null
            : IconButton(
                tooltip: '清除搜索',
                onPressed: () {
                  _searchController.clear();
                  setState(() => _searchQuery = '');
                },
                icon: const Icon(Icons.close_rounded),
              ),
        filled: true,
        fillColor: colors.surfaceContainerHighest.withValues(alpha: .42),
        contentPadding: const EdgeInsets.symmetric(vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: colors.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: colors.primary, width: 1.4),
        ),
      ),
    );
  }

  List<MessageModel> _filterMessages(List<MessageModel> messages) {
    final terms = _normalize(
      _searchQuery,
    ).split(' ').where((term) => term.isNotEmpty).toList();
    if (terms.isEmpty) return messages;

    return messages.where((message) {
      final searchable = _normalize(
        [
          message.title,
          message.content,
          message.createrName,
          message.sendTime,
          message.idCode,
        ].join(' '),
      );
      return terms.every((term) => _fuzzyContains(searchable, term));
    }).toList();
  }

  String _normalize(String value) {
    return value
        .toLowerCase()
        .replaceAll(RegExp(r'[\s,.;:!?，。；：！？、]+'), ' ')
        .trim();
  }

  bool _fuzzyContains(String source, String term) {
    if (source.contains(term)) return true;
    var index = 0;
    for (final character in source.split('')) {
      if (index < term.length && character == term[index]) index++;
    }
    return index == term.length;
  }

  Widget _buildOverview({
    required int unreadCount,
    required int totalCount,
    required int matchingCount,
  }) {
    final colors = Theme.of(context).colorScheme;
    final hasSearch = _searchQuery.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '$totalCount',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
                height: 1,
              ),
            ),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                '条通知',
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            ),
            const Spacer(),
            if (unreadCount > 0)
              TextButton.icon(
                onPressed: _markingAllRead ? null : _markAllAsRead,
                icon: _markingAllRead
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.done_all_rounded, size: 18),
                label: Text(_markingAllRead ? '处理中' : '一键已读'),
                style: TextButton.styleFrom(
                  foregroundColor: colors.primary,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  visualDensity: VisualDensity.compact,
                ),
              )
            else
              Text(
                '全部已读',
                style: TextStyle(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        if (hasSearch) ...[
          const SizedBox(height: 6),
          Text(
            '当前匹配 $matchingCount 条',
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
          ),
        ],
      ],
    );
  }

  Widget _buildFilterControl() {
    final colors = Theme.of(context).colorScheme;
    return SegmentedButton<int>(
      segments: [
        const ButtonSegment(value: 0, label: Text('全部')),
        const ButtonSegment(value: 1, label: Text('未读')),
        const ButtonSegment(value: 2, label: Text('收藏')),
      ],
      selected: {_selectedFilter},
      showSelectedIcon: false,
      style: ButtonStyle(
        visualDensity: VisualDensity.compact,
        side: WidgetStatePropertyAll(BorderSide(color: colors.outlineVariant)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
      ),
      onSelectionChanged: (selection) =>
          setState(() => _selectedFilter = selection.first),
    );
  }

  Widget _buildEmptyState({
    required bool showUnreadOnly,
    required bool showSavedOnly,
    required bool hasSearch,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 72),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              showSavedOnly
                  ? Icons.bookmark_border_rounded
                  : showUnreadOnly
                  ? Icons.mark_email_read_outlined
                  : Icons.notifications_none_rounded,
              size: 44,
              color: colors.secondary,
            ),
            const SizedBox(height: 14),
            Text(
              hasSearch
                  ? '没有找到匹配的通知'
                  : showSavedOnly
                  ? '还没有收藏通知'
                  : showUnreadOnly
                  ? '暂时没有未读通知'
                  : '暂无通知',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              hasSearch
                  ? '换个关键词或缩短搜索词试试'
                  : showSavedOnly
                  ? '点通知右侧的书签，稍后可在这里查看'
                  : '下拉即可同步最新消息',
              style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState(double headerHeight) {
    final colors = Theme.of(context).colorScheme;
    return _buildRefreshable(
      headerHeight: headerHeight,
      child: ListView(
        padding: EdgeInsets.only(top: headerHeight + 22),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.55,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.cloud_off_rounded, size: 44, color: colors.error),
                  const SizedBox(height: 14),
                  const Text(
                    '通知暂时无法同步',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '请检查登录状态后下拉重试',
                    style: TextStyle(
                      fontSize: 13,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadMoreState(NoticeState state) {
    final colors = Theme.of(context).colorScheme;
    if (state.isLoadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(child: CampusLoadingMark(size: 24)),
      );
    }
    if (state.hasMore) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Center(
        child: Text(
          '已查看全部通知',
          style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
        ),
      ),
    );
  }

  Future<void> _openNotice(MessageModel message) async {
    final targetId = message.uuid.isNotEmpty ? message.uuid : message.idCode;
    if (targetId.isEmpty) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => NoticeDetailScreen(noticeId: targetId)),
    );
  }

  bool _isUnread(MessageModel message) => !message.isRead || message.hasRedDot;

  Future<void> _markAllAsRead() async {
    if (_markingAllRead) return;
    setState(() => _markingAllRead = true);
    try {
      final count = await ref.read(noticeProvider.notifier).markAllAsRead();
      if (!mounted || count == 0) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已将 $count 条通知标记为已读')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('标记已读失败，请稍后重试')));
    } finally {
      if (mounted) setState(() => _markingAllRead = false);
    }
  }

  Future<void> _toggleSaved(MessageModel message) async {
    final success = await ref
        .read(noticeProvider.notifier)
        .toggleSaved(message);
    if (!mounted || success) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('收藏保存失败，请稍后重试')));
  }
}

class _NoticeItem extends StatelessWidget {
  final MessageModel message;
  final bool isSaved;
  final VoidCallback onTap;
  final VoidCallback onToggleSaved;

  const _NoticeItem({
    required this.message,
    required this.isSaved,
    required this.onTap,
    required this.onToggleSaved,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final unread = !message.isRead || message.hasRedDot;
    final sender = message.createrName.isEmpty ? '系统' : message.createrName;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 86),
          padding: const EdgeInsets.symmetric(vertical: 13),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: colors.outlineVariant)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 18,
                child: Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: unread
                      ? Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: colors.primary,
                            shape: BoxShape.circle,
                          ),
                        )
                      : Icon(Icons.check, size: 14, color: colors.outline),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            message.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              height: 1.3,
                              fontWeight: unread
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: colors.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          _formatTime(message.sendTime),
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      message.content.replaceAll(RegExp(r'[\r\n]+'), ' '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      sender,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: colors.primary),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: isSaved ? '取消收藏' : '收藏通知',
                onPressed: onToggleSaved,
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  isSaved
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  color: isSaved ? colors.primary : colors.outline,
                ),
              ),
              Icon(Icons.chevron_right, size: 18, color: colors.outline),
            ],
          ),
        ),
      ),
    );
  }

  String _formatTime(String rawTime) {
    try {
      final parts = rawTime.split(' ');
      if (parts.length < 2) return rawTime;
      final now = DateTime.now();
      final today =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      return parts.first == today
          ? parts[1].substring(0, 5)
          : parts.first.substring(5);
    } catch (_) {
      return rawTime;
    }
  }
}
