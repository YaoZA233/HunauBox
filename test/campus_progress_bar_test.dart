import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_hunan_agri/widgets/campus_progress_bar.dart';

void main() {
  testWidgets('determinate progress animates to its exact value', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 200,
            child: CampusProgressBar(value: .4, minHeight: 5),
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 240));
    final barPaint = find.descendant(
      of: find.byType(CampusProgressBar),
      matching: find.byType(CustomPaint),
    );
    expect(barPaint, findsOneWidget);
    final firstPainter = tester.widget<CustomPaint>(barPaint).painter;
    await tester.pump(const Duration(milliseconds: 500));
    final secondPainter = tester.widget<CustomPaint>(barPaint).painter;
    expect(secondPainter, isNot(same(firstPainter)));

    expect(
      find.text('40%'),
      findsNothing,
    ); // Semantics is not rendered as text.
    expect(tester.getSemantics(find.byType(CampusProgressBar)).value, '40%');
  });

  testWidgets('reduced motion presents the target immediately', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: SizedBox(
              width: 200,
              child: CampusProgressBar(value: .65, minHeight: 5),
            ),
          ),
        ),
      ),
    );
    final barPaint = find.descendant(
      of: find.byType(CampusProgressBar),
      matching: find.byType(CustomPaint),
    );
    expect(barPaint, findsOneWidget);
    final initialPainter = tester.widget<CustomPaint>(barPaint).painter;
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<CustomPaint>(barPaint).painter, same(initialPainter));

    expect(tester.getSemantics(find.byType(CampusProgressBar)).value, '65%');
  });
}
