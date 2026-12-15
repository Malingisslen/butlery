import 'dart:convert';

import 'package:flutter/services.dart';

/// Loads a bundled legal document in the app's language, not the phone's.
/// Falls back to Swedish, the source language, when no translation ships.
Future<String> loadLegalAsset(
  String baseName,
  String languageCode, {
  AssetBundle? bundle,
}) async {
  final source = bundle ?? rootBundle;
  try {
    return await _read(source, 'assets/legal/${baseName}_$languageCode.md');
  } catch (_) {
    return _read(source, 'assets/legal/${baseName}_sv.md');
  }
}

// `loadString` can decode a large file in a background isolate, which a widget
// test's fake clock never waits for.
Future<String> _read(AssetBundle source, String key) async {
  final data = await source.load(key);
  return utf8.decode(
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
  );
}
