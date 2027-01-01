import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/cooking/active_allergens.dart';
import 'package:butlery/services/menu/guest_dish_verdict.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/utils/allergen_label.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/menu/party/guest_needs_notice.dart';
import 'package:butlery/widgets/tagging/choice_text.dart';

/// [GuestNeedsNotice] and [CookingHouseholdAllergenNotice] at the very top of
/// cooking mode (V-257, BUT-2785). Both share one height budget so even when
/// guest and household notices appear together at large text on a low screen,
/// the step keeps its room.
class CookingGuestNeeds extends StatefulWidget {
  const CookingGuestNeeds(this.verdict, {this.householdVerdict, super.key});

  final GuestDishVerdict? verdict;
  final HouseholdCookingVerdict? householdVerdict;

  @override
  State<CookingGuestNeeds> createState() => _CookingGuestNeedsState();
}

class _CookingGuestNeedsState extends State<CookingGuestNeeds> {
  static const _maxShareOfHeight = 0.25;

  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final guest = widget.verdict;
    final household = widget.householdVerdict;
    if (guest == null && household == null) return const SizedBox.shrink();
    final ink = Theme.of(context).colorScheme.onPrimary;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * _maxShareOfHeight,
      ),
      child: RawScrollbar(
        controller: _scroll,
        thumbVisibility: true,
        thumbColor: ink,
        child: SingleChildScrollView(
          controller: _scroll,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space16,
              vertical: AppDimensions.space8,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              spacing: AppDimensions.space4,
              children: [
                if (guest != null) GuestNeedsNotice(guest, ink: ink),
                if (household != null)
                  CookingHouseholdAllergenNotice(household, ink: ink),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Calm, square household allergen notice in cooking mode (BUT-2785).
/// Mirrors [GuestNeedsNotice] and never names a household member, keeping it
/// compliant with household privacy and consent rules (H-57, H-82, V-51).
class CookingHouseholdAllergenNotice extends StatelessWidget {
  const CookingHouseholdAllergenNotice(
    this.verdict, {
    required this.ink,
    super.key,
  });

  static const containsKey = ValueKey('cooking-household-allergens-contains');
  static const uncheckedKey = ValueKey('cooking-household-allergens-unchecked');

  final HouseholdCookingVerdict verdict;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: AppDimensions.space4,
      children: [
        if (verdict.contains.isNotEmpty)
          _line(
            containsKey,
            ButleryIcons.triangleAlert,
            l10n.cookingHouseholdAllergensContains(
              _orderedAllergens(l10n, verdict.contains),
            ),
          ),
        if (verdict.unchecked.isNotEmpty)
          _line(
            uncheckedKey,
            ButleryIcons.circleHelp,
            l10n.cookingHouseholdAllergensUnchecked(
              _orderedAllergens(l10n, verdict.unchecked),
            ),
          ),
      ],
    );
  }

  Widget _line(Key key, IconData icon, String text) => Row(
    key: key,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ExcludeSemantics(
        child: ButleryIcon(icon, size: AppDimensions.iconSizeS, color: ink),
      ),
      const SizedBox(width: AppDimensions.space8),
      Expanded(
        child: Text(
          text,
          style: AppTextStyles.bodySmallBold.copyWith(color: ink),
        ),
      ),
    ],
  );

  static String _orderedAllergens(AppLocalizations l10n, Set<String> keys) {
    final known = {for (final entry in AllergenConfig.all) entry.key};
    return choiceList(l10n, [
      for (final entry in AllergenConfig.all)
        if (keys.contains(entry.key))
          allergenLabel(l10n, entry.key).toLowerCase(),
      for (final key in keys)
        if (!known.contains(key)) allergenLabel(l10n, key).toLowerCase(),
    ]);
  }
}
