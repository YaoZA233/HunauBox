import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_hunan_agri/pages/notice_page.dart';
import 'package:smart_hunan_agri/providers/notice_provider.dart';

class _NoticeNotifier extends NoticeNotifier {
  _NoticeNotifier(super.ref, NoticeState initialState) {
    state = initialState;
  }

  Completer<void>? pendingRefresh;

  @override
  Future<void> refresh() async {
    await pendingRefresh?.future;
  }
}

final _notices = List.generate(
  20,
  (index) => MessageModel(
    idCode: '$index',
    title: 'Notice $index',
    content: 'Campus notice with a short summary.',
    createrName: 'Campus',
    sendTime: '2026-12-21 12:00:00',
    isRead: true,
    hasRedDot: false,
    countAll: 0,
    countRead: 0,
  ),
);

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'notice content scrolls and blurs under the $brightness toolbar',
      (tester) async {
        final captureKey = GlobalKey();
        const wallpaper = Color(0xFF62845A);
        await tester.pumpWidget(
          RepaintBoundary(
            key: captureKey,
            child: ProviderScope(
              overrides: [
                noticeProvider.overrideWith(
                  (ref) => _NoticeNotifier(
                    ref,
                    NoticeState(messages: _notices, hasMore: false),
                  ),
                ),
              ],
              child: MaterialApp(
                theme: ThemeData(
                  brightness: brightness,
                  scaffoldBackgroundColor: Colors.transparent,
                ),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(padding: const EdgeInsets.only(top: 24)),
                  child: ColoredBox(color: wallpaper, child: child),
                ),
                home: const NoticePage(),
              ),
            ),
          ),
        );
        final bar = tester.getRect(find.byType(AppBar));
        final title = tester.getRect(find.text('通知'));
        final search = find.byType(TextField);
        expect(bar.bottom, 24 + kToolbarHeight);
        expect(tester.getTopLeft(search).dy, greaterThan(bar.bottom));
        final scroll = tester.widget<CustomScrollView>(
          find.byType(CustomScrollView),
        );
        scroll.controller!.jumpTo(
          tester.getTopLeft(search).dy - bar.bottom + 22,
        );
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(search).dy, lessThan(bar.bottom));
        expect(tester.getBottomLeft(search).dy, greaterThan(bar.bottom));
        expect(tester.getRect(find.text('通知')), title);

        final boundary =
            captureKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final blur = tester.renderObject<RenderBackdropFilter>(
          find.byType(BackdropFilter),
        );
        final (blurred, unblurred) = (await tester.runAsync(() async {
          Future<(Uint8List, int)> pixels() async {
            final image = await boundary.toImage();
            final data = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            final width = image.width;
            image.dispose();
            return (data.buffer.asUint8List(), width);
          }

          final blurred = await pixels();
          blur.enabled = false;
          await tester.pump();
          return (blurred, await pixels());
        }))!;
        Color pixel((Uint8List, int) frame, int x, int y) {
          final i = (y * frame.$2 + x) * 4;
          return Color.fromARGB(
            frame.$1[i + 3],
            frame.$1[i],
            frame.$1[i + 1],
            frame.$1[i + 2],
          );
        }

        final y = bar.bottom.toInt() - 15;
        expect(pixel(blurred, 2, y), wallpaper);
        expect(pixel(blurred, 2, bar.bottom.toInt()), wallpaper);
        expect(
          Iterable<int>.generate(
            36,
            (i) => i + 14,
          ).any((x) => pixel(blurred, x, y) != pixel(unblurred, x, y)),
          isTrue,
          reason: 'The scroll content behind the toolbar is actually blurred.',
        );
      },
    );
  }

  testWidgets(
    'pull to refresh appears below the toolbar and back still works',
    (tester) async {
      late _NoticeNotifier notifier;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            noticeProvider.overrideWith((ref) {
              return notifier = _NoticeNotifier(
                ref,
                NoticeState(messages: _notices, hasMore: false),
              );
            }),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) {
                return Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const NoticePage(),
                      ),
                    ),
                    child: const Text('Open'),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      notifier.pendingRefresh = Completer<void>();
      await tester.dragFrom(const Offset(300, 150), const Offset(0, 420));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        tester.getCenter(find.byType(RefreshProgressIndicator)).dy,
        greaterThan(tester.getBottomLeft(find.byType(AppBar)).dy),
      );
      notifier.pendingRefresh!.complete();
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
    },
  );
}
