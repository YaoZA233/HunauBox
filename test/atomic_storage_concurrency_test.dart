import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_hunan_agri/utils/atomic_storage_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('并发写同一文件都完成，结果为某次完整写入', () async {
    final dir = await Directory.systemTemp.createTemp('atomic_storage_test_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/data.json');
    final contents = List.generate(
      10,
      (i) => '{"id":$i,"data":"${'x' * 8192}"}',
    );
    await Future.wait(
      contents.map(
        (content) => AtomicStorageHelper.atomicWriteString(file, content),
      ),
    );
    expect(contents, contains(await file.readAsString()));
  });

  test(
    'failed write preserves destination and does not poison later writes',
    () async {
      final dir = await Directory.systemTemp.createTemp('atomic_storage_test_');
      addTearDown(() => dir.delete(recursive: true));
      final destination = Directory('${dir.path}/occupied');
      await destination.create();
      final marker = File('${destination.path}/keep');
      await marker.writeAsString('keep');
      final file = File(destination.path);
      await expectLater(
        AtomicStorageHelper.atomicWriteString(file, '{"id":1}'),
        throwsA(isA<FileSystemException>()),
      );
      expect(await marker.readAsString(), 'keep');
      await marker.delete();
      await destination.delete();
      await AtomicStorageHelper.atomicWriteString(file, '{"id":2}');
      expect(await file.readAsString(), '{"id":2}');
    },
  );

  test('invalid old JSON cannot replace a valid backup', () async {
    final dir = await Directory.systemTemp.createTemp('atomic_storage_test_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/data.json');
    final backup = File('${file.path}.bak');
    await file.writeAsString('{"id":1}');
    await AtomicStorageHelper.atomicWriteString(file, '{"id":2}');
    expect(await backup.readAsString(), '{"id":1}');
    await file.writeAsString('{broken');
    await AtomicStorageHelper.atomicWriteString(file, '{"id":3}');
    expect(await backup.readAsString(), '{"id":1}');
    expect(await file.readAsString(), '{"id":3}');
  });
}
