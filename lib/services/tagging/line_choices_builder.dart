import 'package:butlery/models/tagging/firebase_tag_config.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/ingredient_line.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/utils/text/ingredient_alternatives.dart';
import 'package:butlery/services/tagging/config/package_check_ingredients.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_allergen.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_dietary.dart';
import 'package:butlery/services/tagging/usual_make.dart';

/// Builds a recipe's [LineChoices] from the same lookup and the same Phase 1
/// calculators that give the recipe its own status, so an alternative is
/// judged by exactly the rules the whole recipe is (BUT-2483).
abstract final class LineChoicesBuilder {
  /// Null when the recipe has no choice line it can keep, or when [lookup]
  /// does not carry one line per entry of [rawLines] (then no line can be
  /// tied to its place in the recipe).
  static LineChoices? build({
    required IngredientLookupResult lookup,
    required List<String> rawLines,
    required FirebaseTagConfig? config,
    PackageCheckPolicy policy = kPackageCheckPolicy,
  }) {
    if (!lookup.hasRecipeLines) return null;
    final lines = lookup.lines;
    if (lines.length != rawLines.length) return null;

    final chosen = <ChoosableLine>[];
    final rest = <IngredientLine>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final choice = line.choice;
      final byName = {for (final p in line.parts) p.names.single: p};
      final complete = line.names.every(byName.containsKey);
      if (choice == null ||
          !complete ||
          choice.length > kMaxLineAlternatives ||
          chosen.length >= kMaxChoosableLines) {
        rest.addAll(complete && line.parts.isNotEmpty ? line.parts : [line]);
        continue;
      }
      chosen.add(
        ChoosableLine(
          index: i,
          hash: LineChoices.hashOf(rawLines[i]),
          alternatives: [
            for (final alternative in choice)
              _judge(alternative, byName, config, policy),
          ],
        ),
      );
    }
    if (chosen.isEmpty) return null;

    final restLookup = _lookupOf(rest, policy);
    final status = _statuses(restLookup, config);
    // A diet that keeps FREE below full coverage still needs every other line
    // known before a choice may lean on it.
    final restKnown = restLookup.unmatched.isEmpty;
    return LineChoices(
      lines: chosen,
      freeAllergens: restKnown ? status.free.allergens : const {},
      freeDiets: restKnown ? status.free.diets : const {},
    );
  }

  static LineAlternative _judge(
    ChoiceNames alternative,
    Map<String, IngredientLine> byName,
    FirebaseTagConfig? config,
    PackageCheckPolicy policy,
  ) {
    final parts = [
      for (final name in alternative.names)
        byName[name] ??
            IngredientLine(names: [name], ingredients: const [], known: false),
    ];
    final lookup = _lookupOf(parts, policy, isAlternative: true);
    final status = _statuses(lookup, config);
    return LineAlternative(
      name: alternative.label,
      allergens: status.notFree.allergens,
      diets: status.notFree.diets,
      known:
          lookup.unmatched.isEmpty &&
          lookup.matched.isNotEmpty &&
          _namedAsWritten(alternative, byName),
      checkPackage:
          policy == PackageCheckPolicy.freeCheckPackage &&
          lookup.matched.any(
            (i) =>
                kPackageCheckIngredients.containsKey(i.id) ||
                UsualMake.freeOf(i).isNotEmpty,
          ),
    );
  }

  /// Every name of [alternative] is, as written, the name or an alias of the
  /// row it matched, give or take a plural or definite ending. Not a partial
  /// match ("korv" found "korvbröd"), a compound cut to its first part, or a
  /// name the normalizer cut short ("vatten, mjölk" read as "vatten"): an
  /// alternative is picked BECAUSE it reads free, so a wrong row would be
  /// picked for that reason.
  static bool _namedAsWritten(
    ChoiceNames alternative,
    Map<String, IngredientLine> byName,
  ) {
    for (var i = 0; i < alternative.names.length; i++) {
      final cleaned = IngredientAlternatives.withoutDescription(
        alternative.written[i],
      );
      final name = _stem(cleaned);
      final nameEn = _stemEn(cleaned);
      final rows = byName[alternative.names[i]]?.ingredients ?? const [];
      final named = rows.any((row) {
        final candidates = [
          row.swedish,
          // Some registry aliases are several joined by commas.
          for (final alias in row.aliasesSv) ...alias.split(','),
          if (row.english.isNotEmpty) row.english,
          for (final alias in row.aliasesEn) ...alias.split(','),
        ];
        // A redundant "gluten-free" on an inherently gluten-free food (e.g.
        // "gluten-free tamari") still names that food; never strip it on a
        // food whose registry entry carries gluten.
        final withoutRedundantFree = !row.properties.contains('contains-gluten')
            ? cleaned.replaceFirst(_glutenFreeLead, '').trim()
            : cleaned;
        final freeName = _stem(withoutRedundantFree);
        final freeNameEn = _stemEn(withoutRedundantFree);
        return candidates.any((k) {
          final sk = _stem(k);
          final skEn = _stemEn(k);
          return sk == name ||
              skEn == nameEn ||
              (withoutRedundantFree != cleaned &&
                  (sk == freeName || skEn == freeNameEn));
        });
      });
      if (!named) return false;
    }
    return true;
  }

  static final _glutenFreeLead = RegExp(
    r'^(?:gluten[- ]?free|glutenfri(?:tt|a)?)\s+',
    caseSensitive: false,
  );

  static const _endings = [
    'orna',
    'erna',
    'arna',
    'or',
    'ar',
    'er',
    'na',
    'en',
    'et',
    'n',
    'a',
    'e',
  ];

  /// [text] as the lookup compares it, without its plural or definite
  /// endings ("räkorna" and "räka" both give "rak").
  static String _stem(String text) {
    var stem = IngredientLookupService.cleanForLookup(text);
    for (var cut = true; cut;) {
      cut = false;
      for (final ending in _endings) {
        if (stem.endsWith(ending) && stem.length - ending.length >= 3) {
          stem = stem.substring(0, stem.length - ending.length);
          cut = true;
          break;
        }
      }
    }
    return stem;
  }

  /// English-friendly stem for comparing English names and aliases
  /// ("eggs" → "egg", "tomatoes" → "tomato", "almonds" → "almond").
  static String _stemEn(String text) {
    var stem = IngredientLookupService.cleanForLookup(text);
    if (stem.endsWith('ies') && stem.length > 4) {
      stem = '${stem.substring(0, stem.length - 3)}y';
    } else if (stem.endsWith('oes') && stem.length > 4) {
      stem = stem.substring(0, stem.length - 2);
    } else if (stem.endsWith('s') && !stem.endsWith('ss') && stem.length > 3) {
      stem = stem.substring(0, stem.length - 1);
    }
    return stem;
  }

  /// One lookup over [lines] as if they were a whole recipe: every row they
  /// matched, every name they did not, and full coverage only when nothing
  /// is unmatched. An empty set of lines is fully known and free of all.
  static IngredientLookupResult _lookupOf(
    List<IngredientLine> lines,
    PackageCheckPolicy policy, {
    bool isAlternative = false,
  }) {
    final matched = <IngredientData>[];
    final unmatched = <String>[];
    var names = 0;
    var knownNames = 0;
    for (final line in lines) {
      names += line.names.length;
      matched.addAll(
        line.ingredients.map((i) => _asPolicy(i, policy, isAlternative)),
      );
      if (line.known) {
        knownNames += line.names.length;
      } else {
        unmatched.addAll(line.names);
      }
    }
    return IngredientLookupResult(
      matched: matched,
      unmatched: unmatched,
      coverage: names == 0 ? 1.0 : knownNames / names,
    );
  }

  static IngredientData _asPolicy(
    IngredientData row,
    PackageCheckPolicy policy,
    bool isAlternative,
  ) {
    final mayCarry = kPackageCheckIngredients[row.id];
    if (mayCarry == null) return row;
    if (policy != PackageCheckPolicy.unknown) {
      return isAlternative
          ? row.copyWith(
              properties: {...row.properties, kPackageCheckedProperty},
            )
          : row;
    }
    return row.copyWith(properties: {...row.properties, ...mayCarry});
  }

  static ({
    ({Set<String> allergens, Set<String> diets}) free,
    ({Set<String> allergens, Set<String> diets}) notFree,
  })
  _statuses(IngredientLookupResult lookup, FirebaseTagConfig? config) {
    final allergens = Phase1AllergenCalculator.calculate(lookup, config).status;
    final diets = Phase1DietaryCalculator.calculate(lookup, config).status;
    Set<String> where(Map<String, TriState> m, bool free) => {
      for (final e in m.entries)
        if ((e.value == TriState.free) == free) e.key,
    };
    return (
      free: (allergens: where(allergens, true), diets: where(diets, true)),
      notFree: (allergens: where(allergens, false), diets: where(diets, false)),
    );
  }
}
