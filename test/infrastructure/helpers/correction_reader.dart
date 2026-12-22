import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/tagging/correction_trust.dart';

/// Who reads the recipes in a test, and what they have confirmed.
class FakeCorrectionReader implements CorrectionReader {
  FakeCorrectionReader(this.viewerId);

  @override
  String? viewerId;

  final Map<(String, String), String> _confirmed = {};

  @override
  String? confirmedFingerprint(String recipeId, String allergenKey) =>
      _confirmed[(recipeId, allergenKey)];

  /// The viewer says yes to the correction as it stands on [recipe] now.
  void confirm(Recipe recipe, String allergenKey) {
    _confirmed[(recipe.id, allergenKey)] = CorrectionTrust.fingerprint(
      recipe,
      allergenKey,
    );
    CorrectionTrust.notifyChanged();
  }
}

/// Reads recipes as [viewerId] for the rest of the test. Call it in a test or
/// a `setUp`.
FakeCorrectionReader readRecipesAs(String? viewerId) {
  final reader = FakeCorrectionReader(viewerId);
  CorrectionTrust.readAs(reader);
  addTearDown(() => CorrectionTrust.readAs(null));
  return reader;
}

/// Who [CorrectedBy.correctedBy] stands for unless a test says otherwise.
const kViewerId = 'viewer';

extension CorrectedBy on Recipe {
  /// This recipe owned by [uid], who made every correction on it. As
  /// `readRecipesAs(kViewerId)` sees it, the corrections are the user's own.
  Recipe correctedBy([String uid = kViewerId]) => copyWith(
    createdBy: uid,
    tagOverrides: tagOverrides?.copyWith(
      allergenEditedAt: {
        for (final key in tagOverrides!.allergenOverrides.keys)
          key: DateTime.utc(2026, 12, 1),
      },
    ),
  );
}
