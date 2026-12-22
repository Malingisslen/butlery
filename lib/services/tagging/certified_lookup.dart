import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/models/tagging/ingredient_line.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/services/tagging/ingredient_line_parts.dart';
import 'package:butlery/services/tagging/match_certainty.dart';

/// A recipe line as read: its text, the names in it and the choice it offers.
typedef IngredientLineRead = ({
  String raw,
  List<({String parsed, String normalized})> names,
  List<ChoiceNames>? choice,
});

IngredientLineRead readIngredientLine(
  String raw, {
  Set<String>? additionalKnown,
}) {
  final read = IngredientLineParts.read(raw, additionalKnown: additionalKnown);
  return (raw: raw, names: read.names, choice: read.choice);
}

/// [found], looked up by name, laid back on the lines the names came from.
/// A row that does not account for what its line names ([MatchCertainty])
/// keeps adding what it CONTAINS, but its name counts as unmatched. Judged
/// per line, because "kex" and "kexchoklad" are looked up under one name.
IngredientLookupResult certifiedLookup(
  IngredientLookupResult found,
  List<IngredientLineRead> reads,
  Set<String>? registryNames,
) {
  if (reads.isEmpty) return found;
  final foods = registryNames ?? KnownIngredients.all;
  final byName = {for (final line in found.lines) line.names.single: line};
  final certain = <String>{};
  final unmatched = <String>{};

  IngredientLine judged(
    String raw,
    ({String parsed, String normalized}) part,
  ) {
    final line =
        byName[part.normalized] ??
        IngredientLine(
          names: [part.normalized],
          ingredients: const [],
          known: false,
        );
    if (!line.known) {
      unmatched.add(part.normalized);
      return line;
    }
    final partialName = MatchCertainty.unexplained(
      line: raw,
      written: part.parsed,
      name: part.normalized,
      hit: line.ingredients.single,
      isFood: foods.contains,
    );
    if (partialName == null) {
      certain.add(part.normalized);
      return line;
    }
    unmatched.add(partialName);
    return IngredientLine(
      names: line.names,
      ingredients: line.ingredients,
      known: false,
      partialName: partialName,
    );
  }

  final lines = <IngredientLine>[];
  for (final read in reads) {
    final parts = [for (final part in read.names) judged(read.raw, part)];
    lines.add(
      IngredientLine(
        names: [for (final p in read.names) p.normalized],
        ingredients: [for (final p in parts) ...p.ingredients],
        known: parts.isNotEmpty && parts.every((p) => p.known),
        partialName: parts.map((p) => p.partialName).nonNulls.firstOrNull,
        parts: parts,
        choice: read.choice,
      ),
    );
  }
  final total = certain.length + unmatched.length;
  return IngredientLookupResult(
    matched: found.matched,
    unmatched: unmatched.toList(),
    coverage: total == 0 ? 0.0 : certain.length / total,
    lines: lines,
  );
}
