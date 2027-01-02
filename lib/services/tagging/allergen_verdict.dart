// lib/services/tagging/allergen_verdict.dart

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/household_tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/services/tagging/household_answers.dart';
import 'package:butlery/services/tagging/household_choice_verdict.dart';
import 'package:butlery/services/tagging/missing_part_guard.dart';

/// The one answer to "does this recipe contain X", shared by the recipe list,
/// the menu, the detail view and sharing so the same recipe never reads FREE in
/// one place and UNKNOWN in another.
///
/// The trust model is deliberately asymmetric:
/// * A stale or low-coverage `FREE` is downgraded to `UNKNOWN`: a newer tagger
///   may know ingredients the old one missed, and unmatched ingredients cannot
///   prove absence.
/// * `CONTAINS` is never downgraded: it came from a positive ingredient match.
/// * A manual override is applied last and replaces the auto verdict entirely,
///   when the reader made it or has confirmed it ([CorrectionTrust]).
/// * Anyone else's override can only make the verdict more cautious: their
///   CONTAINS counts, their FREE leaves the tagger's answer, and their UNKNOWN
///   takes away a FREE but never a CONTAINS (BUT-2607).
/// * An UNKNOWN is answered by the recipe's household reading, when the
///   reader's household gives the same answers today ([HouseholdAnswers]). It
///   never changes a CONTAINS (BUT-2483).
/// * While a baked-in part is missing, neither the tagger's FREE nor a manual
///   FREE is shown; both read UNKNOWN ([MissingPartGuard]). Where the import
///   only may have left a food unread, a manual FREE is shown (BUT-2842).
class AllergenVerdict {
  /// What every consumer should act on.
  final TriState effective;

  /// The tagger's own status, before staleness and override. UNKNOWN when the
  /// recipe has no tag data.
  final TriState auto;

  /// The tagger's status after the staleness downgrade and the household's
  /// answers but before any override: what [effective] would be if the user had
  /// not corrected it.
  final TriState trusted;

  /// True when a manual override decided [effective].
  final bool overridden;

  const AllergenVerdict({
    required this.effective,
    required this.auto,
    required this.trusted,
    required this.overridden,
  });

  /// An allergen the tagger found counts as ok for the reader. Anything that
  /// repeats the verdict to someone else has to say so.
  bool get overrideHidesContains =>
      overridden && auto == TriState.contains && effective != TriState.contains;

  /// [forOutsiders] leaves the household's answers out, for a text, or a value
  /// stored on the recipe, that goes to someone who never gave them.
  static AllergenVerdict forAllergen(
    Recipe recipe,
    String allergenKey, {
    bool forOutsiders = false,
  }) => _resolve(
    recipe,
    autoStatus: recipe.tagResult?.getAllergenStatus(allergenKey),
    household: forOutsiders
        ? null
        : (reading) => reading.allergenStatus[allergenKey],
    override: recipe.tagOverrides?.allergenOverrides[allergenKey],
    counts: () => CorrectionTrust.allergenCounts(recipe, allergenKey),
  );

  /// [forOutsiders] as in [forAllergen].
  static AllergenVerdict forDietary(
    Recipe recipe,
    String dietaryKey, {
    bool forOutsiders = false,
  }) => _resolve(
    recipe,
    autoStatus: recipe.tagResult?.getDietaryStatus(dietaryKey),
    household: forOutsiders
        ? null
        : (reading) => reading.dietaryStatus[dietaryKey],
    override: recipe.tagOverrides?.dietaryOverrides[dietaryKey],
    // A diet correction stays with its owner when the recipe is shared or
    // copied, so there is none of someone else's to confirm.
    counts: () => CorrectionTrust.viewerOwns(recipe),
  );

  /// Every allergen and diet a household avoids, read together, with the
  /// recipe's choice lines counted (BUT-2483). Its "fritt med val" is never
  /// a plain FREE; see [HouseholdChoiceVerdict].
  static HouseholdVerdict forHousehold(
    Recipe recipe, {
    required Set<String> allergens,
    required Set<String> diets,
  }) => HouseholdChoiceVerdict.resolve(
    recipe,
    allergens: allergens,
    diets: diets,
  );

  /// A week's dish read with the choices stored on it; see
  /// [HouseholdChoiceVerdict.forEntry].
  static HouseholdVerdict forEntry(
    Recipe recipe,
    List<EntryVariant> variants, {
    required Set<String> allergens,
    required Set<String> diets,
  }) => HouseholdChoiceVerdict.forEntry(
    recipe,
    variants,
    allergens: allergens,
    diets: diets,
  );

  static AllergenVerdict _resolve(
    Recipe recipe, {
    required TriState? autoStatus,
    required TriState? Function(HouseholdTagResult reading)? household,
    required TriState? override,
    required bool Function() counts,
  }) {
    final tagResult = recipe.tagResult;
    final auto = autoStatus ?? TriState.unknown;
    var trusted = auto;
    if (trusted == TriState.free &&
        tagResult != null &&
        (tagResult.needsRetagging || tagResult.coverage < 1.0)) {
      trusted = TriState.unknown;
    }
    if (trusted == TriState.unknown && household != null) {
      trusted = HouseholdAnswers.statusFor(recipe, household) ?? trusted;
    }
    trusted = MissingPartGuard.cap(recipe, trusted);
    final applied = switch (override) {
      null || TriState.contains => override,
      _ when counts() => override,
      TriState.free => null,
      TriState.unknown => trusted == TriState.contains ? null : override,
    };
    return AllergenVerdict(
      effective: applied == null
          ? trusted
          : MissingPartGuard.capOwn(recipe, applied),
      auto: auto,
      trusted: trusted,
      overridden: applied != null,
    );
  }
}
