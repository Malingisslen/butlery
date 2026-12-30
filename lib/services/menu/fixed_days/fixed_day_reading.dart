/// Reads the free text of one fixed day into ONE constraint, with the parser
/// the weekly wish already uses, and writes a label that reads back to the
/// same constraint. Pure: no I/O.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/fixed_days/fixed_day_text.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/parser/wish_slips.dart';

enum FixedDayOutcome {
  ok,
  allergenUnclear,
  dietUnclear,
  dayInText,
  countInText,
  mealConflict,
  nothingUnderstood,
}

class FixedDayReading {
  const FixedDayReading({
    required this.outcome,
    required this.constraint,
    required this.mealType,
    this.notUnderstood = const [],
    this.unclearWord,
    this.meantDiet,
    this.slips = const [],
    this.need = const {},
  });

  final FixedDayOutcome outcome;
  final RecipeConstraint constraint;

  /// The pin's meal key: lunch, middag, or what the text names for an övrigt
  /// cell (frukost, mellanmål, fika, dessert), else ovrigt.
  final String mealType;
  final List<String> notUnderstood;
  final String? unclearWord;

  /// The diet [unclearWord] most likely is, when that is what is unclear.
  final String? meantDiet;

  /// The words that were read with a slip put right.
  final List<WishSlip> slips;

  /// Whether the day is kept empty until the text says what may be cooked.
  bool get isUnsafe =>
      outcome == FixedDayOutcome.allergenUnclear ||
      outcome == FixedDayOutcome.dietUnclear;

  /// Allergen keys a group cell carries as code. Empty for a personal cell.
  final Set<String> need;

  bool get isOk => outcome == FixedDayOutcome.ok;
}

abstract final class FixedDayReader {
  static const String groupPhrase = 'anpassad kost';

  static final RegExp _partSplit = RegExp(r'\s*(?:,|;|\soch\s)\s*');
  static final RegExp _wordSplit = RegExp(r'[\s,.]+');

  static const _otherMeals = {'frukost', 'mellanmål', 'fika', 'dessert'};

  static FixedDayReading read(
    String text,
    MealSlot meal,
    Lexicon lexicon, {
    Set<String> need = const {},
  }) {
    final cleaned = FixedDayText.normalize(
      text,
    ).toLowerCase().replaceAll(groupPhrase, '').trim();
    final allergenFree = <String>{...need};
    final dietary = <String>{};
    final tags = <String>{};
    final excluded = <String>{};
    final cuisines = <String>{};
    final notUnderstood = <String>[];
    int? maxTime;
    var cheap = false;
    var outcome = FixedDayOutcome.ok;
    String? unclear;
    AllergyDoubt? diet;
    final slips = <WishSlip>[];
    var named = <String>{};

    void lower(FixedDayOutcome o) {
      if (outcome == FixedDayOutcome.ok) outcome = o;
    }

    for (final part in cleaned.split(_partSplit)) {
      if (part.trim().isEmpty) continue;
      final r = MenuConstraintParser.parse(part, lexicon);
      if (r.dayPins.isNotEmpty) lower(FixedDayOutcome.dayInText);
      if (r.eaterCounts.isNotEmpty ||
          r.dinnerDaysOff.isNotEmpty ||
          r.lunchboxDayChange != null ||
          r.dinnerDays != null) {
        lower(FixedDayOutcome.countInText);
      }
      for (final slot in r.slotRequests) {
        if (slot.totalCount > 1) lower(FixedDayOutcome.countInText);
        for (final c in slot.subRequests) {
          tags.addAll(c.requiredTags);
          cheap = cheap || c.cheap;
          dietary.addAll(c.dietaryFree);
          excluded.addAll(c.excludedTags);
          cuisines.addAll(c.requiredCuisines);
          allergenFree.addAll(c.allergenFree);
          maxTime = _lowest(maxTime, c.maxTimeMinutes);
        }
      }
      cheap = cheap || r.cheapWeek;
      allergenFree.addAll(r.globalAllergenAvoid);
      dietary.addAll(r.globalDietaryRequire);
      excluded.addAll(r.globalExcludedTags);
      maxTime = _lowest(maxTime, r.weekMaxTimeMinutes);
      for (final d in r.trace.allergyDoubts) {
        if (d.suggestedDiet == null) {
          unclear ??= d.phrase;
        } else {
          diet ??= d;
        }
      }
      slips.addAll(r.trace.slips);
      for (final word in r.trace.notUnderstood) {
        notUnderstood.add(word);
        if (word
            .split(_wordSplit)
            .any((w) => w.isNotEmpty && isAllergyWord(w, lexicon))) {
          unclear ??= word;
        }
      }
      final asSaved = WishSlips.applyTo(part, r.trace.slips);
      named = {...named, ..._mealWords(asSaved, lexicon)};
    }

    // A no and an allergy reach past the "och" the text was parted at: "ägg
    // och nötfritt", "utan nötter och ägg".
    final whole = MenuConstraintParser.parse(cleaned, lexicon);
    allergenFree.addAll(whole.globalAllergenAvoid);
    excluded.addAll(whole.globalExcludedTags.difference(tags));
    for (final d in whole.trace.allergyDoubts) {
      // "Fisk, glutenfritt": the fish is the day's dish, and shown as that.
      // Specific seafood/crustacean words like "räkor" in a list with an
      // allergy word stay unclear so the fixed-day guard asks instead.
      final isDish = d.phrase == 'fisk' && tags.contains(d.phrase);
      if (isDish || d.suggestedDiet != null) continue;
      if (!allergenFree.contains(d.suggestedAllergen)) unclear ??= d.phrase;
    }
    // "Utan lök och fisk" both asks for the fish and refuses it.
    unclear ??= tags.intersection(whole.globalAllergenAvoid).firstOrNull;

    final unknown = allergenFree.where(
      (a) => !AllergenPreferenceOptions.allergens.containsKey(a),
    );
    if (unknown.isNotEmpty) unclear ??= unknown.first;
    if (unclear != null) {
      outcome = FixedDayOutcome.allergenUnclear;
    } else if (diet != null) {
      outcome = FixedDayOutcome.dietUnclear;
    }

    final mealKey = _mealKey(meal, named);
    if (outcome == FixedDayOutcome.ok && mealKey == null) {
      outcome = FixedDayOutcome.mealConflict;
    }

    final constraint = RecipeConstraint(
      count: 1,
      requiredTags: tags,
      dietaryFree: dietary,
      excludedTags: excluded,
      requiredCuisines: cuisines,
      allergenFree: allergenFree,
      maxTimeMinutes: maxTime,
      cheap: cheap,
    );
    if (outcome == FixedDayOutcome.ok && constraint.isUnconstrained && !cheap) {
      outcome = FixedDayOutcome.nothingUnderstood;
    }
    return FixedDayReading(
      outcome: outcome,
      constraint: constraint,
      mealType: mealKey ?? meal.name,
      notUnderstood: notUnderstood,
      unclearWord: unclear ?? diet?.phrase,
      meantDiet: unclear == null ? diet?.suggestedDiet : null,
      slips: slips,
      need: need,
    );
  }

  static int? _lowest(int? a, int? b) =>
      a == null ? b : (b == null ? a : (a < b ? a : b));

  /// Meal words the text names, as the keys lunch, middag or the word itself.
  static Set<String> _mealWords(String part, Lexicon lexicon) {
    final stems = lexicon.of(LexiconCategory.mealStems);
    final out = <String>{};
    for (final w in part.split(_wordSplit)) {
      if (w == 'middag' || w == 'middagar') {
        out.add('middag');
        continue;
      }
      final v = stems[w];
      if (v == 'lunch') out.add('lunch');
      if (v != null && _otherMeals.contains(v)) out.add(v);
    }
    return out;
  }

  /// The pin's meal key, or null when the text names another cell's meal.
  static String? _mealKey(MealSlot meal, Set<String> named) {
    if (named.isEmpty) return meal.name;
    switch (meal) {
      case MealSlot.lunch:
        return named.every((m) => m == 'lunch') ? 'lunch' : null;
      case MealSlot.middag:
        return named.every((m) => m == 'middag') ? 'middag' : null;
      case MealSlot.ovrigt:
        if (named.contains('lunch') || named.contains('middag')) return null;
        return named.length == 1 ? named.first : 'ovrigt';
    }
  }

  /// "Vegetariskt, snabbt": kind of dish, cuisine, diet, time. A word with no
  /// lexicon entry is left out, and the round-trip test names it.
  static String label(FixedDayReading reading, Lexicon lexicon) =>
      _compose(reading, lexicon, group: false);

  /// What a group saves: the allergen part is the phrase "anpassad kost".
  static String groupLabel(FixedDayReading reading, Lexicon lexicon) =>
      _compose(reading, lexicon, group: true);

  static String _compose(
    FixedDayReading reading,
    Lexicon lexicon, {
    required bool group,
  }) {
    final c = reading.constraint;
    final parts = <String>[
      for (final t in _sorted(c.requiredTags)) _dishWord(t, lexicon),
      for (final k in _sorted(c.requiredCuisines)) _cuisineWord(k, lexicon),
      for (final d in _sorted(c.dietaryFree)) _dietWord(d, lexicon),
      if (!group)
        for (final a in _sorted(c.allergenFree)) 'utan $a',
      if (c.maxTimeMinutes != null)
        c.maxTimeMinutes! <= 30 ? 'snabbt' : 'under ${c.maxTimeMinutes} min',
      if (c.cheap) 'billigt',
      if (group && (c.allergenFree.isNotEmpty || reading.need.isNotEmpty))
        groupPhrase,
    ].where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '';
    final joined = parts.join(', ');
    return joined[0].toUpperCase() + joined.substring(1);
  }

  static List<String> _sorted(Set<String> s) => s.toList()..sort();

  static String _dishWord(String tag, Lexicon lexicon) => _verified(
    tag,
    lexicon,
    const [LexiconCategory.formatStems, LexiconCategory.themeStems],
    (c) => c.requiredTags,
  );

  static String _dietWord(String diet, Lexicon lexicon) => _verified(
    diet,
    lexicon,
    const [LexiconCategory.dietaryStems],
    (c) => c.dietaryFree,
    neuter: true,
  );

  static String _cuisineWord(String cuisine, Lexicon lexicon) => _verified(
    cuisine,
    lexicon,
    const [LexiconCategory.cuisineStems],
    (c) => c.requiredCuisines,
  );

  /// The first key of [categories] that reads back as exactly [value]: the key
  /// equal to the value first, then the shortest. A value no key reads back to
  /// is written as itself, and the round-trip test names it.
  static String _verified(
    String value,
    Lexicon lexicon,
    List<LexiconCategory> categories,
    Set<String> Function(RecipeConstraint) pick, {
    bool neuter = false,
  }) {
    final keys =
        <String>[
          for (final cat in categories)
            for (final e in lexicon.of(cat).entries)
              if (e.value == value) e.key,
        ]..sort(
          (a, b) => (a == value ? 0 : 1) - (b == value ? 0 : 1) != 0
              ? (a == value ? -1 : 1)
              : a.length.compareTo(b.length),
        );
    for (final k in keys) {
      final word = neuter ? _neuter(k) : k;
      final back = read(word, MealSlot.middag, lexicon);
      final got = pick(back.constraint);
      if (back.isOk && got.length == 1 && got.first == value) return word;
    }
    return value;
  }

  static String _neuter(String word) => word.endsWith('sk') ? '${word}t' : word;
}
