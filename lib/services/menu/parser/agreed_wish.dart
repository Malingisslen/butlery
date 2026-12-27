/// What the user has said yes to, kept in a last line of the wish:
/// "Tillägg: veganskt, utan nötter, ägg". The line is taken off before
/// anything is read, so what the user typed reads the same with it as without
/// it (BUT-2750), and it follows the text wherever the wish is saved.
/// Pure: no I/O.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';

/// A wish as it was [typed], and the [diets] ("veganskt") and [allergens]
/// ("nötter") its last line adds.
class AgreedWish {
  const AgreedWish(
    this.typed, {
    this.diets = const {},
    this.allergens = const {},
  });

  /// A line that names anything but diets and allergens is read as part of
  /// the wish.
  factory AgreedWish.of(String text, Lexicon lexicon) {
    final line = _line.firstMatch(text);
    if (line == null) return AgreedWish(text);
    final words = line[1]!.toLowerCase().split(_mark);
    final no = words.indexWhere((word) => word.startsWith(_no));
    final diets = words.take(no < 0 ? words.length : no).toSet();
    final allergens = {
      if (no >= 0) ...[
        words[no].substring(_no.length).trim(),
        ...words.skip(no + 1),
      ],
    };
    final foods = {
      ...lexicon.of(LexiconCategory.allergenNounStems).values,
      ...lexicon.of(LexiconCategory.allergenFreeStems).values,
    };
    return foods.containsAll(allergens) &&
            diets.every(lexicon.of(LexiconCategory.dietaryStems).containsKey)
        ? AgreedWish(
            text.substring(0, line.start),
            diets: diets,
            allergens: allergens,
          )
        : AgreedWish(text);
  }

  final String typed;
  final Set<String> diets;
  final Set<String> allergens;

  static const _start = 'Tillägg: ', _no = 'utan ';
  static final _line = RegExp(
    '\\n *$_start *([^\\n]+?)[ .]*\\s*\$',
    caseSensitive: false,
  );
  static final _mark = RegExp(' *, *| och ');

  AgreedWish and({String? diet, String? allergen}) => AgreedWish(
    typed,
    diets: {...diets, ?diet},
    allergens: {...allergens, ?allergen},
  );

  AgreedWish withTyped(String text) =>
      AgreedWish(text, diets: diets, allergens: allergens);

  String get text {
    final added = [
      ...diets,
      if (allergens.isNotEmpty) '$_no${allergens.join(', ')}',
    ];
    return added.isEmpty ? typed : '$typed\n$_start${added.join(', ')}';
  }

  /// [wish], read from [typed], with what was agreed to asked of the whole
  /// week and no longer asked about. As when typed right, a diet is demanded
  /// of every dish, and here of the dishes with a day of their own too: the
  /// week's own check lets a recipe without tags through.
  ParsedMenuRequest addTo(ParsedMenuRequest wish, Lexicon lexicon) {
    if (diets.isEmpty && allergens.isEmpty) return wish;
    final trace = wish.trace;
    final stems = lexicon.of(LexiconCategory.dietaryStems);
    final dietKeys = {for (final diet in diets) stems[diet]!};
    bool isAnswered(AllergyDoubt d) =>
        allergens.contains(d.suggestedAllergen) ||
        diets.contains(d.suggestedDiet);
    final answered = {
      for (final d in trace.allergyDoubts)
        if (isAnswered(d)) d.phrase,
    };
    // "utan mjökl" left the misspelled word out as a food of its own.
    final negations = lexicon.of(LexiconCategory.negationWords);
    final foods = lexicon.of(LexiconCategory.allergenNounStems);
    final misspelled = {
      for (final words in answered.map((phrase) => phrase.split(' ')))
        if (words.length == 1 ||
            words.length == 2 && negations.containsKey(words.first))
          if (!foods.containsKey(words.last)) words.last,
    };
    final understood = [
      for (final entry in trace.understood)
        if (!misspelled.any((word) => entry.label == 'inget $word')) entry,
    ];
    return wish.copyWith(
      slotRequests: [
        for (final slot in wish.slotRequests)
          SlotRequest(
            mealType: slot.mealType,
            subRequests: [
              for (final dish in slot.subRequests)
                dish.withWeek(dietKeys, null),
            ],
          ),
      ],
      dayPins: [
        for (final pin in wish.dayPins)
          pin.withConstraint(pin.constraint.withWeek(dietKeys, null)),
      ],
      globalAllergenAvoid: {...wish.globalAllergenAvoid, ...allergens},
      globalDietaryRequire: {...wish.globalDietaryRequire, ...dietKeys},
      globalExcludedTags: wish.globalExcludedTags.difference(misspelled),
      rawPrompt: text,
      trace: ExtractionTrace(
        understood: [
          ...understood,
          for (final diet in diets)
            TraceEntry(label: diet, category: TraceCategory.dietary),
          for (final food in allergens)
            if (!understood.any((entry) => entry.label == 'inget $food'))
              TraceEntry(
                label: 'inget $food',
                category: TraceCategory.allergen,
              ),
        ],
        notUnderstood: [
          for (final words in trace.notUnderstood)
            if (!answered.contains(words)) words,
        ],
        warnings: trace.warnings,
        allergyDoubts: [
          for (final d in trace.allergyDoubts)
            if (!isAnswered(d)) d,
        ],
        slips: trace.slips,
      ),
    );
  }
}
