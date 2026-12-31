// BUT-2368: the root bar belongs to the main tabs.
// A new root bar means a new main tab, so it is added here on
// purpose or not at all.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tools/design_migration_census.dart' show stripComments;

const _rootBarFiles = {
  // The template itself, for ButleryPage.rot.
  'lib/widgets/common/layout/butlery_page.dart',
  // The main weekly menu tab builds its bar in this part.
  'lib/views/veckomeny_scaffold.dart',
  'lib/views/unified_shopping_view.dart',
  'lib/views/more/more_view.dart',
  // Not a main tab: Malin 2026-12-23 (V-170) chose the large title for the
  // shared list, so that it looks like the list on the Inköp tab. It keeps
  // its back button and the tab bar.
  'lib/views/social/collaborative_shopping_view.dart',
};

final _rootBar = RegExp(r'\b(?:ButleryTopBar|ButleryPage)\.rot\(');

void main() {
  test('the weekly menu root bar stays in its main tab', () {
    final tab = stripComments(
      File('lib/views/veckomeny_view.dart').readAsStringSync(),
    );
    final scaffold = stripComments(
      File('lib/views/veckomeny_scaffold.dart').readAsStringSync(),
    );
    expect(tab, contains("part 'veckomeny_scaffold.dart';"));
    expect(scaffold, contains("part of 'veckomeny_view.dart';"));
    expect(_rootBar.allMatches(scaffold), hasLength(1));
  });

  test('only the main tabs draw the root bar', () {
    final offenders = <String>[];
    for (final dir in ['lib/views', 'lib/widgets']) {
      for (final entity in Directory(dir).listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final path = entity.path.replaceAll(r'\', '/');
        if (path == 'lib/widgets/common/butlery_top_bar.dart') continue;
        if (_rootBarFiles.contains(path)) continue;
        if (_rootBar.hasMatch(stripComments(entity.readAsStringSync()))) {
          offenders.add(path);
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'A page that is not a main tab uses ButleryPage.undersida '
          '(ButleryTopBar.undersida).',
    );
  });
}
