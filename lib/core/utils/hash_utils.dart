import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

String sha256Hex(String input) => sha256.convert(utf8.encode(input)).toString();

/// Stable identity for a PDF's current bytes. File pickers often hand the app
/// a fresh cache copy path for the same document, so path-based identity would
/// lose highlights whenever the document is opened again.
Future<String> sha256FileHex(String path) async {
  final file = File(path);
  try {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  } catch (_) {
    return sha256Hex(file.absolute.path);
  }
}
