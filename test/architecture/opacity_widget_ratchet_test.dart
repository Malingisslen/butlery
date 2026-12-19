// A translucent widget takes its level from AppOpacity, never from a number
// written in a view. The `Opacity(` widget is also an offscreen layer, so it
// is the costly way to fade; this ratchet holds the places outside
// lib/widgets/common that still build one and how many times. A file may not
// gain one, and a file that drops one lowers its row in the same change.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tools/design_migration_census.dart' show stripComments;

const _residue = <String, int>{
  'lib/widgets/image/components/image_tile_row.dart': 3,
  'lib/widgets/menu/calendar/calendar_drag.dart': 1,
  'lib/widgets/messaging/message_bubble.dart': 1,
  'lib/widgets/messaging/pending_image_bubble.dart': 1,
  'lib/widgets/social/collaborative/components/collaborative_live_widgets.dart':
      1,
};

final _opacityWidget = RegExp(r'\bOpacity\(');

Map<String, int> _counts() {
  final out = <String, int>{};
  for (final root in ['lib/views', 'lib/widgets', 'lib/core', 'lib/app']) {
    final dir = Directory(root);
    if (!dir.existsSync()) continue;
    for (final entity in dir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (path.startsWith('lib/widgets/common/')) continue;
      final n = _opacityWidget
          .allMatches(stripComments(entity.readAsStringSync()))
          .length;
      if (n > 0) out[path] = n;
    }
  }
  return out;
}

void main() {
  final counts = _counts();

  test('no file gains an Opacity widget', () {
    final grown = [
      for (final e in counts.entries)
        if (e.value > (_residue[e.key] ?? 0))
          ('${e.key} builds Opacity( ${e.value} time(s), residue allows '
              '${_residue[e.key] ?? 0}. Use a colour with AppOpacity alpha, or '
              'an animated fade from lib/widgets/common.'),
    ];
    expect(grown, isEmpty);
  });

  test('the residue only shrinks: every row is still needed', () {
    final stale = [
      for (final e in _residue.entries)
        if ((counts[e.key] ?? 0) < e.value)
          ('${e.key} is down to ${counts[e.key] ?? 0} from ${e.value}. '
              'Lower the row.'),
    ];
    expect(stale, isEmpty);
  });
}
