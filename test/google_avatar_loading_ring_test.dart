import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_hunan_agri/widgets/google_avatar_loading_ring.dart';

void main() {
  testWidgets('shows a framed avatar with loading semantics', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: GoogleAvatarLoadingRing(isLoading: true, size: 88),
        ),
      ),
    );

    expect(find.byType(GoogleAvatarLoadingRing), findsOneWidget);
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
    expect(find.bySemanticsLabel('正在登录，头像加载中'), findsOneWidget);
    expect(
      tester.getSize(find.byType(GoogleAvatarLoadingRing)),
      const Size(88, 88),
    );

    await tester.pump(const Duration(milliseconds: 700));
    expect(find.bySemanticsLabel('正在登录，头像加载中'), findsOneWidget);
  });

  testWidgets('does not animate when motion is reduced', (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          home: Scaffold(body: GoogleAvatarLoadingRing(isLoading: true)),
        ),
      ),
    );

    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });
}
