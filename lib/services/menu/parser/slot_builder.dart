/// Turns what a clause says about its dishes into one constraint per kind of
/// dish: which part is a demand, which is only a wish ("gärna", "helst"), and
/// how "varav" divides them. Pure: no I/O.
library;

import 'dart:math' as math;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/count_reader.dart';
import 'package:butlery/services/menu/parser/food_search_terms.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/parser_utils.dart';
import 'package:butlery/services/menu/parser/week_wide.dart';

final _timeRe = RegExp(
  r'(?:max|under|tar|på)?\s*(\d+)\s*(?:minuter|minut|min)(?![a-zåäö])',
);
final _tokenSplitRe = RegExp(r'[\s\-_]+');
final _itemSplitRe = RegExp(r' och | eller |,');
final _markerRe = RegExp(
  '(?<![a-zåäö])(?:${[...preferenceWords, ...floorWords].join('|')})'
  '(?![a-zåäö])',
);

/// The dishes of one clause: [count] of them, described by [text]. [soft] when
/// "gärna" stood before the count, so all of [text] is a wish. [grows] when the
/// clause gave no number, so "gärna kyckling och pasta" may be two dishes.
SlotRequest buildSlot(
  String mealType,
  int count,
  String text,
  Lexicon lexicon,
  List<TraceEntry> understood,
  List<String> notUnderstood,
  List<String> warnings, {
  bool soft = false,
  bool grows = false,
}) {
  final reader = _DishReader(lexicon, understood, notUnderstood, warnings);
  return SlotRequest(
    mealType: mealType,
    subRequests: switch (reader.divide(text)) {
      null => reader.undivided(text, count, soft: soft, grows: grows),
      (final head, final tail) => reader.divided(
        reader.read(head, count, soft: soft),
        tail,
        soft: soft,
      ),
    },
  );
}

class _DishReader {
  _DishReader(
    this._lexicon,
    this._understood,
    this._notUnderstood,
    this._warnings,
  );

  final Lexicon _lexicon;
  final List<TraceEntry> _understood;
  final List<String> _notUnderstood;
  final List<String> _warnings;

  RecipeConstraint _extract(String text, int count) => extractModifierSet(
    text,
    _lexicon,
    _understood,
    _notUnderstood,
    _warnings,
    countOverride: count,
  );

  /// [text] split where some of the dishes are singled out: at "varav" and its
  /// like, or at "gärna"/"minst" with a number after it. Null when it says one
  /// thing about all the dishes.
  (String head, String tail)? divide(String text) {
    final words = [
      for (final e in _lexicon.of(LexiconCategory.subdivisionWords).entries)
        if (!preferenceWords.contains(e.key) && !floorWords.contains(e.key))
          RegExp.escape(e.key),
    ]..sort((a, b) => b.length.compareTo(a.length));
    final word = words.isEmpty
        ? null
        : RegExp(
            '(?<![a-zåäö])(?:${words.join('|')})(?![a-zåäö])',
          ).firstMatch(text);
    final counted = _markerRe
        .allMatches(text)
        .where((m) => _startsWithCount(text.substring(m.end)))
        .firstOrNull;
    if (counted != null && (word == null || counted.start < word.start)) {
      return (
        text.substring(0, counted.start).trim(),
        text.substring(counted.start).trim(),
      );
    }
    if (word == null) return null;
    return (
      text.substring(0, word.start).trim(),
      text.substring(word.end).trim(),
    );
  }

  bool _startsWithCount(String text) {
    final count = detectCount(text, _lexicon);
    if (count.isUnreadable) return true;
    final label = count.label;
    // "gärna pasta varje dag" counts the days, not some of the dishes.
    return label != null &&
        !_lexicon.of(LexiconCategory.everydayPhrases).containsKey(label);
  }

  /// [text] as one constraint: what stands after "gärna" or "helst" is a wish
  /// and what stands before is a demand. With nothing after the word, as in
  /// "kyckling gärna", the wish is what stands before it.
  RecipeConstraint read(String text, int count, {required bool soft}) {
    final (demand, wish) = _demandAndWish(text, soft: soft);
    final firm = _extract(demand, count);
    return wish.isEmpty ? firm : _preferring(firm, _extract(wish, count));
  }

  (String demand, String wish) _demandAndWish(
    String text, {
    required bool soft,
  }) {
    if (soft) return ('', text);
    final marker = preferenceRe.firstMatch(text);
    if (marker == null) return (text, '');
    final before = text.substring(0, marker.start).trim();
    final after = text.substring(marker.end).trim();
    final saysSomething = after
        .split(_tokenSplitRe)
        .any((t) => t.isNotEmpty && !wishStopWords.contains(t));
    return saysSomething ? (before, after) : ('', '$before $after'.trim());
  }

  List<RecipeConstraint> undivided(
    String text,
    int count, {
    required bool soft,
    required bool grows,
  }) {
    final (demand, wish) = _demandAndWish(text, soft: soft);
    final items = [
      for (final item in wish.split(_itemSplitRe))
        if (item.trim().isNotEmpty) item.trim(),
    ];
    if (items.length < 2) return [read(text, count, soft: soft)];

    // "gärna pasta och soppa" wishes for two dishes; a diet, a time or an
    // allergy in the list is about them all.
    final firm = _extract(demand, count);
    var shared = RecipeConstraint(count: count);
    final dishes = <RecipeConstraint>[];
    for (final item in items) {
      final before = _understood.length;
      final read = _extract(item, 1);
      if (read.requiredTags.isEmpty &&
          read.requiredCuisines.isEmpty &&
          read.searchTerms.isEmpty) {
        shared = _both(shared, read);
      } else if (!grows && dishes.length >= count) {
        _understood.length = before;
        _notUnderstood.add(item);
      } else {
        dishes.add(read);
        shared = _demandingFree(shared, read.allergenFree);
      }
    }
    if (dishes.isEmpty) return [_preferring(firm, shared)];
    final total = math.max(count, dishes.length);
    return [
      for (final (i, dish) in dishes.indexed)
        _preferring(
          firm,
          _both(dish, shared),
        ).withCount(
          total ~/ dishes.length + (i < total % dishes.length ? 1 : 0),
        ),
    ];
  }

  /// The dishes [tail] singles out, and [outer] for those left. Every dish
  /// keeps what [outer] says: "5 nötfria middagar varav 2 vegetariska" is five
  /// nut-free dishes.
  List<RecipeConstraint> divided(
    RecipeConstraint outer,
    String tail, {
    required bool soft,
  }) {
    final dishes = <RecipeConstraint>[];
    var wished = soft;
    var left = outer.count;
    // "minst 2 nötfria" and "gärna 2 nötfria" set no upper bound, and in
    // "2 vegetariska och nötfria" the allergy has no count of its own. Such an
    // allergy keeps to the strict side and covers every dish.
    var open = false;
    final onAll = <String>{};
    for (final part in tail.split(_itemSplitRe)) {
      final lead = takeLeadingPreference(part);
      wished = wished || lead.soft;
      open = open || lead.any;
      if (lead.rest.isEmpty) continue;
      final counted = detectCount(lead.rest, _lexicon);
      if (counted.isUnreadable) {
        _notUnderstood.add(lead.rest);
        continue;
      }
      var dish = read(counted.remaining.trim(), counted.count, soft: wished);
      // "3 middagar varav helst nötfria": an allergy with no count of its own
      // is about every dish still left, not one of them.
      if (counted.label == null &&
          dish.allergenFree.isNotEmpty &&
          left > dish.count) {
        dish = dish.withCount(left);
      }
      if (dish.isUnconstrained && counted.label == null) continue;
      dishes.add(_within(outer, dish));
      left -= dish.count;
      if (open || counted.label == null) onAll.addAll(dish.allergenFree);
    }
    if (dishes.isEmpty) return [outer];
    return [
      for (final dish in [...dishes, if (left > 0) outer.withCount(left)])
        onAll.isEmpty ? dish : _demandingFree(dish, onAll),
    ];
  }

  // [wish] on top of [firm]. An allergen in the wish is a demand all the same:
  // "gärna nötfritt" never lets nuts in.
  static RecipeConstraint _preferring(
    RecipeConstraint firm,
    RecipeConstraint wish,
  ) {
    if (wish.isUnconstrained) return firm;
    return _both(
      firm,
      wish,
      firm: _demandingFree(firm, wish.allergenFree),
    );
  }

  static RecipeConstraint _demandingFree(
    RecipeConstraint c,
    Set<String> allergens,
  ) => _both(
    c,
    RecipeConstraint(count: c.count, allergenFree: allergens),
    firm: c.isSoft
        ? _both(
            c.demanded,
            RecipeConstraint(count: c.count, allergenFree: allergens),
          )
        : null,
  );

  static RecipeConstraint _within(RecipeConstraint outer, RecipeConstraint c) {
    if (outer.isUnconstrained) return c;
    // "5 vegetariska middagar varav en med kyckling": the one is not
    // vegetarian. Only a diet gives way like this, never an allergen.
    RecipeConstraint fitted(RecipeConstraint o) => RecipeConstraint(
      count: o.count,
      dietaryFree: {
        for (final diet in o.dietaryFree)
          if (!ruledOutBy(diet, c.requiredTags) &&
              !ruledOutBy(diet, c.searchTerms))
            diet,
      },
      allergenFree: o.allergenFree,
      requiredTags: o.requiredTags,
      requiredCuisines: o.requiredCuisines,
      maxTimeMinutes: o.maxTimeMinutes,
      searchTerms: o.searchTerms,
    );
    return _both(
      c,
      fitted(outer),
      firm: outer.isSoft || c.isSoft
          ? _both(c.demanded, fitted(outer.demanded))
          : null,
    );
  }

  // Everything [a] and [b] say, for [a]'s count of dishes; a wish when [firm]
  // says what is left to demand.
  static RecipeConstraint _both(
    RecipeConstraint a,
    RecipeConstraint b, {
    RecipeConstraint? firm,
  }) {
    final times = [?a.maxTimeMinutes, ?b.maxTimeMinutes];
    return RecipeConstraint(
      count: a.count,
      dietaryFree: {...a.dietaryFree, ...b.dietaryFree},
      allergenFree: {...a.allergenFree, ...b.allergenFree},
      requiredTags: {...a.requiredTags, ...b.requiredTags},
      requiredCuisines: {...a.requiredCuisines, ...b.requiredCuisines},
      maxTimeMinutes: times.isEmpty ? null : times.reduce(math.min),
      isSoft: firm != null,
      firm: firm,
      searchTerms: {...a.searchTerms, ...b.searchTerms},
    );
  }
}

RecipeConstraint extractModifierSet(
  String fragment,
  Lexicon lexicon,
  List<TraceEntry> understood,
  List<String> notUnderstood,
  List<String> warnings, {
  required int countOverride,
}) {
  if (fragment.trim().isEmpty) {
    return RecipeConstraint(count: countOverride);
  }

  final dietaryFree = <String>{};
  final allergenFree = <String>{};
  final requiredTags = <String>{};
  final requiredCuisines = <String>{};
  final searchTerms = <String>{};
  int? maxTimeMinutes;

  final cuisines = lexicon.of(LexiconCategory.cuisineStems);
  final formats = lexicon.of(LexiconCategory.formatStems);
  final themes = lexicon.of(LexiconCategory.themeStems);

  final timeMatch = _timeRe.firstMatch(fragment);
  if (timeMatch != null) {
    maxTimeMinutes = readWishNumber(timeMatch.group(1)!);
    if (maxTimeMinutes != null) {
      understood.add(
        TraceEntry(
          label: 'max $maxTimeMinutes min',
          category: TraceCategory.time,
        ),
      );
      fragment = fragment.replaceFirst(timeMatch.group(0)!, ' ');
    }
  }

  final tokens = fragment
      .split(_tokenSplitRe)
      .where((t) => t.isNotEmpty)
      .toList();
  final consumed = <int>{};

  for (int i = 0; i < tokens.length; i++) {
    if (consumed.contains(i)) continue;
    final tok = tokens[i];

    // BUT-2794: When an explicit time limit ("under 45 min", "max 30 min") is
    // already present in the same clause, let it govern instead of falling
    // through to the 'snabblagat' theme tag (which requires <= 15 min and
    // <= 6 ingredients). Standalone "snabba middagar" keeps max 30 min.
    if (tok.startsWith('snabb')) {
      if (maxTimeMinutes == null) {
        maxTimeMinutes = 30;
        understood.add(
          const TraceEntry(
            label: 'snabba (max 30 min)',
            category: TraceCategory.time,
          ),
        );
      }
      consumed.add(i);
      continue;
    }

    var key = dietLookup(tok, lexicon);
    if (key != null) {
      dietaryFree.add(key);
      understood.add(TraceEntry(label: tok, category: TraceCategory.dietary));
      consumed.add(i);
      continue;
    }
    key = allergenFreeKey(tok, lexicon);
    if (key != null) {
      allergenFree.add(key);
      understood.add(TraceEntry(label: tok, category: TraceCategory.allergen));
      consumed.add(i);
      continue;
    }
    key = lexiconLookup(tok, cuisines);
    if (key != null) {
      requiredCuisines.add(key);
      understood.add(TraceEntry(label: tok, category: TraceCategory.cuisine));
      consumed.add(i);
      continue;
    }
    key = lexiconLookup(tok, formats);
    if (key != null) {
      requiredTags.add(key);
      understood.add(TraceEntry(label: tok, category: TraceCategory.format));
      consumed.add(i);
      continue;
    }
    key = lexiconLookup(tok, themes);
    if (key != null) {
      requiredTags.add(key);
      understood.add(TraceEntry(label: tok, category: TraceCategory.theme));
      consumed.add(i);
      continue;
    }
    key = lookupFoodSearchTerm(tok);
    if (key != null) {
      searchTerms.add(key);
      understood.add(TraceEntry(label: tok, category: TraceCategory.format));
      consumed.add(i);
      continue;
    }
  }

  for (int i = 0; i < tokens.length; i++) {
    if (consumed.contains(i)) continue;
    final tok = tokens[i];
    if (tok.length < 3) continue;
    if (wishStopWords.contains(tok)) continue;
    if (isReadableNumber(tok)) continue;
    notUnderstood.add(tok);
  }

  return RecipeConstraint(
    count: countOverride,
    dietaryFree: dietaryFree,
    allergenFree: allergenFree,
    requiredTags: requiredTags,
    requiredCuisines: requiredCuisines,
    maxTimeMinutes: maxTimeMinutes,
    searchTerms: searchTerms,
  );
}
