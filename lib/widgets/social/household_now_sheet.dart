import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/models/cooking/cooking_session.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/cooking/cooking_session_card.dart';
import 'package:butlery/widgets/user/user_avatar_widgets.dart';

/// "Hushållet just nu": who is cooking (tap opens the recipe) and who is
/// online.
Future<void> showHemHouseholdSheet(
  BuildContext context, {
  required List<UserProfile> online,
  required List<CookingSession> sessions,
}) {
  return showButlerySheet<void>(
    context: context,
    maxHeightFraction: 0.7,
    builder: (sheetContext) =>
        _HouseholdSheet(online: online, sessions: sessions),
  );
}

class _HouseholdSheet extends StatelessWidget {
  const _HouseholdSheet({required this.online, required this.sessions});

  final List<UserProfile> online;
  final List<CookingSession> sessions;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final byRecipe = <String, List<CookingSession>>{};
    for (final s in sessions) {
      byRecipe.putIfAbsent(s.recipeId, () => []).add(s);
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.layoutMargin,
        0,
        AppDimensions.layoutMargin,
        AppDimensions.space24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            header: true,
            child: Text(
              l10n.hushallNuTitle,
              style: AppTextStyles.headlineSmall.copyWith(
                color: cs.onSurface,
              ),
            ),
          ),
          if (byRecipe.isNotEmpty) ...[
            const SizedBox(height: AppDimensions.space16),
            _Heading(l10n.cookingNowEyebrow),
            ButlerySheetCard(
              margin: false,
              rows: [
                for (final group in byRecipe.values)
                  _CookingTile(sessions: group),
              ],
            ),
          ],
          if (online.isNotEmpty) ...[
            const SizedBox(height: AppDimensions.space16),
            _Heading(l10n.familyPresenceTitle),
            ButlerySheetCard(
              margin: false,
              rows: [
                for (final p in online) _OnlineTile(profile: p),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimensions.space4),
      child: Text(
        text,
        style: AppTextStyles.labelMedium.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _CookingTile extends StatelessWidget {
  const _CookingTile({required this.sessions});

  final List<CookingSession> sessions;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final primary = sessions.first;
    final line = composeCookingLine(
      l10n,
      sessions
          .map((s) => storedNameOr(s.userName, l10n.displayUnknownUser))
          .toList(growable: false),
      primary.recipeTitle,
      currentStep: primary.currentStep,
      totalSteps: primary.totalSteps,
    );
    return Material(
      color: Colors.transparent,
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          onTap: () {
            final navigator = Navigator.of(context);
            navigator.pop();
            openCookingSessionRecipe(navigator.context, primary);
          },
          child: Semantics(
            button: true,
            label: line,
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: AppDimensions.minTouchTarget,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        line,
                        style: AppTextStyles.bodyBold.copyWith(
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                    const ButleryChevron(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OnlineTile extends StatelessWidget {
  const _OnlineTile({required this.profile});

  final UserProfile profile;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: AppDimensions.minTouchTarget,
      ),
      child: Row(
        children: [
          UserAvatarWidgets.avatar(
            imageUrl: profile.avatarUrl,
            displayName: profile.displayName,
            explicitSize: 32,
            showStatus: true,
            isOnline: true,
            announceName: false,
          ),
          const SizedBox(width: AppDimensions.space12),
          Expanded(
            child: Text(
              profile.displayName,
              style: AppTextStyles.bodyMedium.copyWith(
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
