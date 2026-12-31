import 'package:dastresa_mobile/features/annotations/domain/entities/hub_item.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final sample = [
    HubItem(
      id: 'n1',
      kind: HubItemKind.note,
      documentId: 'd1',
      documentTitle: 'کتاب فلسفه',
      documentPath: '/a.pdf',
      sourcePage: 12,
      originalQuote: 'می‌رود به سوی آزادی',
      userText: 'یادداشت مهم درباره سیمون وی',
      createdAt: DateTime.utc(2026, 12, 10),
    ),
    HubItem(
      id: 'h1',
      kind: HubItemKind.highlight,
      documentId: 'd1',
      documentTitle: 'کتاب فلسفه',
      documentPath: '/a.pdf',
      sourcePage: 4,
      originalQuote: 'نکته کلیدی اول',
      colorValue: 0xFFFDE047,
      createdAt: DateTime.utc(2026, 12, 20),
    ),
    HubItem(
      id: 'o1',
      kind: HubItemKind.ocrQuote,
      documentId: 'd2',
      documentTitle: 'مقاله دوم',
      documentPath: '/b.pdf',
      sourcePage: 3,
      originalQuote: 'نقل قول اسکن شده',
      colorValue: 0xFFBBF7D0,
      createdAt: DateTime.utc(2026, 12, 15),
    ),
    HubItem(
      id: 'b1',
      kind: HubItemKind.bookmark,
      documentId: 'd2',
      documentTitle: 'مقاله دوم',
      documentPath: '/b.pdf',
      sourcePage: 9,
      originalQuote: 'نشانک فصل دوم',
      createdAt: DateTime.utc(2026, 12, 25),
    ),
  ];

  test('filters by kind (including highlights grouping OCR quotes), color, and doc', () {
    final highlightsOnly = applyHubFilterAndSort(
      sample,
      const HubFilter(kind: HubItemKind.highlight),
    );
    expect(highlightsOnly.map((e) => e.id).toList(), ['h1', 'o1']);

    final yellowOnly = applyHubFilterAndSort(
      sample,
      const HubFilter(colorValue: 0xFFFDE047),
    );
    expect(yellowOnly.map((e) => e.id).toList(), ['h1']);

    final doc1Only = applyHubFilterAndSort(
      sample,
      const HubFilter(documentId: 'd1', sort: HubSortOrder.sourceOrder),
    );
    expect(doc1Only.map((e) => e.id).toList(), ['h1', 'n1']);
  });

  test('search matches Persian Arabic-variant and ZWNJ forms cleanly', () {
    final hits = applyHubFilterAndSort(
      sample,
      const HubFilter(searchQuery: 'ميرود'), // Arabic yeh without ZWNJ
    );
    expect(hits.map((e) => e.id).toList(), ['n1']);
  });

  test('sorts oldest vs newest correctly', () {
    final oldest = applyHubFilterAndSort(
      sample,
      const HubFilter(sort: HubSortOrder.oldest),
    );
    expect(oldest.first.id, 'n1');
    expect(oldest.last.id, 'b1');
  });
}
