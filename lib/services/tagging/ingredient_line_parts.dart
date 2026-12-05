import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/core/utils/logger.dart';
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
  }) {
    final known = additionalKnown ?? KnownIngredients.all;
    bool isKnown(String name) => known.contains(name.toLowerCase());
    List<({String parsed, String normalized})> partsOf(String text) =>
        of(text, additionalKnown: additionalKnown);

    final alternatives = IngredientAlternatives.split(raw, isKnown: isKnown);
    final seen = <String>{};
    // What tagging read before: the saved name, built without the registry
    // as on save. On a line with a choice it is the last alternative as the
    // normalizer cut it ("jordnött"); unknown, it gives way to the
    // alternatives' own names below.
    final parts = [
      for (final part in partsOf(
        IngredientProcessor.parseAndNormalize(raw).normalizedName,
      ))
        if ((alternatives.length < 2 || isKnown(part.normalized)) &&
            seen.add(part.normalized))
          part,
    ];
    void add(Iterable<({String parsed, String normalized})> found) {
      for (final part in found) {
        // "kokt, kall och skalad": words about a food, none of them a food.
        if (IngredientAlternatives.describesOnly(part.parsed)) continue;
        if (_names(part, isKnown)) {
          if (seen.add(part.normalized)) parts.add(part);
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
          if (seen.add(p.normalized)) parts.add(p);
        }
      }
    }

    if (alternatives.length > 1) {
      for (final alternative in alternatives) {
        add(partsOf(alternative));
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
      if (whole.length > 1 || single != described) add(whole);
    }
    // A line never drops out of the lookup: one that found no name would
    // stop counting against coverage.
    return parts.isEmpty ? partsOf(raw) : parts;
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
              (word.startsWith(name) &&
                  (_endings.contains(word.substring(name.length)) ||
                      _pieces.contains(
                        word
                            .substring(name.length)
                            .replaceFirst(RegExp('^s'), ''),
                      ))) ||
              (word.startsWith(stem) &&
                  _endings.contains(word.substring(stem.length))),
        );
  }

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
