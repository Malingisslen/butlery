import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/keyboard/app_actions.dart'
    show mainTabSwitchRequest;
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_cart_fab.dart';
import 'package:butlery/widgets/common/layout/layout_scaffolds.dart';

/// The week menu's way to the shopping list: a round cart in the same corner
/// whatever the week holds. A week with dishes runs "Till inköpslistan"
/// ([onOpenList]); an empty week only opens the Inköp tab. The mark says
/// whether the week was ever sent: a plus before, a check once it is on a list.
class VeckomenyCart extends StatelessWidget {
  const VeckomenyCart({
    super.key,
    required this.planVm,
    required this.onOpenList,
    this.isLiveMenu = false,
  });

  final WeeklyMenuPlanViewModel planVm;
  final VoidCallback onOpenList;

  /// A live menu's dishes are not in the user's own week, so it carries no mark.
  final bool isLiveMenu;

  @override
  Widget build(BuildContext context) {
    final hasDishes = isLiveMenu || planVm.hasEntries;
    final onList =
        !isLiveMenu && planVm.hasEntries && planVm.weekIsOnShoppingList;
    final mark = isLiveMenu || !planVm.hasEntries
        ? CartMark.none
        : onList
        ? CartMark.check
        : CartMark.plus;
    return ButleryCartFab(
      key: const ValueKey('veckomeny-cart'),
      semanticLabel: onList
          ? context.l10n.menuToShoppingListOnList
          : context.l10n.menuToShoppingList,
      mark: mark,
      onPressed: planVm.isShoppingFlowRunning
          ? null
          : hasDishes
          ? onOpenList
          : () => mainTabSwitchRequest.value = LayoutScaffolds.shoppingTab,
    );
  }
}
