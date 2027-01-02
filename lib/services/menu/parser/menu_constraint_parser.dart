/// Deterministic Swedish constraint parser for veckomeny prompts.
///
/// Pure utility — no IO, no async, no state. Delegates to [clause_parser]
/// and [global_extractor] for the heavy lifting. Sprint 2 will overlay
/// operator-edited Firestore data via [LexiconProvider]; the parser sees
/// only the merged [Lexicon] snapshot.
library;

import 'package:butlery/models/menu/leftover_wish.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/agreed_wish.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/clause_parser.dart';
import 'package:butlery/services/menu/parser/counted_weeks.dart';
import 'package:butlery/services/menu/parser/day_pin_extractor.dart';
import 'package:butlery/services/menu/parser/eaters_reader.dart';
import 'package:butlery/services/menu/parser/fish_wish.dart';
import 'package:butlery/services/menu/parser/foods_in_doubt.dart';
import 'package:butlery/services/menu/parser/global_extractor.dart';
import 'package:butlery/services/menu/parser/leftover_reader.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/novelty_reader.dart';
import 'package:butlery/services/menu/parser/parser_utils.dart';
import 'package:butlery/services/menu/parser/plain_dish_counts.dart';
import 'package:butlery/services/menu/parser/text_normalizer.dart';
import 'package:butlery/services/menu/parser/thrift_reader.dart';
import 'package:butlery/services/menu/parser/trailing_allergy.dart';
import 'package:butlery/services/menu/parser/two_week_reader.dart';
import 'package:butlery/services/menu/parser/unknown_refusals.dart';
import 'package:butlery/services/menu/parser/unread_refusal.dart';
import 'package:butlery/services/search/wish_text.dart';
import 'package:butlery/services/menu/parser/usual_week_extractor.dart';
import 'package:butlery/services/menu/parser/wish_phrasing.dart';
import 'package:butlery/services/menu/parser/wish_slips.dart';
import 'package:butlery/services/menu/parser/week_wide.dart';
import 'package:butlery/services/search/denied_food.dart';

final _hardSepRe = RegExp(r'[,;]');
final _softSepRe = RegExp(r' och | samt | plus ');
final _subdivRe = RegExp(r'\b(varav|där|dar|vilka|den ena)\b');
final _wordsRe = RegExp(r'[a-zåäö]+');
// "räkor o musslor", "ägg å mjölk".
final _shortAndRe = RegExp(r'(?<=[a-zåäö0-9)] )[oå](?= [a-zåäö0-9])');
final _leadingSubdivRe = RegExp(r'^(varav|där|dar|vilka)(?![a-zåäö])');

class MenuConstraintParser {
  MenuConstraintParser._();

  /// [readsSlips] puts misspelled words right and says so in the trace, and
  /// asks about a misspelled diet. The recipe search has a rule of its own.
  /// [readsLeftovers] reads what the wish says about leftovers as middag; off,
  /// the words are left where they stand. [readsParties] reads "bjudning på
  /// lördag för 10" as a party that evening (BUT-2546). [readsWeeks] reads
  /// "två veckor" as weeks to fill rather than two dishes, and more middagar or
  /// luncher than a week holds as a wish for two (BUT-2548).
  static ParsedMenuRequest parse(
    String prompt,
    Lexicon lexicon, {
    bool readsSlips = true,
    bool readsLeftovers = false,
    bool readsParties = false,
    bool readsWeeks = false,
  }) {
    final agreed = AgreedWish.of(prompt, lexicon);
    final hasDiet = agreed.diets.isNotEmpty;
    ParsedMenuRequest read(String text, Lexicon words) => readsWeeks
        ? _readWeeksWish(text, words, readsLeftovers, readsParties, hasDiet)
        : _readWish(text, words, readsLeftovers, readsParties, hasDiet);
    final wish = readsSlips
        ? WishSlips(lexicon, read).read(agreed.typed)
        : read(agreed.typed, lexicon);
    return agreed.addTo(wish, lexicon);
  }

  static ParsedMenuRequest _readWeeksWish(
    String prompt,
    Lexicon lexicon,
    bool readsLeftovers,
    bool readsParties,
    bool hasAgreedDiet,
  ) {
    final (:text, :weeks, :asked, :said, :isSettled) = readWeeks(
      prompt,
      lexicon,
    );
    final plain = withPlainDishCounts(text, lexicon);
    final wish = _readWish(
      withPlusAsAnd(plain, lexicon),
      lexicon,
      readsLeftovers,
      readsParties,
      hasAgreedDiet,
      weeks: weeks,
      typed: prompt,
    );
    if (said == null) {
      final asTyped = wish.copyWith(rawPrompt: prompt);
      return isSettled ? asTyped : withCountedWeeks(asTyped, plain, lexicon);
    }
    final trace = wish.trace;
    return wish.copyWith(
      rawPrompt: prompt,
      weeks: weeks,
      weeksAsked: asked,
      trace: ExtractionTrace(
        understood: [
          TraceEntry(label: said, category: TraceCategory.day),
          ...trace.understood,
        ],
        notUnderstood: trace.notUnderstood,
        warnings: trace.warnings,
        allergyDoubts: trace.allergyDoubts,
      ),
    );
  }

  static ParsedMenuRequest _readWish(
    String prompt,
    Lexicon lexicon,
    bool readsLeftovers,
    bool readsParties,
    bool hasAgreedDiet, {
    int weeks = 1,
    String? typed,
  }) {
    ParsedMenuRequest read(Lexicon words) => _read(
      prompt,
      words,
      readsLeftovers,
      readsParties,
      hasAgreedDiet,
      weeks,
      typed ?? prompt,
    );
    final strict = read(lexicon);
    if (!mayWishForFish(prompt, strict, lexicon)) return strict;
    final withFish = read(withFishAsDish(lexicon));
    return readsFishSafely(withFish) ? withFish : strict;
  }

  static ParsedMenuRequest _read(
    String prompt,
    Lexicon lexicon,
    bool readsLeftovers,
    bool readsParties,
    bool hasAgreedDiet,
    int weeks,
    String typed,
  ) {
    if (prompt.trim().isEmpty) return ParsedMenuRequest.empty(prompt);

    final englishRewritten = rewriteEnglishAllergyPhrasing(prompt);
    var working = WishText.joinEndings(
      normalize(WishText.readSigns(englishRewritten)),
    ).replaceAll(_shortAndRe, 'och');
    // Spoken-register passes (voice prompts, but harmless for typed text):
    // fillers out first so they can't mask a correction marker, then
    // last-wins self-correction resolution within same-vocabulary tokens.
    working = stripSpokenFillers(working);
    final singleDishWords = singleDishWordsIn(working);
    working = resolveSelfCorrections(
      working,
      exactVocabularies: [lexicon.of(LexiconCategory.numbers).keys],
      stemVocabularies: [
        lexicon.of(LexiconCategory.dietaryStems).keys,
        lexicon.of(LexiconCategory.allergenFreeStems).keys,
        lexicon.of(LexiconCategory.cuisineStems).keys,
        lexicon.of(LexiconCategory.mealStems).keys,
      ],
    );
    final asWritten = working;
    final preamble = lexicon.of(LexiconCategory.politePreamble).keys;
    working = stripPolitePreamble(working, preamble);
    // The guard reads the wish as rewritten, so a negation the rewrite makes
    // ("fisk nej tack" -> "utan fisk") counts too.
    final rewritten = rewriteWishPhrasing(working, lexicon);
    if (rewritten.isEmpty) return ParsedMenuRequest.empty(prompt);

    final understood = <TraceEntry>[];
    // Before the rewrite, which moves "två kvällar" to where dishes are
    // counted, and with "laga" in place, which the preamble takes away.
    var leftovers = LeftoverWish.none;
    if (readsLeftovers) {
      (text: working, wish: leftovers) = readLeftovers(
        asWritten,
        lexicon,
        understood,
      );
      working = stripPolitePreamble(working, preamble);
      if (leftovers.isNone) {
        (text: working, wish: leftovers) = readLeftovers(
          working,
          lexicon,
          understood,
        );
      }
    }
    working = rewriteWishPhrasing(working, lexicon);
    final (text: withoutNovelty, wish: novelty) = readNovelty(
      working,
      lexicon,
      understood,
    );
    final (text: withoutThrift, :isCheapWeek) = readThrift(
      withoutNovelty,
      lexicon,
      understood,
      singleDishWords,
    );
    working = withoutThrift;
    final notUnderstood = <String>[], warnings = <String>[];
    final allergyDoubts = <AllergyDoubt>[];
    final globalAllergenAvoid = <String>{};
    final globalDietaryRequire = <String>{};
    final globalExcludedTags = <String>{};
    final dayPins = <DayPin>[];
    final eaterCounts = <EaterCountPin>[];
    final dinnerDaysOff = <int>{};
    bool skipFrukost = false;

    working = readEaters(
      working,
      typed,
      lexicon,
      eaterCounts,
      understood,
      readsParties: readsParties,
    );
    final usualWeek = extractUsualWeek(
      working,
      lexicon,
      dinnerDaysOff,
      understood,
    );
    working = usualWeek.text;

    // Skip-frukost markers (16:8, "ingen frukost")
    final skipMarkers = lexicon.of(LexiconCategory.skipFrukostMarkers);
    for (final marker in skipMarkers.keys) {
      if (working.contains(marker)) {
        skipFrukost = true;
        working = working.replaceAll(marker, ' ');
        understood.add(
          const TraceEntry(
            label: 'ingen frukost',
            category: TraceCategory.mealType,
          ),
        );
      }
    }

    // Day idioms (tacofredag, fredagsmys)
    final dayIdioms = lexicon.of(LexiconCategory.dayIdioms);
    for (final entry in dayIdioms.entries) {
      if (working.contains(entry.key)) {
        final parts = entry.value.split('|');
        if (parts.length == 3) {
          dayPins.add(
            DayPin(
              weekdayIndex: int.tryParse(parts[0]) ?? 5,
              mealType: parts[2],
              constraint: RecipeConstraint(
                count: 1,
                requiredTags: {parts[1]},
              ),
            ),
          );
          understood.add(
            TraceEntry(
              label: entry.key,
              category: TraceCategory.day,
            ),
          );
          working = working.replaceAll(entry.key, ' ');
        }
      }
    }

    working = extractDayFormatPins(working, lexicon, dayPins, understood);
    working = extractThingOnDayPins(working, lexicon, dayPins, understood);
    working = extractGlobalDietary(
      working,
      lexicon,
      globalDietaryRequire,
      understood,
    );
    final refusedSpans = <RefusedSpan>[];
    final workingBeforeNegs = working;
    working = extractAllergenNegations(
      working,
      lexicon,
      globalAllergenAvoid,
      globalExcludedTags,
      understood,
      doubts: allergyDoubts,
      refusedSpans: refusedSpans,
    );
    working = _extractAllergyCompounds(
      working,
      lexicon,
      globalAllergenAvoid,
      understood,
    );

    final weekWide = WeekWide(singleDishWords: singleDishWords);
    final clauses = _splitClauses(working, lexicon, weekWide, understood);

    final slotRequests = <SlotRequest>[];
    for (final clause in clauses) {
      final slot = parseClause(
        clause,
        lexicon,
        understood,
        notUnderstood,
        warnings,
        weekWide: weekWide,
      );
      if (slot != null) {
        if (skipFrukost && slot.mealType == 'frukost') continue;
        slotRequests.add(slot);
      }
    }

    sweepVerbObjects(
      working,
      lexicon,
      slotRequests,
      understood,
      notUnderstood: notUnderstood,
    );

    final settled = weekWide.settle({
      for (final slot in slotRequests)
        for (final sub in slot.subRequests) ...[
          ...sub.requiredTags,
          ...sub.searchTerms,
        ],
      for (final pin in dayPins) ...[
        ...pin.constraint.requiredTags,
        ...pin.constraint.searchTerms,
      ],
      for (final entry in notUnderstood)
        for (final m in _wordsRe.allMatches(entry)) m.group(0)!,
    });
    slotRequests.addAll(settled.dishes);
    globalDietaryRequire.addAll(settled.diets);
    globalAllergenAvoid.addAll(weekWide.allergenAvoid);
    final weekMaxTime = weekWide.maxTimeMinutes;
    final merged = [
      for (final slot in _mergeSlotsByMealType(slotRequests))
        SlotRequest(
          mealType: slot.mealType,
          subRequests: [
            for (final sub in slot.subRequests)
              sub.withWeek(globalDietaryRequire, weekMaxTime),
          ],
        ),
    ];
    final guard = _NegatedAllergenGuard(rewritten, lexicon);
    String unread(String said) =>
        withoutReadFree(said, lexicon, globalAllergenAvoid);
    final refusedWords = {
      ...globalExcludedTags,
      for (final s in refusedSpans) s.token,
    };
    addUnreadRefusals(
      unread(withoutThrift),
      notUnderstood.map(unread).where((part) => part.isNotEmpty).toList(),
      lexicon,
      allergyDoubts,
      afterNo: guard.saidNoBefore,
      keepsOut: globalAllergenAvoid.isNotEmpty,
      leftOut: refusedWords,
    );
    final safeSlots = [
      for (final slot in merged)
        SlotRequest(
          mealType: slot.mealType,
          subRequests: slot.subRequests
              .map((sub) => guard.strip(sub).cheapAsWish(cheapTag))
              .toList(),
        ),
    ];
    final safePins = [
      for (final pin in dayPins)
        // After the guard, which drops a pin with nothing left to ask for: the
        // week's diet alone would keep it.
        if (guard.stripPin(pin) case final kept?)
          _ofWeek(
            kept,
            globalDietaryRequire,
            weekMaxTime,
          ).cheapAsWish(cheapTag),
    ];
    guard.askAbout(globalAllergenAvoid, allergyDoubts);
    addFoodsInDoubt(
      withoutThrift,
      lexicon,
      allergyDoubts,
      keptOut: globalAllergenAvoid,
      leftOut: refusedWords,
    );
    final resolvedTrailing = resolveTrailingAllergy(
      originalPrompt: typed,
      working: workingBeforeNegs,
      refusedSpans: refusedSpans,
      doubts: allergyDoubts,
      notUnderstood: notUnderstood,
      lexicon: lexicon,
    );
    return ParsedMenuRequest(
      slotRequests: safeSlots,
      globalAllergenAvoid: globalAllergenAvoid,
      globalDietaryRequire: globalDietaryRequire,
      globalExcludedTags: globalExcludedTags,
      dayPins: safePins,
      eaterCounts: eaterCounts,
      dinnerDaysOff: dinnerDaysOff,
      lunchboxDayChange: usualWeek.lunchbox,
      weekMaxTimeMinutes: weekMaxTime,
      fillsWeek:
          (hasAgreedDiet ||
              weekWide.hasLook ||
              !novelty.isNone ||
              isCheapWeek ||
              weeks > 1 ||
              !leftovers.isNone) &&
          !weekWide.countsDishes &&
          (safeSlots.isNotEmpty || safePins.isNotEmpty),
      novelty: novelty,
      cheapWeek: isCheapWeek,
      leftovers: leftovers,
      trace: ExtractionTrace(
        understood: understood,
        notUnderstood: [
          ...resolvedTrailing.notUnderstood,
          ...unknownRefusals(
            refusedSpans,
            leftOut: globalExcludedTags,
            understood: understood,
            doubts: resolvedTrailing.doubts,
            notUnderstood: resolvedTrailing.notUnderstood,
          ),
        ],
        warnings: warnings,
        allergyDoubts: List.unmodifiable(resolvedTrailing.doubts),
      ),
      rawPrompt: prompt,
    );
  }

  // "veganskt" and "max 20 min" are about the day's dish too, unless the day
  // has its own time.
  static DayPin _ofWeek(DayPin pin, Set<String> diets, int? minutes) =>
      pin.withConstraint(
        pin.constraint.withWeek(
          diets,
          pin.constraint.maxTimeMinutes == null ? minutes : null,
        ),
      );

  // "nötallergi", "laktosintolerant" anywhere in the wish keep that
  // allergen out of the whole week, like "utan nötter".
  static String _extractAllergyCompounds(
    String working,
    Lexicon lexicon,
    Set<String> avoid,
    List<TraceEntry> understood,
  ) {
    return working.replaceAllMapped(_wordsRe, (m) {
      final word = m.group(0)!;
      final key = allergyCompoundKey(word, lexicon);
      if (key == null) return word;
      avoid.add(key);
      understood.add(TraceEntry(label: word, category: TraceCategory.allergen));
      return ' ' * word.length;
    });
  }

  // "4 middagar, varav 2 vegetariska", "3 middagar, gärna vegetariskt" and "5
  // middagar och minst 2 med kyckling": the later part is about the dishes
  // already counted. On its own it would add dishes.
  static List<String> _splitClauses(
    String input,
    Lexicon lexicon,
    WeekWide weekWide,
    List<TraceEntry> understood,
  ) {
    final result = <String>[];
    for (final raw in input.split(_hardSepRe)) {
      final clause = raw.trim();
      if (clause.isEmpty) continue;
      if (result.isNotEmpty && _leadingSubdivRe.hasMatch(clause)) {
        final at = _lastCounted(result, lexicon) ?? result.length - 1;
        result[at] = '${result[at]} $clause';
        continue;
      }
      // Don't split on "och" inside subdivisions — "och" is part of the
      // sub-request enumeration (e.g. "varav en glutenfri och två matlådor").
      final parts = _subdivRe.hasMatch(clause)
          ? [clause]
          : clause.split(_softSepRe);
      // Where a wish the next "och" goes on with stands ("gärna pasta och
      // soppa").
      int? wishAt;
      for (final part in parts.map((p) => p.trim())) {
        if (part.isEmpty) continue;
        if (wishAt != null && _continuesWish(part, lexicon)) {
          result[wishAt] = '${result[wishAt]} och $part';
          continue;
        }
        final lead = takeLeadingPreference(part);
        final at =
            lead.any && detectMealType(lead.rest, lexicon).mealType == null
            ? _lastCounted(result, lexicon)
            : null;
        if (at == null) {
          result.add(part);
        } else {
          // Its allergy words are about the whole week, as after any comma.
          final said = takeWeekAllergens(part, lexicon, weekWide, understood);
          result[at] = '${result[at]} $said';
        }
        final marker = preferenceRe.firstMatch(part);
        wishAt = marker != null && marker.end < part.length
            ? at ?? result.length - 1
            : null;
      }
    }
    return result;
  }

  static int? _lastCounted(List<String> clauses, Lexicon lexicon) {
    final at = clauses.lastIndexWhere((clause) {
      final said = takeLeadingPreference(clause).rest;
      return detectCount(said, lexicon).label != null ||
          detectMealType(said, lexicon).mealType != null;
    });
    return at < 0 ? null : at;
  }

  static bool _continuesWish(String part, Lexicon lexicon) =>
      detectCount(part, lexicon).label == null &&
      detectMealType(part, lexicon).mealType == null &&
      allergenFreeKeysIn(part, lexicon).isEmpty &&
      hasAnyModifier(part, lexicon);

  static List<SlotRequest> _mergeSlotsByMealType(List<SlotRequest> slots) {
    final byMeal = <String, List<RecipeConstraint>>{};
    final order = <String>[];
    for (final slot in slots) {
      if (!byMeal.containsKey(slot.mealType)) {
        byMeal[slot.mealType] = [];
        order.add(slot.mealType);
      }
      byMeal[slot.mealType]!.addAll(slot.subRequests);
    }
    return [
      for (final m in order) SlotRequest(mealType: m, subRequests: byMeal[m]!),
    ];
  }
}

// The last word on a dish that names an allergen. The code lexicon reads no
// word as one, but a lexicon overlay could. When a negation or an allergy
// word stands anywhere before such a dish in the wish ("allergisk mot
// nötter & fisk", "nötallergi + fisk"), no reading of the joiner between
// them can be trusted, so the dish is not asked for and the app asks about
// the allergen instead (unless it is kept out already). Runs on the
// finished request, whatever read the dish.
class _NegatedAllergenGuard {
  _NegatedAllergenGuard(String text, this._lexicon) {
    final words = [for (final m in _wordsRe.allMatches(text)) m.group(0)!];
    final negations = [
      for (final key in _lexicon.of(LexiconCategory.negationWords).keys)
        key.split(' '),
    ];
    var negated = false;
    for (var i = 0; i < words.length; i++) {
      final word = words[i];
      if (negated) {
        _afterNo.add(word);
        final allergen = _dishAllergen(word);
        if (allergen != null) _phrases.putIfAbsent(allergen, () => word);
      }
      if (isAllergyWord(word, _lexicon) ||
          negations.any((n) => _endsAt(words, i + 1, n))) {
        negated = true;
      }
    }
  }

  final Lexicon _lexicon;
  late final Map<String, String> _foldedNouns = DeniedFood.allergenNouns(
    _lexicon,
  );

  // Allergen -> the first word after a negation that asks for it.
  final _phrases = <String, String>{};
  final _afterNo = <String>{};

  /// Whether [word] stands somewhere after a negation or an allergy word.
  bool saidNoBefore(String word) => _afterNo.contains(word);
  final _dropped = <String>{};

  static bool _endsAt(List<String> words, int end, List<String> phrase) {
    if (end < phrase.length) return false;
    for (var i = 0; i < phrase.length; i++) {
      if (words[end - phrase.length + i] != phrase[i]) return false;
    }
    return true;
  }

  String? _allergenOfTag(String? tag) {
    if (tag == null) return null;
    final direct =
        _lexicon.of(LexiconCategory.allergenNounStems)[tag] ??
        inflectedAllergenNoun(tag, _lexicon);
    if (direct != null) return direct;
    final named = DeniedFood.allergenNamed(WishText.fold(tag), _foldedNouns);
    return named != null && !DeniedFood.isNoAllergen(named) ? named : null;
  }

  // The allergen a word names, itself or through the dish tag it reads as.
  String? _dishAllergen(String word) =>
      _allergenOfTag(word) ??
      _allergenOfTag(
        _lexicon.of(LexiconCategory.formatStems)[word] ??
            _lexicon.of(LexiconCategory.themeStems)[word],
      );

  RecipeConstraint strip(RecipeConstraint c) {
    final kept = <String>{};
    for (final tag in c.requiredTags) {
      final allergen = _allergenOfTag(tag);
      if (allergen != null && _phrases.containsKey(allergen)) {
        _dropped.add(allergen);
      } else {
        kept.add(tag);
      }
    }
    final firm = c.firm == null ? null : strip(c.firm!);
    if (kept.length == c.requiredTags.length) return c;
    return RecipeConstraint(
      count: c.count,
      dietaryFree: c.dietaryFree,
      allergenFree: c.allergenFree,
      requiredTags: kept,
      excludedTags: c.excludedTags,
      requiredCuisines: c.requiredCuisines,
      maxTimeMinutes: c.maxTimeMinutes,
      proteinCategory: c.proteinCategory,
      isSoft: c.isSoft,
      firm: firm,
      cheap: c.cheap,
      searchTerms: c.searchTerms,
    );
  }

  // A pin left with nothing to put on its day is no pin.
  DayPin? stripPin(DayPin pin) {
    final c = strip(pin.constraint);
    if (identical(c, pin.constraint)) return pin;
    if (c.requiredTags.isEmpty &&
        c.requiredCuisines.isEmpty &&
        c.dietaryFree.isEmpty &&
        c.searchTerms.isEmpty) {
      return null;
    }
    return DayPin(
      weekdayIndex: pin.weekdayIndex,
      mealType: pin.mealType,
      constraint: c,
      fromRule: pin.fromRule,
      ruleId: pin.ruleId,
    );
  }

  void askAbout(Set<String> avoid, List<AllergyDoubt> doubts) {
    for (final allergen in _dropped) {
      if (avoid.contains(allergen)) continue;
      if (doubts.any((d) => d.suggestedAllergen == allergen)) continue;
      doubts.add(
        AllergyDoubt(phrase: _phrases[allergen]!, suggestedAllergen: allergen),
      );
    }
  }
}
