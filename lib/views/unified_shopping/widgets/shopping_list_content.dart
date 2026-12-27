import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:butlery/services/shopping/buy_later.dart';
import 'package:butlery/widgets/shopping/shopping_claim_trailing.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/core/keyboard/app_actions.dart'
    show mainTabSwitchRequest, weekShoppingRequest;
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/core/utils/snackbar_utils.dart'
    show SnackBarConfig, SnackBarUtils;
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/widgets/common/list/section_band.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_item_tiles.dart';
import 'package:butlery/views/unified_shopping/widgets/category_picker_sheet.dart';
import 'package:butlery/views/unified_shopping/widgets/have_at_home_action.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/shopping/fresh_row_split.dart';
import 'package:butlery/widgets/shopping/shopping_dietary_hints_scope.dart';
import 'package:butlery/widgets/shopping/shopping_from_recipe.dart';
import 'package:butlery/widgets/shopping/shopping_from_previous_list.dart';

/// Main content area for shopping list.
///
/// **UI Redesign:** Category headers with collapse/expand.
///
/// Kept as static class for backward compatibility. Use [ShoppingListContent.build]
/// for the static variant, or [ShoppingListContentWidget] for the stateful version
/// with collapse/expand support.
class ShoppingListContent {
  static Widget build(
    BuildContext context,
    UnifiedShoppingViewModel viewModel,
    Function(UnifiedShoppingItem) onItemTap,
    Function(UnifiedShoppingItem) onEditItem,
    Function(UnifiedShoppingItem) onDeleteItem,
    VoidCallback onCreateList,
    VoidCallback onAddItem,
  ) {
    return ShoppingListContentWidget(
      viewModel: viewModel,
      onItemTap: onItemTap,
      onEditItem: onEditItem,
      onDeleteItem: onDeleteItem,
      onCreateList: onCreateList,
      onAddItem: onAddItem,
    );
  }
}

/// Stateful widget with collapse/expand per category and progress indicators.
class ShoppingListContentWidget extends StatefulWidget {
  final UnifiedShoppingViewModel viewModel;
  final Function(UnifiedShoppingItem) onItemTap;
  final Function(UnifiedShoppingItem) onEditItem;
  final Function(UnifiedShoppingItem) onDeleteItem;
  final VoidCallback onCreateList;
  final VoidCallback onAddItem;

  const ShoppingListContentWidget({
    super.key,
    required this.viewModel,
    required this.onItemTap,
    required this.onEditItem,
    required this.onDeleteItem,
    required this.onCreateList,
    required this.onAddItem,
  });

  /// The receipt after an item moved to [category].
  ///
  /// A category move is class 3: no Ångra. The row
  /// leaves the user's view, into a section that may be collapsed, so the
  /// receipt stays, and a snackbar with no possible follow-up action gets
  /// `Stäng` (content-style-guide.md:96-97). With an action Flutter would keep
  /// it until tapped, so for most users [SnackBar.persist] is false and it
  /// closes on its own after the app's normal snackbar time
  /// ([SnackBarConfig.normalDuration]). Under assistive navigation it stays
  /// until `Stäng`: the action must be a real focusable target,
  /// and Flutter's timeout does not pause while
  /// a screen reader reads it.
  static void showCategoryMoveReceipt(BuildContext context, String category) {
    SnackBarUtils.showInfo(
      context,
      context.l10n.shoppingItemMoved(ShoppingCategory.displayName(category)),
      duration: SnackBarConfig.normalDuration,
    );
  }

  /// Get category-specific color from ModeColors (public for reuse).
  static Color getCategoryColor(BuildContext context, String category) {
    final bc = context.modeColors;
    switch (category) {
      case ShoppingCategory.meatFish:
        return bc.categoryMeatFish;
      case ShoppingCategory.dairy:
        return bc.categoryDairy;
      case ShoppingCategory.fruitVeg:
        return bc.categoryVegetables;
      case ShoppingCategory.breadGrain:
        return bc.categoryBreadGrains;
      case ShoppingCategory.frozen:
        return bc.categoryFrozen;
      case ShoppingCategory.pantry:
      case ShoppingCategory.dryGoods:
      case ShoppingCategory.spices:
        return bc.categoryDryGoods;
      case ShoppingCategory.canned:
        return bc.categoryCanned;
      case ShoppingCategory.drinks:
        return bc.categoryDrinks;
      case ShoppingCategory.snacks:
        return bc.categorySnacks;
      case ShoppingCategory.cleaning:
        return bc.categoryCleaning;
      default:
        return bc.categoryOther;
    }
  }

  @override
  State<ShoppingListContentWidget> createState() =>
      _ShoppingListContentWidgetState();
}

class _ShoppingListContentWidgetState extends State<ShoppingListContentWidget> {
  final Set<String> _collapsedCategories = {};

  // Malin 2026-12-07 (Bockning C): the bought rows start folded.
  bool _boughtOpen = false;

  /// Cached categorized pending items — invalidated when items change
  Map<String, List<UnifiedShoppingItem>>? _pendingByCategory;
  List<String>? _pendingSortedKeys;

  /// Cached categorized completed items — invalidated when items change
  Map<String, List<UnifiedShoppingItem>>? _completedByCategory;
  List<String>? _completedSortedKeys;

  /// Cached category progress
  Map<String, ({int total, int completed})>? _categoryProgressCache;

  /// Cache invalidation keys
  int _lastItemsHash = 0;
  List<String>? _lastCategoryOrder;

  void _invalidateCaches() {
    _pendingByCategory = null;
    _pendingSortedKeys = null;
    _completedByCategory = null;
    _completedSortedKeys = null;
    _categoryProgressCache = null;
    _lastItemsHash = 0;
    _lastCategoryOrder = null;
  }

  void _ensureCaches(UnifiedShoppingViewModel viewModel) {
    final items = viewModel.items;
    final categoryOrder = viewModel.categoryOrder;

    // A changed row is a new object, so identity also catches edits that keep
    // id, category and tick: who takes it, its name, its amount.
    final itemsHash = Object.hashAll(
      items.map(
        (i) => Object.hash(
          identityHashCode(i),
          i.id,
          i.category,
          i.isCompleted,
        ),
      ),
    );
    final orderChanged =
        _lastCategoryOrder == null ||
        !listEquals(_lastCategoryOrder, categoryOrder);

    if (itemsHash == _lastItemsHash && !orderChanged) return;
    _lastItemsHash = itemsHash;
    _lastCategoryOrder = List.of(categoryOrder);

    // Compute category progress
    final progress = <String, ({int total, int completed})>{};
    for (final item in viewModel.items) {
      final category = item.category.isEmpty
          ? ShoppingCategory.other
          : item.category;
      final existing = progress[category] ?? (total: 0, completed: 0);
      progress[category] = (
        total: existing.total + 1,
        completed: existing.completed + (item.isCompleted ? 1 : 0),
      );
    }
    _categoryProgressCache = progress;

    // Compute pending items by category
    final pendingMap = <String, List<UnifiedShoppingItem>>{};
    final completedMap = <String, List<UnifiedShoppingItem>>{};
    for (final item in viewModel.items) {
      final category = item.category.isEmpty
          ? ShoppingCategory.other
          : item.category;
      if (item.isCompleted) {
        completedMap.putIfAbsent(category, () => []).add(item);
      } else {
        pendingMap.putIfAbsent(category, () => []).add(item);
      }
    }
    final listWeek = viewModel.activeList?.generatedForWeek;
    _pendingByCategory = pendingMap.map(
      (key, rows) =>
          MapEntry(key, FreshRowSplit.earliestFirst(rows, listWeek: listWeek)),
    );
    final compare = ShoppingCategory.orderComparator(categoryOrder);
    _pendingSortedKeys = pendingMap.keys.toList()..sort(compare);
    _completedByCategory = completedMap;
    _completedSortedKeys = completedMap.keys.toList()..sort(compare);
  }

  @override
  void didUpdateWidget(ShoppingListContentWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      _invalidateCaches();
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;

    if (viewModel.isLoading) {
      return StateWidget.loading(message: context.l10n.loadingShoppingList);
    }

    if (viewModel.hasError) {
      return StateWidget.error(
        message: viewModel.error ?? context.l10n.commonUnknownError,
        onAction: () => viewModel.initialize(),
      );
    }

    if (viewModel.activeList == null) {
      return StateWidget.noShoppingList(
        actionLabel: context.l10n.shoppingCreateList,
        onAction: widget.onCreateList,
      );
    }

    if (!viewModel.hasItems) {
      // A list exists but is empty — distinct from "no list at all" above, so
      // the copy must say "list is empty", not "no list to derive from".
      final isHousehold = viewModel.activeList?.isHousehold == true;
      return StateWidget(
        type: StateType.empty,
        title: context.l10n.shoppingEmptyTitle,
        subtitle: isHousehold
            ? context.l10n.shoppingHouseholdListEmpty
            : context.l10n.shoppingEmptyBody,
        customAction: Wrap(
          alignment: WrapAlignment.center,
          spacing: AppDimensions.space8,
          runSpacing: AppDimensions.space8,
          children: [
            HeroButton(
              key: const ValueKey('shopping-empty-from-week-menu'),
              label: context.l10n.shoppingFromWeekMenu,
              // Opens the Meny tab in the shell the user is already in (the
              // same bridge as Ctrl/Cmd+2, app_actions.dart), never a second
              // shell on top, then asks the week to run its own "Till
              // inköpslistan". A week with no dishes just stays on Meny. The
              // request waits a frame so the sheet is not popped with the
              // route stack.
              onPressed: () {
                mainTabSwitchRequest.value = 1;
                Navigator.of(context).popUntil((route) => route.isFirst);
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => weekShoppingRequest.value++,
                );
              },
            ),
            ActionButtons.outlinedButton(
              context,
              key: const ValueKey('shopping-empty-from-recipe'),
              label: context.l10n.shoppingFromRecipe,
              onPressed: () => addRecipeToEmptyShoppingList(context, viewModel),
            ),
            ActionButtons.outlinedButton(
              context,
              key: const ValueKey('shopping-empty-from-previous-list'),
              label: context.l10n.shoppingFromPreviousList,
              onPressed: () => copyPreviousListToEmptyList(context, viewModel),
            ),
            ActionButtons.outlinedButton(
              context,
              key: const ValueKey('shopping-empty-add-item'),
              label: context.l10n.shoppingEmptyWriteItem,
              onPressed: widget.onAddItem,
            ),
          ],
        ),
      );
    }

    return _buildShoppingList(context, viewModel);
  }

  Widget _buildShoppingList(
    BuildContext context,
    UnifiedShoppingViewModel viewModel,
  ) {
    _ensureCaches(viewModel);

    final categoryProgress = _categoryProgressCache!;
    final pendingKeys = _pendingSortedKeys!;
    final pendingMap = _pendingByCategory!;
    final completedKeys = _completedSortedKeys!;
    final completedMap = _completedByCategory!;

    // BUT-403: running counter so every item gets a unique `item-toggle-{n}`
    // regardless of category, in visual order (pending first, then completed).
    var runningIndex = 0;
    final pendingSections = <Widget>[];
    for (final key in pendingKeys) {
      final items = pendingMap[key]!;
      pendingSections.add(
        _buildCategorySection(
          context,
          key,
          items,
          progress: categoryProgress[key]!,
          startingIndex: runningIndex,
        ),
      );
      runningIndex += items.length;
    }

    // The bought rows sit in one list under "Köpt (N)", as #inkop draws
    // them, in the order of the categories they came from.
    final boughtRows = <Widget>[
      for (final key in completedKeys)
        for (final item in completedMap[key]!)
          _itemRow(context, item, true, runningIndex++),
    ];

    final widgets = <Widget>[
      const ShoppingDietaryHintsNotice(),
      ...pendingSections,

      // Completed items section
      if (viewModel.boughtItems > 0) ...[
        const SizedBox(height: AppDimensions.space24),
        KeyedSubtree(
          key: const ValueKey('shopping-bought-header'),
          child: SectionBand(
            title: context.l10n.shoppingBoughtCount(viewModel.boughtItems),
            expanded: _boughtOpen,
            onTap: () => setState(() => _boughtOpen = !_boughtOpen),
          ),
        ),
        if (_boughtOpen) ...boughtRows,
      ],

      const SizedBox(
        height: AppDimensions.buttonHeight + AppDimensions.space24,
      ),
    ];

    return ListView.builder(
      padding: const EdgeInsets.all(AppDimensions.space16),
      itemCount: widgets.length,
      itemBuilder: (context, index) => widgets[index],
    );
  }

  Widget _buildCategorySection(
    BuildContext context,
    String category,
    List<UnifiedShoppingItem> items, {
    required ({int total, int completed}) progress,
    int startingIndex = 0,
  }) {
    final isCollapsed = _collapsedCategories.contains(category);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Min 48px keeps the collapse toggle a full tap target.
        KeyedSubtree(
          key: ValueKey('shopping-category-header-$category'),
          child: SectionBand(
            title: ShoppingCategory.displayName(category),
            count: context.l10n.shoppingCategoryProgress(
              progress.completed,
              progress.total,
            ),
            expanded: !isCollapsed,
            onTap: () => setState(() {
              if (isCollapsed) {
                _collapsedCategories.remove(category);
              } else {
                _collapsedCategories.add(category);
              }
            }),
          ),
        ),

        // Items in category (hidden when collapsed). `startingIndex` keeps
        // the `item-toggle-{n}` identifier globally unique across sections.
        if (!isCollapsed)
          for (final (i, item) in items.indexed)
            _itemRow(context, item, false, startingIndex + i),

        const SizedBox(height: AppDimensions.space16),
      ],
    );
  }

  Widget _itemRow(
    BuildContext context,
    UnifiedShoppingItem item,
    bool isCompleted,
    int visualIndex,
  ) {
    return ShoppingItemTiles.buildItemTile(
      context,
      item,
      isCompleted,
      widget.onItemTap,
      widget.onEditItem,
      widget.onDeleteItem,
      onMoveToCategory: widget.viewModel.canEditActiveList
          ? () => _showCategoryPicker(context, item)
          : null,
      visualIndex: visualIndex,
      week: BuyLater.weekOfRow(widget.viewModel.activeList, item),
      showBoughtBy: widget.viewModel.activeList?.isHousehold == true,
      claim: _claimFor(context, item),
      onHaveAtHome: _haveAtHomeFor(context, item),
    );
  }

  Future<void> Function()? _haveAtHomeFor(
    BuildContext context,
    UnifiedShoppingItem item,
  ) {
    final viewModel = widget.viewModel;
    final list = viewModel.activeList;
    if (list == null || !viewModel.canMarkAtHome(list)) return null;
    // The row leaves the list, so the snackbar is captured from the list.
    return () => markRowAtHome(this.context, viewModel, item, list.id);
  }

  ShoppingRowClaim? _claimFor(BuildContext context, UnifiedShoppingItem item) {
    final viewModel = widget.viewModel;
    final list = viewModel.activeList;
    if (list == null || !list.isCollaborative) return null;
    final uid = viewModel.currentUserId;
    final canEdit = viewModel.canEditActiveList;
    final mine = !item.bought && item.assignedToUserId == uid && uid != null;
    return ShoppingRowClaim(
      currentUserId: uid,
      onClaim: canEdit
          ? () => runShoppingClaim(
              context,
              () => viewModel.claimItem(item.id, listId: list.id),
            )
          : null,
      onRelease: canEdit && mine
          ? () => runShoppingClaim(
              context,
              () => viewModel.unclaimItem(item.id, listId: list.id),
            )
          : null,
    );
  }

  Future<void> _showCategoryPicker(
    BuildContext context,
    UnifiedShoppingItem item,
  ) async {
    final listId = widget.viewModel.activeList?.id;
    final selected = await CategoryPickerSheet.show(
      context,
      currentCategory: item.category,
    );
    if (selected != null && context.mounted) {
      final moved = await widget.viewModel.moveItemToCategory(
        item.id,
        selected,
        listId: listId,
      );
      if (moved && context.mounted) {
        ShoppingListContentWidget.showCategoryMoveReceipt(context, selected);
      }
    }
  }
}
