import 'dart:async';
import 'dart:io';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_hunan_agri/providers/homework_provider.dart';
import 'package:smart_hunan_agri/pages/homework_page.dart';
import 'package:smart_hunan_agri/services/homework_storage.dart';

class DelayedHomeworkStorage extends HomeworkStorage {
  final firstSaveStarted = Completer<void>();
  final allowFirstSave = Completer<void>();
  List<HomeworkModel> items = [];
  int writes = 0;

  @override
  Future<List<HomeworkModel>?> readHomeworkList() async => List.of(items);

  @override
  Future<void> saveHomeworkList(
    List<HomeworkModel> list, {
    bool throwOnError = false,
  }) async {
    writes++;
    if (writes == 1) {
      firstSaveStarted.complete();
      await allowFirstSave.future;
    }
    items = List.of(list);
  }
}

class InitializingHomeworkStorage extends HomeworkStorage {
  final readGate = Completer<List<HomeworkModel>?>();
  List<HomeworkModel> items = [];
  bool failSave = false;

  @override
  Future<List<HomeworkModel>?> readHomeworkList() => readGate.future;

  @override
  Future<void> saveHomeworkList(
    List<HomeworkModel> list, {
    bool throwOnError = false,
  }) async {
    if (failSave) throw StateError('disk write failed');
    items = List.of(list);
  }
}

HomeworkModel manual(String id) => HomeworkModel(
  id: id,
  title: id,
  courseName: '测试课程',
  status: HomeworkStatus.pending,
  studentId: 'test',
  isManual: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'concurrent manual additions retain both items on disk and in state',
    () async {
      final storage = DelayedHomeworkStorage();
      final container = ProviderContainer(
        overrides: [homeworkStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);
      final notifier = container.read(homeworkProvider.notifier);
      final first = notifier.addManualHomework(manual('first'));
      await storage.firstSaveStarted.future;
      final second = notifier.addManualHomework(manual('second'));
      await Future<void>.delayed(Duration.zero);
      storage.allowFirstSave.complete();
      await Future.wait([first, second]);
      expect(storage.items.map((item) => item.id), ['first', 'second']);
      expect(container.read(homeworkProvider).value!.map((item) => item.id), [
        'first',
        'second',
      ]);
    },
  );
  test(
    'refresh waits for local initialization, preserves manual data and coalesces requests',
    () async {
      final storage = InitializingHomeworkStorage();
      var calls = 0;
      final container = ProviderContainer(
        overrides: [
          homeworkStorageProvider.overrideWithValue(storage),
          homeworkRemoteLoaderProvider.overrideWithValue(() async {
            calls++;
            return [manual('remote').copyWith(isManual: false)];
          }),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(homeworkProvider.notifier);
      final first = notifier.refresh();
      final second = notifier.refresh();
      await Future<void>.delayed(Duration.zero);
      expect(calls, 0);
      storage.readGate.complete([manual('local')]);
      await Future.wait([first, second]);
      expect(calls, 1);
      expect(storage.items.map((item) => item.id), ['remote', 'local']);
      expect(container.read(homeworkProvider).value!.map((item) => item.id), [
        'remote',
        'local',
      ]);
    },
  );

  test('refresh persistence failure keeps the previously saved list', () async {
    final storage = InitializingHomeworkStorage()..failSave = true;
    storage.readGate.complete([manual('local')]);
    final container = ProviderContainer(
      overrides: [
        homeworkStorageProvider.overrideWithValue(storage),
        homeworkRemoteLoaderProvider.overrideWithValue(
          () async => [manual('remote').copyWith(isManual: false)],
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(homeworkProvider.notifier).refresh();
    final state = container.read(homeworkProvider);
    expect(state.hasError, isTrue);
    expect(state.value!.map((item) => item.id), ['local']);
  });

  test(
    'corrupt local file is kept intact and remote refresh is refused',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'homework_corrupt_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/homework_list.json');
      await file.writeAsString('{broken');
      var calls = 0;
      final container = ProviderContainer(
        overrides: [
          homeworkStorageProvider.overrideWithValue(
            HomeworkStorage(baseDirectory: directory),
          ),
          homeworkRemoteLoaderProvider.overrideWithValue(() async {
            calls++;
            return <HomeworkModel>[];
          }),
        ],
      );
      addTearDown(container.dispose);
      await container.read(homeworkProvider.notifier).refresh();
      expect(container.read(homeworkProvider).hasError, isTrue);
      expect(calls, 0);
      expect(await file.readAsString(), '{broken');
    },
  );

  testWidgets('refresh failure shows stored homework and an actionable retry', (
    tester,
  ) async {
    final storage = InitializingHomeworkStorage();
    storage.readGate.complete([manual('local')]);
    final container = ProviderContainer(
      overrides: [
        homeworkStorageProvider.overrideWithValue(storage),
        homeworkRemoteLoaderProvider.overrideWithValue(
          () async => throw StateError('offline'),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: HomeworkPage()),
      ),
    );
    await tester.pumpAndSettle();
    await container.read(homeworkProvider.notifier).refresh();
    await tester.pumpAndSettle();
    expect(find.text('local'), findsOneWidget);
    expect(find.text('作业同步失败，正在显示已保存的作业。'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });
}
