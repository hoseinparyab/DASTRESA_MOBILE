import 'package:dastresa_mobile/app/theme/app_theme.dart';
import 'package:dastresa_mobile/core/models/app_settings.dart';
import 'package:dastresa_mobile/core/utils/hash_utils.dart';
import 'package:dastresa_mobile/features/annotations/data/repositories/shared_prefs_annotation_repository.dart';
import 'package:dastresa_mobile/features/annotations/data/repositories/shared_prefs_hub_loader.dart';
import 'package:dastresa_mobile/features/annotations/domain/entities/hub_item.dart';
import 'package:dastresa_mobile/features/pdf_reader/pdf_highlights.dart';
import 'package:dastresa_mobile/features/reading_progress/data/repositories/shared_prefs_reading_progress_repository.dart';
import 'package:dastresa_mobile/features/study_analytics/domain/services/study_session_tracker.dart';
import 'package:dastresa_mobile/features/study_analytics/presentation/widgets/focus_session_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'FocusSessionBar inactivity prompt wraps cleanly on 360dp RTL phone',
    (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(360, 640);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: Stack(
                children: [
                  Positioned(
                    top: 10,
                    left: 14,
                    right: 14,
                    child: Align(
                      alignment: AlignmentDirectional.topStart,
                      child: FocusSessionBar(
                        snapshot: const StudyTrackerSnapshot(
                          phase: TrackerPhase.paused,
                          inactivityPromptVisible: true,
                        ),
                        palette: ReaderPalette.of(ReaderThemeId.paper),
                        fa: true,
                        onPauseResume: () {},
                        onEndFocus: () {},
                        onConfirmContinue: () {},
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('ادامه مطالعه'), findsOneWidget);
    },
  );

  test(
    'UnifiedNotesHubService.deleteItem removes highlights using injected prefs',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final docId = sha256Hex('/tmp/sample.pdf');
      final progressRepo = SharedPrefsReadingProgressRepository(prefs);
      final annotationRepo = SharedPrefsAnnotationRepository(prefs);
      addTearDown(progressRepo.dispose);
      addTearDown(annotationRepo.dispose);

      await PdfHighlightStore.save(
        PdfHighlight(
          id: 'hl-1',
          documentId: docId,
          pageNumber: 3,
          color: 0xFFFDE047,
          rects: const [Rect.fromLTRB(0.1, 0.2, 0.8, 0.25)],
          text: 'نکته کلیدی برای حذف',
          createdAt: DateTime.utc(2027, 1, 1),
        ),
        prefs: prefs,
      );

      final hub = UnifiedNotesHubService(
        prefs: prefs,
        annotations: annotationRepo,
        progress: progressRepo,
      );
      final before = await hub.loadAll(recentDocuments: const []);
      expect(before.where((e) => e.id == 'hl-1'), hasLength(1));

      await hub.deleteItem(
        HubItem(
          id: 'hl-1',
          kind: HubItemKind.highlight,
          documentId: docId,
          documentTitle: 'sample',
          documentPath: '/tmp/sample.pdf',
          sourcePage: 3,
          originalQuote: 'نکته کلیدی برای حذف',
        ),
      );

      final after = await hub.loadAll(recentDocuments: const []);
      expect(after.where((e) => e.id == 'hl-1'), isEmpty);
    },
  );
}
