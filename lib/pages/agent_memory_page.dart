import 'package:flutter/material.dart';

import '../widgets/top_fade_scroll_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/agent_models.dart';
import '../services/agent_memory_store.dart';
import '../widgets/app_ui_kit.dart';
import '../widgets/campus_loading_mark.dart';

class AgentMemoryPage extends ConsumerWidget {
  const AgentMemoryPage({super.key});

  Future<void> _editMemory(
    BuildContext context,
    WidgetRef ref, {
    AgentMemoryItem? item,
  }) async {
    final controller = TextEditingController(text: item?.content ?? '');
    final formKey = GlobalKey<FormState>();
    final content = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(item == null ? '添加记忆' : '编辑记忆'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            minLines: 2,
            maxLines: 5,
            maxLength: AgentMemoryStore.maxContentLength,
            decoration: const InputDecoration(
              hintText: '例如：我偏好简洁的回答',
              helperText: '只记录你希望 Agent 在新对话中参考的内容',
              border: OutlineInputBorder(),
            ),
            validator: (value) {
              if (value == null || value.trim().isEmpty) return '请输入记忆内容';
              if (value.trim().length > AgentMemoryStore.maxContentLength) {
                return '最多 500 个字符';
              }
              return null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.pop(context, controller.text);
              }
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (content == null || !context.mounted) return;
    try {
      final store = ref.read(agentMemoriesProvider);
      if (item == null) {
        await store.add(content);
      } else {
        await store.update(item.id, content);
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(item == null ? '记忆已添加' : '记忆已更新')),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_message(error))));
      }
    }
  }

  Future<void> _deleteMemory(
    BuildContext context,
    WidgetRef ref,
    AgentMemoryItem item,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这条记忆？'),
        content: Text('“${item.content}”'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('保留'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(agentMemoriesProvider).delete(item.id);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_message(error))));
      }
    }
  }

  Future<void> _clearMemories(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空所有记忆？'),
        content: const Text('所有本机保存的 Agent 记忆都会删除。此操作无法撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(agentMemoriesProvider).clear();
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_message(error))));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(agentMemoriesProvider);
    final colors = Theme.of(context).colorScheme;
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('Agent 记忆'),
        actions: [
          if (store.items.isNotEmpty)
            IconButton(
              tooltip: '清空所有记忆',
              onPressed: () => _clearMemories(context, ref),
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
          IconButton(
            tooltip: '添加记忆',
            onPressed:
                !store.loaded ||
                    store.loadError != null ||
                    store.items.length >= AgentMemoryStore.maxItems
                ? null
                : () => _editMemory(context, ref),
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: !store.loaded
          ? Padding(
              padding: EdgeInsets.only(top: topInset),
              child: const Center(child: CampusLoadingMark(size: 36)),
            )
          : store.loadError != null
          ? Padding(
              padding: EdgeInsets.only(top: topInset),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(store.loadError!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: store.retryLoad,
                        child: const Text('重试加载'),
                      ),
                    ],
                  ),
                ),
              ),
            )
          : TopFadeScrollView(
              topInset: topInset,
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, topInset + 14, 16, 28),
                children: [
                  AppCard(
                    variant: AppCardVariant.filled,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.privacy_tip_outlined,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                '你自己管理 Agent 的长期记忆',
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          '记忆只保存在本机。每次向模型发送消息时，它都会随上下文发送给你配置的模型服务；Agent 不会自动新增记忆。登出时会一并清除。',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (store.saveError != null) ...[
                    AppCard(
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              store.saveError!,
                              style: TextStyle(color: colors.error),
                            ),
                          ),
                          TextButton(
                            onPressed: store.retrySave,
                            child: const Text('重试保存'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (store.items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 50),
                      child: Column(
                        children: [
                          Icon(Icons.psychology_outlined, size: 46),
                          SizedBox(height: 12),
                          Text('还没有保存记忆'),
                          SizedBox(height: 6),
                          Text('添加回答偏好、长期目标或其他希望 Agent 记住的内容。'),
                        ],
                      ),
                    )
                  else ...[
                    Text(
                      '已保存 ${store.items.length}/${AgentMemoryStore.maxItems}',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 8),
                    ...store.items.map(
                      (item) => Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: AppCard(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: SelectableText(item.content)),
                              PopupMenuButton<String>(
                                tooltip: '记忆操作',
                                onSelected: (action) {
                                  if (action == 'edit') {
                                    _editMemory(context, ref, item: item);
                                  } else if (action == 'delete') {
                                    _deleteMemory(context, ref, item);
                                  }
                                },
                                itemBuilder: (context) => const [
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text('编辑'),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text('删除'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  String _message(Object error) =>
      error is AgentException ? error.message : '操作未完成，请稍后重试';
}
