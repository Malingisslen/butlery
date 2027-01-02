import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/widgets/menu/menu_placement_footer.dart';
import 'package:butlery/widgets/menu/veckomeny_selection_widgets.dart';

/// The week menu's bottom row. The cart stands in the same corner whatever
/// the week holds; the main button beside it follows the week on screen:
/// "Föreslå veckomeny" on an empty week, "Fyll i resten av veckan" on a
/// partly filled one, and none on a full, passed or unread week or a live
/// menu. A suggestion in Lista that is not in the week gets the placement
/// choice instead, since a list only comes from the saved week.
class VeckomenyFooterRow extends StatelessWidget {
  const VeckomenyFooterRow({
    super.key,
    required this.cart,
    required this.weekState,
    required this.onMainAction,
    this.unplaced = false,
    this.isPlacing = false,
    this.onPlaceAuto,
    this.onPlaceManual,
    this.onWish,
    this.fillRestLabel,
  });

  final Widget cart;
  final WeekFillState weekState;
  final VoidCallback onMainAction;

  /// A suggestion in Lista that is not in the week yet.
  final bool unplaced;

  /// BUT-1987: a distribution is being placed.
  final bool isPlacing;
  final VoidCallback? onPlaceAuto;
  final VoidCallback? onPlaceManual;

  /// "Önska en rätt", for an account that cannot plan the empty week: it
  /// takes the place of the main button, which that account has none of.
  final VoidCallback? onWish;

  /// Replaces "Fyll i resten av veckan" when the wish fills two weeks.
  final String? fillRestLabel;

  @override
  Widget build(BuildContext context) {
    if (unplaced) {
      return MenuPlacementChoiceFooter(
        cart: cart,
        isPlacing: isPlacing,
        onPlaceAuto: onPlaceAuto ?? () {},
        onPlaceManual: onPlaceManual ?? () {},
      );
    }
    final l10n = context.l10n;
    final label = switch (weekState) {
      WeekFillState.empty => l10n.menuGenerate,
      WeekFillState.partial => fillRestLabel ?? l10n.menuFillRestButton,
      _ => null,
    };
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppDimensions.space16,
          AppDimensions.space8,
          AppDimensions.space16,
          AppDimensions.space12,
        ),
        // The footer slot gives unbounded height; without this the strip
        // would fill the screen and swallow taps on the body.
        child: Align(
          heightFactor: 1,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (label != null) ...[
                Expanded(
                  child: KeyedSubtree(
                    key: const ValueKey('test-veckomeny-generate'),
                    child: VeckomenyGenerateButton(
                      label: label,
                      busy: false,
                      busyLabel: label,
                      onGenerate: onMainAction,
                      reasonBelow: false,
                      expand: true,
                    ),
                  ),
                ),
                const SizedBox(width: AppDimensions.space8),
              ] else if (onWish != null) ...[
                Expanded(
                  child: ActionButtons.secondaryButton(
                    context,
                    key: const ValueKey('veckomeny-wish-dish'),
                    label: l10n.dishWishesWishButton,
                    icon: ButleryIcons.heart,
                    onPressed: onWish,
                    isExpanded: true,
                  ),
                ),
                const SizedBox(width: AppDimensions.space8),
              ] else
                const Spacer(),
              cart,
            ],
          ),
        ),
      ),
    );
  }
}
