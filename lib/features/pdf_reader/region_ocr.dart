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
import '../../core/security/ocr_bounds.dart';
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

  /// Bumped whenever saved region quotes change so open tabs can refresh.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);
  static Future<List<RegionQuote>> loadAll({SharedPreferences? prefs}) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final raw = store.getString(_key);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => RegionQuote.fromJson((e as Map).cast<String, dynamic>()))
          .toList()
          .reversed
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<List<RegionQuote>> load(
    String path, {
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final raw = store.getString(_key);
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

  static Future<void> save(
    RegionQuote quote, {
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final raw = store.getString(_key);
    final list = raw == null ? <dynamic>[] : (jsonDecode(raw) as List);
    list.add(quote.toJson());
    if (!await store.setString(_key, jsonEncode(list))) {
      throw StateError('Could not save quote');
    }
    revision.value++;
  }

  static Future<void> deleteMatch({
    required String path,
    required int page,
    required String text,
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final raw = store.getString(_key);
    if (raw == null) return;
    final decoded = jsonDecode(raw) as List;
    final target = text.trim();
    final kept = <dynamic>[];
    for (final entry in decoded) {
      try {
        final q = RegionQuote.fromJson((entry as Map).cast<String, dynamic>());
        if (q.path == path && q.page == page && q.text.trim() == target) {
          continue;
        }
        kept.add(entry);
      } catch (_) {}
    }
    if (!await store.setString(_key, jsonEncode(kept))) {
      throw StateError('Could not update quotes');
    }
    revision.value++;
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
  bool _stripMode = false;
  double _stripHeight = 0.055; // Normalized height for single-line band.
  bool _busy = false;
  bool _failed = false;

  Future<void> _extractFullPage() async {
    if (_busy || _preview == null) return;
    setState(() => _rect = const Rect.fromLTRB(0, 0, 1, 1));
    await _extract();
  }

  Rect _buildStripRect(Offset start, Offset current) {
    final half = _stripHeight / 2;
    final top = (current.dy - half).clamp(0.0, 1.0 - _stripHeight);
    final left = start.dx < current.dx ? start.dx : current.dx;
    final right = start.dx > current.dx ? start.dx : current.dx;
    // If the user just tapped, select a full-width strip centered on y.
    if ((right - left) < 0.02) {
      return Rect.fromLTRB(0.02, top, 0.98, (top + _stripHeight).clamp(0.0, 1.0));
    }
    return Rect.fromLTRB(left, top, right, (top + _stripHeight).clamp(0.0, 1.0));
  }

  void _resizeRectVertical({required bool isTop, required double deltaNorm}) {
    final r = _rect;
    if (r == null) return;
    const minH = 0.02;
    if (isTop) {
      final newTop = (r.top + deltaNorm).clamp(0.0, r.bottom - minH);
      setState(() {
        _rect = Rect.fromLTRB(r.left, newTop, r.right, r.bottom);
        _stripHeight = (r.bottom - newTop).clamp(0.025, 0.25);
      });
    } else {
      final newBottom = (r.bottom + deltaNorm).clamp(r.top + minH, 1.0);
      setState(() {
        _rect = Rect.fromLTRB(r.left, r.top, r.right, newBottom);
        _stripHeight = (newBottom - r.top).clamp(0.025, 0.25);
      });
    }
  }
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
      final safeSize = computeSafeOcrRenderSize(
        pageWidth: page.width,
        pageHeight: page.height,
      );
      if (safeSize == null) throw StateError('Invalid page dimensions');
      final w = safeSize.width;
      final h = safeSize.height;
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
      ).timeout(const Duration(seconds: 45));
      if (!mounted) return;
      await _edit(_cleanOcrOutput(text), rect);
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

  /// Removes garbled edge lines caused by a crop rectangle slicing across the
  /// top or bottom of a line (which Tesseract turns into chains of 1–2 char
  /// fragments). Middle lines and short headings are left untouched.
  String _cleanOcrOutput(String raw) {
    final lines = raw
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    while (lines.length > 1 && _isGarbledEdgeLine(lines.first)) {
      lines.removeAt(0);
    }
    while (lines.length > 1 && _isGarbledEdgeLine(lines.last)) {
      lines.removeLast();
    }
    return lines.join('\n').trim();
  }

  bool _isGarbledEdgeLine(String line) {
    final words = line
        .split(RegExp(r'\s+'))
        .map((w) => w.replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), ''))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.length < 6) return false;
    final shortCount = words.where((w) => w.length <= 2).length;
    final totalChars = words.fold<int>(0, (sum, w) => sum + w.length);
    final avgLen = totalChars / words.length;
    return (shortCount / words.length) >= 0.70 && avgLen <= 2.5;
  }

  Future<void> _edit(String text, Rect rect) async {
    final controller = TextEditingController(text: text.trim());
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('ویرایش نقل‌قول', 'Edit quote')),
        content: SingleChildScrollView(
          child: TextField(
            controller: controller,
            minLines: 4,
            maxLines: 10,
            textDirection: TextDirection.rtl,
            decoration: InputDecoration(
              hintText: tr('متن استخراج‌شده', 'Extracted text'),
            ),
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
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Text(
                _stripMode
                    ? tr(
                        'روی خط بکشید؛ با نوار پایین ضخامت را تنظیم کنید.',
                        'Drag along a line; adjust thickness below.',
                      )
                    : tr(
                        'دور متن کادر بکشید یا دسته‌های بالا/پایین را جابه‌جا کنید.',
                        'Draw a box or drag the top/bottom handles.',
                      ),
                textAlign: TextAlign.center,
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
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
                  const SizedBox(width: 4),
                  ChoiceChip(
                    label: Text(tr('نوار خط', 'Line strip')),
                    avatar: const Icon(Icons.horizontal_rule_rounded, size: 18),
                    selected: _stripMode && !_panMode,
                    onSelected: _busy
                        ? null
                        : (selected) => setState(() {
                              _stripMode = selected;
                              _panMode = false;
                            }),
                  ),
                  const SizedBox(width: 6),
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
            ),
            if (_stripMode || _rect != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Text(
                      tr('ضخامت نوار', 'Strip size'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    Expanded(
                      child: Slider(
                        value: _stripHeight.clamp(0.025, 0.25),
                        min: 0.025,
                        max: 0.25,
                        onChanged: _busy
                            ? null
                            : (value) {
                                setState(() {
                                  _stripHeight = value;
                                  final r = _rect;
                                  if (r != null) {
                                    final center = (r.top + r.bottom) / 2;
                                    final top = (center - value / 2)
                                        .clamp(0.0, 1.0 - value);
                                    _rect = Rect.fromLTRB(
                                      r.left,
                                      top,
                                      r.right,
                                      (top + value).clamp(0.0, 1.0),
                                    );
                                  }
                                });
                              },
                      ),
                    ),
                    Text(
                      '${(_stripHeight * 100).round()}%',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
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
                                            final pt = _point(
                                              d.localPosition,
                                              size,
                                            );
                                            _anchor = pt;
                                            _rect = _stripMode
                                                ? _buildStripRect(pt, pt)
                                                : Rect.fromPoints(pt, pt);
                                          }),
                                    onPanUpdate: (_busy || _panMode)
                                        ? null
                                        : (d) => setState(() {
                                            if (_anchor != null) {
                                              final pt = _point(
                                                d.localPosition,
                                                size,
                                              );
                                              _rect = _stripMode
                                                  ? _buildStripRect(
                                                      _anchor!,
                                                      pt,
                                                    )
                                                  : Rect.fromPoints(
                                                      _anchor!,
                                                      pt,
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
                                        if (r != null) ...[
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
                                          // Top resize handle
                                          Positioned(
                                            left: r.left * size.width,
                                            width: (r.width * size.width)
                                                .clamp(44.0, size.width),
                                            top: (r.top * size.height - 14)
                                                .clamp(0.0, size.height - 28),
                                            height: 28,
                                            child: GestureDetector(
                                              behavior: HitTestBehavior.opaque,
                                              onVerticalDragUpdate: _busy
                                                  ? null
                                                  : (d) => _resizeRectVertical(
                                                        isTop: true,
                                                        deltaNorm: d.delta.dy /
                                                            size.height,
                                                      ),
                                              child: Center(
                                                child: Container(
                                                  width: 44,
                                                  height: 6,
                                                  decoration: BoxDecoration(
                                                    color: Colors.blue,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            3),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                          // Bottom resize handle
                                          Positioned(
                                            left: r.left * size.width,
                                            width: (r.width * size.width)
                                                .clamp(44.0, size.width),
                                            top: (r.bottom * size.height - 14)
                                                .clamp(0.0, size.height - 28),
                                            height: 28,
                                            child: GestureDetector(
                                              behavior: HitTestBehavior.opaque,
                                              onVerticalDragUpdate: _busy
                                                  ? null
                                                  : (d) => _resizeRectVertical(
                                                        isTop: false,
                                                        deltaNorm: d.delta.dy /
                                                            size.height,
                                                      ),
                                              child: Center(
                                                child: Container(
                                                  width: 44,
                                                  height: 6,
                                                  decoration: BoxDecoration(
                                                    color: Colors.blue,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            3),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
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
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: (!_busy && _preview != null)
                          ? _extractFullPage
                          : null,
                      icon: const Icon(Icons.select_all_rounded),
                      label: Text(
                        tr('استخراج کل صفحه', 'Extract full page'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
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
          ],
        ),
      ),
    );
  }
}
