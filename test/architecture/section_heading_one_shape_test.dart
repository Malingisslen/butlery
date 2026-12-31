// BUT-2369: a section heading inside a page is SectionHeading. A file that
// marks text as a header and styles it in the overline role is drawing its
// own copy, which is how five copies in three colours came about.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _home = 'lib/widgets/common/section_heading.dart';

/// Comments out, so a doc line naming the role does not count.
String _code(File file) => file
    .readAsStringSync()
    .replaceAll('\r\n', '\n')
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .replaceAll(RegExp(r'(?<!:)//[^\n]*'), '');

/// A `header: true` with the overline role within the next few lines.
final _ownCopy = RegExp(
  r'header:\s*true,(?:[^\n]*\n){0,6}?[^\n]*AppTextStyles\.(overline|sectionHeading)\b',
);

/// An uppercased Text in the overline role is the same copy without the
/// `header: true` the first pattern keys on.
final _uppercaseOverline = RegExp(
  r'toUpperCase\(\)(?:[^\n]*\n){0,4}?[^\n]*AppTextStyles\.(overline|sectionHeading)\b',
);

/// Capitals in the overline role that are not a section heading inside a
/// page: a stat or table column label, a badge, a diff badge, and the cooking
/// mode's ink band, which sets its own colours on a dark surface.
const _notSectionHeadings = {
  'lib/views/admin/widgets/admin_stat_card.dart',
  'lib/views/cooking_mode/cooking_step_card.dart',
  'lib/views/cooking_ingredients_panel.dart',
  'lib/widgets/admin/admin_table.dart',
  'lib/widgets/common/badges/unified_badge.dart',
  'lib/widgets/common/diff_field_row.dart',
};

void main() {
  test('no view draws its own overline section heading', () {
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (path == _home) continue;
      final code = _code(entity);
      if (_ownCopy.hasMatch(code)) offenders.add(path);
      if (code.contains('AppTextStyles.sectionHeading')) offenders.add(path);
      if (_uppercaseOverline.hasMatch(code) &&
          !_notSectionHeadings.contains(path)) {
        offenders.add(path);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'Use SectionHeading (lib/widgets/common/section_heading.dart).',
    );
  });

  test('the guard catches the shape it is written for', () {
    const copy = '''
      Semantics(
        header: true,
        child: Text(
          text.toUpperCase(),
          style: AppTextStyles.overline.copyWith(color: cs.tertiary),
        ),
      )''';
    expect(_ownCopy.hasMatch(copy), isTrue);
    const upper = '''
      Text(
        label.toUpperCase(),
        style: AppTextStyles.overline.copyWith(color: cs.tertiary),
      )''';
    expect(_uppercaseOverline.hasMatch(upper), isTrue);
  });
}
