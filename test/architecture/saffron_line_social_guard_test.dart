// No page draws a line under its heading: neither the shared top bar nor a
// view of its own (Malin 2026-12-22, "Bara rubriken", supersedes the saffron
// dash of 2026-10-12).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _line = RegExp(r'accentRule|AccentRule|ruleUnderBar|PageRule');

void main() {
  test('nothing in lib draws or switches a line under a heading', () {
    final found = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (_line.hasMatch(entity.readAsStringSync())) {
        found.add(entity.path.replaceAll(r'\', '/'));
      }
    }

    expect(found, isEmpty);
  });

  test('the guard catches the shapes it replaces', () {
    for (final gone in [
      'const AccentRule.inline()',
      'ruleUnderBar: false',
      'accentRule: true',
      'const PageRule.inline()',
    ]) {
      expect(_line.hasMatch(gone), isTrue, reason: gone);
    }
  });
}
