import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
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
  const AgentPage({super.key, this.service, this.tools});
  final AgentService? service;
  final AgentToolRegistry? tools;
  @override
  ConsumerState<AgentPage> createState() => _AgentPageState();
}

class _AgentPageState extends ConsumerState<AgentPage> {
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

  @override
  void initState() {
    super.initState();
    _restore();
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
        text.isEmpty ||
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
    final requestHistory = [
      ..._history,
      {'role': 'user', 'content': text},
    ];
    setState(() {
      _busy = true;
      _error = null;
      _activity = '正在思考';
      _turnStarted = true;
      _messages.add(AgentDisplayMessage('user', text));
      _history = [
        ...requestHistory,
        {'role': 'assistant', 'content': agentInterruptedText},
      ];
      _input.clear();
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
              leading: const Icon(Icons.today_outlined),
              title: const Text('查询今天的课程'),
              subtitle: const Text('查看上课时间和教室'),
              onTap: () => Navigator.pop(sheetContext, '今天有哪些课，分别在哪上？'),
            ),
            ListTile(
              leading: const Icon(Icons.assignment_outlined),
              title: const Text('查看待办作业'),
              subtitle: const Text('列出还没有完成的作业'),
              onTap: () => Navigator.pop(sheetContext, '列出还没完成的作业'),
            ),
            ListTile(
              leading: const Icon(Icons.tune_rounded),
              title: const Text('Agent 设置'),
              subtitle: const Text('修改模型服务和连接配置'),
              onTap: () => Navigator.pop(sheetContext, 'settings'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'settings') {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => const AgentSettingsPage()),
      );
      return;
    }
    _input.text = action;
    _input.selection = TextSelection.collapsed(offset: _input.text.length);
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
        title: const Text('Agent'),
        actions: [
          IconButton(
            tooltip: '聊天记录',
            onPressed: chats.loaded && chats.loadError == null
                ? _openHistory
                : null,
            icon: const Icon(Icons.history_rounded),
          ),
          IconButton(
            tooltip: '新建会话',
            onPressed: _chatsReady ? _newConversation : null,
            icon: const Icon(Icons.add_comment_outlined),
          ),
          PopupMenuButton<String>(
            tooltip: '导出对话',
            enabled: _messages.isNotEmpty,
            onSelected: _export,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'copy', child: Text('复制完整对话')),
              PopupMenuItem(value: 'share', child: Text('分享 / 导出对话')),
            ],
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(child: _AgentAmbientBackground(colors: colors)),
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
                            child: _buildWelcome(topInset, available),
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
                          color: colors.surfaceContainerHighest.withValues(
                            alpha: .74,
                          ),
                          borderRadius: BorderRadius.circular(30),
                          border: Border.all(
                            color: colors.outlineVariant.withValues(alpha: .5),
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
                                tooltip: '快捷操作',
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
                                        ? '问问你的校园助手…'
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
                                      : colors.primary,
                                  foregroundColor: _busy
                                      ? colors.onErrorContainer
                                      : colors.onPrimary,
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

  Widget _buildWelcome(double topInset, bool available) => LayoutBuilder(
    builder: (context, constraints) {
      final colors = Theme.of(context).colorScheme;
      final availableHeight = constraints.maxHeight.isFinite
          ? constraints.maxHeight
          : MediaQuery.sizeOf(context).height;
      final centerHeight = max(430.0, availableHeight - topInset - 120);
      final prompts = <({IconData icon, String label, String value})>[
        (
          icon: Icons.calendar_month_outlined,
          label: '今天的课程',
          value: '今天有哪些课，分别在哪上？',
        ),
        (icon: Icons.assignment_outlined, label: '未完成作业', value: '列出还没完成的作业'),
        (
          icon: Icons.account_balance_wallet_outlined,
          label: '查电费余额',
          value: '查询宿舍电费余额',
        ),
        (icon: Icons.fact_check_outlined, label: '待办问卷', value: '有哪些待填写的学工问卷？'),
      ];
      return ListView(
        padding: EdgeInsets.fromLTRB(20, topInset + 8, 20, 28),
        children: [
          SizedBox(
            height: centerHeight,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _AgentSparkleMark(color: colors.primary),
                const SizedBox(height: 22),
                Text(
                  '你好，今天想做什么？',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -1.1,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '课表、作业、校园服务，都可以直接交给我。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 28),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 9,
                    runSpacing: 9,
                    children: [
                      for (final prompt in prompts)
                        ActionChip(
                          avatar: Icon(prompt.icon, size: 17),
                          label: Text(prompt.label),
                          onPressed: available
                              ? () => _startSend(prompt.value)
                              : null,
                          side: BorderSide(
                            color: colors.outlineVariant.withValues(alpha: .6),
                          ),
                          backgroundColor: colors.surface.withValues(
                            alpha: .48,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 8,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Center(
            child: Text(
              '对话会自动保存在本机。需要执行修改操作时，我会先向你确认。',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.onSurfaceVariant.withValues(alpha: .78),
                fontSize: 12,
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _AgentAmbientBackground extends StatelessWidget {
  const _AgentAmbientBackground({required this.colors});
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(
      painter: _AgentAmbientPainter(colors),
      child: const SizedBox.expand(),
    ),
  );
}

class _AgentAmbientPainter extends CustomPainter {
  const _AgentAmbientPainter(this.colors);
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final dark =
        ThemeData.estimateBrightnessForColor(colors.surface) == Brightness.dark;
    final alpha = dark ? .24 : .14;
    final blobs = [
      (
        Offset(size.width * .18, size.height * .94),
        size.width * .78,
        colors.primary,
      ),
      (
        Offset(size.width * .86, size.height * .86),
        size.width * .62,
        colors.secondary,
      ),
      (
        Offset(size.width * .52, size.height * .72),
        size.width * .46,
        colors.tertiary,
      ),
    ];
    for (final (center, radius, color) in blobs) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha),
            color.withValues(alpha: alpha * .34),
            Colors.transparent,
          ],
          stops: const [0, .34, 1],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }
    final haze = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          colors.surface.withValues(alpha: dark ? .04 : .18),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, haze);
  }

  @override
  bool shouldRepaint(covariant _AgentAmbientPainter oldDelegate) =>
      oldDelegate.colors != colors;
}

class _AgentSparkleMark extends StatelessWidget {
  const _AgentSparkleMark({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 58,
    height: 58,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: color.withValues(alpha: .12),
      boxShadow: [
        BoxShadow(
          color: color.withValues(alpha: .24),
          blurRadius: 32,
          spreadRadius: 8,
        ),
      ],
    ),
    child: ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => const LinearGradient(
        colors: [Color(0xFFFF5C8A), Color(0xFF6B8CFF), Color(0xFF42D9B4)],
      ).createShader(bounds),
      child: const Icon(Icons.auto_awesome_rounded, size: 38),
    ),
  );
}
