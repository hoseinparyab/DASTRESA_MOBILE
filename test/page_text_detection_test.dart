import 'package:flutter_test/flutter_test.dart';
import 'package:dastresa_mobile/features/pdf_reader/page_text_detection.dart';

void main() {
  test('classifies text, image, mixed and uncertain pages', () {
    expect(classifyPageText(text: 'سلام دنیا', largeImage: false), PageTextKind.text);
    expect(classifyPageText(text: '', largeImage: true), PageTextKind.image);
    expect(classifyPageText(text: 'سلام دنیا', largeImage: true), PageTextKind.mixed);
    expect(classifyPageText(text: '\uFFFD', largeImage: false), PageTextKind.uncertain);
    expect(classifyPageText(text: '', largeImage: false), PageTextKind.uncertain);
  });
}
