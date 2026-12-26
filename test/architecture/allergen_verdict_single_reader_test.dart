// BUT-2550: every place that tells the user whether a recipe contains an
// allergen or holds a diet reads `AllergenVerdict`, so one recipe never says
// "mjölkfri" in one place and "Ej kontrollerat" in another, and the user's own
// correction counts everywhere.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tools/design_migration_census.dart' show stripComments;

/// Any member access on the stored allergen/diet status or on an override.
final _rawRead = RegExp(
  r'\.(allergenStatus|dietaryStatus|allergenOverrides|dietaryOverrides|'
  r'getAllergenStatus|getDietaryStatus|isAllergenFree|containsAllergen|'
  r'isAllergenUnknown|isDietarySafe)\b',
);

/// Files allowed to read raw status, each for a reason that is not a verdict
/// shown to the user.
const _allowed = {
  // The verdict itself.
  'lib/services/tagging/allergen_verdict.dart',
  // The model and its serialization.
  'lib/models/tagging/tag_result.dart',
  'lib/models/tagging/household_tag_result.dart',
  'lib/models/tagging/tag_overrides.dart',
  // The service that writes overrides, and its wrapper; their effective
  // statuses come from the verdict.
  'lib/services/tagging/tag_editing_service.dart',
  'lib/services/tagging/tag_resolution_service.dart',
  // Whose correction counts, which the verdict asks, and the lines that say who
  // made each one (BUT-2607).
  'lib/services/tagging/correction_trust.dart',
  'lib/services/tagging/allergen_correction.dart',
  // Only list WHICH allergens a recipe has an answer for; each answer is read
  // through the verdict.
  'lib/services/tagging/allergen_mismatch.dart',
  'lib/services/share_service.dart',
  // The tagger, which produces the status.
  'lib/services/tagging/tag_generator.dart',
  'lib/services/tagging/tagging_service.dart',
  'lib/services/tagging/household_statuses.dart',
  'lib/services/tagging/phases/tag_phase1_base.dart',
  'lib/services/tagging/phases/tag_phase3_complex.dart',
  'lib/services/tagging/title_keyword_rules.dart',
  'lib/services/tagging/missing_part_guard.dart',
  // Produces the status of a week's dish with its swaps made (BUT-2488); the
  // judges read it through the verdict.
  'lib/services/tagging/swapped_dish.dart',
  // Asks whether a new answer takes away a "free" the stored one has, so an
  // older app can withdraw it; shows no verdict (BUT-2709).
  'lib/services/tagging/retagging_scheduler.dart',
  // The override editor, and where its result is stored; the statuses it shows
  // come from the verdict.
  'lib/services/tagging/tag_override_draft.dart',
  'lib/views/recipe_detail/recipe_tag_editing.dart',
  // Compares what the tagger itself said with a correction, to find the food it
  // was about; shows no verdict (BUT-2483).
  'lib/services/tagging/food_correction_sender.dart',
  // Only lists WHICH keys have a row; each status is handed in from the
  // verdict.
  'lib/widgets/tagging/tag_result_display/status_rows.dart',
  // Drops the corrections that no longer hold when an import replaces the
  // ingredients; the sheet shows no allergen or diet (BUT-2552).
  'lib/widgets/recipe/duplicate_merge_sheet.dart',
  // A variety score for a live menu, not a safety verdict; route it through
  // AllergenVerdict before any screen shows it.
  'lib/models/realtime/realtime_menu_analytics.dart',
};

void main() {
  test('no allergen or diet verdict is read past AllergenVerdict', () {
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (path.endsWith('.g.dart') || path.endsWith('.freezed.dart')) continue;
      if (path.startsWith('lib/l10n/')) continue;
      if (_allowed.contains(path)) continue;
      final code = stripComments(entity.readAsStringSync());
      final hits = _rawRead.allMatches(code).length;
      if (hits > 0) offenders.add('$path ($hits)');
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'Read allergen and diet status through AllergenVerdict.forAllergen / '
          'forDietary (lib/services/tagging/allergen_verdict.dart). A file '
          'that produces or edits the status, and shows no verdict, may be '
          'added to _allowed with its reason.',
    );
  });

  test('every allowed file still exists and still reads raw status', () {
    final stale = [
      for (final path in _allowed)
        if (!File(path).existsSync() ||
            !_rawRead.hasMatch(stripComments(File(path).readAsStringSync())))
          path,
    ];
    expect(stale, isEmpty, reason: 'Remove these from _allowed');
  });
}
