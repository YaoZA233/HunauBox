import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../models/agent_models.dart';
import '../services/agent_service.dart';
import '../services/agent_conversation_store.dart';
import '../services/agent_memory_store.dart';
import '../services/agent_settings_store.dart';
import '../services/agent_tool_registry.dart';
import '../services/local_avatar_store.dart';
import '../services/campus_agent_tools.dart';
import '../widgets/agent_history_sheet.dart';
import '../widgets/campus_loading_mark.dart';
import '../widgets/agent_message_bubble.dart';
import '../widgets/top_fade_scroll_view.dart';
import 'agent_settings_page.dart';
import 'campus_card_recharge_page.dart';
import 'electricity_recharge_page.dart';
import 'empty_classroom_page.dart';
import 'homework_page.dart';
import 'notice_page.dart';
import 'questionnaire_list_page.dart';
import 'score_page.dart';
import 'timetable_page.dart';
import 'sunshine_page.dart';
import 'leave_page.dart';
import 'repair_page.dart';
import 'chaoxing_courses_page.dart';
import 'chaoxing_messages_page.dart';
import 'exam_page.dart';

class AgentPage extends ConsumerStatefulWidget {
  const AgentPage({
    super.key,
    this.service,
    this.tools,
    this.animateBackground = false,
  });
  final AgentService? service;
  final AgentToolRegistry? tools;
  final bool animateBackground;
  @override
  ConsumerState<AgentPage> createState() => _AgentPageState();
}

class _AgentPageState extends ConsumerState<AgentPage>
    with SingleTickerProviderStateMixin {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _messages = <AgentDisplayMessage>[];
  List<Map<String, dynamic>> _history = [];
  late final AgentService _service = widget.service ?? AgentService();
  CancelToken? _cancelToken;
  bool _busy = false;
  bool _turnStarted = false;
  String? _activity;
  String? _error;
  late final AgentConversationStore _conversations = ref.read(
    agentConversationsProvider,
  );
  String? _conversationId;
  bool _chatsReady = false;
  final List<PlatformFile> _attachments = [];
  int _welcomeMessageIndex = 0;
  static const _welcomeMessages = [
    '今天，想聊点什么？\n看你的了！',
    '课程、作业或校园生活，\n我都可以帮你看看。',
    '有问题尽管说，\n我们一起把它理清楚。',
    '今天也来点效率，\n先从你最想做的开始吧。',
    '需要我帮忙整理资料？\n发给我就好。',
  ];
  String? _localAvatarPath;
  final _avatarStore = LocalAvatarStore();
  late final AnimationController _ambientController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 7200),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animateBackground) _ambientController.repeat(reverse: true);
    _restore();
    _avatarStore.addListener(_onLocalAvatarChanged);
    _loadLocalAvatar();
  }

  Future<void> _loadLocalAvatar() async {
    await _avatarStore.loadPath();
    if (mounted) setState(() => _localAvatarPath = _avatarStore.path);
  }

  void _onLocalAvatarChanged() {
    if (mounted && _localAvatarPath != _avatarStore.path) {
      setState(() => _localAvatarPath = _avatarStore.path);
    }
  }

  Future<void> _restore({bool retry = false}) async {
    if (retry) {
      await _conversations.retryLoad();
    } else {
      await _conversations.load();
    }
    if (!mounted) return;
    setState(() {
      _chatsReady = _conversations.loadError == null;
      _showConversation(_conversations.active);
    });
    _scrollToEnd();
  }

  void _showConversation(AgentConversation? conversation) {
    _conversationId = conversation?.id;
    _messages.clear();
    _messages.addAll(conversation?.messages ?? []);
    _history = conversation?.history.toList() ?? [];
    _error = null;
    _input.clear();
  }

  Future<bool> _saveConversation({bool pending = false}) async {
    if (_messages.isEmpty || _conversationId == null) return true;
    final first = _messages.first.text.replaceAll(RegExp(r'\s+'), ' ');
    final record = AgentConversation(
      id: _conversationId!,
      title:
          _conversations.byId(_conversationId!)?.title ??
          (first.length > 32 ? '${first.substring(0, 32)}…' : first),
      updatedAt: DateTime.now(),
      messages: _messages,
      history: _history,
      pending: pending,
    );
    try {
      await _conversations.upsert(record);
      return true;
    } catch (_) {
      return false;
    }
  }

  void _interruptTurn() {
    _cancelToken?.cancel();
    _cancelToken = null;
    if (_turnStarted) {
      _messages.add(
        const AgentDisplayMessage(
          'assistant',
          agentInterruptedText,
          incomplete: true,
        ),
      );
      // _history already contains the safe placeholder persisted at send time.
      unawaited(_saveConversation());
    }
    _busy = false;
    _turnStarted = false;
    _activity = null;
  }

  @override
  void dispose() {
    _interruptTurn();
    _avatarStore.removeListener(_onLocalAvatarChanged);
    _ambientController.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _stop({bool clear = false}) {
    _interruptTurn();
    setState(() {
      _busy = false;
      _activity = null;
      _error = null;
      if (clear) {
        _showConversation(null);
        unawaited(_selectConversation(null));
      }
    });
  }

  Future<void> _selectConversation(String? id) async {
    try {
      await _conversations.select(id);
    } catch (_) {}
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<bool> _confirm(String title, String details) async {
    if (!mounted || _cancelToken?.isCancelled != false) return false;
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(title),
            content: SingleChildScrollView(child: Text(details)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('确认操作'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _openService(String service) async {
    if (!mounted) return;
    final Widget page = switch (service) {
      'timetable' => const TimetablePage(),
      'homework' => const HomeworkPage(),
      'notice' => const NoticePage(),
      'scores' => const ScorePage(),
      'classroom' => const EmptyClassroomPage(),
      'campus_card' => const CampusCardRechargePage(),
      'electricity' => const ElectricityRechargePage(),
      'questionnaire' => const QuestionnaireListPage(),
      'sunshine' => const SunshinePage(),
      'leave' => const LeavePage(),
      'repair' => const RepairPage(),
      'chaoxing_courses' => const ChaoxingCoursesPage(),
      'chaoxing_messages' => const ChaoxingMessagesPage(),
      'exam' => const ExamPage(),
      _ => throw const AgentException('不支持的校园页面'),
    };
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => page),
    );
  }

  Future<void> _send([String? suggested]) async {
    final text = (suggested ?? _input.text).trim();
    final config = ref.read(agentSettingsProvider).config;
    if (_busy ||
        !_chatsReady ||
        (text.isEmpty && _attachments.isEmpty) ||
        !config.enabled ||
        !config.isConfigured) {
      return;
    }
    if (text.length > 4000) {
      setState(() => _error = '消息过长，请控制在 4000 字以内');
      return;
    }
    if (_messages.where((m) => m.role == 'user').length >= 20) {
      setState(() => _error = '当前会话已达 20 轮，请新建会话后继续');
      return;
    }
    final token = CancelToken();
    _cancelToken = token;
    setState(() {
      _busy = true;
      _error = null;
      _activity = '正在准备';
    });
    final memoryStore = ref.read(agentMemoriesProvider);
    await memoryStore.load();
    if (!mounted || token.isCancelled) return;
    if (memoryStore.loadError != null) {
      setState(() {
        _busy = false;
        _activity = null;
        _error = memoryStore.loadError;
        _cancelToken = null;
      });
      return;
    }
    _conversationId ??=
        '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';
    final attachmentParts = <Map<String, dynamic>>[];
    final displayParts = <String>[];
    for (final file in _attachments) {
      final bytes = file.bytes;
      if (bytes == null) continue;
      final ext = (file.extension ?? '').toLowerCase();
      if (const {'png', 'jpg', 'jpeg', 'webp', 'gif'}.contains(ext)) {
        final mime = ext == 'jpg' ? 'jpeg' : ext;
        attachmentParts.add({
          'type': 'image_url',
          'image_url': {
            'url': 'data:image/$mime;base64,${base64Encode(bytes)}',
          },
        });
        displayParts.add('[图片：${file.name}]');
      } else {
        final content = utf8.decode(bytes, allowMalformed: true);
        attachmentParts.add({
          'type': 'text',
          'text': '文件：${file.name}\n$content',
        });
        displayParts.add('[文件：${file.name}]');
      }
    }
    final displayText = [if (text.isNotEmpty) text, ...displayParts].join('\n');
    final userContent = attachmentParts.isEmpty
        ? text
        : [
            if (text.isNotEmpty) {'type': 'text', 'text': text},
            ...attachmentParts,
          ];
    final requestHistory = [
      ..._history,
      {'role': 'user', 'content': userContent},
    ];
    setState(() {
      _busy = true;
      _error = null;
      _activity = '正在思考';
      _turnStarted = true;
      _messages.add(AgentDisplayMessage('user', displayText));
      _history = [
        ...requestHistory,
        {'role': 'assistant', 'content': agentInterruptedText},
      ];
      _input.clear();
      _attachments.clear();
    });
    _scrollToEnd();
    try {
      if (!await _saveConversation(pending: true)) {
        throw const AgentException('消息未能保存，本次尚未请求模型，请重试保存后再发送');
      }
      if (!mounted || token.isCancelled) return;
      final result = await _service.chat(
        config: config,
        history: requestHistory,
        tools:
            widget.tools ??
            buildCampusAgentTools(ref, openService: _openService),
        context: AgentToolContext(cancelToken: token, confirm: _confirm),
        memories: memoryStore.items.map((item) => item.content).toList(),
        onActivity: (label) {
          if (mounted && !token.isCancelled) setState(() => _activity = label);
        },
      );
      if (!mounted || token.isCancelled) return;
      setState(() {
        _busy = false;
        _turnStarted = false;
        _activity = null;
        _history = result.history;
        _messages.add(
          AgentDisplayMessage(
            'assistant',
            result.text,
            reasoning: result.reasoning,
            usage: result.usage,
            model: result.model,
            durationMs: result.durationMs,
          ),
        );
      });
      await _saveConversation();
      _scrollToEnd();
    } catch (e) {
      if (!mounted || token.isCancelled) return;
      final errorMessage = e is AgentException ? e.message : '请求未完成，请检查配置或稍后重试';
      setState(() {
        _busy = false;
        _turnStarted = false;
        _activity = null;
        _error = null;
        _messages.add(
          AgentDisplayMessage('assistant', errorMessage, incomplete: true),
        );
      });
      await _saveConversation();
    } finally {
      if (mounted && identical(_cancelToken, token)) {
        setState(() {
          _busy = false;
          _turnStarted = false;
          _activity = null;
          _cancelToken = null;
        });
      }
    }
  }

  void _newConversation() {
    _stop(clear: true);
  }

  Future<void> _openHistory() async {
    if (_busy) _stop();
    final id = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const AgentHistorySheet(),
    );
    if (!mounted) return;
    if (id != null) {
      await _selectConversation(id);
      if (!mounted) return;
      setState(() => _showConversation(_conversations.byId(id)));
      _scrollToEnd();
    } else if (_conversationId != null &&
        _conversations.byId(_conversationId!) == null) {
      _stop(clear: true);
    }
  }

  Future<void> _export(String action) async {
    final conversation = _conversationId == null
        ? null
        : _conversations.byId(_conversationId!);
    if (conversation == null) return;
    final text = conversation.exportText();
    try {
      if (action == 'copy') {
        await Clipboard.setData(ClipboardData(text: text));
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('对话已复制为 Markdown')));
        }
      } else {
        final box = context.findRenderObject() as RenderBox?;
        await SharePlus.instance.share(
          ShareParams(
            text: text,
            title: conversation.title,
            sharePositionOrigin: box == null
                ? null
                : box.localToGlobal(Offset.zero) & box.size,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('导出未完成，请尝试复制对话')));
      }
    }
  }

  Future<void> _showComposerActions() async {
    if (!_chatsReady || _busy) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: const Text('上传图片'),
              subtitle: const Text('支持 PNG、JPG、WebP、GIF'),
              onTap: () => Navigator.pop(sheetContext, 'image'),
            ),
            ListTile(
              leading: const Icon(Icons.attach_file_rounded),
              title: const Text('上传文件'),
              subtitle: const Text('可上传文本、表格或代码文件'),
              onTap: () => Navigator.pop(sheetContext, 'file'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    final result = await FilePicker.pickFiles(
      type: action == 'image' ? FileType.image : FileType.any,
      allowMultiple: true,
      withData: true,
    );
    if (!mounted || result == null) return;
    const textExtensions = {
      'txt',
      'md',
      'csv',
      'json',
      'yaml',
      'yml',
      'xml',
      'html',
      'css',
      'dart',
      'py',
      'js',
      'ts',
      'log',
    };
    final accepted = <PlatformFile>[];
    var skipped = 0;
    var availableBytes =
        10 * 1024 * 1024 -
        _attachments.fold<int>(0, (sum, file) => sum + file.size);
    for (final file in result.files) {
      final ext = (file.extension ?? '').toLowerCase();
      final isImage = const {'png', 'jpg', 'jpeg', 'webp', 'gif'}.contains(ext);
      if (file.size > 5 * 1024 * 1024 ||
          file.size > availableBytes ||
          file.bytes == null ||
          (!isImage && !textExtensions.contains(ext))) {
        skipped++;
      } else {
        accepted.add(file);
        availableBytes -= file.size;
      }
    }
    if (accepted.isNotEmpty) {
      setState(() => _attachments.addAll(accepted));
    }
    if (skipped > 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('暂支持图片和文本类文件（TXT、MD、CSV、JSON、代码等）')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(agentSettingsProvider);
    final chats = ref.watch(agentConversationsProvider);
    ref.listen<AgentSettingsStore>(agentSettingsProvider, (previous, next) {
      // ChangeNotifier 的 previous/next 是同一对象，配置快照在消息发送时检查。
      if (_cancelToken != null &&
          (!next.config.enabled || !identical(next.config, _activeConfig))) {
        _stop(clear: true);
        _cancelToken = null;
      }
    });
    final config = store.config;
    final available =
        store.loaded && config.enabled && config.isConfigured && _chatsReady;
    final colors = Theme.of(context).colorScheme;
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        forceMaterialTransparency: true,
        leading: Navigator.of(context).canPop()
            ? const BackButton()
            : IconButton(
                tooltip: '聊天记录',
                onPressed: chats.loaded && chats.loadError == null
                    ? _openHistory
                    : null,
                icon: const Icon(Icons.menu_rounded),
              ),
        titleSpacing: 0,
        title: const Padding(
          padding: EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  'Agent',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
        ),
        actions: [
          IconButton(
            tooltip: '新建会话',
            onPressed: _chatsReady ? _newConversation : null,
            icon: const Icon(Icons.edit_outlined),
          ),
          const SizedBox(width: 2),
          PopupMenuButton<String>(
            tooltip: '导出对话',
            icon: CircleAvatar(
              radius: 17,
              backgroundColor: colors.primaryContainer,
              backgroundImage: _localAvatarPath == null
                  ? null
                  : FileImage(File(_localAvatarPath!)),
              child: _localAvatarPath == null
                  ? Icon(
                      Icons.person_outline_rounded,
                      size: 20,
                      color: colors.onPrimaryContainer,
                    )
                  : null,
            ),
            onSelected: (value) {
              if (value == 'copy' || value == 'share') {
                _export(value);
              } else if (value == 'settings') {
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const AgentSettingsPage(),
                  ),
                );
              }
            },
            itemBuilder: (_) => [
              if (_messages.isNotEmpty) ...const [
                PopupMenuItem(value: 'copy', child: Text('复制完整对话')),
                PopupMenuItem(value: 'share', child: Text('分享 / 导出对话')),
              ],
              const PopupMenuItem(value: 'settings', child: Text('Agent 设置')),
            ],
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: _AgentAmbientBackground(
              colors: colors,
              animation: _ambientController,
            ),
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                children: [
                  if (chats.loadError != null || chats.saveError != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        children: [
                          Text(
                            chats.loadError ?? chats.saveError!,
                            style: TextStyle(color: colors.error),
                          ),
                          TextButton(
                            onPressed: () async {
                              if (chats.loadError != null) {
                                await _restore(retry: true);
                              } else {
                                try {
                                  await chats.retrySave();
                                } catch (_) {}
                              }
                            },
                            child: Text(
                              chats.loadError != null ? '重试读取聊天记录' : '重试保存',
                            ),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: !store.loaded || !chats.loaded
                        ? const Center(child: CampusLoadingMark(size: 36))
                        : !config.enabled || !config.isConfigured
                        ? TopFadeScrollView(
                            topInset: topInset,
                            child: _buildSetup(store, topInset),
                          )
                        : _messages.isEmpty
                        ? TopFadeScrollView(
                            topInset: topInset,
                            child: _buildWelcome(topInset),
                          )
                        : TopFadeScrollView(
                            topInset: topInset,
                            child: ListView.builder(
                              controller: _scroll,
                              padding: EdgeInsets.fromLTRB(
                                20,
                                topInset,
                                20,
                                24,
                              ),
                              itemCount: _messages.length,
                              itemBuilder: (context, i) =>
                                  AgentMessageBubble(message: _messages[i]),
                            ),
                          ),
                  ),
                  if (_busy)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CampusLoadingMark(size: 16),
                          ),
                          const SizedBox(width: 10),
                          Expanded(child: Text(_activity ?? '正在思考')),
                          TextButton(onPressed: _stop, child: const Text('停止')),
                        ],
                      ),
                    ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                      child: Text(
                        _error!,
                        style: TextStyle(color: colors.error),
                      ),
                    ),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? colors.surfaceContainerHigh.withValues(
                                  alpha: .92,
                                )
                              : Colors.white.withValues(alpha: .94),
                          borderRadius: BorderRadius.circular(42),
                          border: Border.all(
                            color: colors.outlineVariant.withValues(alpha: .22),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: colors.shadow.withValues(alpha: .08),
                              blurRadius: 24,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(6, 6, 7, 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              IconButton(
                                tooltip: '上传图片或文件',
                                onPressed: available && !_busy
                                    ? _showComposerActions
                                    : null,
                                icon: const Icon(Icons.add_rounded),
                                visualDensity: VisualDensity.compact,
                              ),
                              Expanded(
                                child: TextField(
                                  controller: _input,
                                  enabled: available && !_busy,
                                  minLines: 1,
                                  maxLines: 4,
                                  maxLength: 4000,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                  decoration: InputDecoration(
                                    hintText: available
                                        ? '问问校园助手…'
                                        : '先完成模型服务配置',
                                    counterText: '',
                                    border: InputBorder.none,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 12,
                                    ),
                                  ),
                                  onSubmitted: (_) => _startSend(),
                                ),
                              ),
                              if (_attachments.isNotEmpty)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '${_attachments.length} 个附件',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.labelSmall,
                                    ),
                                    IconButton(
                                      tooltip: '移除所有附件',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () =>
                                          setState(_attachments.clear),
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 18,
                                      ),
                                    ),
                                  ],
                                ),
                              IconButton.filled(
                                tooltip: _busy ? '停止生成' : '发送',
                                onPressed: _busy
                                    ? _stop
                                    : available
                                    ? _startSend
                                    : null,
                                style: IconButton.styleFrom(
                                  backgroundColor: _busy
                                      ? colors.errorContainer
                                      : Theme.of(context).brightness ==
                                            Brightness.dark
                                      ? colors.primaryContainer
                                      : const Color(0xFFDFF2FF),
                                  foregroundColor: _busy
                                      ? colors.onErrorContainer
                                      : Theme.of(context).brightness ==
                                            Brightness.dark
                                      ? colors.onPrimaryContainer
                                      : const Color(0xFF17212A),
                                ),
                                icon: Icon(
                                  _busy
                                      ? Icons.stop_rounded
                                      : Icons.arrow_upward_rounded,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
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

  AgentConfig? _activeConfig;
  void _startSend([String? text]) {
    _activeConfig = ref.read(agentSettingsProvider).config;
    _send(text);
  }

  Widget _buildSetup(AgentSettingsStore store, double topInset) => ListView(
    padding: EdgeInsets.fromLTRB(28, topInset + 28, 28, 28),
    children: [
      const SizedBox(height: 32),
      const Icon(Icons.auto_awesome_rounded, size: 48),
      const SizedBox(height: 20),
      Text(
        store.config.enabled ? '先连接你的模型服务' : 'Agent 已关闭',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 12),
      Text(
        store.config.enabled
            ? '填写服务 URL、API Key 和模型。配置只保存在设备上，发送消息后才会连接服务。'
            : '如需使用，请从右上角头像进入设置，开启 Agent。',
      ),
      if (store.error != null) ...[
        const SizedBox(height: 12),
        Text(store.error!),
      ],
      const SizedBox(height: 24),
      if (store.config.enabled)
        FilledButton.icon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const AgentSettingsPage()),
          ),
          icon: const Icon(Icons.tune_rounded),
          label: const Text('填写模型服务配置'),
        ),
    ],
  );

  Widget _buildWelcome(double topInset) => LayoutBuilder(
    builder: (context, constraints) {
      final availableHeight = constraints.maxHeight.isFinite
          ? constraints.maxHeight
          : MediaQuery.sizeOf(context).height;
      final centerHeight = max(430.0, availableHeight - topInset - 30);
      return ListView(
        padding: EdgeInsets.fromLTRB(20, topInset + 8, 20, 12),
        children: [
          SizedBox(
            height: centerHeight,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedBuilder(
                  animation: _ambientController,
                  builder: (context, child) => Transform.scale(
                    scale: 0.94 + _ambientController.value * 0.12,
                    child: child,
                  ),
                  child: const _AgentSparkleMark(color: Color(0xFF448AFF)),
                ),
                const SizedBox(height: 30),
                Semantics(
                  button: true,
                  label: '更换欢迎语',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => setState(
                      () => _welcomeMessageIndex =
                          (_welcomeMessageIndex + 1) % _welcomeMessages.length,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        _welcomeMessages[_welcomeMessageIndex],
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(
                              fontSize: 31,
                              fontWeight: FontWeight.w500,
                              letterSpacing: -.8,
                              height: 1.35,
                            ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

class _AgentAmbientBackground extends StatelessWidget {
  const _AgentAmbientBackground({
    required this.colors,
    required this.animation,
  });
  final ColorScheme colors;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(
      painter: _AgentAmbientPainter(colors, animation),
      child: const SizedBox.expand(),
    ),
  );
}

class _AgentAmbientPainter extends CustomPainter {
  const _AgentAmbientPainter(this.colors, this.animation)
    : super(repaint: animation);
  final ColorScheme colors;
  final Animation<double> animation;

  @override
  void paint(Canvas canvas, Size size) {
    final dark =
        ThemeData.estimateBrightnessForColor(colors.surface) == Brightness.dark;
    final t = animation.value;
    canvas.drawColor(
      dark ? const Color(0xFF111318) : const Color(0xFFFCFCFD),
      BlendMode.src,
    );
    final baseAlpha = dark ? .22 : .48;
    final blobs = [
      (
        Offset(size.width * (.18 + .18 * t), size.height * (.92 - .10 * t)),
        size.width * 1.02,
        const Color(0xFF54C8FF),
        baseAlpha,
      ),
      (
        Offset(size.width * (.88 - .20 * t), size.height * (.83 - .12 * t)),
        size.width * .78,
        const Color(0xFF9C7BFF),
        baseAlpha * .88,
      ),
      (
        Offset(size.width * (.48 - .10 * t), size.height * (.68 + .06 * t)),
        size.width * .58,
        const Color(0xFFFF8DAA),
        baseAlpha * .62,
      ),
      (
        Offset(size.width * (.12 + .13 * t), size.height * (.75 - .08 * t)),
        size.width * .50,
        const Color(0xFF77E4C5),
        baseAlpha * .48,
      ),
    ];
    for (final (center, radius, color, alpha) in blobs) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha * (.82 + .36 * t)),
            color.withValues(alpha: alpha * .48),
            Colors.transparent,
          ],
          stops: const [0, .45, 1],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }
    final colorWash = Paint()
      ..shader = LinearGradient(
        begin: Alignment(-1 + t * .45, -.8),
        end: Alignment(1 - t * .4, 1),
        colors: dark
            ? [
                const Color(0xFF211B3D).withValues(alpha: .42),
                const Color(0xFF102B36).withValues(alpha: .32),
                const Color(0xFF321F2A).withValues(alpha: .30),
              ]
            : [
                const Color(0xFFFFE2EC).withValues(alpha: .24),
                const Color(0xFFE7DEFF).withValues(alpha: .20),
                const Color(0xFFD7F6FF).withValues(alpha: .28),
              ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, colorWash);
    final haze = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          colors.surface.withValues(alpha: dark ? .08 : .04),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, haze);
  }

  @override
  bool shouldRepaint(covariant _AgentAmbientPainter oldDelegate) =>
      oldDelegate.colors != colors || oldDelegate.animation != animation;
}

class _AgentSparkleMark extends StatelessWidget {
  const _AgentSparkleMark({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.srcIn,
    shaderCallback: (bounds) => const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color(0xFFFF5D79),
        Color(0xFFFFC857),
        Color(0xFF43D6A5),
        Color(0xFF4185FF),
      ],
      stops: [0, .28, .58, 1],
    ).createShader(bounds),
    child: Icon(
      Icons.auto_awesome_rounded,
      size: 52,
      color: color,
      shadows: const [Shadow(color: Color(0x66428AFF), blurRadius: 18)],
    ),
  );
}
