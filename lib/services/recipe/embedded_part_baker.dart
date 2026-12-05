import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/widgets/common/input/portion_scaler_logic.dart';

/// Why a recipe can or cannot be baked into the dish being edited.
enum PartEligibility {
  ok,

  /// The recipe being edited.
  self,

  /// Already baked into this dish.
  alreadyBaked,

  /// It has a part of its own that is not in the app yet. Baking it in would
  /// copy its rows without the missing ones and drop the "ej kontrollerat".
  hasMissingPart,

  /// No ingredients: a part is tied to its ingredient heading.
  empty,
}

/// The pure rules for baking one recipe into another (BUT-2518/2519 del 4):
/// which rows go in, how amounts are scaled, the original's fingerprint, and
/// the three-way update from a changed original (also used by del 6).
///
/// Amounts are always scaled through the TEXT of a line, never a stored
/// structured amount, so the same line scales the same way at bake-in, at a
/// change of amount and when an update compares the dish with the original.
class EmbeddedPartBaker {
  EmbeddedPartBaker._();

  /// The amounts offered: ½ sats, 1 sats, 2 satser.
  static const List<double> scales = [0.5, 1, 2];

  static PartEligibility eligibility(
    Recipe candidate, {
    String? editingRecipeId,
    Set<String> bakedSourceIds = const {},
  }) {
    if (editingRecipeId != null &&
        editingRecipeId.isNotEmpty &&
        candidate.id == editingRecipeId) {
      return PartEligibility.self;
    }
    if (bakedSourceIds.contains(candidate.id)) {
      return PartEligibility.alreadyBaked;
    }
    if (candidate.core.hasMissingParts) return PartEligibility.hasMissingPart;
    if (_nonEmpty(candidate.ingredients).isEmpty) {
      return PartEligibility.empty;
    }
    return PartEligibility.ok;
  }

  /// The original's ingredient lines, blanks dropped. Its own headings are not
  /// part of a line, so a part is always one level under the dish's heading.
  static List<String> sourceIngredients(Recipe original) =>
      _nonEmpty(original.ingredients);

  static List<String> sourceSteps(Recipe original) =>
      _nonEmpty(original.instructions);

  /// The lines that go into the dish: [sourceIngredients] without the
  /// [excluded] indexes, scaled from 1 batch to [scale].
  static List<String> ingredientLines(
    Recipe original, {
    required double scale,
    Set<int> excluded = const {},
  }) {
    final lines = sourceIngredients(original);
    return scaleLines(
      [
        for (var i = 0; i < lines.length; i++)
          if (!excluded.contains(i)) lines[i],
      ],
      from: 1,
      to: scale,
    );
  }

  /// Scales each line from [from] to [to] batches.
  static List<String> scaleLines(
    List<String> lines, {
    required double from,
    required double to,
  }) {
    if (from == to) return List.of(lines);
    return PortionScalerLogic.scaleEntries(
      [for (final l in lines) RecipeIngredient.rawOnly(l)],
      _halves(from),
      _halves(to),
      false,
    );
  }

  /// A short content fingerprint over what a part copies: ingredients, steps
  /// and portions. Rating, favourite and cooking history do not change it.
  static String fingerprint({
    required List<String> ingredients,
    required List<String> instructions,
    int? portions,
  }) {
    final payload = jsonEncode([ingredients, instructions, portions]);
    return sha256.convert(utf8.encode(payload)).toString().substring(0, 16);
  }

  static String fingerprintOf(Recipe recipe) => fingerprint(
    ingredients: sourceIngredients(recipe),
    instructions: sourceSteps(recipe),
    portions: recipe.portions,
  );

  /// The record for a part baked in from [original] under [heading].
  static EmbeddedPart partFor(
    Recipe original, {
    required String heading,
    required double scale,
  }) => EmbeddedPart(
    heading: heading,
    sourceRecipeId: original.id.isEmpty ? null : original.id,
    sourceTitle: original.title.trim(),
    status: EmbeddedPartStatus.ready,
    scale: snap(scale),
    sourceIngredients: sourceIngredients(original),
    sourceInstructions: sourceSteps(original),
    sourceFingerprint: fingerprintOf(original),
  );

  /// Rescales a part's current [lines] from [from] to [to] batches. A line
  /// still equal to an original row at [from] is rebuilt from that row, so
  /// going ½ → 2 → 1 does not drift; an edited line is scaled as written.
  static List<String> rescale(
    List<String> lines, {
    required List<String> source,
    required double from,
    required double to,
  }) {
    final atFrom = scaleLines(source, from: 1, to: from);
    final atTo = scaleLines(source, from: 1, to: to);
    final used = List<bool>.filled(source.length, false);
    return [
      for (final line in lines) _rescaleOne(line, atFrom, atTo, used, from, to),
    ];
  }

  static String _rescaleOne(
    String line,
    List<String> atFrom,
    List<String> atTo,
    List<bool> used,
    double from,
    double to,
  ) {
    for (var i = 0; i < atFrom.length; i++) {
      if (!used[i] && atFrom[i] == line) {
        used[i] = true;
        return atTo[i];
      }
    }
    return scaleLines([line], from: from, to: to).single;
  }

  /// The three-way update of a part's [mine] lines when the original went
  /// from [base] (as baked in) to [theirs] (now). [toMine] turns an original
  /// row into the form the dish holds it in (scaled for ingredients).
  ///
  /// - A row the original changed or added comes in.
  /// - A row the original removed goes, also from the dish.
  /// - A row the user removed from the dish stays removed.
  /// - A row the user added or edited stays.
  ///
  /// A new row lands after the nearest row before it in the original that the
  /// dish still holds.
  static List<String> merge({
    required List<String> base,
    required List<String> theirs,
    required List<String> mine,
    String Function(String line)? toMine,
  }) {
    final convert = toMine ?? (String s) => s;
    final baseInMine = [for (final b in base) convert(b)];

    // Pair each base row with an equal row in the dish (first free match).
    final mineToBase = List<int?>.filled(mine.length, null);
    final baseKeptByUser = List<bool>.filled(base.length, false);
    for (var k = 0; k < base.length; k++) {
      for (var j = 0; j < mine.length; j++) {
        if (mineToBase[j] == null && mine[j] == baseInMine[k]) {
          mineToBase[j] = k;
          baseKeptByUser[k] = true;
          break;
        }
      }
    }

    // Pair each current original row with an equal base row.
    final baseInTheirs = List<bool>.filled(base.length, false);
    final newAfter = <int?, List<String>>{};
    int? anchor;
    for (final t in theirs) {
      var k = -1;
      for (var i = 0; i < base.length; i++) {
        if (!baseInTheirs[i] && base[i] == t) {
          k = i;
          break;
        }
      }
      if (k >= 0) {
        baseInTheirs[k] = true;
        if (baseKeptByUser[k]) anchor = k;
      } else {
        (newAfter[anchor] ??= []).add(convert(t));
      }
    }

    final result = <String>[...?newAfter[null]];
    for (var j = 0; j < mine.length; j++) {
      final k = mineToBase[j];
      if (k == null) {
        result.add(mine[j]);
      } else if (baseInTheirs[k]) {
        result.add(mine[j]);
        result.addAll(newAfter[k] ?? const []);
      }
    }
    return result;
  }

  /// The nearest offered amount. A stored scale is any positive number, and
  /// the scaler counts in half batches, so 0.2 would scale to nothing.
  static double snap(double batches) => scales.reduce(
    (a, b) => (batches - b).abs() < (batches - a).abs() ? b : a,
  );

  static int _halves(double batches) => (snap(batches) * 2).round();

  static List<String> _nonEmpty(List<String> lines) => [
    for (final l in lines)
      if (l.trim().isNotEmpty) l,
  ];
}
