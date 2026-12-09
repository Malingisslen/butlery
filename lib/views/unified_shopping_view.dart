/// Unified shopping view with facade pattern delegation for list management, item operations, and collaborative features.
/// Implements MVVM architecture with Swedish localization and component-based UI (AppBar, Header, Content, Dialogs).

// lib/views/unified_shopping_view.dart

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/dialogs/dialog_cancel_button.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:provider/provider.dart';

// ViewModel integration for shopping state management
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/viewmodels/shopping/shopping_selection_manager.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/butlery_control_focus.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';

// Theme and utility components
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/layout_components.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';

// Core services and dependency injection
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/share_service.dart';

// Focused shopping components implementing facade pattern
import 'package:butlery/widgets/shopping/shopping_template_browser.dart';
import 'package:butlery/views/unified_shopping/widgets/order_suggestion_banner.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_app_bar.dart';
import 'package:butlery/views/unified_shopping/widgets/list_invitations_section.dart';
import 'package:butlery/views/social/collaborative_shopping/collaborative_shopping_notices.dart';
import 'package:butlery/views/unified_shopping/widgets/list_picker_sheet.dart';
import 'package:butlery/views/unified_shopping/widgets/week_list_follow_notice_bar.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_list_content.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_lists_pane.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_dialogs.dart';
import 'package:butlery/views/unified_shopping/widgets/store_bar.dart';
import 'package:butlery/views/unified_shopping/widgets/category_order_sheet.dart';
import 'package:butlery/views/unified_shopping/widgets/restore_items_sheet.dart';

// The canonical top bar
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';

// Pantry sub-tab
import 'package:butlery/viewmodels/pantry/pantry_selection_manager.dart';
import 'package:butlery/viewmodels/pantry/pantry_viewmodel.dart';
import 'package:butlery/views/pantry/pantry_view.dart';
import 'package:butlery/widgets/shopping/shopping_dietary_hints_scope.dart';

/// Shopping list management view using facade pattern architecture.
class UnifiedShoppingView extends StatefulWidget {
  const UnifiedShoppingView({super.key});

  @override
  State<UnifiedShoppingView> createState() => _UnifiedShoppingViewState();
}

class _UnifiedShoppingViewState extends State<UnifiedShoppingView>
    with TickerProviderStateMixin {
  late UnifiedShoppingViewModel _viewModel;
  // BUT-948: view-local multi-select state for the shopping list.
  final ShoppingSelectionManager _selection = ShoppingSelectionManager();
  late TabController _tabController;
  int _currentTabIndex = 0;
  // Delay instantiating PantryView until the user first visits the tab,
  // so pantry data isn't loaded for users who only use shopping lists.
  bool _pantryTabVisited = false;
  // P5-U31: the pantry tab's "Välj" and selection counter sit in this
  // view's own top bar, never in the shell's, so the
  // view holds the pantry's rows and selection. Created on the first visit.
  PantryViewModel? _pantryViewModel;
  final PantrySelectionManager _pantrySelection = PantrySelectionManager();

  @override
  void initState() {
    super.initState();
    _viewModel = ServiceLocator.get<UnifiedShoppingViewModel>();
    _viewModel.addListener(_onViewModelChanged);
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (_tabController.indexIsChanging) return;
      if (_currentTabIndex != _tabController.index) {
        setState(() {
          _currentTabIndex = _tabController.index;
          if (_currentTabIndex == 1) {
            _pantryTabVisited = true;
            _pantryViewModel ??= ServiceLocator.get<PantryViewModel>();
          }
        });
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _viewModel.initialize();
    });
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: _viewModel),
        ChangeNotifierProvider.value(value: _selection),
      ],
      child: ShoppingDietaryHintsScope(
        source: _viewModel,
        rows: () => _viewModel.items,
        child: Consumer<UnifiedShoppingViewModel>(
          builder: (context, viewModel, child) => ListenableBuilder(
            listenable: Listenable.merge([
              _pantrySelection,
              ?_pantryViewModel,
            ]),
            builder: (context, _) => _buildScaffold(context, viewModel),
          ),
        ),
      ),
    );
  }

  Widget _buildScaffold(
    BuildContext context,
    UnifiedShoppingViewModel viewModel,
  ) {
    final itemCount = viewModel.activeList?.items.length ?? 0;
    final boughtCount =
        viewModel.activeList?.items.where((item) => item.bought).length ?? 0;

    final isShoppingTab = _currentTabIndex == 0;
    final selection = context.watch<ShoppingSelectionManager>();
    final inSelection = isShoppingTab && selection.isSelectionMode;
    // P5-U31
    // "Välj" in this view's own bar for the tab in
    // view, shown from two rows. In selection mode the counter
    // replaces the title and Avbryt stands on the left, and the bar
    // keeps its height: the line under the title stays, and Avbryt's
    // 48 dp hitbox takes the place of the 48 dp actions.
    final pantryInSelection =
        !isShoppingTab && _pantrySelection.isSelectionMode;
    final selecting = inSelection || pantryInSelection;
    final selectedCount = isShoppingTab
        ? selection.selectedCount
        : _pantrySelection.selectedCount;
    final selectableRows = isShoppingTab
        ? itemCount
        : (_pantryViewModel?.items.length ?? 0);

    final activeList = viewModel.activeList;
    final String? countLine = !isShoppingTab || activeList == null
        ? null
        : itemCount == 0
        ? context.l10n.shoppingRootLineEmptyShort
        : context.l10n.shoppingRootLineShort(boughtCount, itemCount);
    // "Listan är rubriken" (Malin 2026-12-07): the open list's name is the
    // bar's title and opens the lists; the count line and bar sit under it.
    final listIsTitle = isShoppingTab && !selecting && activeList != null;

    final titleStyle = selecting ? ButleryTopBar.selectionCountStyle : null;
    final Widget? leading = selecting
        ? ButleryCancelSelectionButton(
            key: const ValueKey('shopping-selection-cancel'),
            onPressed: isShoppingTab
                ? selection.clearSelection
                : _pantrySelection.clearSelection,
          )
        : null;
    // Välj B (Malin 2026-12-07): one bar on top while selecting, with the
    // cancel cross, the count and the delete; no bar at the bottom. The pantry
    // keeps its own bulk bar.
    final actions = selecting
        ? <Widget>[
            if (inSelection)
              AppIconButton(
                key: const ValueKey('shopping-selection-delete'),
                icon: ButleryIcons.trash2,
                semanticLabel: context.l10n.commonDelete,
                onPressed: selection.selectedCount >= 1
                    ? () => _deleteSelectedShopping(selection)
                    : null,
              ),
          ]
        : [
            if (ButlerySelectButton.shownFor(selectableRows))
              ButlerySelectButton(
                key: const ValueKey('shopping-select-enter'),
                semanticLabel: isShoppingTab
                    ? context.l10n.selectionEnterShoppingItems
                    : context.l10n.selectionEnterPantryItems,
                onPressed: isShoppingTab
                    ? selection.startSelection
                    : _pantrySelection.startSelection,
              ),
            if (isShoppingTab)
              ...ShoppingAppBar.buildHeaderActions(
                context,
                viewModel,
                _showCreateListDialog,
                _showShoppingShareDialog,
                _shareListExternally,
                () => _showSharingStatus(viewModel),
                onBrowseTemplates: _showTemplateBrowser,
                onSortCategories: () => _showCategoryOrderSheet(viewModel),
                onUncheckAll: () => _uncheckAllItems(viewModel),
                onRestoreItems: () =>
                    RestoreItemsSheet.show(context, viewModel),
                onClearBought: () =>
                    _clearBoughtItemsWithConfirmation(viewModel),
                onRenameList: () => _showRenameListDialog(viewModel),
                onConvertList: _canConvertActiveList(viewModel)
                    ? () => _convertActiveList(viewModel)
                    : null,
                onDeleteList: () => _showDeleteListConfirmation(viewModel),
              ),
          ];
    final twoPanes = useDetailPane(MediaQuery.sizeOf(context));

    // BUT-948: the add FAB gives way to the bulk-action bar while
    // selecting.
    // "Lägg till vara" is the list's one saffron action. An empty
    // list carries its own actions in the body, with "Från
    // veckomenyn" as the hero, so the button steps aside there
    // (#tominkop).
    final fab = isShoppingTab && !inSelection && viewModel.hasItems
        ? ShoppingAppBar.buildFloatingActionButton(context, _showAddItemDialog)
        : null;

    if (!twoPanes) {
      return ButleryPage.rot(
        title: selecting
            ? context.l10n.bulkSelectedCount(selectedCount)
            : listIsTitle
            ? activeList.name
            : context.l10n.shoppingRootTitle,
        titleStyle: titleStyle,
        titleAction: listIsTitle ? () => _showListPicker(viewModel) : null,
        titleActionLabel: listIsTitle ? context.l10n.shoppingSelectList : null,
        progress: listIsTitle && itemCount > 0 ? boughtCount / itemCount : null,
        secondaryLine: countLine,
        secondaryLineIsLive: !selecting,
        leading: leading,
        actions: actions,
        width: PageWidth.wide,
        floatingActionButton: fab,
        body: Column(
          children: [
            _buildTabBar(context),
            Expanded(child: _buildTabViews(context, viewModel)),
          ],
        ),
      );
    }

    // BUT-723: beside the list of lists the bar belongs to the right side,
    // so on a tablet in landscape each side draws its own.
    return Scaffold(
      body: _buildTwoPanes(
        context,
        viewModel,
        title: selecting
            ? context.l10n.bulkSelectedCount(selectedCount)
            : isShoppingTab
            ? (activeList?.name ?? context.l10n.shoppingRootTitle)
            : context.l10n.shoppingTabPantry,
        titleStyle: titleStyle,
        leading: leading,
        actions: actions,
        floatingActionButton: fab,
      ),
    );
  }

  /// Material's own horizontal label padding on a tab.
  static const double _tabLabelPadding = AppDimensions.space16 * 2;

  Widget _buildTabBar(BuildContext context) {
    final names = [
      context.l10n.shoppingTabLists,
      context.l10n.shoppingTabPantry,
    ];
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: LayoutBuilder(
        builder: (context, constraints) => TabBar(
          controller: _tabController,
          // Large text: tabs that cannot each hold their widest word at half
          // the width take their own width and scroll, instead of clipping.
          isScrollable:
              widestWord(
                    context,
                    names,
                    Theme.of(context).tabBarTheme.labelStyle ??
                        AppTextStyles.tabText,
                  ) +
                  _tabLabelPadding >
              constraints.maxWidth / names.length,
          tabs: [
            ButleryTab(
              icon: const ButleryIcon(ButleryIcons.shoppingCart),
              text: names[0],
            ),
            ButleryTab(
              icon: const ButleryIcon(ButleryIcons.refrigerator),
              text: names[1],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabViews(
    BuildContext context,
    UnifiedShoppingViewModel viewModel,
  ) {
    return TabBarView(
      controller: _tabController,
      children: [
        _buildShoppingTab(context, viewModel),
        _pantryTabVisited
            ? PantryView(
                viewModel: _pantryViewModel,
                selection: _pantrySelection,
              )
            : const SizedBox.shrink(),
      ],
    );
  }

  /// BUT-723: the lists on the left and the active list, or the pantry, on
  /// the right, under a bar that carries what the root bar carries on a phone.
  Widget _buildTwoPanes(
    BuildContext context,
    UnifiedShoppingViewModel viewModel, {
    required String title,
    required TextStyle? titleStyle,
    required Widget? leading,
    required List<Widget> actions,
    required Widget? floatingActionButton,
  }) {
    return ShoppingTwoPanes(
      floatingActionButton: floatingActionButton,
      lists: ShoppingListsPane(
        viewModel: viewModel,
        bar: ButleryTopBar.rot(
          title: context.l10n.shoppingRootTitle,
          secondaryLine: context.l10n.shoppingListsCount(
            viewModel.lists.length,
          ),
        ),
        tabBar: _buildTabBar(context),
        showLists: _currentTabIndex == 0,
        // A selection names rows of the list it was made in.
        onPickList: (listId) {
          _selection.clearSelection();
          viewModel.setActiveList(listId);
        },
        onCreateList: _showCreateListDialog,
      ),
      bar: ButleryTopBar.undersida(
        title: title,
        titleStyle: titleStyle,
        accentRule: false,
        implyBack: false,
        leading: leading,
        actions: actions,
      ),
      detail: _buildTabViews(context, viewModel),
    );
  }

  Widget _buildShoppingTab(
    BuildContext context,
    UnifiedShoppingViewModel viewModel,
  ) {
    return ButleryPageBody(
      width: PageWidth.wide,
      child: Column(
        children: [
          if (!viewModel.isOnline) LayoutComponents.offlineIndicator(),
          const ListInvitationsSection(),
          if (viewModel.updatedByNotice != null)
            CollaborativeUpdatedByNotice(
              key: const ValueKey('unifiedShopping.updatedByNotice'),
              text: viewModel.updatedByNotice!,
              onDismiss: viewModel.dismissUpdatedByNotice,
            ),
          WeekListFollowNoticeBar(
            listId: _currentTabIndex == 0 ? viewModel.activeList?.id : null,
            canUndo: viewModel.isOnline,
          ),
          ShoppingStoreBar(viewModel: viewModel),
          OrderSuggestionBanner(viewModel: viewModel),
          Expanded(
            child: ShoppingListContent.build(
              context,
              viewModel,
              _onItemTap,
              _onEditItem,
              _onDeleteItem,
              _showCreateListDialog,
              _showAddItemDialog,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _onItemTap(UnifiedShoppingItem item) async {
    // A fresh check-off is a false→true transition. Capture intent BEFORE the
    // toggle so the one-time prompt only fires on a genuine check-off, not on
    // un-checking (BUT-1306).
    final isFreshCheckoff = !item.bought;
    final shouldPrompt =
        isFreshCheckoff && _viewModel.shouldShowFirstCheckoffPrompt;

    final success = await _viewModel.toggleItemBought(item.id);

    if (!success) {
      // BUT-1696: the tick has just un-ticked itself on screen. On a shared
      // list "did that work?" is the whole question, so say which of the three
      // things happened — denied, list gone, or no connection — instead of
      // letting the checkbox answer silently.
      //
      // Consume BEFORE the mounted check: the read is what clears the reason, so
      // navigating away mid-tick must not leave it for the next reader.
      final reason = _viewModel.consumeMutationError();
      if (!mounted) return;
      _showErrorSnackBar(
        reason ?? context.l10n.shoppingCouldNotUpdateItem(item.name),
      );
      return;
    }

    if (shouldPrompt && mounted) {
      await _maybeShowFirstCheckoffPrompt(item.id);
    }
  }

  /// BUT-1306: one-time dialog offered on the user's first shopping check-off
  /// when the auto-add preference is still unset. Marking it prompted (whatever
  /// the answer) ensures it never re-nags across sessions/devices. [itemId] is
  /// the row whose tick opened it, which "Ja" also puts in the pantry.
  Future<void> _maybeShowFirstCheckoffPrompt(String itemId) async {
    final enable = await showButleryDialog<bool>(
      context: context,
      builder: (ctx) => ButleryDialog(
        title: ctx.l10n.pantryAutoAddPromptTitle,
        message: ctx.l10n.pantryAutoAddPromptBody,
        actions: [
          DialogCancelButton(
            label: ctx.l10n.pantryAutoAddPromptDecline,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          ButleryDialogPrimary(
            label: ctx.l10n.pantryAutoAddPromptEnable,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );

    // Record that the prompt was shown regardless of the choice.
    await _viewModel.markPantryAutoAddPrompted();
    if (enable == true) {
      await _viewModel.acceptPantryAutoAdd(itemId);
    }
  }

  /// Show edit dialog for item.
  /// and user feedback through dialog management and ViewModel integration with
  /// success and error handling coordination.
  /// **Item Editing Features:**
  /// - Dialog-based editing with form validation and user-friendly interface
  /// - Comprehensive validation with Swedish localized error messages
  /// - Success and error feedback with snackbar integration and user guidance
  Future<void> _onEditItem(UnifiedShoppingItem item) async {
    await ShoppingDialogs.showEditItemDialog(
      context,
      item,
      _viewModel,
      _showErrorSnackBar,
    );
  }

  /// Advanced item deletion with confirmation and collaborative synchronization coordination.
  /// [item] Shopping item for deletion and synchronization coordination
  /// Handles item deletion events enabling comprehensive item removal, collaborative synchronization,
  /// and user feedback through ViewModel integration with success and error handling coordination.
  /// **Item Deletion Features:**
  /// - Comprehensive item removal with collaborative synchronization and state management
  /// - Success and error feedback with Swedish localized messages and user guidance
  /// - Collaborative coordination with real-time synchronization and multi-user support
  Future<void> _onDeleteItem(UnifiedShoppingItem item) async {
    final removedMsg = context.l10n.shoppingItemRemoved(item.name);
    final errorMsg = context.l10n.shoppingItemRemoveError(item.name);

    final success = await _viewModel.removeItemFromActiveList(item.id);
    if (!success) {
      _showErrorSnackBar(errorMsg);
      return;
    }

    if (!mounted) return;

    SnackBarUtils.showUndo(
      context,
      removedMsg,
      onUndo: () {
        _viewModel.addItemToActiveList(
          name: item.name,
          amount: item.amount,
          unit: item.unit,
          category: item.category,
          note: item.note,
          estimatedPrice: item.estimatedPrice,
          priority: item.priority,
        );
      },
    );
  }

  /// BUT-948: bulk delete the selected items with a single undo snackbar.
  /// Captures the removed items + strings before the await so undo can re-add
  /// them; a failed delete keeps the selection and says so instead of offering undo.
  Future<void> _deleteSelectedShopping(
    ShoppingSelectionManager selection,
  ) async {
    // Explicit snapshot copy: decouple from the manager's set so clearSelection
    // below can't affect the ids we're about to delete.
    final ids = {...selection.selectedIds};
    if (ids.isEmpty) return;
    final removed = _viewModel.items.where((i) => ids.contains(i.id)).toList();
    // Items may have vanished via real-time sync between selecting and deleting.
    if (removed.isEmpty) return;
    final removedMsg = context.l10n.shoppingItemsRemovedUndoMessage(
      removed.length,
    );

    final ok = await _viewModel.bulkRemoveItems(ids);
    if (!mounted) return;
    if (!ok) {
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.shoppingBulkRemoveFailed,
        preserved: context.l10n.shoppingBulkRemoveFailedKept,
      );
      return;
    }

    selection.clearSelection();
    SnackBarUtils.showUndo(
      context,
      removedMsg,
      onUndo: () => _viewModel.restoreItems(removed),
    );
  }

  /// Comprehensive item addition dialog with form validation and user feedback coordination.
  /// Presents item addition dialog enabling comprehensive item creation, validation,
  /// and user feedback through dialog management and ViewModel integration with
  /// success and error handling coordination.
  /// **Item Addition Features:**
  /// - Dialog-based item creation with comprehensive form validation and user interface
  /// - Swedish localized validation messages and user guidance
  /// - Success and error feedback with snackbar integration and user experience optimization
  Future<void> _showAddItemDialog() async {
    await ShoppingDialogs.showAddItemDialog(
      context,
      _viewModel,
      _showErrorSnackBar,
    );
  }

  /// Advanced shopping list sharing dialog with collaborative features and friend selection coordination.
  /// Presents shopping sharing dialog enabling collaborative shopping list sharing,
  /// friend selection, and comprehensive sharing functionality through dialog management
  /// and ViewModel integration with social feature coordination.
  /// **Shopping Sharing Features:**
  /// - Collaborative sharing with friend selection and permission management
  /// - Social integration with sharing status tracking and delivery coordination
  /// - Comprehensive sharing options with real-time collaboration and synchronization
  Future<void> _showShoppingShareDialog() async {
    await ShoppingDialogs.showShareDialog(context, _viewModel);
  }

  /// External shopping list sharing with system integration and content distribution coordination.
  /// Handles external sharing functionality enabling system share dialog presentation,
  /// content formatting, and platform integration through ShareService coordination
  /// with comprehensive sharing functionality and user experience optimization.
  /// **External Sharing Features:**
  /// - System share dialog integration with platform-specific sharing capabilities
  /// - Content formatting with readable shopping list presentation and user-friendly format
  /// - Platform integration with comprehensive sharing options and distribution coordination
  void _shareListExternally() {
    if (_viewModel.activeList == null) return;

    final shareService = ServiceLocator.get<ShareService>();
    shareService.shareShoppingList(_viewModel.items);
  }

  /// Comprehensive sharing status dialog with collaborative information and permission coordination.
  /// [viewModel] UnifiedShoppingViewModel instance for sharing status access and management
  /// Presents sharing status dialog enabling collaborative status display,
  /// member permissions, and comprehensive sharing management through
  /// dialog presentation and ViewModel integration.
  /// **Sharing Status Features:**
  /// - Collaborative sharing status with member information and permission level tracking
  /// - Real-time sharing information with member activity and permission management display
  /// - Permission management with user roles and collaborative coordination
  Future<void> _showSharingStatus(UnifiedShoppingViewModel viewModel) async {
    await ShoppingDialogs.showSharingStatus(context, viewModel);
  }

  Future<void> _showListPicker(UnifiedShoppingViewModel viewModel) {
    return ShoppingListPickerSheet.show(
      context,
      viewModel,
      onCreateList: _showCreateListDialog,
      onPicked: (listId) {
        _selection.clearSelection();
        viewModel.setActiveList(listId);
      },
    );
  }

  /// Advanced shopping list creation dialog with validation and collaborative setup coordination.
  /// Presents list creation dialog enabling comprehensive shopping list creation,
  /// validation, and collaborative setup through dialog management and ViewModel
  /// integration with success feedback and user experience optimization.
  /// **List Creation Features:**
  /// - Comprehensive list creation with form validation and Swedish localized interface
  /// - Collaborative setup with sharing options and participant management
  /// - Success feedback with user guidance and list management coordination
  Future<void> _showCreateListDialog() async {
    await ShoppingDialogs.showCreateListDialog(
      context,
      _viewModel,
      _showSuccessSnackBar,
      _showErrorSnackBar,
    );
  }

  Future<void> _showTemplateBrowser() async {
    await showShoppingTemplateBrowser(
      context,
      onTemplateSelected: (templateId) async {
        final successMsg = context.l10n.shoppingTemplateCreated;
        try {
          await _viewModel.createListFromTemplate(templateId);
          if (mounted) {
            _showSuccessSnackBar(successMsg);
          }
        } catch (e) {
          if (mounted) {
            SnackBarUtils.showUserFriendlyError(
              context,
              e,
              contextAction: context.l10n.shoppingCreateFromTemplate,
            );
          }
        }
      },
    );
  }

  /// Comprehensive completed items clearing with confirmation and collaborative synchronization coordination.
  /// [viewModel] UnifiedShoppingViewModel instance for completed items management and synchronization
  /// Handles completed items clearing with confirmation dialog, collaborative synchronization,
  /// and user feedback through dialog management and ViewModel integration with
  /// comprehensive bulk operation coordination.
  /// **Completed Items Clearing Features:**
  /// - Confirmation dialog with user safety and operation preview
  /// - Collaborative synchronization with real-time updates and multi-user coordination
  /// - Success feedback with operation summary and user experience optimization
  Future<void> _clearBoughtItemsWithConfirmation(
    UnifiedShoppingViewModel viewModel,
  ) async {
    await ShoppingDialogs.showClearCompletedConfirmation(
      context,
      viewModel,
      _showSuccessSnackBar,
      _showErrorSnackBar,
    );
  }

  /// Advanced bulk item unchecking with collaborative synchronization and user feedback coordination.
  /// [viewModel] UnifiedShoppingViewModel instance for bulk operation management and synchronization
  /// Handles bulk item unchecking enabling comprehensive status reset, collaborative synchronization,
  /// and user feedback through ViewModel integration with bulk operation management
  /// and Swedish localized success messaging.
  /// **Bulk Unchecking Features:**
  /// - Comprehensive status reset with all items unchecking and state synchronization
  /// - Collaborative coordination with real-time synchronization and multi-user support
  /// - Success feedback with Swedish localized messaging and user experience optimization
  Future<void> _uncheckAllItems(UnifiedShoppingViewModel viewModel) async {
    final msg = context.l10n.shoppingAllUnchecked;
    final success = await viewModel.uncheckAllItems();

    if (!success) {
      // BUT-1696/BUT-1697: same defect class as the single checkbox in
      // [_onItemTap]. The module rolls every row back on failure, so a
      // green "Alla avmarkerade" here would contradict what the user sees.
      // Consumed before the mounted check so an early return can't strand the
      // reason for whoever reads next.
      final reason = viewModel.consumeMutationError();
      if (!mounted) return;
      // The fallback is cause-NEUTRAL on purpose: every path that knows why now
      // reports a reason, so a message left here would be asserting a cause
      // nobody established. Telling a shopper with four bars that their
      // connection is broken is its own bug (BUT-1696).
      _showErrorSnackBar(reason ?? context.l10n.errorGeneric);
      return;
    }

    if (!mounted) return;
    _showSuccessSnackBar(msg);
  }

  /// Show rename list dialog with text input and validation
  Future<void> _showRenameListDialog(UnifiedShoppingViewModel viewModel) async {
    final activeList = viewModel.activeList;
    if (activeList == null) {
      _showErrorSnackBar(context.l10n.shoppingNoListForRename);
      return;
    }

    await ShoppingDialogs.showRenameListDialog(
      context,
      activeList,
      viewModel,
      _showSuccessSnackBar,
      _showErrorSnackBar,
    );
  }

  /// Show delete list confirmation dialog with item count warning
  Future<void> _showDeleteListConfirmation(
    UnifiedShoppingViewModel viewModel,
  ) async {
    final activeList = viewModel.activeList;
    if (activeList == null) {
      _showErrorSnackBar(context.l10n.shoppingNoListForDelete);
      return;
    }

    await ShoppingDialogs.showDeleteListConfirmationDialog(
      context,
      activeList,
      viewModel,
      _showSuccessSnackBar,
      _showErrorSnackBar,
    );
  }

  /// Whether the current user can convert the active list.
  /// Personal lists owned by the user can become collaborative.
  /// Collaborative lists owned by the user can become personal.
  bool _canConvertActiveList(UnifiedShoppingViewModel viewModel) {
    final list = viewModel.activeList;
    if (list == null) return false;
    final currentUserId = viewModel.currentUserId;
    if (currentUserId == null) return false;
    // Only owner can convert
    if (list.ownerId != currentUserId) return false;
    // Templates cannot be converted
    if (list.type == ListType.template) return false;
    return true;
  }

  /// Dispatches to the appropriate conversion dialog based on current list type
  Future<void> _convertActiveList(UnifiedShoppingViewModel viewModel) async {
    final list = viewModel.activeList;
    if (list == null) return;

    if (list.isPersonal) {
      await ShoppingDialogs.showConvertToCollaborativeDialog(
        context,
        list,
        _showSuccessSnackBar,
        _showErrorSnackBar,
      );
      // Reload lists after conversion
      await viewModel.loadLists();
    } else if (list.isCollaborative) {
      await ShoppingDialogs.showConvertToPersonalDialog(
        context,
        list,
        _showSuccessSnackBar,
        _showErrorSnackBar,
      );
      // Reload lists after conversion
      await viewModel.loadLists();
    }
  }

  void _showErrorSnackBar(String message) {
    SnackBarUtils.showFailure(context, what: message);
  }

  void _showSuccessSnackBar(String message) {
    SnackBarUtils.showSuccess(context, message);
  }

  void _showCategoryOrderSheet(UnifiedShoppingViewModel viewModel) {
    CategoryOrderSheet.show(
      context,
      title: viewModel.activeStore == null
          ? null
          : context.l10n.shoppingStoreOrderTitle(viewModel.activeStore!.name),
      storeName: viewModel.activeStore?.name,
      currentOrder: viewModel.categoryOrder,
      onSave: (order) async {
        await viewModel.saveCategoryOrder(order);
      },
      onReset: () async {
        await viewModel.resetListCategoryOrder();
      },
    );
  }

  void _onViewModelChanged() {
    final name = _viewModel.consumePantryAddError();
    if (name == null || !mounted) return;
    _showErrorSnackBar(context.l10n.shoppingPantryAddFailed(name));
  }

  /// Comprehensive resource disposal with proper lifecycle management and cleanup coordination.
  /// Performs complete resource cleanup preventing memory leaks and ensuring proper
  /// lifecycle management through systematic disposal of state resources, event handlers,
  /// and ViewModel references with comprehensive cleanup coordination.
  /// **Disposal Features:**
  /// - State resource cleanup with proper lifecycle management
  /// - Memory leak prevention with comprehensive resource disposal
  /// - Event handler cleanup with proper subscription management
  @override
  void dispose() {
    _viewModel.removeListener(_onViewModelChanged);
    _selection.dispose();
    _pantrySelection.dispose();
    _pantryViewModel?.dispose();
    _tabController.dispose();
    super.dispose();
  }
}
