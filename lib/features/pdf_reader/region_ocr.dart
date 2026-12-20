import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tesseract_ocr/tesseract_ocr.dart';
import 'package:tesseract_ocr/ocr_engine_config.dart';

import '../../core/models/app_settings.dart';
import '../../core/widgets/dastresa_loading.dart';
import '../highlight/highlight_card_sheet.dart';

class RegionQuote {
  const RegionQuote(this.path, this.page, this.rect, this.text);
  final String path;
  final int page;
  final Rect rect; // Normalized coordinates from the top-left of the page.
  final String text;

  Map<String, dynamic> toJson() => {
    'path': path,
    'page': page,
    'text': text,
    'rect': [rect.left, rect.top, rect.right, rect.bottom],
  };

  factory RegionQuote.fromJson(Map<String, dynamic> json) {
    final r = (json['rect'] as List).cast<num>();
    return RegionQuote(
      json['path'] as String,
      json['page'] as int,
      Rect.fromLTRB(
        r[0].toDouble(),
        r[1].toDouble(),
        r[2].toDouble(),
        r[3].toDouble(),
      ),
      json['text'] as String,
    );
  }
}

class RegionQuoteStore {
  static const _key = 'dastresa.regionQuotes.v1';
  static Future<List<RegionQuote>> load(String path) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => RegionQuote.fromJson((e as Map).cast<String, dynamic>()))
          .where((q) => q.path == path)
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(RegionQuote quote) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    final list = raw == null ? <dynamic>[] : (jsonDecode(raw) as List);
    list.add(quote.toJson());
    if (!await prefs.setString(_key, jsonEncode(list))) {
      throw StateError('Could not save quote');
    }
  }
}

Future<Uint8List> _png(PdfImage image) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(image.pixels);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: image.width,
      height: image.height,
      pixelFormat: ui.PixelFormat.bgra8888,
    );
    try {
      final codec = await descriptor.instantiateCodec();
      try {
        final frame = await codec.getNextFrame();
        try {
          final data = await frame.image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          if (data == null) throw StateError('Image encoding failed');
          return data.buffer.asUint8List(
            data.offsetInBytes,
            data.lengthInBytes,
          );
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
      buffer.dispose();
    }
  } finally {
    image.dispose();
  }
}

class RegionOcrScreen extends StatefulWidget {
  const RegionOcrScreen({
    super.key,
    required this.document,
    required this.path,
    required this.page,
    required this.language,
    this.initialRect,
  });
  final PdfDocument document;
  final String path;
  final int page;
  final AppLanguage language;
  final Rect? initialRect;
  @override
  State<RegionOcrScreen> createState() => _RegionOcrScreenState();
}

class _RegionOcrScreenState extends State<RegionOcrScreen> {
  Uint8List? _preview;
  Rect? _rect;
  Offset? _anchor;
  final TransformationController _zoomController = TransformationController();
  Size _viewport = Size.zero;
  bool _panMode = false;
  bool _busy = false;
  bool _failed = false;
  @override
  void dispose() {
    _zoomController.dispose();
    super.dispose();
  }

  void _zoomBy(double factor) {
    final current = _zoomController.value;
    final oldScale = current.getMaxScaleOnAxis();
    final scale = (oldScale * factor).clamp(1.0, 4.0);
    final ratio = scale / oldScale;
    final center = _viewport.center(Offset.zero);
    final tx = (center.dx - (center.dx - current.storage[12]) * ratio).clamp(
      _viewport.width * (1 - scale),
      0.0,
    );
    final ty = (center.dy - (center.dy - current.storage[13]) * ratio).clamp(
      _viewport.height * (1 - scale),
      0.0,
    );
    _zoomController.value = Matrix4.diagonal3Values(scale, scale, 1)
      ..setEntry(0, 3, tx)
      ..setEntry(1, 3, ty);
  }

  bool get _fa => widget.language == AppLanguage.fa;
  String tr(String fa, String en) => _fa ? fa : en;

  @override
  void initState() {
    super.initState();
    _rect = widget.initialRect;
    _load();
  }

  Future<void> _load() async {
    try {
      final page = widget.document.pages[widget.page - 1];
      final scale = 1800 / page.width;
      final image = await page.render(
        fullWidth: page.width * scale,
        fullHeight: page.height * scale,
      );
      if (image == null) throw StateError('Render failed');
      final bytes = await _png(image);
      if (mounted) setState(() => _preview = bytes);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _extract() async {
    final rect = _rect;
    if (rect == null || rect.width < .01 || rect.height < .01 || _busy) return;
    setState(() => _busy = true);
    File? file;
    try {
      final page = widget.document.pages[widget.page - 1];
      final scale = (2200 / page.width).clamp(1.0, 5.0);
      final w = (page.width * scale).ceil();
      final h = (page.height * scale).ceil();
      final x = (rect.left * w).floor().clamp(0, w - 1);
      final y = (rect.top * h).floor().clamp(0, h - 1);
      final right = (rect.right * w).ceil().clamp(x + 1, w);
      final bottom = (rect.bottom * h).ceil().clamp(y + 1, h);
      final image = await page.render(
        x: x,
        y: y,
        width: right - x,
        height: bottom - y,
        fullWidth: w.toDouble(),
        fullHeight: h.toDouble(),
      );
      if (image == null) throw StateError('Render failed');
      final bytes = await _png(image);
      final temp = await getTemporaryDirectory();
      final dir = await temp.createTemp('dastresa_ocr_');
      file = File('${dir.path}/region.png');
      await file.writeAsBytes(bytes, flush: true);
      final text = await TesseractOcr.extractText(
        file.path,
        config: OCRConfig(
          language: 'fas',
          engine: OCREngine.tesseract,
          options: {'tessedit_pageseg_mode': '6'},
        ),
      );
      if (!mounted) return;
      await _edit(text, rect);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'استخراج متن ناموفق بود. دوباره تلاش کنید.',
                'Text extraction failed. Please retry.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (file != null) {
        try {
          await file.parent.delete(recursive: true);
        } catch (_) {}
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(String text, Rect rect) async {
    final controller = TextEditingController(text: text.trim());
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('ویرایش نقل‌قول', 'Edit quote')),
        content: TextField(
          controller: controller,
          minLines: 4,
          maxLines: 10,
          textDirection: TextDirection.rtl,
          decoration: InputDecoration(
            hintText: tr('متن استخراج‌شده', 'Extracted text'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr('انصراف', 'Cancel')),
          ),
          TextButton(
            onPressed: () async {
              if (controller.text.trim().isEmpty) return;
              try {
                await RegionQuoteStore.save(
                  RegionQuote(
                    widget.path,
                    widget.page,
                    rect,
                    controller.text.trim(),
                  ),
                );
                if (dialogContext.mounted) Navigator.pop(dialogContext, true);
              } catch (_) {
                if (dialogContext.mounted) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(
                      content: Text(tr('ذخیره ناموفق بود', 'Save failed')),
                    ),
                  );
                }
              }
            },
            child: Text(tr('ذخیره', 'Save')),
          ),
        ],
      ),
    );
    final controllerText = controller.text.trim();
    controller.dispose();
    if (saved == true && mounted) {
      await showHighlightCardSheet(
        context: context,
        initialText: controllerText,
        documentTitle: widget.path.split(Platform.pathSeparator).last,
        pageNumber: widget.page,
      );
      if (mounted) Navigator.pop(context);
    }
  }

  Offset _point(Offset p, Size size) => Offset(
    (p.dx / size.width).clamp(0.0, 1.0),
    (p.dy / size.height).clamp(0.0, 1.0),
  );

  @override
  Widget build(BuildContext context) {
    final page = widget.document.pages[widget.page - 1];
    return Scaffold(
      appBar: AppBar(
        title: Text(
          tr('استخراج متن از این بخش', 'Extract text from this area'),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                tr('دور متن کادر بکشید.', 'Draw a box around the text.'),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: tr('کوچک‌نمایی', 'Zoom out'),
                  onPressed: _busy ? null : () => _zoomBy(0.8),
                  icon: const Icon(Icons.zoom_out),
                ),
                IconButton(
                  tooltip: tr('بزرگ‌نمایی', 'Zoom in'),
                  onPressed: _busy ? null : () => _zoomBy(1.25),
                  icon: const Icon(Icons.zoom_in),
                ),
                IconButton(
                  tooltip: tr('بازنشانی زوم', 'Reset zoom'),
                  onPressed: _busy
                      ? null
                      : () => _zoomController.value = Matrix4.identity(),
                  icon: const Icon(Icons.fit_screen),
                ),
                IconButton.filledTonal(
                  tooltip: _panMode
                      ? tr('انتخاب کادر', 'Select area')
                      : tr('جابه‌جایی تصویر', 'Move image'),
                  onPressed: _busy
                      ? null
                      : () => setState(() => _panMode = !_panMode),
                  icon: Icon(_panMode ? Icons.crop : Icons.pan_tool_outlined),
                ),
              ],
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, viewport) {
                  _viewport = viewport.biggest;
                  return InteractiveViewer(
                    transformationController: _zoomController,
                    minScale: 1,
                    maxScale: 4,
                    panEnabled: _panMode && !_busy,
                    scaleEnabled: _panMode && !_busy,
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: page.width / page.height,
                        child: _failed
                            ? Text(
                                tr(
                                  'نمایش صفحه ناموفق بود',
                                  'Page rendering failed',
                                ),
                              )
                            : _preview == null
                            ? DastresaLoading(
                                label: tr(
                                  'در حال آماده‌سازی صفحه',
                                  'Preparing page',
                                ),
                              )
                            : LayoutBuilder(
                                builder: (context, constraints) {
                                  final size = constraints.biggest;
                                  final r = _rect;
                                  return GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onPanStart: (_busy || _panMode)
                                        ? null
                                        : (d) => setState(() {
                                            _anchor = _point(
                                              d.localPosition,
                                              size,
                                            );
                                            _rect = Rect.fromPoints(
                                              _anchor!,
                                              _anchor!,
                                            );
                                          }),
                                    onPanUpdate: (_busy || _panMode)
                                        ? null
                                        : (d) => setState(() {
                                            if (_anchor != null) {
                                              _rect = Rect.fromPoints(
                                                _anchor!,
                                                _point(d.localPosition, size),
                                              );
                                            }
                                          }),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        Image.memory(
                                          _preview!,
                                          fit: BoxFit.fill,
                                          gaplessPlayback: true,
                                        ),
                                        if (r != null)
                                          Positioned.fromRect(
                                            rect: Rect.fromLTRB(
                                              r.left * size.width,
                                              r.top * size.height,
                                              r.right * size.width,
                                              r.bottom * size.height,
                                            ),
                                            child: IgnorePointer(
                                              child: DecoratedBox(
                                                decoration: BoxDecoration(
                                                  color: Colors.blue.withValues(
                                                    alpha: .18,
                                                  ),
                                                  border: Border.all(
                                                    color: Colors.blue,
                                                    width: 2,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton(
                onPressed:
                    !_busy &&
                        _rect != null &&
                        _rect!.width >= .01 &&
                        _rect!.height >= .01
                    ? _extract
                    : null,
                child: _busy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(tr('استخراج متن', 'Extract text')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
