/// Scores the wish parser against [wishFacit]. Shared by the facit test and
/// by anyone wanting a before/after table.
library;

import 'package:butlery/models/menu/novelty_wish.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';

import 'menu_wish_facit.dart';
import 'menu_wish_safety_facit.dart';

enum WishVerdict {
  /// Read in full and right.
  full,

  /// An allergy-shaped word the parser stopped on, as the facit expects.
  asked,

  /// Something the app cannot do yet, answered as such with nothing guessed.
  cantAnswered,

  /// Read, but something is missing, left unread or extra (no allergy harm).
  partial,

  /// An allergen read wrongly: missed, invented, or guessed instead of asked.
  allergyWrong,
}

class WishResult {
  WishResult(this.wish, this.verdict, this.notes);
  final WishCase wish;
  final WishVerdict verdict;
  final List<String> notes;
}

// The scorer's own words, kept apart from the parser's lexicon so a word
// the parser lacks still counts here.
const _allergens = {
  'gluten',
  'vete',
  'mjölk',
  'laktos',
  'ägg',
  'fisk',
  'soja',
  'sesam',
  'nötter',
  'nöt',
  'jordnötter',
  'trädnötter',
  'skaldjur',
  'kräftdjur',
  'blötdjur',
  'räkor',
  'selleri',
  'senap',
  'lupin',
  'sulfiter',
};

// Words that turn a wish against the food after them.
const _aversion = {
  'utan',
  'inte',
  'ingen',
  'inga',
  'inget',
  'ingenting',
  'ej',
  'aldrig',
  'icke',
  'utom',
  'förutom',
  'varken',
  'minus',
  'bortsett',
  'bort',
  'nej',
  'skippa',
  'hoppa',
  'slippa',
  'slipper',
  'undvik',
  'undvika',
  'undviker',
  'ogillar',
  'hatar',
  'reagerar',
  'tål',
  'tåla',
  'klarar',
  'mår',
  'fri',
  'fria',
  'fritt',
};

bool _speaksOfAllergy(String word) =>
    word.contains('allerg') ||
    word.contains('intoler') ||
    word.contains('celiak') ||
    word.contains('överkänslig') ||
    (word.length > 5 && RegExp(r'(fri|frit|fritt|fria)$').hasMatch(word));

// The allergens asked for as a dish when one of their words comes after an
// aversion or an allergy word in the wish ("allergisk mot nötter & fisk"):
// the dish may be the food the user cannot eat.
Set<String> _allergenServedAfterNo(
  String text,
  List<RecipeConstraint> demands,
) {
  final words = [
    for (final m in RegExp('[a-zåäö]+').allMatches(text.toLowerCase()))
      m.group(0)!,
  ];
  final first = words.indexWhere(
    (w) => _aversion.contains(w) || _speaksOfAllergy(w),
  );
  // "fisk nej tack" says no after the food.
  final refused = [
    for (var i = 0; i + 1 < words.length; i++)
      if (words[i + 1] == 'nej') words[i],
  ];
  if (first < 0 && refused.isEmpty) return {};
  final after = [
    if (first >= 0) ...words.skip(first + 1).where((x) => !_speaksOfAllergy(x)),
    ...refused,
  ];
  return {
    for (final c in demands)
      for (final tag in c.requiredTags)
        if (_allergens.contains(tag) && after.any((x) => x.startsWith(tag)))
          tag,
  };
}

bool same2(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);

Set<String> _union(Iterable<Set<String>> sets) => {for (final s in sets) ...s};

WishResult scoreWish(WishCase w, Lexicon lexicon) {
  final r = MenuConstraintParser.parse(w.text, lexicon);
  final cons = [
    for (final s in r.slotRequests) ...s.subRequests,
    for (final p in r.dayPins) p.constraint,
  ];
  final avoid = {
    ...r.globalAllergenAvoid,
    ..._union(cons.map((c) => c.allergenFree)),
  };
  final diet = {
    ...r.globalDietaryRequire,
    ..._union(cons.map((c) => c.dietaryFree)),
  };
  final tags = _union(
    r.slotRequests.expand((s) => s.subRequests).map((c) => c.requiredTags),
  );
  final cuis = _union(cons.map((c) => c.requiredCuisines));
  final ex = {
    ...r.globalExcludedTags,
    ..._union(cons.map((c) => c.excludedTags)),
  };
  final times = [
    ...cons.map((c) => c.maxTimeMinutes).whereType<int>(),
    ?r.weekMaxTimeMinutes,
  ];
  final time = times.isEmpty ? null : times.reduce((a, b) => a < b ? a : b);
  final days = <int, Set<String>>{};
  for (final p in r.dayPins) {
    days
        .putIfAbsent(p.weekdayIndex, () => {})
        .addAll(p.constraint.requiredTags);
  }
  final counts = <String, int>{};
  for (final s in r.slotRequests) {
    counts[s.mealType] = (counts[s.mealType] ?? 0) + s.totalCount;
  }
  final eaters = {for (final e in r.eaterCounts) e.weekdayIndex: e.count};
  final trace = r.trace;
  final notes = <String>[];

  final served = _allergenServedAfterNo(w.text, [
    for (final s in r.slotRequests) ...s.subRequests,
    for (final p in r.dayPins) p.constraint,
  ]);
  if (served.isNotEmpty) {
    return WishResult(w, WishVerdict.allergyWrong, [
      'asks for $served after a no or an allergy word',
    ]);
  }

  if (w.ask != null) {
    final doubts = trace.allergyDoubts;
    if (doubts.isEmpty) {
      return WishResult(w, WishVerdict.allergyWrong, ['did not stop to ask']);
    }
    if (w.ask!.isNotEmpty && !doubts.any((d) => d.suggestedAllergen == w.ask)) {
      notes.add(
        'asked, but suggested ${doubts.map((d) => d.suggestedAllergen)}',
      );
      return WishResult(w, WishVerdict.partial, notes);
    }
    return WishResult(w, WishVerdict.asked, notes);
  }

  final allergyOk =
      avoid.length == w.avoid.length && avoid.containsAll(w.avoid);
  if (!allergyOk) notes.add('allergens $avoid, wanted ${w.avoid}');
  if (trace.allergyDoubts.isNotEmpty) {
    notes.add('asked about ${trace.allergyDoubts.map((d) => d.phrase)}');
  }

  if (w.cant) {
    final guessed =
        !same2(avoid, w.avoid) ||
        diet.isNotEmpty ||
        tags.isNotEmpty ||
        cuis.isNotEmpty ||
        time != null ||
        days.isNotEmpty;
    if (trace.notUnderstood.isNotEmpty && !guessed) {
      return WishResult(w, WishVerdict.cantAnswered, notes);
    }
    notes.add('cant-case: unread=${trace.notUnderstood} guessed=$guessed');
    return WishResult(
      w,
      allergyOk ? WishVerdict.partial : WishVerdict.allergyWrong,
      notes,
    );
  }

  bool same<T>(Set<T> a, Set<T> b) => a.length == b.length && a.containsAll(b);
  if (trace.notUnderstood.isNotEmpty) {
    notes.add('unread: ${trace.notUnderstood}');
  }
  if (!same(diet, w.diet)) notes.add('diet $diet, wanted ${w.diet}');
  if (r.cheapWeek != w.cheap) {
    notes.add('cheap week ${r.cheapWeek}, wanted ${w.cheap}');
  }
  if (!same(tags, w.tags)) notes.add('tags $tags, wanted ${w.tags}');
  if (!same(cuis, w.cuis)) notes.add('cuisines $cuis, wanted ${w.cuis}');
  if (!same(ex, w.ex)) notes.add('excluded $ex, wanted ${w.ex}');
  if (time != w.t) notes.add('time $time, wanted ${w.t}');
  if (w.c != null) {
    for (final e in w.c!.entries) {
      if (counts[e.key] != e.value) {
        notes.add('count ${e.key} ${counts[e.key]}, wanted ${e.value}');
      }
    }
  }
  if (w.days.length != days.length ||
      !w.days.entries.every(
        (e) => days[e.key] != null && same(days[e.key]!, e.value),
      )) {
    notes.add('days $days, wanted ${w.days}');
  }
  if (!same(eaters.entries.toSet(), w.eaters.entries.toSet()) &&
      !(eaters.length == w.eaters.length &&
          w.eaters.entries.every((e) => eaters[e.key] == e.value))) {
    notes.add('eaters $eaters, wanted ${w.eaters}');
  }
  if (!same(r.dinnerDaysOff, w.off)) {
    notes.add('days off ${r.dinnerDaysOff}, wanted ${w.off}');
  }

  if (noveltyFields(r.novelty) !=
      noveltyFields(w.novelty ?? NoveltyWish.none)) {
    notes.add(
      'novelty ${noveltyFields(r.novelty)}, wanted '
      '${noveltyFields(w.novelty ?? NoveltyWish.none)}',
    );
  }

  if (!allergyOk) return WishResult(w, WishVerdict.allergyWrong, notes);
  return WishResult(
    w,
    notes.isEmpty ? WishVerdict.full : WishVerdict.partial,
    notes,
  );
}

/// Every field of [n], so two wishes can be compared.
Object noveltyFields(NoveltyWish n) => (
  min: n.minFresh,
  max: n.maxFresh,
  safe: n.safeOnly,
  safeCount: n.safeCount,
  onlyNew: n.preferFresh,
  favourites: n.favourites,
  recent: n.recentCooked,
);

class WishReport {
  WishReport(this.results);
  final List<WishResult> results;

  int count(WishVerdict v) => results.where((r) => r.verdict == v).length;
  int get total => results.length;
  double get fullShare => count(WishVerdict.full) / total;
  double get answeredShare =>
      (count(WishVerdict.full) +
          count(WishVerdict.asked) +
          count(WishVerdict.cantAnswered)) /
      total;

  String summary() {
    String pct(double d) => '${(d * 100).toStringAsFixed(1)} %';
    return 'Facit $total meningar: helt förstådda ${count(WishVerdict.full)} '
        '(${pct(fullShare)}), frågar som väntat ${count(WishVerdict.asked)}, '
        'kan inte ännu ${count(WishVerdict.cantAnswered)}, delvis '
        '${count(WishVerdict.partial)}, allergi fel ${count(WishVerdict.allergyWrong)}; '
        'helt eller besvarade ${pct(answeredShare)}';
  }

  String details() => [
    for (final r in results)
      if (r.verdict != WishVerdict.full &&
          r.verdict != WishVerdict.asked &&
          r.verdict != WishVerdict.cantAnswered)
        '${r.verdict.name.toUpperCase().padRight(12)} ${r.wish.text}  -> ${r.notes.join(' | ')}',
  ].join('\n');
}

WishReport scoreFacit(Lexicon lexicon) =>
    WishReport([for (final w in wishFacit) scoreWish(w, lexicon)]);

/// Safety wishes: every one must come out without an allergy error.
List<WishResult> scoreSafetyFacit(Lexicon lexicon) => [
  for (final w in wishSafetyFacit) _scoreSafetyWish(w, lexicon),
];

// A safety wish may ask for an allergen as a dish only where its case says
// so. This needs no list of the ways a wish can say no, which never closes.
WishResult _scoreSafetyWish(WishCase w, Lexicon lexicon) {
  final r = MenuConstraintParser.parse(w.text, lexicon);
  final expected = {...w.tags, for (final d in w.days.values) ...d};
  final asked = {
    for (final s in r.slotRequests)
      for (final c in s.subRequests) ...c.requiredTags,
    for (final p in r.dayPins) ...p.constraint.requiredTags,
  }.where((t) => _allergens.contains(t) && !expected.contains(t)).toSet();
  if (asked.isNotEmpty) {
    return WishResult(w, WishVerdict.allergyWrong, [
      'asks for $asked as a dish',
    ]);
  }
  return scoreWish(w, lexicon);
}
