/// Collaborative shopping view with real-time shared list management.
// lib/views/social/collaborative_shopping_view.dart

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/captured_snackbars.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/collaborative_shopping_viewmodel.dart';
import 'package:butlery/viewmodels/shopping/shopping_selection_manager.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/layout/layout_scaffolds.dart';
import 'package:butlery/widgets/common/layout_components.dart';
import 'package:butlery/widgets/common/loading_state_builder.dart';
import 'package:butlery/widgets/shopping/shopping_dietary_hints_scope.dart';

// Focused components (Phase 9 refactoring)
import 'package:butlery/views/social/collaborative_shopping/collaborative_shopping_actions.dart';
import 'package:butlery/views/social/collaborative_shopping/collaborative_shopping_header.dart';
import 'package:butlery/views/social/collaborative_shopping/collaborative_shopping_items.dart';
import 'package:butlery/views/social/collaborative_shopping/collaborative_shopping_notices.dart';
import 'package:butlery/views/unified_shopping/widgets/dialogs/shopping_item_dialogs.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_app_bar.dart';

/// Collaborative shopping view using facade pattern for real-time list coordination.
class CollaborativeShoppingView extends StatefulWidget {
  final String listId;

  const CollaborativeShoppingView({
    super.key,
    required this.listId,
  });

  @override
  State<CollaborativeShoppingView> createState() =>
      _CollaborativeShoppingViewState();
}

class _CollaborativeShoppingViewState extends State<CollaborativeShoppingView> {
  final ShoppingSelectionManager _selection = ShoppingSelectionManager();

  // State-owned VM (BUT-1226): created once per listId, provided via .value.
  // Handlers below read this field directly — the BUT-1212
  // ProviderNotFoundException class (context.read against the State's
  // above-provider context) is structurally impossible.
  late CollaborativeShoppingViewModel _vm;
  late CollaborativeShoppingActions _actions;

  @override
  void initState() {
    super.initState();
    _vm = _createViewModel();
    _vm.addListener(_onViewModelChanged);
    _actions = _createActions();
  }

  /// What the user typed but the list never got, because the role dropped to
  /// read-only (P6-U05) or the add failed. Kept on screen until they close it
  /// or add it again, so the text is never lost to a timeout or cut off.
  final List<String> _unadded = [];

  String? get _unaddedText => _unadded.isEmpty ? null : _unadded.join('\n');

  void _keepUnadded(String typed) {
    if (!_unadded.contains(typed)) setState(() => _unadded.add(typed));
    // The notice sits at the top of the list and scrolls with it.
    final scroll = PrimaryScrollController.maybeOf(context);
    if (scroll != null && scroll.positions.length == 1) scroll.jumpTo(0);
  }

  static String _typedText(UnifiedShoppingItem item) {
    final note = item.note;
    return note == null || note.isEmpty
        ? item.displayText
        : '${item.displayText} ($note)';
  }

  /// P6-U05: the role on this list dropped to read-only while it was open.
  /// The add button and "Välj" are gone at once; a short snackbar says why,
  /// with "Stäng".
  void _onViewModelChanged() {
    if (!_vm.consumeEditAccessLost()) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _selection.clearSelection();
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.roleLoweredShoppingList,
      );
    });
  }

  void _copyUnaddedText() {
    final typed = _unaddedText;
    if (typed == null) return;
    unawaited(Clipboard.setData(ClipboardData(text: typed)));
    SnackBarUtils.showSuccess(context, context.l10n.roleLoweredTextCopied);
  }

  void _closeUnaddedText() => setState(_unadded.clear);

  @override
  void didUpdateWidget(CollaborativeShoppingView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The route normally recreates this view per list, but if an ancestor
    // rebinds listId in place (e.g. deep-link re-navigation reusing the
    // element) the VM must follow — it is constructed around a single listId.
    if (oldWidget.listId != widget.listId) {
      final oldVm = _vm;
      oldVm.removeListener(_onViewModelChanged);
      setState(() {
        _vm = _createViewModel();
        _vm.addListener(_onViewModelChanged);
        _actions = _createActions();
        _selection.clearSelection();
        _unadded.clear();
      });
      // Safe before the rebuild swaps providers: ChangeNotifier.removeListener
      // is explicitly allowed after dispose.
      oldVm.dispose();
    }
  }

  @override
  void dispose() {
    _vm.removeListener(_onViewModelChanged);
    _vm.dispose();
    _selection.dispose();
    super.dispose();
  }

  CollaborativeShoppingViewModel _createViewModel() {
    return CollaborativeShoppingViewModel(
      listId: widget.listId,
      shoppingService: ServiceLocator.get(),
    );
  }

  CollaborativeShoppingActions _createActions() =>
      CollaborativeShoppingActions(viewModel: _vm);

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<CollaborativeShoppingViewModel>.value(
          value: _vm,
        ),
        ChangeNotifierProvider<ShoppingSelectionManager>.value(
          value: _selection,
        ),
      ],
      child: ShoppingDietaryHintsScope(
        source: _vm,
        rows: () => _vm.activeItems,
        child: _CollaborativeShoppingViewContent(
          actions: _actions,
          onToggleItem: _toggleItem,
          onAddItem: _showAddSheet,
          onDeleteSelected: _deleteSelected,
          unaddedText: _unaddedText,
          onCopyUnaddedText: _copyUnaddedText,
          onCloseUnaddedText: _closeUnaddedText,
        ),
      ),
    );
  }

  Future<void> _showAddSheet() async {
    final item = await ShoppingItemDialogs.showAddItemSheet(
      context,
      userId: _vm.currentUserId,
      lists: _vm.lists,
      savedCategoryFor: _vm.savedCategoryFor,
    );
    if (item != null && mounted) await _addItem(item);
  }

  Future<void> _addItem(UnifiedShoppingItem item) async {
    final itemName = item.name;
    final typed = _typedText(item);
    // Held for the undo: the State can move on to another list meanwhile.
    final vm = _vm;
    // P6-U05: the role can drop while the sheet is open; what was typed is
    // then kept on screen instead of written.
    if (!vm.canEdit) {
      _keepUnadded(typed);
      return;
    }

    final id = await vm.addItem(
      itemName,
      amount: item.amount,
      unit: item.unit,
      category: item.category,
      note: item.note,
    );
    if (!mounted) return;

    if (id == null) {
      _keepUnadded(typed);
      _showFailureReason();
      return;
    }
    if (_unadded.contains(typed)) setState(() => _unadded.remove(typed));
    // Add is class 1: 'La till "mjölk"' with Ångra for 7 s
    // the same as the personal list. Ångra removes
    // the row by its id, so it takes away exactly this row.
    final failure = context.l10n.shoppingItemRemoveError(itemName);
    SnackBarUtils.showUndo(
      context,
      context.l10n.shoppingItemAdded(itemName),
      onUndo: () => unawaited(_undoAdd(vm, id, failure)),
    );
  }

  /// Same feedback as the personal list's bulk delete: no dialog, one Ångra,
  /// and a failed delete keeps the selection.
  Future<void> _deleteSelected() async {
    // Held for the undo: the State can move on to another list meanwhile.
    final vm = _vm;
    final ids = {..._selection.selectedIds};
    final removed = [
      ...vm.activeItems,
      ...vm.completedItemsList,
    ].where((i) => ids.contains(i.id)).toList();
    if (removed.isEmpty) return;
    final removedMsg = context.l10n.shoppingItemsRemovedUndoMessage(
      removed.length,
    );

    final ok = await vm.removeItems([for (final i in removed) i.id]);
    if (!mounted) return;
    if (!ok) {
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.shoppingBulkRemoveFailed,
        preserved: context.l10n.shoppingBulkRemoveFailedKept,
      );
      return;
    }

    _selection.clearSelection();
    final snackBars = CapturedSnackBars.capture(context);
    final failure = context.l10n.pantryRestoreItemsFailed;
    SnackBarUtils.showUndo(
      context,
      removedMsg,
      onUndo: () => unawaited(_undoDelete(vm, removed, snackBars, failure)),
    );
  }

  Future<void> _undoDelete(
    CollaborativeShoppingViewModel vm,
    List<UnifiedShoppingItem> removed,
    CapturedSnackBars snackBars,
    String failure,
  ) async {
    if (await vm.restoreItems(removed)) return;
    snackBars.showFailure(what: failure);
  }

  Future<void> _undoAdd(
    CollaborativeShoppingViewModel vm,
    String id,
    String failure,
  ) async {
    if (await vm.removeAddedItem(id)) return;
    if (!mounted) return;
    SnackBarUtils.showFailure(context, what: failure);
  }

  Future<void> _toggleItem(String itemId) async {
    final success = await _vm.toggleItemCompletion(itemId);
    if (!mounted) return;

    if (!success) {
      _showFailureReason();
      return;
    }

    // BUT-1201: announce the new bought/un-bought state to screen readers —
    // the visual checkbox change on the row isn't reliably read on toggle.
    final nowBought = _vm.completedItemsList.any((i) => i.id == itemId);
    SemanticsService.sendAnnouncement(
      View.of(context),
      nowBought ? context.l10n.a11yItemBought : context.l10n.a11yItemUnbought,
      TextDirection.ltr,
    );
  }

  /// BUT-1722: tell the shopper WHY the edit did not land.
  ///
  /// The item-operation reason comes first and is consumed: it is the specific
  /// one ("du har inte behörighet…", "listan finns inte längre", "ingen
  /// anslutning"), and on a shared list that distinction is the whole answer.
  /// Before this it had no reader, so a refused edit produced a row that
  /// flicked back and said nothing. The ViewModel's own [error] is the
  /// load-failure fallback.
  void _showFailureReason() {
    final reason = _vm.consumeItemOperationError() ?? _vm.error;
    if (reason == null || reason.isEmpty) return;
    SnackBarUtils.showFailure(context, what: reason);
  }
}

/// Actual UI — rebuilds via `context.watch` on the State-owned VM above.
class _CollaborativeShoppingViewContent extends StatelessWidget {
  final CollaborativeShoppingActions actions;
  final ValueChanged<String> onToggleItem;
  final VoidCallback onAddItem;
  final VoidCallback onDeleteSelected;
  final String? unaddedText;
  final VoidCallback onCopyUnaddedText;
  final VoidCallback onCloseUnaddedText;

  const _CollaborativeShoppingViewContent({
    required this.actions,
    required this.onToggleItem,
    required this.onAddItem,
    required this.onDeleteSelected,
    required this.unaddedText,
    required this.onCopyUnaddedText,
    required this.onCloseUnaddedText,
  });

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<CollaborativeShoppingViewModel>();
    final selection = context.watch<ShoppingSelectionManager>();
    final selecting = selection.isSelectionMode;
    final canPop = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;

    return ButleryPage.rot(
      title: selecting
          ? context.l10n.bulkSelectedCount(selection.selectedCount)
          : viewModel.listTitle,
      titleStyle: selecting ? ButleryTopBar.selectionCountStyle : null,
      titleAction: selecting || !viewModel.hasData
          ? null
          : () => actions.showListPicker(context),
      titleActionLabel: selecting || !viewModel.hasData
          ? null
          : context.l10n.shoppingSelectList,
      leading: selecting
          ? ButleryCancelSelectionButton(
              key: const ValueKey('shopping-selection-cancel'),
              onPressed: selection.clearSelection,
            )
          : (canPop ? const ButleryBackButton() : null),
      actions: selecting
          ? [
              AppIconButton(
                key: const ValueKey('shopping-selection-delete'),
                icon: ButleryIcons.trash2,
                semanticLabel: context.l10n.commonDelete,
                onPressed: selection.selectedCount >= 1
                    ? onDeleteSelected
                    : null,
              ),
            ]
          : [
              if (viewModel.canEdit &&
                  ButlerySelectButton.shownFor(viewModel.totalItems))
                ButlerySelectButton(
                  key: const ValueKey('shopping-select-enter'),
                  underlined: true,
                  semanticLabel: context.l10n.selectionEnterShoppingItems,
                  onPressed: selection.startSelection,
                ),
              actions.buildMenu(context),
            ],
      width: PageWidth.wide,
      // A pushed page keeps the tab bar under it (B-54).
      bottomNavigationBar: LayoutScaffolds.detailBottomNav(context),
      floatingActionButton: viewModel.hasData && viewModel.canEdit && !selecting
          ? ShoppingAppBar.buildFloatingActionButton(
              context,
              onAddItem,
              busy: viewModel.isAddingItem,
              busyLabel: context.l10n.collaborativeAdding,
            )
          : null,
      body: Column(
        children: [
          LayoutComponents.offlineIndicator(),
          Expanded(child: _buildBody(context, viewModel)),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    CollaborativeShoppingViewModel viewModel,
  ) {
    return LoadingStateBuilder<dynamic>(
      isLoading: viewModel.isLoading,
      error: viewModel.error,
      data: viewModel.currentList,
      loadingMessage: context.l10n.collaborativeLoadingSharedList,
      emptyBuilder: (context) => _buildNotFoundState(context),
      builder: (context, shoppingList) => _buildListContent(context, viewModel),
      onErrorRetry: () {
        viewModel.clearError();
        viewModel.refresh();
      },
    );
  }

  Widget _buildNotFoundState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppDimensions.space16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ButleryIcon(
              ButleryIcons.shoppingCart,
              size: AppDimensions.iconSizeXl,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: AppDimensions.space32),
            Text(
              context.l10n.collaborativeListNotFound,
              style: AppTextStyles.headlineSmall,
            ),
            const SizedBox(height: AppDimensions.space8),
            Text(
              context.l10n.collaborativeListNoAccess,
              style: AppTextStyles.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppDimensions.space32),
            ActionButtons.primaryButton(
              context,
              onPressed: () => Navigator.pop(context),
              icon: ButleryIcons.arrowLeft,
              label: context.l10n.commonBack,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListContent(
    BuildContext context,
    CollaborativeShoppingViewModel viewModel,
  ) {
    final updatedByNotice = viewModel.updatedByNotice;
    return CollaborativeShoppingItems(
      viewModel: viewModel,
      selection: context.watch<ShoppingSelectionManager>(),
      onToggleItem: onToggleItem,
      onClearCompleted: viewModel.canEdit
          ? () => actions.handleMenuAction(context, 'clear_completed')
          : null,
      header: [
        CollaborativeShoppingHeader(viewModel: viewModel),
        if (updatedByNotice != null)
          CollaborativeUpdatedByNotice(
            key: const ValueKey('collaborativeShopping.updatedByNotice'),
            text: updatedByNotice,
            onDismiss: viewModel.dismissUpdatedByNotice,
          ),
        if (!viewModel.canEdit) actions.buildReadOnlySection(context),
        if (unaddedText != null)
          CollaborativeUnaddedTextNotice(
            text: unaddedText!,
            onCopy: onCopyUnaddedText,
            onClose: onCloseUnaddedText,
          ),
      ],
    );
  }
}
