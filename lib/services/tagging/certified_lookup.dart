import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/models/tagging/ingredient_allergen_impact.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/ingredient_line.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:butlery/services/tagging/dried_fruit.dart';
import 'package:butlery/services/tagging/dried_lasagne_sheets.dart';
import 'package:butlery/services/tagging/foods_beside.dart';
import 'package:butlery/services/tagging/free_of_claim.dart';
import 'package:butlery/services/tagging/household_lookup_reader.dart';
import 'package:butlery/services/tagging/ingredient_line_parts.dart';
import 'package:butlery/services/tagging/match_certainty.dart';
import 'package:butlery/services/tagging/merged_row.dart';
import 'package:butlery/services/tagging/registry_line.dart';
import 'package:butlery/services/tagging/rival_name.dart';
import 'package:butlery/services/tagging/unsaid_animal.dart';
import 'package:butlery/services/tagging/unshown_food.dart';
import 'package:butlery/services/tagging/unsure_free_from.dart';

/// A recipe line as read: its text, the names in it and the choice it offers.
typedef IngredientLineRead = ({
  String raw,
  List<({String parsed, String normalized})> names,
  List<ChoiceNames>? choice,
});

IngredientLineRead readIngredientLine(
  String raw, {
  Set<String>? additionalKnown,
  Set<String>? joins,
}) {
  if (RegistryLine.isHeading(raw)) return (raw: raw, names: [], choice: null);
  final text = RegistryLine.forLookup(raw);
  final read = IngredientLineParts.read(
    text,
    additionalKnown: additionalKnown,
    joins: joins,
  );
  return (raw: text, names: read.names, choice: read.choice);
}

/// What a match can hold that some allergen or diet verdict reads.
final _countsAgainst = {
  ...kAllergenRelevantProperties,
  for (final diet in DietaryConfig.all) ...diet.excludedProperties,
};

/// [found], looked up by name, laid back on the lines the names came from.
/// A row that does not account for what its line names ([MatchCertainty])
/// keeps adding what it CONTAINS, but its name counts as unmatched. Judged
/// per line, because "kex" and "kexchoklad" are looked up under one name.
///
/// A row that says its food is free of what the match is made of
/// ([FreeOfClaim]) loses that, and one that names such a food at all is not
/// known. A row several ingredients ran together in ([MergedRow]) is never
/// fully known. [owners] holds the registry foods a phrase of a row is a name
/// of ([RivalName]), [unshown] what a row names that no match of it holds
/// ([UnshownFood]), which leaves every name of the row unknown. [meanings]
/// holds what the household says a line is, by the line's key
/// ([HouseholdLookupReader]).
IngredientLookupResult certifiedLookup(
  IngredientLookupResult found,
  List<IngredientLineRead> reads,
  Set<String>? registryNames, {
  Map<String, List<IngredientData>> owners = const {},
  Map<String, String> unshown = const {},
  Map<String, IngredientData> meanings = const {},
}) {
  if (reads.isEmpty) return found;
  final foods = registryNames ?? KnownIngredients.all;
  final byName = {for (final line in found.lines) line.names.single: line};
  final certain = <String>{};
  final unmatched = <String>{};

  IngredientLine judged(
    String raw,
    ({String parsed, String normalized}) part,
    Iterable<String> others, {
    Set<String> knownHere = const {},
  }) {
    final line =
        byName[part.normalized] ??
        IngredientLine(
          names: [part.normalized],
          ingredients: const [],
          known: false,
        );
    if (!line.known) {
      // Matching a pantry never asks for a "marinerad" or a "tillbehör".
      return line.ingredients.isEmpty &&
              FoodsBeside.saysNoFood(line.names.single)
          ? IngredientLine(
              names: line.names,
              ingredients: const [],
              known: false,
              partialName: line.names.single,
            )
          : line;
    }
    if (FreeOfClaim.isPlantBrandDrink(raw, line.ingredients.single)) {
      return IngredientLine(
        names: line.names,
        ingredients: const [],
        known: false,
      );
    }
    final hit = DriedFruit.mark(
      raw,
      part.normalized,
      UnsaidAnimal.mark(
        part.parsed,
        UnsureFreeFrom.mark(
          raw,
          part.parsed,
          DriedLasagneSheets.mark(raw, line.ingredients.single),
        ),
        line: raw,
      ),
      others: others,
    );
    final gone = FreeOfClaim.ruledOut(raw, part.normalized, hit);
    if (gone.isNotEmpty) {
      final left = hit.properties.difference(gone);
      final says = left.any(_countsAgainst.contains);
      return IngredientLine(
        names: line.names,
        ingredients: [if (says) hit.copyWith(properties: left)],
        known: false,
        claimed: says,
      );
    }
    if (FreeOfClaim.leavesOpen(raw, hit)) {
      return IngredientLine(
        names: line.names,
        ingredients: line.ingredients,
        known: false,
        claimed: true,
      );
    }
    final rival = RivalName.isNamed(
      line: raw,
      written: part.parsed,
      name: part.normalized,
      hit: hit,
      owners: owners,
    );
    final partialName = unshown.containsKey(raw)
        ? unshown[raw]
        : rival
        ? part.normalized
        : MatchCertainty.unexplained(
            line: raw,
            written: part.parsed,
            name: part.normalized,
            hit: hit,
            isFood: (word) => foods.contains(word) || knownHere.contains(word),
          );
    return IngredientLine(
      names: line.names,
      ingredients: [hit],
      known: partialName == null,
      partialName: partialName,
    );
  }

  final household = HouseholdLookupReader(meanings, foods);
  final lines = <IngredientLine>[];
  for (final read in reads) {
    // Keep the original line number for household choices and weights.
    if (read.names.isEmpty && RegistryLine.isHeading(read.raw)) {
      lines.add(
        household.take(
          read.raw,
          const IngredientLine(
            names: [],
            ingredients: [],
            known: true,
          ),
          merged: false,
        ),
      );
      continue;
    }
    final merged = MergedRow.isMerged(read.raw);
    if (merged) unmatched.add(read.raw.trim());
    final judgedParts = [
      for (final part in read.names)
        judged(read.raw, part, [
          for (final other in read.names)
            if (other != part) other.parsed,
        ]),
    ];
    // A compound food on the same row may already be read in full as its own
    // part ("grytkött" in "500 g grytkött i kycklingbuljong") without standing
    // verbatim in [foods]; re-judge the combined part with those exact names.
    final knownHere = {
      for (final p in judgedParts)
        if (p.known && p.names.length == 1 && !p.names.single.contains(' '))
          p.names.single,
    };
    final parts = [
      for (var i = 0; i < judgedParts.length; i++)
        if (!merged && _readInFull(judgedParts[i], read.names, judgedParts))
          IngredientLine(
            names: judgedParts[i].names,
            ingredients: judgedParts[i].ingredients,
            known: true,
          )
        else if (!merged &&
            !judgedParts[i].known &&
            judgedParts[i].ingredients.isNotEmpty &&
            knownHere.isNotEmpty &&
            read.names[i].normalized.contains(' '))
          judged(read.raw, read.names[i], [
            for (final other in read.names)
              if (other != read.names[i]) other.parsed,
          ], knownHere: knownHere)
        else
          judgedParts[i],
    ];
    for (final p in parts) {
      (p.known ? certain : unmatched).add(p.partialName ?? p.names.single);
    }
    lines.add(
      household.take(
        read.raw,
        IngredientLine(
          names: [for (final p in read.names) p.normalized],
          ingredients: [for (final p in parts) ...p.ingredients],
          known: !merged && parts.isNotEmpty && parts.every((p) => p.known),
          partialName: merged
              ? read.raw.trim()
              : parts.map((p) => p.partialName).nonNulls.firstOrNull,
          claimed: parts.any((p) => p.claimed),
          parts: parts,
          choice: read.choice,
        ),
        merged: merged,
      ),
    );
  }
  // Two rows can keep different parts of one match, and the match is equal to
  // itself by id alone.
  final kept = <String, Set<String>>{};
  for (final data in lines.expand((l) => l.ingredients)) {
    kept.putIfAbsent(data.id, () => {}).addAll(data.properties);
  }
  final total = certain.length + unmatched.length;
  final matched = [
    for (final data in household.withGiven(found.matched))
      if (kept[data.id] case final properties?)
        properties.length == data.properties.length &&
                data.properties.containsAll(properties)
            ? data
            : data.copyWith(properties: properties),
  ];
  return IngredientLookupResult(
    matched: matched,
    unmatched: unmatched.toList(),
    coverage: total == 0 ? 0.0 : certain.length / total,
    lines: lines,
    household: household.result(matched),
  );
}

/// Whether another name of the line reads all of what [part] read a piece of:
/// "curry" and "röd currypasta". What the piece contains still counts. The
/// whole name has to be the registry's own: read by its head it says too
/// little ("currysill").
bool _readInFull(
  IngredientLine part,
  List<({String parsed, String normalized})> names,
  List<IngredientLine> parts,
) {
  final partial = part.partialName;
  if (partial == null || part.ingredients.isEmpty) return false;
  final words = partial.split(' ').toSet();
  for (var i = 0; i < parts.length; i++) {
    final other = parts[i];
    if (!other.known) continue;
    final whole = {
      ...names[i].normalized.split(' '),
      ...names[i].parsed.toLowerCase().split(' '),
    };
    if (whole.containsAll(words) &&
        // "renskav, fryst" is parsed as "renskav fryst".
        [names[i].parsed, names[i].normalized].any(
          (n) => MatchCertainty.isOwnName(n, other.ingredients.single),
        )) {
      return true;
    }
  }
  return false;
}
