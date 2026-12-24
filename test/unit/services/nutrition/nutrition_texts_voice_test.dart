/// The nutrition strings follow the butler voice guide, and none of them calls
/// a figure or a food safe.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Map<String, String> _nutritionTexts(String path) => {
  for (final e
      in (jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>)
          .entries)
    if (!e.key.startsWith('@') && e.key.toLowerCase().contains('nutrition'))
      e.key: e.value as String,
};

void main() {
  final emoji = RegExp(
    r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]',
    unicode: true,
  );

  for (final (path, forbidden) in [
    ('lib/l10n/app_sv.arb', RegExp(r'(?<!o)säk(er|ra)', caseSensitive: false)),
    ('lib/l10n/app_en.arb', RegExp(r'\bsafe(ly)?\b', caseSensitive: false)),
  ]) {
    test('nutrition texts in $path', () {
      final texts = _nutritionTexts(path);
      expect(texts.length, greaterThan(40), reason: 'the keys were found');
      final broken = [
        for (final e in texts.entries)
          if (e.value.contains('!') ||
              emoji.hasMatch(e.value) ||
              forbidden.hasMatch(e.value))
            '${e.key}: ${e.value}',
      ];
      expect(broken, isEmpty);
    });
  }
}
