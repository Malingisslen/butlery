import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/cooking/cooking_session.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/common/indicators/pulse_dot.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/core/utils/stored_display_name.dart';

/// Compose the primary presence line from one or more [names] cooking a
/// single [recipe].
///
/// Step suffix ("· steg N av M") is appended ONLY in the single-cook case
/// with both [currentStep] and [totalSteps] non-null. The merge case
/// ("Erik & Sara lagar X") deliberately hides the suffix — different cooks
/// are on different steps, and picking one is ambiguous.
String composeCookingLine(
  AppLocalizations l10n,
  List<String> names,
  String recipe, {
  int? currentStep,
  int? totalSteps,
}) {
  if (names.isEmpty) return '';
  if (names.length == 1) {
    final base = l10n.cookingNowSingle(names.first, recipe);
    if (currentStep != null && totalSteps != null) {
      return '$base${l10n.cookingStepSuffix(currentStep, totalSteps)}';
    }
    return base;
  }
  // Merge case: deliberately no step suffix.
  return l10n.cookingNowMerge(_joinNames(names), recipe);
}

String _joinNames(List<String> names) {
  if (names.length == 2) return '${names[0]} & ${names[1]}';
  return '${names.take(names.length - 1).join(', ')} & ${names.last}';
}

/// Live cooking presence card. Pass the latest stream value as [sessions].
///
/// Grouping rules:
/// - No sessions → renders nothing (hidden via [SizedBox.shrink]).
/// - One session → "\<name\> lagar \<recipe\>".
/// - Multiple sessions on the SAME recipe → merged ("\<a\> & \<b\> lagar \<recipe\>")
///   keyed on the first session's recipe.
/// - Multiple sessions across DIFFERENT recipes → the earliest-started
///   session wins the card, remaining sessions remain live in the data but
///   aren't stacked in UI (staff-engineer tradeoff: one card stays legible
///   and predictable; stacking can come later if needed).
class CookingSessionCard extends StatelessWidget {
  const CookingSessionCard({
    required this.sessions,
    super.key,
  });

  /// The raw, ordered list of live sessions for the group being displayed.
  /// Pass `const []` when the stream is idle — the widget hides itself.
  final List<CookingSession> sessions;

  @override
  Widget build(BuildContext context) {
    if (sessions.isEmpty) return const SizedBox.shrink();

    final l10n = context.l10n;

    // Primary session anchors the recipe; same-recipe peers merge in.
    final primary = sessions.first;
    final peers = sessions
        .where((s) => s.recipeId == primary.recipeId)
        .toList(growable: false);
    final names = peers
        .map((s) => storedNameOr(s.userName, l10n.displayUnknownUser))
        .toList(growable: false);

    final primaryLine = composeCookingLine(
      l10n,
      names,
      primary.recipeTitle,
      currentStep: primary.currentStep,
      totalSteps: primary.totalSteps,
    );
    final eyebrow = l10n.cookingNowEyebrow;

    final cs = Theme.of(context).colorScheme;
    final starGold = context.modeColors.starGold;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.space16,
        AppDimensions.space16,
        AppDimensions.space16,
        0,
      ),
      child: Material(
        color: cs.primary,
        child: PressFill(
          surface: PressSurface.ink,
          child: InkWell(
            onTap: () => _onTap(context, primary),
            child: Semantics(
              button: true,
              label: '$primaryLine. $eyebrow',
              child: Container(
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: starGold,
                      width: AppDimensions.borderWidthAccentEdge,
                    ),
                  ),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimensions.space16,
                  vertical: AppDimensions.space8 + AppDimensions.space4,
                ),
                child: Row(
                  children: [
                    PulseDot(color: starGold, size: AppDimensions.pulseDotSize),
                    const SizedBox(width: AppDimensions.space16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            eyebrow,
                            style: AppTextStyles.labelSmall.copyWith(
                              color: context.modeColors.accentOnInk,
                              letterSpacing: 1.8,
                            ),
                          ),
                          const SizedBox(height: AppDimensions.space4),
                          Text(
                            primaryLine,
                            style: AppTextStyles.bodyBold.copyWith(
                              color: cs.onPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    ButleryChevron(color: AppModeColors.textSecondaryOnInk()),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _onTap(BuildContext context, CookingSession session) =>
      openCookingSessionRecipe(context, session);
}

/// Opens the recipe a friend is cooking, resolved from the local cache; a
/// recipe the viewer cannot see opens nothing.
void openCookingSessionRecipe(BuildContext context, CookingSession session) {
  final service = ServiceLocator.tryGet<UnifiedRecipeService>();
  final recipe = service?.libraryRecipeById(session.recipeId);
  if (recipe == null) return;
  Navigator.pushNamed(
    context,
    Routes.recipeDetail,
    arguments: partyDinnerEnabled()
        ? <String, dynamic>{'recipe': recipe, 'findGuestNeeds': true}
        : recipe,
  );
}
