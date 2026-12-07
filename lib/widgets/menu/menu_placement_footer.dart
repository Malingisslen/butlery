// lib/widgets/menu/menu_placement_footer.dart
//
// BUT-1241: pinned footer under the lista-mode generation result. Offers
// the two placement paths — auto-distribute onto the calendar, or open the
// manual placement mode. Replaces the
// old silent distribute-on-mode-toggle bridge with an explicit choice.
//
// The cart footer is the same strip without the frame.

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

/// The strip every week-menu footer stands in: paper, a hairline above, and
/// room for the home indicator.
class VeckomenyFooterFrame extends StatelessWidget {
  const VeckomenyFooterFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: cs.surface,
        border: Border(top: BorderSide(color: cs.outlineVariant)),
      ),
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.space16,
        AppDimensions.space12,
        AppDimensions.space16,
        AppDimensions.space12,
      ),
      // BUT-2275: the bottom slot runs under the home indicator.
      child: SafeArea(top: false, child: child),
    );
  }
}

/// The strip under the week with the cart in its corner. No surface of its
/// own: the cart sits on the paper and the body ends above it, so it never
/// covers anything.
class VeckomenyShoppingFooter extends StatelessWidget {
  const VeckomenyShoppingFooter({super.key, required this.cart});

  final Widget cart;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppDimensions.space16,
          AppDimensions.space8,
          AppDimensions.space16,
          AppDimensions.space12,
        ),
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          // The footer slot gives unbounded height; without this the strip
          // would fill the screen and swallow taps on the body.
          heightFactor: 1,
          child: cart,
        ),
      ),
    );
  }
}

/// Under a suggestion that is not in the week. It has no "Till
/// inköpslista": a list only ever comes from the saved week (Malin
/// 2026-11-26), so the way on is to place first.
class MenuPlacementChoiceFooter extends StatelessWidget {
  final VoidCallback onPlaceAuto;
  final VoidCallback onPlaceManual;

  /// BUT-1987: a distribution is being placed. The viewmodel refuses a second
  /// tap and says nothing — this surface ranks error above data, so a message
  /// would replace the calendar the first tap placed — so the button carries
  /// the state instead. `isLoading` is what disables it; it also draws the
  /// spinner, which a bare disabled control would not.
  final bool isPlacing;

  /// The cart, in its usual corner beside the two buttons.
  final Widget cart;

  const MenuPlacementChoiceFooter({
    super.key,
    required this.onPlaceAuto,
    required this.onPlaceManual,
    required this.cart,
    this.isPlacing = false,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final manual = ActionButtons.outlinedButton(
      context,
      label: l10n.menuPlaceManualButton,
      icon: ButleryIcons.hand,
      onPressed: onPlaceManual,
      isExpanded: true,
    );
    return VeckomenyFooterFrame(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ActionButtons.primaryButton(
                  context,
                  label: l10n.menuPlaceAutoButton,
                  icon: ButleryIcons.calendar,
                  onPressed: onPlaceAuto,
                  isLoading: isPlacing,
                ),
                const SizedBox(height: AppDimensions.space8),
                manual,
              ],
            ),
          ),
          const SizedBox(width: AppDimensions.space12),
          cart,
        ],
      ),
    );
  }
}
