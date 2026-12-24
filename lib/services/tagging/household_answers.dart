import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/household_tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/correction_trust.dart';

/// What the household of the person reading says its unknown ingredients are,
/// as it stands now.
abstract interface class HouseholdAnswerReader {
  /// `HouseholdMeaningKey.stamp` of the ingredient the reader's household gives
  /// for [key], or null: no answer, nobody signed in, the household not read
  /// yet, or an ingredient that is gone from the registry.
  String? currentStamp(String key);
}

/// Whether a recipe's household reading speaks for the person reading it
/// (BUT-2483).
///
/// Static for the reason [CorrectionTrust] is: the verdict is a pure function
/// called from places that hold only the recipe. Without a reader no
/// household reading counts. A change is announced through
/// [CorrectionTrust.changes], which every view of a verdict already follows.
abstract final class HouseholdAnswers {
  static HouseholdAnswerReader? _reader;

  // The service that sets this lives in the DI container; tests set their own.
  // ignore: use_setters_to_change_properties
  static void readAs(HouseholdAnswerReader? reader) {
    _reader = reader;
    CorrectionTrust.notifyChanged();
  }

  /// Whether every answer [reading] rests on is the reader's household's own
  /// answer today. One that differs is enough to set the whole reading aside,
  /// since its statuses were worked out from all of them together.
  static bool allCurrent(HouseholdTagResult reading) {
    final reader = _reader;
    return reader != null &&
        reading.answers.isNotEmpty &&
        reading.answers.entries.every(
          (e) => reader.currentStamp(e.key) == e.value,
        );
  }

  /// What the household reading of [recipe] says through [statusOf], or null
  /// when there is none this reader may use. A FREE needs every name known.
  static TriState? statusFor(
    Recipe recipe,
    TriState? Function(HouseholdTagResult reading) statusOf,
  ) {
    final result = recipe.tagResult;
    final reading = result?.household;
    if (result == null || reading == null || result.needsRetagging) return null;
    if (!allCurrent(reading)) return null;
    final status = statusOf(reading) ?? TriState.unknown;
    return status == TriState.free && reading.coverage < 1.0
        ? TriState.unknown
        : status;
  }
}
