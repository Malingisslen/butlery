// BUT-2576: a diet in DietaryConfig.hiddenFromUsers is computed by the tagger
// but never shown, searched or tracked. Every user-facing list of diets reads
// DietaryConfig.userVisible; only code that stores or computes statuses may
// walk the full list.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tools/design_migration_census.dart' show stripComments;

final _fullList = RegExp(r'\bDietaryConfig\.(all|allKeys)\b');

/// Files allowed to walk every diet, each for a reason that shows nothing.
const _allowed = {
  // Parses stored statuses; dropping a hidden key here would lose it.
  'lib/models/tagging/tag_result.dart',
  'lib/models/tagging/household_tag_result.dart',
};

bool _isTagging(String path) => path.startsWith('lib/services/tagging/');

void main() {
  test('no user-facing code walks the full diet list', () {
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (_isTagging(path) || _allowed.contains(path)) continue;
      final code = stripComments(entity.readAsStringSync());
      if (_fullList.hasMatch(code)) offenders.add(path);
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'Use DietaryConfig.userVisible / userVisibleKeys, so a diet in '
          'hiddenFromUsers stays hidden. Code that only stores or computes '
          'statuses may be added to _allowed with its reason.',
    );
  });

  test('every allowed file still exists and still walks the full list', () {
    final stale = [
      for (final path in _allowed)
        if (!File(path).existsSync() ||
            !_fullList.hasMatch(stripComments(File(path).readAsStringSync())))
          path,
    ];
    expect(stale, isEmpty, reason: 'Remove these from _allowed');
  });
}
