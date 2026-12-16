// Dialogs open through showButleryDialog so they share the motion tokens and
// reduced motion. Outside the helper, showDialog is not called.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _helper = 'lib/widgets/common/dialogs/butlery_dialog.dart';

/// Strips comments so a sentence that names the call is not counted.
String _code(String path) => File(path)
    .readAsStringSync()
    .replaceAll('\r\n', '\n')
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .replaceAll(RegExp(r'(?<!:)//[^\n]*'), '');

final _rawDialog = RegExp(r'(?<![A-Za-z_])showDialog\s*(<[^(]*>)?\s*\(');

void main() {
  test('every dialog in lib/ opens through showButleryDialog', () {
    expect(
      _rawDialog.hasMatch(_code(_helper)),
      isTrue,
      reason:
          'the helper no longer calls showDialog; the scan is aimed at the '
          'wrong place',
    );
    final offenders = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final path = file.path.replaceAll(r'\', '/');
      if (path == _helper) continue;
      if (_rawDialog.hasMatch(_code(path))) offenders.add(path);
    }
    expect(offenders, isEmpty, reason: 'use showButleryDialog: $offenders');
  });
}
