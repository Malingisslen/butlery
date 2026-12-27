// Chips that wrap onto more rows need air between the rows. At large text a
// chip fills its tap area, and without `runSpacing` the rows touch. The scan
// reads a `Wrap` that builds the chips in its own arguments.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _wrap = RegExp(r'(?<![\w.])Wrap\(');
final _chip = RegExp(r'\bButlery(?:Filter|Choice)Chip\(');

/// Returns one message per chip `Wrap(` whose own arguments name no
/// `runSpacing`.
List<String> findTightChipWraps(String source, String label) {
  final code = source
      .replaceAll('\r\n', '\n')
      .replaceAll(RegExp(r'(?<!:)//[^\n]*'), '');
  final problems = <String>[];
  for (final match in _wrap.allMatches(code)) {
    final own = StringBuffer();
    var depth = 1;
    var i = match.end;
    for (; i < code.length && depth > 0; i++) {
      final c = code[i];
      if ('([{'.contains(c)) depth++;
      if (')]}'.contains(c)) depth--;
      if (depth == 1) own.write(c);
    }
    if (_chip.hasMatch(code.substring(match.end, i)) &&
        !own.toString().contains('runSpacing:')) {
      final line = '\n'.allMatches(code.substring(0, match.start)).length + 1;
      problems.add('$label:$line');
    }
  }
  return problems;
}

void main() {
  test('a Wrap of chips names its runSpacing', () {
    final problems = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      problems.addAll(
        findTightChipWraps(
          entity.readAsStringSync(),
          entity.path.replaceAll(r'\', '/'),
        ),
      );
    }
    expect(
      problems,
      isEmpty,
      reason: 'Give the Wrap runSpacing: AppDimensions.space8.',
    );
  });

  group('scan self-test', () {
    test('refuses a chip Wrap without runSpacing', () {
      const source = '''
Widget a() => Wrap(
  spacing: 8,
  children: [ButleryFilterChip(label: 'a')],
);
Widget b() => Wrap(
  children: [
    for (final x in xs) ButleryChoiceChip(label: x),
    Wrap(runSpacing: 8),
  ],
);''';
      expect(findTightChipWraps(source, 'fixture'), [
        'fixture:1',
        'fixture:5',
      ]);
    });

    test('accepts runSpacing and a Wrap without chips', () {
      const source = '''
Widget a() => Wrap(runSpacing: 8, children: [ButleryFilterChip(label: 'a')]);
Widget b() => Wrap(children: [Text('x')]);''';
      expect(findTightChipWraps(source, 'fixture'), isEmpty);
    });
  });
}
