import 'package:dastresa_mobile/features/pdf_reader/pdf_cover_thumbnail.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'PdfCoverThumbnail renders fallback safely for missing or invalid paths',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PdfCoverThumbnail(
              path: '/nonexistent/path/missing.pdf',
              width: 56,
              height: 76,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byIcon(Icons.menu_book_outlined), findsOneWidget);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PdfCoverThumbnail(
              path: '/nonexistent/path/done.pdf',
              completed: true,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byIcon(Icons.check_circle_outline_rounded), findsOneWidget);
    },
  );
}
