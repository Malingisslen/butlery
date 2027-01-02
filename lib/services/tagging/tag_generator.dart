import 'package:clock/clock.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/firebase_tag_config.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/tagging/household_statuses.dart';
import 'package:butlery/services/tagging/tag_config_service.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_base.dart';
import 'package:butlery/services/tagging/phases/tag_phase2_derived.dart';
import 'package:butlery/services/tagging/phases/tag_phase3_complex.dart';
import 'package:butlery/services/tagging/phases/tag_phase4_mood.dart';
import 'package:butlery/services/tagging/phases/tag_phase5_cuisine.dart';
import 'package:butlery/services/tagging/title_keyword_rules.dart';

/// BUT-1483: the two config-backed phases (allergen/dietary Phase 1 + cuisine
/// Phase 5) resolved for one tagging run. Captured once per run so a
/// concurrent config rebuild can't swap them mid-run. See
/// [TagGenerator.resolveConfigPhases].
///
/// BUT-1482: [configVersion] is the `combinedVersion` of the config these
/// phases were built from (null = static fallback). Resolved from the same
/// decision that picks the phases, so the revision stamped onto a [TagResult]
/// matches the config that actually produced its tags.
typedef ConfigBackedPhases = ({
  TagPhase1Base phase1,
  TagPhase5Cuisine phase5,
  int? configVersion,
});

/// Generator version for tracking changes.
/// Bump on any tagging logic change so needsRetagging detects stale recipes.
/// 2.2.0: seafood→skaldjur safety net + vegetarisk/vegansk/kosher exclusion
/// fixes + 87 register corrections (2026-07-02) — retag flushes stale
/// pre-fix verdicts.
/// 2.3.0: a matched trigger gives CONTAINS regardless of coverage (BUT-2247)
/// and skaldjur no longer fires on the generic 'seafood' property
/// (BUT-2234) — retag flushes the all-UNKNOWN and fish-as-shellfish verdicts.
/// 2.4.0: kärnflöde steg 5 (seasons in English, title words, scored
/// cuisines, holiday pairs, main ingredients by weight, coverage bars) —
/// retag gives every recipe the new rules at once.
/// 2.4.1: draft ingredients reviewed and synced (2026-11-03), with
/// allergen markers added and corrected — retag replaces verdicts computed
/// from the old values.
/// 2.4.2: every alternative on an ingredient line is read (BUT-2549) —
/// retag replaces verdicts that saw only one of them.
/// 2.4.3: a recipe's choice lines are kept with what each alternative
/// carries (`lineChoices`, BUT-2483) — retag gives every recipe them, and
/// recipes stored as `all_unknown` are read again once.
/// 2.4.4: bought bouillon, sausage, sauce and chocolate of unknown make no
/// longer prove allergens absent, and meat with milk breaks kosher
/// (BUT-2572) — retag replaces the "fri från" they gave.
/// 2.4.5: bought breadcrumbs and pickles join them (BUT-2572).
/// 2.4.6: a registry name inside another word counts only as its head
/// (BUT-2573) — retag replaces verdicts read from a look-alike food.
/// 2.4.7: every food after a comma on an ingredient line is read
/// (BUT-2571) — retag replaces verdicts that saw only the first.
/// 2.4.8: a match that does not account for the whole name ("kexchoklad" as
/// "kex") adds what it contains and proves nothing free (BUT-2483) — retag
/// replaces the "fri från" such rows gave.
/// 2.4.9: plant milk is no longer read as milk, an English name is found under
/// the words describing it, and a row several ingredients ran together in
/// proves nothing free (BUT-2608).
/// 2.4.10: an English row is read without the description after its food, a
/// food in a parenthesis is read, and ready-made foods whose recipe the brand
/// decides prove less free (BUT-2483).
/// 2.4.11: a spice never counts as premium, and risotto, lasagne, pytt and
/// biff are dish types (BUT-2559, BUT-2528).
/// 2.4.12: what the household says an unknown ingredient is adds what it
/// contains, and gives the household a reading of its own (BUT-2483).
/// 2.4.13: a dish written in two words ("räk sallad") and a ready-made mixed
/// food ("räkröra") prove less free, and a food named by a first part ("räk
/// ost", "smörstekt") or after "med", "i" or "på" ("kyckling i gräddsås") is
/// read (BUT-2483).
/// 2.4.14: a row that also names a food one slip of the keys from one with an
/// allergen or an animal in it ("jordnltssmör"), or a known one nothing was read
/// from, proves nothing free (BUT-2678).
/// 2.4.15: a row that leaves open what is in it ("sås", "kryddmix", "marinerad
/// kyckling", "ris, zhoug") proves nothing free, and a cut that does not say its
/// animal ("rökt bog") is never free of pork or beef (BUT-2683).
/// 2.4.16: "budgetvänlig" needs every main ingredient whose price counts to cost
/// at most 100 kr per kilo, and the registry got new prices (BUT-2495).
/// 2.4.17: ready-made seasoning mixes and margarine prove nothing free of
/// gluten, milk or soy, and a few bought foods are open for what makers add
/// (BUT-2688).
/// 2.4.18: more bought foods are open for what makers add, "hamburgare" with no
/// animal is never free of pork, and margarine proves no dish vegan (BUT-2688).
/// 2.4.19: a food written as two words is read as one ("kebab krydda"), a food
/// name inside another word is not read ("sake" in "grönsaker"), and
/// "hamburgare utan nöt" is not free of pork (BUT-2692).
/// 2.4.20: a dish with margarine or cooking fat can be vegan again (BUT-2688).
/// 2.4.21: wild boar is pork, game that names no animal is never free of it, and
/// corn tortillas, gluten-free bread and lasagne sheets are open for what makers
/// add (BUT-2695).
/// 2.4.22: gluten-free tortillas, flour mixes and pasta are open for what makers
/// add (BUT-2695).
/// 2.4.23: a food that is usually free of something reads as free, one that
/// often is not reads as unknown (`UsualMake`, Malin 2026-12-25).
/// 2.4.24: malt is no longer read as the fish "mal", nor "räksmörgås" as goose,
/// rye, stout, porter, julmust and cornflakes hold gluten, krill is a
/// crustacean, and puffed rice is never free of gluten (BUT-2700).
/// 2.4.25: the English "asparagus" is not the fish "asp" (BUT-2702).
/// 2.4.26: "indonesian soy", "breaded shrimp", "monterey jack", roe and other
/// rows read as a food that lacks what they hold prove nothing free (BUT-2719).
/// 2.4.27: fresh pasta of every shape leaves egg open, and gnocchi milk
/// (BUT-2720).
/// 2.4.28: more English words no longer split as a Swedish food (BUT-2717).
/// 2.4.29: "blood orange" and other English names are not read as meat
/// or rum (BUT-2722).
/// 2.4.30: dried lasagne sheets are not meat (BUT-2743).
/// 2.4.31: cuisine tags (BUT-2745).
/// 2.4.32: a bottle ("sprayflaska") is not read as pork, and English metric
/// units are read as units.
/// 2.4.33: malt powder is never free of milk, and "räksmörgås" holds shellfish
/// and gluten (BUT-2702).
/// 2.4.34: "white" and "unsweetened" after another food warn for no egg and
/// no milk (BUT-2758).
/// 2.4.36: a food is not read from its packing or shape alone ("zhoug ur
/// burken" as beans, "till servering" as a sausage ring), and the food after
/// "plus" is read (BUT-2773).
/// 2.4.37: "coconut milk (400ml)", "soy milk, plain" and "white or yellow
/// onion" warn for no milk and no egg, and "soy milk, plain" warns for soy
/// (BUT-2758); "LF mjölk" is not read as free of lactose (BUT-2760).
/// 2.4.38: an unknown word directly before a known food ("zhoug mjölk",
/// "zhoug filet") proves nothing free (BUT-2779).
/// 2.4.39: margarine said to be light holds milk (BUT-2716).
/// 2.4.40: "griljerad skinka" holds gluten, egg and mustard, as its crust of
/// breadcrumbs, egg and mustard does, and "julskinka" proves none of them
/// absent.
/// 2.4.41: parenthetical additions such as "(plus ev. steksky)" fail closed
/// instead of yielding free-from, and describing words such as "mer" no longer
/// fuzzy-match unrelated registry aliases.
/// 2.4.42: plant-based brands ("alpro mjölk", "planti grädde") without an
/// explicit plant base are never read as cow's dairy or free of soy/gluten/nuts.
/// 2.4.43: unmeasured allergens mentioned in title, description or steps hold
/// back free-from on the rule path too (BUT-2609).
/// 2.4.44: vardagsmiddag and middagsbjudning only on dinner meal types, and
/// "rulla" no longer marks simple dishes as avancerad (BUT-2793).
/// 2.4.45: distinguish pork, game and preparation text, ignore pure section
/// headings and year-round entries when choosing seasons.
/// 2.4.46: words of a step that are no food where they stand ("tills köttet är
/// mört", "gräddas") no longer hold back free-from (BUT-2609), and a dish named
/// beside the recipe's own ("servera med ostpaj") does (BUT-2812).
/// 2.4.47: serving tips ("servera med bröd") and what a step calls optional
/// ("toppa med ost om du vill") no longer hold back free-from (BUT-2812).
/// 2.4.48: more ways to say a serving tip ("gott att doppa bröd i") no longer
/// hold back free-from, and bread the lists lack ("i tunnbrödet") does
/// (BUT-2848).
/// 2.4.49: a food that only a step names, misspelled ("mozarellan"), in a form
/// the food lists lack ("strömmingen") or by a name they lack ("kippers"),
/// holds back free-from (BUT-2844, BUT-2849).
/// 2.4.50: uncommon foods with an allergen ("doubanjiang", "romesco", "old
/// bay") are registry rows, and hold back free-from when only a step names
/// them (BUT-2839).
const String kTagGeneratorVersion = '2.4.50';

/// Orchestrates the 5-phase tag generation process.
///
/// Each phase depends on results from previous phases:
/// - Phase 1: Base tags from properties and metadata
/// - Phase 2: Simple derived tags
/// - Phase 3: Complex derived tags
/// - Phase 4: Mood and occasion tags
/// - Phase 5: Cuisine tags
class TagGenerator {
  // Phase 1 (allergen/dietary) and Phase 5 (cuisine) are the config-backed
  // phases. These fields hold the BOOT-time build (from the constructor's
  // firebaseConfig, or the static fallback) and are final — never mutated.
  // A later, different remote config is picked up via [resolveConfigPhases],
  // which returns a per-run immutable pair (see BUT-1483 concurrency note).
  final TagPhase1Base _phase1;
  final TagPhase2Derived _phase2;
  final TagPhase3Complex _phase3;
  final TagPhase4Mood _phase4;
  final TagPhase5Cuisine _phase5;

  /// BUT-1483: `combinedVersion` of the [FirebaseTagConfig] the boot-time
  /// [_phase1]/[_phase5] were built with (null = static fallback).
  /// [resolveConfigPhases] rebuilds only when the live config differs from
  /// this (the version hash is not monotonic, so a rollback also counts).
  final int? _bootConfigVersion;

  final TagConfigService? Function()? _getTagConfig;

  /// BUT-1483: True only when this generator built [_phase1] and [_phase5]
  /// itself from config — i.e. neither was injected. When a caller injects
  /// either phase (tests), [resolveConfigPhases] must never rebuild over
  /// their instance.
  final bool _canRebuildConfigPhases;

  /// BUT-1483: memoised rebuild of the config-backed phases for the latest
  /// seen live-config version, so a version change is parsed at most once
  /// rather than per run. Only touched (synchronously) inside
  /// [resolveConfigPhases]; guarded by [_canRebuildConfigPhases].
  int? _cachedConfigVersion;
  TagPhase1Base? _cachedPhase1;
  TagPhase5Cuisine? _cachedPhase5;

  /// Creates a TagGenerator with optional Firebase-backed configuration.
  ///
  /// If [firebaseConfig] is provided, it will be used for allergen, dietary,
  /// and cuisine configurations. Otherwise, phases fall back to hardcoded
  /// static configs.
  TagGenerator({
    FirebaseTagConfig? firebaseConfig,
    TagPhase1Base? phase1,
    TagPhase2Derived? phase2,
    TagPhase3Complex? phase3,
    TagPhase4Mood? phase4,
    TagPhase5Cuisine? phase5,
    FeatureFlagService? featureFlags,
    TagConfigService? Function()? getTagConfig,
  }) : _getTagConfig = getTagConfig,
       _phase1 = phase1 ?? TagPhase1Base(firebaseConfig: firebaseConfig),
       _phase2 = phase2 ?? TagPhase2Derived(),
       _phase3 = phase3 ?? _createPhase3(featureFlags),
       _phase4 = phase4 ?? _createPhase4(featureFlags),
       _phase5 = phase5 ?? TagPhase5Cuisine(firebaseConfig: firebaseConfig),
       _bootConfigVersion = firebaseConfig?.combinedVersion,
       _canRebuildConfigPhases = phase1 == null && phase5 == null;

  /// BUT-1483: Resolve the (phase1, phase5) pair to use for ONE tagging run.
  ///
  /// The generator is usually constructed during boot, before
  /// [TagConfigService] finishes its late Firebase load, so the boot-time
  /// [_phase1]/[_phase5] would otherwise stay pinned to the static fallback
  /// for the whole session even after the remote config arrives. This returns
  /// the config-current pair — rebuilt (and memoised per version) when the
  /// live config version differs from the boot one.
  ///
  /// The returned record is IMMUTABLE and must be captured ONCE per run. A
  /// caller with separately-awaited phases (the pipeline runner) resolves this
  /// once at the start of a recipe and reuses it for phase 1 and phase 5, so a
  /// concurrent run rebuilding to a newer version can never swap phases out
  /// from under an in-flight run — the shared generator is reused across a
  /// parallel retag batch (see retagging_scheduler), and mutating shared phase
  /// fields there used to let one recipe mix a fallback phase 1 with a live
  /// phase 5. A single recipe now always tags phase 1 and phase 5 against one
  /// consistent config version.
  ///
  /// Returns the boot phases when they were injected (tests) or no different
  /// live config is available.
  ConfigBackedPhases resolveConfigPhases() {
    // BUT-1482: configVersion tracks the config revision each returned pair was
    // built from, so [generate]/[assembleResult] can stamp it onto the result.
    if (!_canRebuildConfigPhases) {
      return (
        phase1: _phase1,
        phase5: _phase5,
        configVersion: _bootConfigVersion,
      );
    }
    final live = _getTagConfig?.call()?.configOrNull;
    if (live == null || live.combinedVersion == _bootConfigVersion) {
      return (
        phase1: _phase1,
        phase5: _phase5,
        configVersion: _bootConfigVersion,
      );
    }
    if (live.combinedVersion != _cachedConfigVersion) {
      _cachedPhase1 = TagPhase1Base(firebaseConfig: live);
      _cachedPhase5 = TagPhase5Cuisine(firebaseConfig: live);
      _cachedConfigVersion = live.combinedVersion;
      AppLogger.debug(
        'TagGenerator rebuilt config-backed phases for late/changed config '
            '(version: ${live.combinedVersion})',
        'TagGenerator',
      );
    }
    return (
      phase1: _cachedPhase1!,
      phase5: _cachedPhase5!,
      configVersion: live.combinedVersion,
    );
  }

  // BUT-553: per-phase accessors expose individual phase calculation to
  // `TaggingPipelineRunner` so each phase can be wrapped in its own
  // Future.timeout. Kept thin — orchestration logic lives in the runner.
  //
  // BUT-1483: the config-backed phases (phase1, phase5) are passed in by the
  // caller, resolved ONCE per run via [resolveConfigPhases], so a concurrent
  // rebuild can't swap them mid-run. The config-independent phases (2-4) read
  // the generator's immutable fields directly.
  Phase1Result runPhase1(
    TagPhase1Base phase1,
    IngredientLookupResult lookup,
    Recipe recipe,
  ) => phase1.calculate(lookup, recipe);

  Phase2Result runPhase2(Phase1Result phase1, Recipe recipe) =>
      _phase2.calculate(phase1, recipe);

  Phase3Result runPhase3(
    Phase1Result phase1,
    Phase2Result phase2,
    Recipe recipe,
  ) => _phase3.calculate(phase1, phase2, recipe);

  Phase4Result runPhase4(
    Phase1Result phase1,
    Phase2Result phase2,
    Phase3Result phase3,
    Recipe recipe,
  ) => _phase4.calculate(phase1, phase2, phase3, recipe);

  Phase5Result runPhase5(
    TagPhase5Cuisine phase5,
    Phase4Result phase4,
    Recipe recipe,
  ) => phase5.calculate(phase4, recipe);

  /// CRIT-7 fallback path — used by the runner when Phases 2-4 are
  /// unavailable but Phase 1 succeeded, so we can still surface cuisine tags.
  Phase5ResultPartial runPhase5FromPhase1(
    TagPhase5Cuisine phase5,
    Phase1Result phase1,
    Recipe recipe,
  ) => phase5.calculateFromPhase1(phase1, recipe);

  /// Combines per-phase results into a final TagResult. Mirrors the
  /// combination logic at the bottom of [generate], extracted so the
  /// per-phase runner can produce a result from any subset of phases.
  TagResult assembleResult({
    required IngredientLookupResult ingredients,
    required Recipe recipe,
    required Phase1Result phase1Result,
    Phase2Result? phase2Result,
    Phase3Result? phase3Result,
    Phase4Result? phase4Result,
    Phase5Result? phase5Result,
    Phase5ResultPartial? phase5PartialResult,
    required bool isPartial,
    required int? configVersion,
    TagPhase1Base? phase1,
  }) {
    final allTags = <String>{
      ...phase1Result.tags,
      if (phase2Result != null) ...phase2Result.tags,
      if (phase3Result != null) ...phase3Result.tags,
      if (phase4Result != null) ...phase4Result.tags,
      if (phase5Result != null) ...phase5Result.tags,
      if (phase5PartialResult != null) ...phase5PartialResult.tags,
    };

    final resolvedTags = _resolveTagConflicts(
      TitleKeywordRules.apply(
        tags: allTags,
        recipe: recipe,
        phase1: phase1Result,
      ),
      recipe,
    );
    final hasDraft = ingredients.matched.any((i) => i.status == 'draft');

    return TagResult(
      tags: resolvedTags,
      allergenStatus: phase1Result.allergenStatus,
      dietaryStatus: phase1Result.dietaryStatus,
      coverage: ingredients.coverage,
      unknownIngredients: ingredients.unmatched,
      generatedAt: clock.now(),
      generatorVersion: kTagGeneratorVersion,
      isPartial: isPartial,
      hasDraftIngredients: hasDraft,
      // BUT-1482/BUT-1483: stamp the config version the CALLER resolved once for
      // this run (runner: single [resolveConfigPhases] at run start). A second
      // resolve here would re-read the memoised cache, which pins to the LATEST
      // seen version — a parallel retag batch sharing this generator can advance
      // it during the awaited phases, stamping OLD-config tags with a NEWER
      // revision. Threading the run's own version avoids that mid-run swap.
      configRevision: configVersion,
      lineChoices: phase1Result.lineChoices,
      household: HouseholdStatuses.read(
        ingredients.household,
        recipe,
        phase1 ?? _phase1,
      ),
      decisions: phase1Result.decisions.isNotEmpty
          ? phase1Result.decisions
          : null,
    );
  }

  static TagPhase3Complex _createPhase3(FeatureFlagService? flags) {
    if (flags == null) return TagPhase3Complex();
    return TagPhase3Complex(
      easyMaxIngredients: flags.getInt(FeatureFlags.tagEasyMaxIngredients),
      easyMaxMinutes: flags.getInt(FeatureFlags.tagEasyMaxMinutes),
      advancedMinIngredients: flags.getInt(
        FeatureFlags.tagAdvancedMinIngredients,
      ),
      advancedMinMinutes: flags.getInt(FeatureFlags.tagAdvancedMinMinutes),
      proteinGramsPerPortion: flags.getInt(
        FeatureFlags.tagProteinGramsPerPortion,
      ),
      spiceRichCount: flags.getInt(FeatureFlags.tagSpiceRichCount),
      veggieRichCount: flags.getInt(FeatureFlags.tagVeggieRichCount),
    );
  }

  static TagPhase4Mood _createPhase4(FeatureFlagService? flags) {
    if (flags == null) return TagPhase4Mood();
    return TagPhase4Mood(
      seasonThreshold: flags.getInt(FeatureFlags.tagSeasonThreshold),
    );
  }

  /// Generates tags for a recipe given its ingredient lookup result.
  ///
  /// Uses defensive error handling: if any phase fails, returns partial results
  /// from completed phases rather than failing entirely. This ensures recipes
  /// always get at least basic tagging even if advanced phases have issues.
  ///
  /// C3: If [timeout] is provided and elapsed time exceeds it after any phase,
  /// returns a partial result with `isPartial: true`. Phase 1 (allergens/dietary)
  /// always completes to ensure safety-critical tags are preserved.
  ///
  /// HIGH-7: Phase skip behavior (intentional asymmetry):
  /// - **Exception in phase**: Skip only that phase, continue to next phases.
  ///   Rationale: Exceptions may be phase-specific bugs; other phases may succeed.
  /// - **Timeout**: Skip ALL remaining phases immediately.
  ///   Rationale: Time is exhausted; return available results without delay.
  TagResult generate({
    required IngredientLookupResult ingredients,
    required Recipe recipe,
    Duration? timeout,
  }) {
    final cfgPhases = resolveConfigPhases();
    final stopwatch = timeout != null ? (Stopwatch()..start()) : null;

    Phase1Result? phase1Result;
    Phase2Result? phase2Result;
    Phase3Result? phase3Result;
    Phase4Result? phase4Result;
    Phase5Result? phase5Result;
    bool timedOut = false;

    // Phase 1: Base tags (critical - if this fails, return failed result)
    // Phase 1 ALWAYS completes (allergens/dietary are safety-critical)
    try {
      phase1Result = cfgPhases.phase1.calculate(ingredients, recipe);
    } catch (e, stack) {
      AppLogger.error(
        'Phase 1 tagging failed for recipe ${recipe.id}',
        e,
        'TagGenerator',
        stack,
      );
      return TagResult.failed(reason: 'Phase 1 error: $e');
    }

    // C3: Check timeout after Phase 1
    if (_hasTimedOut(stopwatch, timeout)) {
      timedOut = true;
      AppLogger.debug(
        'Tag generation timeout after Phase 1 for recipe ${recipe.id}',
        'TagGenerator',
      );
    }

    // Phase 2: Simple derived (can continue without if fails)
    if (!timedOut) {
      try {
        phase2Result = _phase2.calculate(phase1Result, recipe);
      } catch (e) {
        AppLogger.warning(
          'Phase 2 tagging failed for recipe ${recipe.id}: $e, continuing with Phase 1 only',
          'TagGenerator',
        );
      }

      // C3: Check timeout after Phase 2
      if (_hasTimedOut(stopwatch, timeout)) {
        timedOut = true;
        AppLogger.debug(
          'Tag generation timeout after Phase 2 for recipe ${recipe.id}',
          'TagGenerator',
        );
      }
    }

    // Phase 3: Complex derived (needs Phase 2)
    if (!timedOut && phase2Result != null) {
      try {
        phase3Result = _phase3.calculate(phase1Result, phase2Result, recipe);
      } catch (e) {
        AppLogger.warning(
          'Phase 3 tagging failed for recipe ${recipe.id}: $e, continuing with Phases 1-2',
          'TagGenerator',
        );
      }

      // C3: Check timeout after Phase 3
      if (_hasTimedOut(stopwatch, timeout)) {
        timedOut = true;
        AppLogger.debug(
          'Tag generation timeout after Phase 3 for recipe ${recipe.id}',
          'TagGenerator',
        );
      }
    }

    // Phase 4: Mood/occasion (needs Phases 2 & 3)
    if (!timedOut && phase2Result != null && phase3Result != null) {
      try {
        phase4Result = _phase4.calculate(
          phase1Result,
          phase2Result,
          phase3Result,
          recipe,
        );
      } catch (e) {
        AppLogger.warning(
          'Phase 4 tagging failed for recipe ${recipe.id}: $e, continuing with Phases 1-3',
          'TagGenerator',
        );
      }

      // C3: Check timeout after Phase 4
      if (_hasTimedOut(stopwatch, timeout)) {
        timedOut = true;
        AppLogger.debug(
          'Tag generation timeout after Phase 4 for recipe ${recipe.id}',
          'TagGenerator',
        );
      }
    }

    // Phase 5: Cuisine tags
    // CRIT-7: Phase 5 can run with Phase 1 fallback if Phases 2-4 failed
    Phase5ResultPartial? phase5PartialResult;
    if (!timedOut && phase4Result != null) {
      // Full chain available - use normal calculation
      try {
        phase5Result = cfgPhases.phase5.calculate(phase4Result, recipe);
      } catch (e) {
        AppLogger.warning(
          'Phase 5 tagging failed for recipe ${recipe.id}: $e, continuing with Phases 1-4',
          'TagGenerator',
        );
      }
    } else if (!timedOut && phase4Result == null) {
      // CRIT-7 FIX: Phases 2-4 failed but we can still get cuisine tags
      // Phase 5 only needs Phase 1's ingredient lookup
      try {
        phase5PartialResult = cfgPhases.phase5.calculateFromPhase1(
          phase1Result,
          recipe,
        );
        AppLogger.debug(
          'Phase 5 using Phase 1 fallback for recipe ${recipe.id}',
          'TagGenerator',
        );
      } catch (e) {
        AppLogger.warning(
          'Phase 5 fallback tagging failed for recipe ${recipe.id}: $e',
          'TagGenerator',
        );
      }
    }

    // Combine results from all completed phases
    final allTags = <String>{
      ...phase1Result.tags,
      if (phase2Result != null) ...phase2Result.tags,
      if (phase3Result != null) ...phase3Result.tags,
      if (phase4Result != null) ...phase4Result.tags,
      if (phase5Result != null) ...phase5Result.tags,
      if (phase5PartialResult != null) ...phase5PartialResult.tags,
    };

    // MED-5: Resolve conflicting tags (e.g., stark vs mild)
    final resolvedTags = _resolveTagConflicts(
      TitleKeywordRules.apply(
        tags: allTags,
        recipe: recipe,
        phase1: phase1Result,
      ),
      recipe,
    );

    // C3: Mark as partial if timeout or if any phase was skipped
    // CRIT-7: Phase 5 partial result counts as having cuisine tags
    final hasPhase5Tags = phase5Result != null || phase5PartialResult != null;
    final isPartial =
        timedOut ||
        phase2Result == null ||
        phase3Result == null ||
        phase4Result == null ||
        !hasPhase5Tags;

    // Check for draft ingredients (AI-generated, unvalidated data)
    final hasDraft = ingredients.matched.any((i) => i.status == 'draft');

    return TagResult(
      tags: resolvedTags,
      allergenStatus: phase1Result.allergenStatus,
      dietaryStatus: phase1Result.dietaryStatus,
      coverage: ingredients.coverage,
      unknownIngredients: ingredients.unmatched,
      generatedAt: clock.now(),
      generatorVersion: kTagGeneratorVersion,
      isPartial: isPartial,
      hasDraftIngredients: hasDraft,
      // BUT-1482: stamp the config revision resolved once for this run.
      configRevision: cfgPhases.configVersion,
      lineChoices: phase1Result.lineChoices,
      household: HouseholdStatuses.read(
        ingredients.household,
        recipe,
        cfgPhases.phase1,
      ),
      // H3: Include decision logs from Phase 1
      decisions: phase1Result.decisions.isNotEmpty
          ? phase1Result.decisions
          : null,
    );
  }

  /// C3: Checks if the stopwatch has exceeded the timeout.
  bool _hasTimedOut(Stopwatch? stopwatch, Duration? timeout) {
    if (stopwatch == null || timeout == null) return false;
    return stopwatch.elapsed > timeout;
  }

  /// MED-5: Resolves conflicting tags by keeping the more specific/safer one.
  ///
  /// Conflicts are resolved with a safety-first approach:
  /// - 'stark' wins over 'mild' (safer to warn about spiciness)
  /// - 'avancerad' wins over 'enkel' (safer to warn about difficulty)
  /// - 'varm-rätt' wins over 'kall-rätt' (mutually exclusive, warm is more common)
  /// - 'stark' wins over 'barnvänlig'
  /// Season tags are NOT mutually exclusive: recipes can span multiple seasons
  /// when ingredients have multi-season seasonAvailability data.
  Set<String> _resolveTagConflicts(Set<String> tags, Recipe recipe) {
    final resolved = Set<String>.from(tags);

    // Define conflicting pairs: the first wins over the second
    const conflicts = [
      ('stark', 'mild'), // If both, keep 'stark' (safety: warn about spicy)
      (
        'avancerad',
        'enkel',
      ), // If both, keep 'avancerad' (safety: warn difficulty)
      ('varm-rätt', 'kall-rätt'), // CRIT-9: Mutually exclusive temperature tags
      ('stark', 'barnvänlig'), // A strong dish is not for children (beslut 3)
    ];

    for (final (winner, loser) in conflicts) {
      if (resolved.contains(winner) && resolved.contains(loser)) {
        resolved.remove(loser);
        AppLogger.debug(
          'Tag conflict resolved: removed "$loser" in favor of "$winner"',
          'TagGenerator',
        );
      }
    }

    return resolved;
  }

  /// Generates only Phase 1 tags (for quick preview).
  /// C3: Always returns isPartial: true since only Phase 1 is included.
  ///
  /// HIGH-8: Optional [timeout] parameter for future-proofing. Note that
  /// Phase 1 is synchronous, so timeout is only checked AFTER calculation.
  /// For true timeout protection in async contexts, wrap the call in
  /// `Future.timeout()` at the caller level.
  TagResult generatePhase1Only({
    required IngredientLookupResult ingredients,
    required Recipe recipe,
    Duration? timeout,
  }) {
    final cfgPhases = resolveConfigPhases();
    final stopwatch = timeout != null ? (Stopwatch()..start()) : null;
    final phase1Result = cfgPhases.phase1.calculate(ingredients, recipe);

    // HIGH-8: Check timeout after calculation (can't interrupt sync code)
    final timedOut = _hasTimedOut(stopwatch, timeout);
    if (timedOut) {
      AppLogger.warning(
        'Phase 1 preview exceeded timeout (${stopwatch?.elapsedMilliseconds}ms)',
        'TagGenerator',
      );
    }

    return TagResult(
      tags: phase1Result.tags,
      allergenStatus: phase1Result.allergenStatus,
      dietaryStatus: phase1Result.dietaryStatus,
      coverage: ingredients.coverage,
      unknownIngredients: ingredients.unmatched,
      generatedAt: clock.now(),
      generatorVersion: '$kTagGeneratorVersion-phase1',
      isPartial: true, // C3: Phase 1 only is always partial
      // BUT-1482: stamp the config revision resolved once for this run.
      configRevision: cfgPhases.configVersion,
      // H3: Include decision logs from Phase 1
      decisions: phase1Result.decisions.isNotEmpty
          ? phase1Result.decisions
          : null,
    );
  }
}
