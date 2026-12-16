// A sheet's side margin is the shared 16 (ButlerySheetBody, BUT-2373 family):
// a file that draws a sheet head must not write its own 24 in the sides.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _code(String path) => File(path)
    .readAsStringSync()
    .replaceAll('\r\n', '\n')
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .replaceAll(RegExp(r'(?<!:)//[^\n]*'), '');

/// Every `EdgeInsets*.<ctor>(...)` statement, read to its closing bracket.
Iterable<String> _insets(String code) sync* {
  final start = RegExp(r'EdgeInsets(?:Directional)?\.\w+\(');
  for (final m in start.allMatches(code)) {
    var depth = 1;
    var i = m.end;
    while (i < code.length && depth > 0) {
      final c = code[i];
      if (c == '(') depth++;
      if (c == ')') depth--;
      i++;
    }
    yield code.substring(m.start, i);
  }
}

bool _sideways24(String stmt) {
  final args = stmt.substring(stmt.indexOf('(') + 1, stmt.length - 1);
  if (stmt.contains('.fromLTRB(')) {
    final parts = args.split(',').map((s) => s.trim()).toList();
    return parts.length >= 3 &&
        (parts[0].endsWith('space24') || parts[2].endsWith('space24'));
  }
  if (stmt.contains('.all(')) return args.contains('space24');
  return RegExp(
    r'\b(horizontal|start|end|left|right):\s*AppDimensions\.space24',
  ).hasMatch(args);
}

void main() {
  test('no file with a ButlerySheetHeader writes 24 in the sides', () {
    final offenders = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final path = file.path.replaceAll(r'\', '/');
      final code = _code(path);
      if (!code.contains('ButlerySheetHeader(')) continue;
      if (_insets(code).any(_sideways24)) offenders.add(path);
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'use ButlerySheetBody / ButlerySheetFrame (16 at the sides) instead '
          'of a margin of your own',
    );
  });
}
