import 'dart:convert';

const int _maxSsePayloadBytes = 2 * 1024 * 1024;

/// Parses a Gradio SSE response and returns the `data: [...]` payload of the
/// `complete` event. Throws [FormatException] for `error` events or when no
/// complete event is present.
List<dynamic> parseGradioSse(String raw) {
  if (raw.length > _maxSsePayloadBytes) {
    throw const FormatException('SSE response exceeds size limit');
  }
  final blocks = raw.split(RegExp(r'\r?\n\r?\n'));

  for (final block in blocks) {
    final lines = block.split(RegExp(r'\r?\n'));
    String? event;
    final dataLines = <String>[];

    for (final line in lines) {
      if (line.startsWith('event:')) {
        event = line.substring('event:'.length).trim();
      } else if (line.startsWith('data:')) {
        dataLines.add(line.substring('data:'.length).trimLeft());
      }
    }

    if (event == 'complete' && dataLines.isNotEmpty) {
      final decoded = jsonDecode(dataLines.join('\n'));
      if (decoded is List) return decoded;
      if (decoded is Map) return [decoded];
      throw const FormatException('Unexpected complete payload');
    }

    if (event == 'error') {
      final detail = dataLines.isEmpty ? 'unknown error' : dataLines.join('\n');
      throw FormatException('Synthesis failed: $detail');
    }
  }

  throw const FormatException('No complete event in Gradio response');
}
