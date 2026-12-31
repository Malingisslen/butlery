part of 'llm_enhancement_service.dart';

// A recipe that states no servings or time is saved without them rather
// than with a guess that reads as a fact. The bounds are the ones LlmTier
// rejects an answer for.
int? _plausiblePortions(int? portions) =>
    portions != null && portions >= 1 && portions <= ParsingTier.kMaxPortions
    ? portions
    : null;

int? _plausibleMinutes(int? minutes) =>
    minutes != null && minutes >= 1 && minutes <= 2880 ? minutes : null;

/// Infer meal type from recipe tags.
String _inferMealType(List<String> tags) {
  final lowercaseTags = tags.map((t) => t.toLowerCase()).toList();

  if (lowercaseTags.any(
    (t) => t.contains('frukost') || t.contains('breakfast'),
  )) {
    return 'Frukost';
  }
  if (lowercaseTags.any((t) => t.contains('lunch'))) {
    return 'Lunch';
  }
  if (lowercaseTags.any(
    (t) => t.contains('middag') || t.contains('dinner'),
  )) {
    return 'Middag';
  }
  if (lowercaseTags.any(
    (t) => t.contains('dessert') || t.contains('efterrätt'),
  )) {
    return 'Dessert';
  }
  if (lowercaseTags.any(
    (t) => t.contains('snacks') || t.contains('mellanmål'),
  )) {
    return 'Mellanmål';
  }

  // The menu generator matches a slot's meal type exactly, in the app's
  // Swedish vocabulary, so a recipe that says nothing is a dinner.
  return 'Middag';
}
