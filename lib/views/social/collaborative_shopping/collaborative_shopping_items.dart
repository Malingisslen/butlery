// lib/views/social/collaborative_shopping/collaborative_shopping_items.dart
//
// BUT-238: the shared list's rows, drawn with the same parts as the personal
// list: category bands, "Köpt (N)" folded, and who takes what at the right.
// The whole page under the top bar is one scroll view, so the header and the
// notices leave with it when the screen is short or the text large.
// All Firestore work routes through the ViewModel.

import 'package:flutter/material.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/viewmodels/collaborative_shopping_viewmodel.dart';
import 'package:butlery/viewmodels/shopping/shopping_selection_manager.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/section_band.dart';
import 'package:butlery/widgets/common/swipe_hint_banner.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/views/social/collaborative_shopping/collaborative_shopping_items/collaborative_item_card.dart';
import 'package:butlery/views/social/collaborative_shopping/collaborative_shopping_items/collaborative_view_mode_toggle.dart';
import 'package:butlery/widgets/shopping/shopping_dietary_hints_scope.dart';

/// Focused widget for collaborative shopping items list (BUT-238 redesign).
class CollaborativeShoppingItems extends StatefulWidget {
  final CollaborativeShoppingViewModel viewModel;
  final Function(String itemId) onToggleItem;

  /// The clear-bought button under the open bought band; null leaves it out,
  /// as for a reader.
  final VoidCallback? onClearCompleted;

  /// "Välj"; null where rows cannot be picked.
  final ShoppingSelectionManager? selection;

  /// Scrolls with the rows, above the tabs.
  final List<Widget> header;

  const CollaborativeShoppingItems({
    super.key,
    required this.viewModel,
    required this.onToggleItem,
    this.onClearCompleted,
    this.selection,
    this.header = const [],
  });

  @override
  State<CollaborativeShoppingItems> createState() =>
      _CollaborativeShoppingItemsState();
}

class _CollaborativeShoppingItemsState
    extends State<CollaborativeShoppingItems> {
  bool _boughtOpen = false;
  final Set<String> _collapsed = {};

  CollaborativeShoppingViewModel get _vm => widget.viewModel;

  @override
  Widget build(BuildContext context) {
    final empty = _vm.totalItems == 0;
    final children = <Widget>[
      ...widget.header,
      if (empty)
        _buildEmptyState(context)
      else ...[
        CollaborativeViewModeToggle(
          mode: _vm.viewMode,
          onChanged: _vm.setViewMode,
        ),
        // BUT-1199: first-use hint for the swipe-to-claim gesture.
        SwipeHintBanner(
          seenKey: SwipeHintBanner.shoppingClaimSeenKey,
          icon: ButleryIcons.hand,
          message: context.l10n.shoppingClaimHintText,
        ),
        _inset(const ShoppingDietaryHintsNotice()),
        ...switch (_vm.viewMode) {
          ShoppingViewMode.all => _allRows(context),
          ShoppingViewMode.myPart => _myPartRows(context),
        },
        ..._boughtRows(context),
      ],
      // Room for the pinned add button.
      const SizedBox(
        height: AppDimensions.buttonHeight + AppDimensions.space24,
      ),
    ];
    return ListView.builder(
      // The view scrolls this to the top to show a notice.
      primary: true,
      itemCount: children.length,
      itemBuilder: (context, index) => children[index],
    );
  }

  List<Widget> _allRows(BuildContext context) {
    final byCategory = <String, List<UnifiedShoppingItem>>{};
    final total = <String, int>{};
    final bought = <String, int>{};
    for (final item in [..._vm.activeItems, ..._vm.completedItemsList]) {
      final category = _categoryOf(item);
      total[category] = (total[category] ?? 0) + 1;
      if (item.bought) {
        bought[category] = (bought[category] ?? 0) + 1;
      } else {
        byCategory.putIfAbsent(category, () => []).add(item);
      }
    }
    final keys = byCategory.keys.toList()
      ..sort(ShoppingCategory.orderComparator(_vm.categoryOrder));
    return [
      for (final key in keys) ...[
        _band(
          key,
          ShoppingCategory.displayName(key),
          context.l10n.shoppingCategoryProgress(bought[key] ?? 0, total[key]!),
        ),
        if (!_collapsed.contains(key))
          for (final item in byCategory[key]!) _row(item),
        const SizedBox(height: AppDimensions.space16),
      ],
    ];
  }

  List<Widget> _myPartRows(BuildContext context) {
    final mine = _vm.myItems;
    final others = _vm.othersItems;
    final unassigned = _vm.unassignedItems;
    Iterable<Widget> section(
      String key,
      String title,
      List<UnifiedShoppingItem> items, {
      bool greyed = false,
    }) => [
      if (items.isNotEmpty) ...[
        _band(key, title, '${items.length}'),
        if (!_collapsed.contains(key))
          for (final item in items) _row(item, greyed: greyed),
        const SizedBox(height: AppDimensions.space16),
      ],
    ];

    return [
      ...section('part:mine', context.l10n.minDel, mine),
      if (others.isNotEmpty)
        ...section(
          'part:others',
          _othersTitle(context, others),
          others,
          greyed: true,
        ),
      ...section('part:unassigned', context.l10n.otilldelat, unassigned),
    ];
  }

  String _othersTitle(BuildContext context, List<UnifiedShoppingItem> others) {
    // Plan: "Annas del". When >1 assignee, collapse to "Andra".
    final uniqueAssignees = <String>{
      for (final i in others)
        if (i.assignedToDisplayName != null)
          knownStoredName(i.assignedToDisplayName) ??
              context.l10n.shoppingUnknownUser,
    };
    if (uniqueAssignees.length == 1 && uniqueAssignees.first.isNotEmpty) {
      return context.l10n.annasDel(uniqueAssignees.first);
    }
    return context.l10n.annasDel(
      context.l10n.commonYou == 'Du' ? 'andra' : 'others',
    );
  }

  List<Widget> _boughtRows(BuildContext context) {
    final compare = ShoppingCategory.orderComparator(_vm.categoryOrder);
    final completed = _vm.completedItemsList
      ..sort((a, b) => compare(_categoryOf(a), _categoryOf(b)));
    if (completed.isEmpty) return const [];
    return [
      const SizedBox(height: AppDimensions.space8),
      _inset(
        SectionBand(
          key: const ValueKey('collaborativeShopping.boughtHeader'),
          title: context.l10n.shoppingBoughtCount(completed.length),
          expanded: _boughtOpen,
          onTap: () => setState(() => _boughtOpen = !_boughtOpen),
        ),
      ),
      if (_boughtOpen) ...[
        for (final item in completed) _row(item, isCompleted: true),
        if (widget.onClearCompleted != null &&
            !(widget.selection?.isSelectionMode ?? false))
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: _inset(
              ButleryTextButton(
                onPressed: widget.onClearCompleted,
                label: context.l10n.shoppingClearBought,
              ),
            ),
          ),
      ],
    ];
  }

  String _categoryOf(UnifiedShoppingItem item) =>
      item.category.isEmpty ? ShoppingCategory.other : item.category;

  Widget _inset(Widget child) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: AppDimensions.layoutMargin,
    ),
    child: child,
  );

  Widget _band(String key, String title, String count) => _inset(
    SectionBand(
      key: ValueKey('collaborativeShopping.band.$key'),
      title: title,
      count: count,
      expanded: !_collapsed.contains(key),
      onTap: () => setState(() {
        if (!_collapsed.remove(key)) _collapsed.add(key);
      }),
    ),
  );

  Widget _buildEmptyState(BuildContext context) {
    return StateWidget.empty(
      title: context.l10n.collaborativeNoItemsYet,
      subtitle: _vm.canEdit
          ? context.l10n.collaborativeAddFirstItem
          : context.l10n.collaborativeWaitingForOthers,
      icon: ButleryIcons.shoppingCart,
    );
  }

  Widget _row(
    UnifiedShoppingItem item, {
    bool isCompleted = false,
    bool greyed = false,
  }) {
    final selection = widget.selection;
    return _inset(
      CollaborativeItemCard(
        key: ValueKey(item.id),
        item: item,
        isCompleted: isCompleted,
        greyed: greyed,
        viewModel: _vm,
        onToggleItem: widget.onToggleItem,
        selectionMode: selection?.isSelectionMode ?? false,
        selected: selection?.isSelected(item.id) ?? false,
        onSelect: selection?.toggleSelection,
      ),
    );
  }
}
