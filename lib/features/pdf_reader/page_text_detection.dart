import 'package:pdfrx/pdfrx.dart';

enum PageTextKind { text, image, mixed, uncertain }

/// A page-level hint. Image objects may be illustrations, and a text layer
/// may contain invalid font mappings, so this is deliberately conservative.
PageTextKind classifyPageText({
  required String text,
  required bool largeImage,
}) {
  final meaningful = RegExp(
    r'[\p{L}\p{N}]',
    unicode: true,
  ).allMatches(text).length;
  final replacement = '\uFFFD'.allMatches(text).length;
  if (meaningful >= 3 && replacement <= meaningful ~/ 4) {
    return largeImage ? PageTextKind.mixed : PageTextKind.text;
  }
  if (meaningful == 0 && replacement == 0 && largeImage) {
    return PageTextKind.image;
  }
  return PageTextKind.uncertain;
}

Future<PageTextKind> inspectPageText(PdfPage page) async {
  final raw = await page.loadText();
  final text = raw?.fullText ?? '';
  final images = await page.loadImages();
  final pageArea = page.width * page.height;
  final largeImage =
      pageArea > 0 &&
      images.any(
        (image) =>
            image.width >= 100 &&
            image.height >= 100 &&
            image.bounds.width * image.bounds.height / pageArea >= 0.25,
      );
  return classifyPageText(text: text, largeImage: largeImage);
}
