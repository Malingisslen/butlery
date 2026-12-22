import 'package:butlery/constants/grocery_brands.dart';
import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/tagging/ingredient_line.dart';
import 'package:butlery/services/tagging/match_certainty.dart';
import 'package:butlery/utils/text/ingredient_alternatives.dart';
import 'package:butlery/utils/text/ingredient_normalizer.dart';
import 'package:butlery/utils/text/ingredient_parser.dart';
import 'package:butlery/utils/text/ingredient_processor.dart';

abstract final class IngredientLineParts {
  /// The ingredient names in one raw line, each as parsed and as normalized:
  /// "2 dl mjölk" is "mjölk", "salt och peppar" is two names, and the parsed
  /// name keeps words the normalizer drops ("rökt lax" normalizes to "lax").
  static List<({String parsed, String normalized})> of(
    String raw, {
    Set<String>? additionalKnown,
  }) {
    // M2: Parse raw ingredient to extract name (strips quantity and unit)
    // BUT-1496: parse och-conjunctions ("salt och peppar") into separate
    // ingredients — the compound parser existed but was never used here, so
    // conjunction lines stayed one unmatchable blob.
    // LOW-2: Wrap parsing in try-catch to prevent failures from bad input
    List<String> namesToNormalize;
    try {
      final parsedParts = IngredientParser.parseCompoundIngredient(raw);
      namesToNormalize = [
        for (final parsed in parsedParts)
          if (parsed.name.isNotEmpty) parsed.name,
      ];
      if (namesToNormalize.isEmpty) namesToNormalize = [raw];
    } catch (e) {
      AppLogger.warning(
        'LOW-2: Failed to parse ingredient "$raw": $e, using raw string',
      );
      namesToNormalize = [raw];
    }
    return [
      for (final name in namesToNormalize)
        (
          parsed: name,
          normalized: IngredientNormalizer.normalize(
            name,
            additionalKnown: additionalKnown,
          ).normalized,
        ),
    ].where((part) => part.normalized.isNotEmpty).toList();
  }

  /// The names a verdict on [raw] has to see: the line's saved name
  /// ([IngredientProcessor], what tagging read before), each part of an
  /// "och" line, and every alternative the line offers, since the cook may
  /// pick any ("smör eller margarin" is "smör" and "margarin"). Every name
  /// tagging read before that the registry holds is still read, so a verdict
  /// can only gain what the rest brings (BUT-2549).
  static List<({String parsed, String normalized})> withAlternatives(
    String raw, {
    Set<String>? additionalKnown,
  }) => read(raw, additionalKnown: additionalKnown).names;

  /// [withAlternatives]' names, and for a line that offers its alternatives
  /// in place of one another ([IngredientAlternatives.choices]) each
  /// alternative's name and a label for it, in the order written. Both come out of the same
  /// reading, so a choice never names a food the line's verdict did not see.
  /// [choice] is null when the line offers no choice, when an alternative
  /// does not read as exactly one food, or when a name the verdict sees
  /// belongs to no alternative: such a line is never narrowed to one of its
  /// parts.
  static ({
    List<({String parsed, String normalized})> names,
    List<ChoiceNames>? choice,
  })
  read(String raw, {Set<String>? additionalKnown}) {
    final known = additionalKnown ?? KnownIngredients.all;
    bool isKnown(String name) => known.contains(name.toLowerCase());
    List<({String parsed, String normalized})> partsOf(String text) =>
        of(text, additionalKnown: additionalKnown);

    final alternatives = IngredientAlternatives.split(raw, isKnown: isKnown);
    final seen = <String>{};
    // The saved name can be cut out of another word. Out of a describing word
    // or a brand it is no food of the line ("mal", a fish, in "mald
    // spiskummin"; "ris" in "Risenta müsli"); out of a food's name the food
    // itself is still to be read ("kex" in "kexchoklad") (BUT-2483).
    var savedNameCut = false;
    bool isOfLine(({String parsed, String normalized}) part) {
      final from = _word
          .allMatches(raw.toLowerCase())
          .map((m) => m[0]!)
          .where((w) => w.startsWith(part.normalized));
      final onlyDescribed =
          from.isNotEmpty &&
          from.every(
            (w) => MatchCertainty.describes(w) || GroceryBrands.isBrand(w),
          );
      if (!onlyDescribed &&
          (!isKnown(part.normalized) ||
              _names((parsed: raw, normalized: part.normalized), isKnown) ||
              from.any((w) => MatchCertainty.isFormOf(w, part.normalized)))) {
        return true;
      }
      savedNameCut = true;
      return !onlyDescribed;
    }

    // What tagging read before: the saved name, built without the registry
    // as on save. On a line with a choice it is the last alternative as the
    // normalizer cut it ("jordnött"); unknown, it gives way to the
    // alternatives' own names below.
    final parts = [
      for (final part in partsOf(
        IngredientProcessor.parseAndNormalize(raw).normalizedName,
      ))
        if ((alternatives.length < 2 || isKnown(part.normalized)) &&
            isOfLine(part) &&
            seen.add(part.normalized))
          part,
    ];
    List<({String parsed, String normalized})> namesIn(
      Iterable<({String parsed, String normalized})> found,
    ) {
      final names = <({String parsed, String normalized})>[];
      final own = <String>{};
      for (final part in found) {
        // "kokt, kall och skalad": words about a food, none of them a food.
        if (IngredientAlternatives.describesOnly(part.parsed)) continue;
        if (_names(part, isKnown)) {
          if (own.add(part.normalized)) names.add(part);
          // "vatten, mjölk" is two foods: the parser keeps one name and the
          // normalizer cuts it to the first, so the rest would count as free.
          for (final p in _foodsAfterComma(part.parsed, partsOf, isKnown)) {
            if (own.add(p.normalized)) names.add(p);
          }
          continue;
        }
        // "nymald svartpeppar": the food once the words describing it are
        // gone, if the app knows it; otherwise the words as written, never a
        // name the normalizer cut out of them ("kli" from "klippt dill").
        final text = IngredientAlternatives.withoutDescription(part.parsed);
        final bare = partsOf(text);
        final found = bare.isNotEmpty && bare.every((p) => _names(p, isKnown))
            ? bare
            : [(parsed: part.parsed, normalized: text)];
        for (final p in found) {
          if (own.add(p.normalized)) names.add(p);
        }
      }
      return names;
    }

    void add(Iterable<({String parsed, String normalized})> found) {
      for (final part in found) {
        if (seen.add(part.normalized)) parts.add(part);
      }
    }

    List<ChoiceNames>? choice;
    if (alternatives.length > 1) {
      // The parser drops an alternative's commas ("fänkål, lite smör"), so
      // the foods after them are read from the alternative as written.
      final each = [
        for (final a in alternatives)
          namesIn([
            ...partsOf(a),
            ..._foodsAfterComma(a, partsOf, isKnown),
          ]),
      ];
      each.forEach(add);
      final offered = IngredientAlternatives.choices(raw, isKnown: isKnown);
      final named = {
        for (final names in each) ...names.map((p) => p.normalized),
      };
      // One food per alternative: "vetemjöl eller majsmjöl och smör" and
      // "ris eller pasta, 1 dl grädde" read the last food as part of the
      // last alternative, so picking the first would drop it.
      bool oneFood(List<({String parsed, String normalized})> names) =>
          names.length == 1 && !names.single.parsed.contains(RegExp('[,;]'));
      if (offered != null &&
          !alternatives.any(_comma.hasMatch) &&
          each.every(oneFood) &&
          parts.every((p) => named.contains(p.normalized))) {
        choice = [
          for (final names in each)
            (
              label: names.single.parsed.trim(),
              names: [names.single.normalized],
              written: [names.single.parsed.trim()],
            ),
        ];
      }
    } else {
      // "salt och peppar": the saved name keeps only "salt". "ev.
      // jordnötter": the saved name keeps the "ev.".
      final line = raw.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
      final single = alternatives.isEmpty ? line : alternatives.single;
      final whole = partsOf(single);
      final described = line
          .replaceAll(RegExp(r'\s*\([^()]*\)\s*'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (savedNameCut ||
          whole.length > 1 ||
          single != described ||
          _comma.hasMatch(single)) {
        add(namesIn(whole));
      }
    }
    // A line never drops out of the lookup: one that found no name would
    // stop counting against coverage.
    return (names: parts.isEmpty ? partsOf(raw) : parts, choice: choice);
  }

  static final _word = RegExp('[a-zåäöéü]+');
  static final _comma = RegExp('[,;]');

  /// The known foods in the pieces of [parsed] after its first comma: a piece
  /// that is no known food ("hackad", "till servering") adds nothing, so a
  /// description never turns into a name, and "lite smör" is still smör.
  static List<({String parsed, String normalized})> _foodsAfterComma(
    String parsed,
    List<({String parsed, String normalized})> Function(String) partsOf,
    bool Function(String) isKnown,
  ) {
    final found = <({String parsed, String normalized})>[];
    for (final piece in parsed.split(_comma).skip(1)) {
      final whole = [
        for (final p in partsOf(piece))
          if (_names(p, isKnown)) p,
      ];
      if (whole.isNotEmpty) {
        found.addAll(whole);
        continue;
      }
      // "lite smör" reads as an amount and no food; the words one by one do.
      for (final word in piece.trim().split(RegExp(r'\s+'))) {
        for (final p in partsOf(word)) {
          if (_names(p, isKnown)) found.add(p);
        }
      }
    }
    return found;
  }

  /// A known name that is a word of the part, give or take a plural or
  /// definite ending: "smält smör" names "smör" and "tomater" names "tomat",
  /// but "mald svartpeppar" does not name "mal" (a fish), nor "klippt dill"
  /// "kli", nor "filé" "fil".
  static bool _names(
    ({String parsed, String normalized}) part,
    bool Function(String) isKnown,
  ) {
    if (!isKnown(part.normalized)) return false;
    final name = part.normalized.split(' ').last;
    final stem = RegExp(r'[ae]$').hasMatch(name)
        ? name.substring(0, name.length - 1)
        : name;
    return part.parsed
        .toLowerCase()
        .split(RegExp(r'[\s,;:()/+]+'))
        .any(
          (word) =>
              word == name ||
              // "mager" is no form of "mage".
              (!MatchCertainty.describes(word) && _isFormOf(word, name, stem)),
        );
  }

  static bool _isFormOf(String word, String name, String stem) =>
      (word.startsWith(name) &&
          (_endings.contains(word.substring(name.length)) ||
              _pieces.contains(
                word.substring(name.length).replaceFirst(RegExp('^s'), ''),
              ))) ||
      (word.startsWith(stem) && _endings.contains(word.substring(stem.length)));

  // "hasselnötskärnor" is hazelnuts, "dillkvistar" is dill.
  static const _pieces = {
    'kärnor',
    'kärna',
    'kvistar',
    'kvist',
    'huvud',
    'huvuden',
    'blad',
    'klyftor',
    'klyfta',
    'bitar',
    'skivor',
    'strimlor',
    'kuber',
    'filé',
    'filéer',
    'fileer',
    'flingor',
    'pulver',
    'frukt',
    'frukter',
  };

  static const _endings = {
    'r',
    'n',
    's',
    't',
    'a',
    'e',
    'er',
    'ar',
    'or',
    'en',
    'et',
    'na',
    'ter',
    'erna',
    'arna',
    'orna',
    'ens',
    'ets',
  };
}
