import 'package:dastresa_mobile/features/pdf_reader/reading_ruler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'ReadingRulerOverlay moves smoothly via handle drag, rail drag, and arrow buttons',
    (tester) async {
      var fraction = 0.3;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => SizedBox(
                width: 400,
                height: 800,
                child: ReadingRulerOverlay(
                  fraction: fraction,
                  onChanged: (next) => setState(() => fraction = next),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final initial = fraction;
      await tester.tap(find.byKey(const ValueKey('reading_ruler_down')));
      await tester.pumpAndSettle();
      expect(fraction, greaterThan(initial));

      final afterDown = fraction;
      await tester.tap(find.byKey(const ValueKey('reading_ruler_up')));
      await tester.pumpAndSettle();
      expect(fraction, lessThan(afterDown));

      final beforeDrag = fraction;
      await tester.drag(
        find.byKey(const ValueKey('reading_ruler_handle')),
        const Offset(0, 120),
      );
      await tester.pumpAndSettle();
      expect(fraction, greaterThan(beforeDrag + 0.05));

      final beforeRailDrag = fraction;
      await tester.drag(
        find.byKey(const ValueKey('reading_ruler_top_rail')),
        const Offset(0, -100),
      );
      await tester.pumpAndSettle();
      expect(fraction, lessThan(beforeRailDrag - 0.05));
    },
  );
}
