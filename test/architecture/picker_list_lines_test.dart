// Rows one picks from on a white card have thin lines between them (V-235).
// ButlerySheetListCard draws none itself, so its list must.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _notPickLists = {
  // Read-only fields, nothing to pick.
  'lib/views/admin/ingredient_detail_dialog.dart',
  // Draws its own lines through duplicateMergeDivided.
  'lib/widgets/recipe/duplicate_merge_sheet.dart',
};

/// The text of each `ButlerySheetListCard(...)` in [source], to its closing
/// parenthesis.
Iterable<String> _cards(String source) sync* {
  for (final match in 'ButlerySheetListCard('.allMatches(source)) {
    var depth = 1;
    var end = match.end;
    while (end < source.length && depth > 0) {
      if (source[end] == '(') depth++;
      if (source[end] == ')') depth--;
      end++;
    }
    yield source.substring(match.start, end);
  }
}

void main() {
  test('no list on a ButlerySheetListCard is drawn without separators', () {
    // `ListView(` and `ListView.builder(`, the two that draw no separator.
    final bare = RegExp(r'(?<![A-Za-z])ListView(\.builder)?\(');
    final offenders = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      if (_notPickLists.contains(file.path.replaceAll('\\', '/'))) continue;
      final unlined = _cards(file.readAsStringSync()).any(
        (card) => bare.hasMatch(card) && !card.contains('ButleryDivider'),
      );
      if (unlined) offenders.add(file.path);
    }
    expect(offenders, isEmpty);
  });
}
