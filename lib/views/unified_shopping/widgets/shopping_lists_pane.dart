// lib/views/unified_shopping/widgets/shopping_lists_pane.dart

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_list_display_name.dart';

/// BUT-723: Inköp on a tablet in landscape, the lists on the left and the
/// active list or the pantry on the right under its own [bar].
class ShoppingTwoPanes extends StatelessWidget {
  const ShoppingTwoPanes({
    required this.lists,
    required this.bar,
    required this.detail,
    this.floatingActionButton,
    super.key,
  });

  final Widget lists;
  final ButleryTopBar bar;
  final Widget detail;

  /// The right side's own, so they stand under the list and not across both
  /// sides.
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: AppDimensions.detailPaneListWidth,
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            label: context.l10n.a11yDetailPaneList,
            child: lists,
          ),
        ),
        SizedBox(
          width: AppDimensions.dividerHeight,
          child: ColoredBox(color: cs.outlineVariant),
        ),
        Expanded(
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            label: context.l10n.a11yDetailPaneDetail,
            child: Scaffold(
              appBar: bar,
              body: detail,
              // The add button sizes itself to the slot and leaves its own
              // margins, so it is centred rather than placed from the end.
              floatingActionButtonLocation:
                  FloatingActionButtonLocation.centerFloat,
              floatingActionButton: floatingActionButton,
            ),
          ),
        ),
      ],
    );
  }
}

/// BUT-723: the left side of Inköp on a tablet in landscape. The right side
/// is the active list, so picking a card makes that list active.
class ShoppingListsPane extends StatelessWidget {
  const ShoppingListsPane({
    required this.viewModel,
    required this.bar,
    required this.tabBar,
    required this.showLists,
    required this.onPickList,
    required this.onCreateList,
    super.key,
  });

  final UnifiedShoppingViewModel viewModel;

  /// The tab's root bar, drawn by the view that owns it.
  final ButleryTopBar bar;
  final Widget tabBar;

  /// False while Skafferiet is the chosen tab: the pantry then fills the
  /// right side and the left keeps only the title and the tabs.
  final bool showLists;
  final ValueChanged<String> onPickList;
  final VoidCallback onCreateList;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final lists = viewModel.lists;

    return ColoredBox(
      color: cs.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The bar's preferred height is its ceiling at 200 % text; below
          // it the bar takes what its content needs, as under a Scaffold.
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: bar.preferredSize.height,
            ),
            child: bar,
          ),
          tabBar,
          if (showLists)
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppDimensions.space16),
                children: [
                  for (final list in lists)
                    _ShoppingListCard(
                      key: ValueKey('shopping-pane-list-${list.id}'),
                      list: list,
                      displayName: shoppingListDisplayName(
                        context.l10n,
                        list,
                        lists,
                      ),
                      isActive: list.id == viewModel.activeList?.id,
                      onTap: () => onPickList(list.id),
                    ),
                  const SizedBox(height: AppDimensions.space8),
                  ActionButtons.outlinedButton(
                    context,
                    key: const ValueKey('shopping-pane-new-list'),
                    label: context.l10n.shoppingNewShoppingList,
                    icon: ButleryIcons.plus,
                    isExpanded: true,
                    onPressed: onCreateList,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ShoppingListCard extends StatelessWidget {
  const _ShoppingListCard({
    required this.list,
    required this.displayName,
    required this.isActive,
    required this.onTap,
    super.key,
  });

  final UnifiedShoppingList list;
  final String displayName;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final detail = [
      if (list.rowsLoaded) context.l10n.shoppingItemCount(list.items.length),
      if (list.isCollaborative) context.l10n.shoppingPermissionShared,
      if (list.isHousehold) context.l10n.shoppingHouseholdListShared,
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimensions.space8),
      child: Material(
        color: cs.surfaceContainerHighest,
        // As Meny's dish cards: the card already sits on the selected
        // surface, so the chosen one takes the border instead of a fill.
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppDimensions.radiusCard),
          side: isActive
              ? BorderSide(
                  color: cs.onSurface,
                  width: AppDimensions.borderWidthOutlinedEdge,
                )
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          label: context.l10n.a11yShoppingPickList,
          button: true,
          selected: isActive,
          child: PressFill(
            surface: PressSurface.raised,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimensions.space16,
                  vertical: AppDimensions.space8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayName,
                      style: AppTextStyles.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (detail.isNotEmpty)
                      Text(
                        detail,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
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
