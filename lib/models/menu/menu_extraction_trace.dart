part of 'parsed_menu_request.dart';

/// What the parser understood and didn't. Drives the chip strip UI.
class ExtractionTrace {
  final List<TraceEntry> understood;
  final List<String> notUnderstood;
  final List<String> warnings;

  /// Words the parser could not read next to "utan", "inte", "-fri" or
  /// "allergi". No menu is made from the wish until the user has answered
  /// for them (Malin 2026-12-04: stanna och fråga).
  final List<AllergyDoubt> allergyDoubts;

  /// Misspelled words the wish was read with put right, in the order they
  /// stand. Always shown to the user (Malin 2026-12-24).
  final List<WishSlip> slips;

  const ExtractionTrace({
    this.understood = const [],
    this.notUnderstood = const [],
    this.warnings = const [],
    this.allergyDoubts = const [],
    this.slips = const [],
  });

  bool get hasGaps => notUnderstood.isNotEmpty || warnings.isNotEmpty;
}

/// A word as it was [typed] and as it was [read]: "snabt", "snabbt".
class WishSlip {
  const WishSlip({required this.typed, required this.read});

  /// Lower-cased, as [read].
  final String typed;
  final String read;
}

/// A phrase in the wish that may name an allergy or a diet the parser did not
/// read.
class AllergyDoubt {
  /// The words as the user wrote them, lower-cased.
  final String phrase;

  /// The allergen it most likely means ("nötter"), when only one fits.
  final String? suggestedAllergen;

  /// The diet word it most likely is ("veganskt"), never with an allergen.
  final String? suggestedDiet;

  const AllergyDoubt({
    required this.phrase,
    this.suggestedAllergen,
    this.suggestedDiet,
  });
}

/// One understood fragment, ready to render as a chip.
class TraceEntry {
  final String label;
  final TraceCategory category;

  const TraceEntry({required this.label, required this.category});
}

/// Category drives the chip icon in the UI.
enum TraceCategory {
  count,
  mealType,
  dietary,
  allergen,
  cuisine,
  format,
  theme,
  time,
  day,
  novelty,
}
