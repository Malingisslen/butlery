import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/correction_trust.dart';

/// Who made a correction, as the person reading should be told.
enum CorrectionSender {
  viewer,

  /// The owner of a recipe shared with the viewer.
  owner,

  /// Whoever the viewer got the recipe from. A copy does not say who.
  giver,
}

/// One manual allergen correction, as the recipe page shows it.
class AllergenCorrection {
  const AllergenCorrection({
    required this.allergenKey,
    required this.status,
    required this.foundByApp,
    required this.sender,
    this.ownerName,
    this.confirmed = false,
    this.canConfirm = false,
    this.canReset = false,
  });

  final String allergenKey;

  /// [TriState.free] or [TriState.contains].
  final TriState status;

  final bool foundByApp;
  final CorrectionSender sender;

  /// The owner's name, for [CorrectionSender.owner] when the recipe has it.
  final String? ownerName;

  /// The viewer has said yes to someone else's "free from".
  final bool confirmed;

  /// Someone else's "free from" that does not count for the viewer yet.
  final bool canConfirm;

  /// The viewer may take the correction itself off the recipe.
  final bool canReset;

  /// The corrections on [recipe] that say something the app's own answer does
  /// not, in stored order.
  static List<AllergenCorrection> of(Recipe recipe) {
    final overrides = recipe.tagOverrides?.allergenOverrides;
    if (overrides == null || overrides.isEmpty) return const [];
    final owns = CorrectionTrust.viewerOwns(recipe);
    final ownerName =
        (recipe.invitation?.ownerDisplayName ??
                recipe.socialData?.ownerDisplayName)
            ?.trim();
    return [
      for (final MapEntry(:key, value: status) in overrides.entries)
        if (_shown(recipe, key, status))
          () {
            final mine = CorrectionTrust.madeByViewer(recipe, key);
            final othersFree = !mine && status == TriState.free;
            final confirmed =
                othersFree && CorrectionTrust.confirmedByViewer(recipe, key);
            return AllergenCorrection(
              allergenKey: key,
              status: status,
              foundByApp:
                  AllergenVerdict.forAllergen(recipe, key).auto ==
                  TriState.contains,
              sender: mine
                  ? CorrectionSender.viewer
                  : owns
                  ? CorrectionSender.giver
                  : CorrectionSender.owner,
              ownerName: ownerName == null || ownerName.isEmpty
                  ? null
                  : ownerName,
              confirmed: confirmed,
              // With a part missing no "free from" can count, so there is
              // nothing to say yes to yet.
              canConfirm: othersFree && !confirmed && !recipe.hasMissingParts,
              canReset: owns && !othersFree,
            );
          }(),
    ];
  }

  static bool _shown(Recipe recipe, String key, TriState status) {
    final own = AllergenVerdict.forAllergen(recipe, key);
    return switch (status) {
      TriState.contains => own.auto != TriState.contains,
      TriState.unknown => false,
      TriState.free =>
        CorrectionTrust.madeByViewer(recipe, key)
            ? own.auto == TriState.contains
            : own.trusted != TriState.free,
    };
  }
}
