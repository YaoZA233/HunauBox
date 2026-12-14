import 'package:chilleast_core/chilleast_core.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/campus_api_provider.dart';
import '../widgets/app_ui_kit.dart';
import '../widgets/campus_loading_mark.dart';

class LibraryBookSearchPage extends ConsumerStatefulWidget {
  const LibraryBookSearchPage({super.key});

  @override
  ConsumerState<LibraryBookSearchPage> createState() =>
      _LibraryBookSearchPageState();
}

class _LibraryBookSearchPageState extends ConsumerState<LibraryBookSearchPage> {
  static const _searchTypes = <(String, String)>[
    ('title', '书名'),
    ('author', '作者'),
    ('subject', '主题'),
    ('Identifier', 'ISBN'),
  ];

  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  CancelToken? _searchToken;
  LibraryBookSearchResult? _result;
  String _searchType = 'title';
  String? _error;
  bool _loading = false;
  int _progress = 0;
  int _totalPages = 0;
  int _requestId = 0;

  @override
  void dispose() {
    _requestId++;
    _searchToken?.cancel('页面已关闭');
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final keyword = _controller.text.trim();
    if (keyword.isEmpty || _loading) return;
    _focusNode.unfocus();
    final requestId = ++_requestId;
    final token = CancelToken();
    _searchToken = token;
    setState(() {
      _loading = true;
      _error = null;
      _progress = 0;
      _totalPages = 0;
      _result = null;
    });
    try {
      final result = await ref
          .read(campusApiProvider)
          .libraryBooks
          .searchBooks(
            keyword: keyword,
            searchType: _searchType,
            cancelToken: token,
            onProgress: (current, total) {
              if (mounted && requestId == _requestId) {
                setState(() {
                  _progress = current;
                  _totalPages = total;
                });
              }
            },
          );
      if (!mounted || requestId != _requestId || token.isCancelled) return;
      setState(() => _result = result);
    } catch (_) {
      if (mounted && requestId == _requestId && !token.isCancelled) {
        setState(() => _error = '检索失败，请检查网络后重试');
      }
    } finally {
      if (mounted && requestId == _requestId) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _showBook(LibraryBook book) async {
    try {
      final detail = await ref
          .read(campusApiProvider)
          .libraryBooks
          .fetchBookDetail(book);
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => _BookDetailSheet(detail: detail),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('馆藏详情加载失败，请稍后重试')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('图书馆藏书')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          focusNode: _focusNode,
                          textInputAction: TextInputAction.search,
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) => _search(),
                          decoration: InputDecoration(
                            hintText: '输入书名、作者或 ISBN',
                            prefixIcon: const Icon(Icons.search_rounded),
                            suffixIcon: _controller.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: '清除',
                                    onPressed: () =>
                                        setState(_controller.clear),
                                    icon: const Icon(Icons.close_rounded),
                                  ),
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _loading ? null : _search,
                        child: const Text('搜索'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 8,
                      children: [
                        for (final (value, label) in _searchTypes)
                          ChoiceChip(
                            label: Text(label),
                            selected: _searchType == value,
                            onSelected: _loading
                                ? null
                                : (_) {
                                    setState(() => _searchType = value);
                                    if (_controller.text.trim().isNotEmpty) {
                                      _search();
                                    }
                                  },
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_loading)
              LinearProgressIndicator(
                value: _totalPages > 0 ? _progress / _totalPages : null,
              ),
            Expanded(child: _buildBody(colors)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(ColorScheme colors) {
    if (_loading && _result == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CampusLoadingMark(size: 36),
            const SizedBox(height: 12),
            Text(
              _totalPages > 0
                  ? '正在检索第 $_progress / $_totalPages 页'
                  : '正在连接图书馆…',
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          ],
        ),
      );
    }
    if (_error case final error?) {
      return _EmptyState(
        icon: Icons.wifi_off_rounded,
        message: error,
        action: TextButton.icon(
          onPressed: _search,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('重试'),
        ),
      );
    }
    if (_result case final result?) {
      if (result.books.isEmpty) {
        return const _EmptyState(
          icon: Icons.menu_book_outlined,
          message: '没有找到相关馆藏',
        );
      }
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        itemCount: result.books.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '共 ${result.totalCount} 条馆藏 · 展示 ${result.books.length} 条',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
            );
          }
          final book = result.books[index - 1];
          return AppCard(
            padding: EdgeInsets.zero,
            onTap: () => _showBook(book),
            child: ListTile(
              leading: Icon(Icons.menu_book_rounded, color: colors.primary),
              title: Text(
                book.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                [
                  if (book.author.isNotEmpty) book.author,
                  if (book.publisher.isNotEmpty) book.publisher,
                  if (book.callNumber.isNotEmpty) '索书号 ${book.callNumber}',
                ].join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
            ),
          );
        },
      );
    }
    return const _EmptyState(
      icon: Icons.local_library_outlined,
      message: '搜索学校图书馆馆藏，查看图书位置和可借副本',
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.icon, required this.message, this.action});
  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 42,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 8), action!],
        ],
      ),
    ),
  );
}

class _BookDetailSheet extends StatelessWidget {
  const _BookDetailSheet({required this.detail});
  final LibraryBookDetail detail;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.78,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          children: [
            Text(detail.title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            for (final item in detail.effectiveCatalogItems)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 90,
                      child: Text(
                        item.key,
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    ),
                    Expanded(child: Text(item.value)),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            Row(
              children: [
                Text('馆藏副本', style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                Text(
                  '${detail.availableCount} / ${detail.totalCount} 可借',
                  style: TextStyle(color: colors.primary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (detail.holdings.isEmpty)
              const Text('暂无副本信息')
            else
              for (final holding in detail.holdings)
                AppCard(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(holding.holdingUnit)),
                          Text(
                            holding.status,
                            style: TextStyle(
                              color: holding.isAvailable
                                  ? colors.primary
                                  : colors.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      if (holding.location.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text('位置：${holding.location}'),
                      ],
                      if (holding.accessionNo.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text('登录号：${holding.accessionNo}'),
                      ],
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
