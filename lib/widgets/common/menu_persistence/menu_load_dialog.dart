// lib/widgets/common/menu_persistence/menu_load_dialog.dart

import 'package:butlery/widgets/common/section_heading.dart';
import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/cards/styled_card.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/common/menu_persistence/menu_shared_with_sheet.dart';
import 'package:butlery/widgets/common/menu_persistence/own_weeks_section.dart';
import 'package:butlery/widgets/common/menu_persistence/saved_menus_sheet_header.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/own_weeks_viewmodel.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/viewmodels/menu/menu_state_manager.dart'
    show SavedMenuInfo;
import 'package:butlery/widgets/common/dialogs/confirmation_dialogs.dart';

/// Bottom sheet for loading a saved menu.
class LoadMenuBottomSheet extends StatefulWidget {
  final MenuViewModel viewModel;

  /// Unused — kept for API compatibility during cleanup.
  final ValueChanged<String>? onTemplateSelected;

  /// BUT-2522: opens a week template's preview. The sheet closes first.
  final ValueChanged<SavedMenuInfo>? onUseWeekTemplate;

  /// BUT-2522: renames a week template; true when it was saved.
  final Future<bool> Function(String menuId, String name)? onRenameWeekTemplate;

  /// Hushållet del 5a-ii: puts one of the person's own weeks on the shown
  /// week. Set, the sheet lists them under "Dina egna veckor" while the
  /// household week applies. The sheet closes first.
  final ValueChanged<WeeklyMenuPlan>? onUseOwnWeek;

  /// Tests pass one; otherwise built from the locator when [onUseOwnWeek] is set.
  final OwnWeeksViewModel? ownWeeksViewModel;

  const LoadMenuBottomSheet({
    super.key,
    required this.viewModel,
    this.onTemplateSelected,
    this.onUseWeekTemplate,
    this.onRenameWeekTemplate,
    this.onUseOwnWeek,
    this.ownWeeksViewModel,
  });

  @override
  State<LoadMenuBottomSheet> createState() => _LoadMenuBottomSheetState();
}

class _LoadMenuBottomSheetState extends State<LoadMenuBottomSheet> {
  List<dynamic> _savedMenus = [];
  bool _isLoading = false;
  bool _loadFailed = false;
  Map<String, Set<String>> _shares = const {};
  OwnWeeksViewModel? _ownWeeks;
  bool _ownsOwnWeeks = false;

  @override
  void initState() {
    super.initState();
    _loadSavedMenus();
    if (widget.onUseOwnWeek != null) {
      _ownsOwnWeeks = widget.ownWeeksViewModel == null;
      _ownWeeks = widget.ownWeeksViewModel ?? OwnWeeksViewModel.fromLocator();
      _ownWeeks!
        ..addListener(_onOwnWeeks)
        ..load();
    }
  }

  void _onOwnWeeks() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ownWeeks?.removeListener(_onOwnWeeks);
    if (_ownsOwnWeeks) _ownWeeks?.dispose();
    super.dispose();
  }

  bool get _hasOwnWeeks => _ownWeeks?.hasContent ?? false;

  bool get _ownWeeksLoading => _ownWeeks?.state == OwnWeeksState.loading;

  Future<void> _loadSavedMenus() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _loadFailed = false;
      });
    }

    try {
      // One query for every menu's marks; a failed one only hides the marks.
      final sharesFuture = widget.viewModel.getOwnMenuShares().catchError(
        (Object _) => <String, Set<String>>{},
      );
      await widget.viewModel.refreshSavedMenus();
      final shares = await sharesFuture;

      if (mounted) {
        setState(() {
          _shares = shares;
          _savedMenus = widget.viewModel.savedMenus;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadFailed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.8,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(
          AppDimensions.radiusCard,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SavedMenusSheetHeader(),

          // Saved menus content
          Flexible(
            // An empty sheet waits for the own weeks before saying so.
            child: _isLoading || (_savedMenus.isEmpty && _ownWeeksLoading)
                // The plate line says what it fetches.
                ? Center(
                    child: PlateLineMessage(
                      message: context.l10n.menuLoadingSaved,
                    ),
                  )
                : _loadFailed
                ? _buildErrorState()
                : _savedMenus.isEmpty && !_hasOwnWeeks
                ? _buildEmptyState()
                : _buildMenuList(),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState() {
    return Padding(
      padding: const EdgeInsets.all(AppDimensions.space32),
      child: StateWidget.error(
        message: context.l10n.menuListLoadFailed,
        actionLabel: context.l10n.commonRetry,
        onAction: _loadSavedMenus,
      ),
    );
  }

  Widget _buildEmptyState() {
    return Padding(
      padding: const EdgeInsets.all(AppDimensions.space32),
      child: StateWidget.empty(
        title: context.l10n.menuNoSavedMenus,
        subtitle: context.l10n.menuNoSavedMenusDescription,
        icon: ButleryIcons.folder,
        onAction: () => Navigator.pop(context),
        actionLabel: context.l10n.commonClose,
      ),
    );
  }

  bool _isTemplate(dynamic menu) =>
      menu is SavedMenuInfo && menu.isWeekTemplate;

  Widget _buildMenuList() {
    final templates = _savedMenus.where(_isTemplate).toList();
    final menus = _savedMenus.where((m) => !_isTemplate(m)).toList();
    return ListView(
      shrinkWrap: true,
      children: [
        if (_ownWeeks case final ownWeeks?)
          OwnWeeksSection(viewModel: ownWeeks, onUseWeek: _useOwnWeek),
        if (templates.isNotEmpty) ...[
          _sectionLabel(context.l10n.weekTemplateSectionMine),
          for (final template in templates)
            _buildTemplateListItem(template as SavedMenuInfo),
        ],
        if (menus.isNotEmpty && (templates.isNotEmpty || _hasOwnWeeks))
          _sectionLabel(context.l10n.weekTemplateSectionSavedMenus),
        for (final menu in menus) _buildMenuListItem(menu),
      ],
    );
  }

  Widget _sectionLabel(String label) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppDimensions.space16,
      AppDimensions.space12,
      AppDimensions.space16,
      AppDimensions.space4,
    ),
    child: SectionHeading(label),
  );

  Widget _buildTemplateListItem(SavedMenuInfo template) {
    final l = context.l10n;
    return StyledCard(
      margin: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space12,
        vertical: AppDimensions.space4,
      ),
      child: ButleryItemRow(
        leadingIcon: ButleryIcons.calendar,
        title: template.name,
        subtitle: l.weekTemplateRowSubtitle(template.templateEntries!.length),
        trailing: ButleryMenu<String>(
          semanticLabel: l.rootBarMoreActions,
          onSelected: (value) => _handleTemplateAction(template, value),
          choices: [
            if (widget.onUseWeekTemplate != null)
              ButleryMenuChoice(
                value: 'use',
                label: l.weekTemplateUse,
                icon: ButleryIcons.calendar,
              ),
            if (widget.onRenameWeekTemplate != null)
              ButleryMenuChoice(
                value: 'rename',
                label: l.weekTemplateRename,
                icon: ButleryIcons.pencil,
              ),
            ButleryMenuChoice(
              value: 'delete',
              label: l.commonDelete,
              icon: ButleryIcons.trash2,
              danger: true,
            ),
          ],
        ),
        onTap: widget.onUseWeekTemplate == null
            ? null
            : () => _useTemplate(template),
      ),
    );
  }

  void _handleTemplateAction(SavedMenuInfo template, String action) {
    switch (action) {
      case 'use':
        _useTemplate(template);
      case 'rename':
        _renameTemplate(template);
      case 'delete':
        _deleteMenuWithUndo(template);
    }
  }

  void _useOwnWeek(WeeklyMenuPlan week) {
    Navigator.pop(context);
    widget.onUseOwnWeek?.call(week);
  }

  void _useTemplate(SavedMenuInfo template) {
    Navigator.pop(context);
    widget.onUseWeekTemplate?.call(template);
  }

  Future<void> _renameTemplate(SavedMenuInfo template) async {
    final rename = widget.onRenameWeekTemplate;
    if (rename == null) return;
    final l = context.l10n;
    final name = await ConfirmationDialogs.showTextInputDialog(
      context,
      title: l.weekTemplateRenameTitle,
      initialValue: template.name,
      confirmText: l.commonSave,
      isRequired: true,
      maxLength: 50,
    );
    final trimmed = (name?.trim()).orEmpty();
    if (trimmed.isEmpty || trimmed == template.name || !mounted) return;
    final ok = await rename(template.key, trimmed);
    if (!mounted) return;
    if (!ok) {
      SnackBarUtils.showFailure(context, what: l.weekTemplateRenameFailed);
      return;
    }
    final renamed = SavedMenuInfo(
      key: template.key,
      name: trimmed,
      savedDate: template.savedDate,
      recipeCount: template.recipeCount,
      comment: template.comment,
      isOwned: template.isOwned,
      firebaseId: template.firebaseId,
      templateEntries: template.templateEntries,
    );
    setState(() {
      _savedMenus = [
        for (final m in _savedMenus) identical(m, template) ? renamed : m,
      ];
    });
  }

  Widget _buildMenuListItem(dynamic menu) {
    return StyledCard(
      margin: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space12,
        vertical: AppDimensions.space4,
      ),
      child: ButleryItemRow(
        leading: Container(
          width: AppDimensions.iconSizeXl,
          height: AppDimensions.iconSizeXl,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
          ),
          child: ButleryIcon(
            ButleryIcons.utensils,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        title: menu.name ?? context.l10n.menuUnnamed,
        subtitle: _shares.containsKey(menu.key)
            ? null
            : context.l10n.menuSavedEarlier,
        subtitleWidget: _sharedSubtitle(menu),
        trailing: ButleryMenu<String>(
          semanticLabel: context.l10n.rootBarMoreActions,
          onSelected: (value) => _handleMenuAction(menu, value),
          choices: [
            ButleryMenuChoice(
              value: 'load',
              label: context.l10n.menuLoad,
              icon: ButleryIcons.download,
            ),
            ButleryMenuChoice(
              value: 'delete',
              label: context.l10n.commonDelete,
              icon: ButleryIcons.trash2,
              danger: true,
            ),
          ],
        ),
        onTap: () => _loadMenu(menu),
      ),
    );
  }

  Widget? _sharedSubtitle(dynamic menu) {
    final recipients = _shares[menu.key as String];
    if (recipients == null) return null;
    final line = PressFill(
      surface: PressSurface.raised,
      child: InkWell(
        onTap: () => showMenuSharedWithSheet(
          context,
          viewModel: widget.viewModel,
          menuName: (menu.name as String?) ?? context.l10n.menuUnnamed,
          recipientIds: recipients,
        ),
        child: const Padding(
          padding: EdgeInsets.only(top: AppDimensions.space4),
          child: MenuSharedWithLine(),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.menuSavedEarlier,
          style: AppTextStyles.bodySmall.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        line,
      ],
    );
  }

  void _handleMenuAction(dynamic menu, String action) {
    switch (action) {
      case 'load':
        _loadMenu(menu);
        break;
      case 'delete':
        _deleteMenuWithUndo(menu);
        break;
    }
  }

  Future<void> _loadMenu(dynamic menu) async {
    try {
      final success = await widget.viewModel.loadSavedMenu(menu.key);

      if (mounted) {
        Navigator.pop(context);
        if (success) {
          SnackBarUtils.showSuccess(
            context,
            context.l10n.menuLoadedSuccess((menu.name as String?).orEmpty()),
          );
        } else {
          SnackBarUtils.showFailure(
            context,
            what: widget.viewModel.error ?? context.l10n.menuLoadFailed,
          );
        }
      }
    } catch (e) {
      if (mounted) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.errorLoadingWithDetails(
            SnackBarUtils.userFriendlyMessage(context, e),
          ),
        );
      }
    }
  }

  // BUT-2145: deleting a saved menu is class 1:
  // it happens at once with seven seconds of Ångra, no confirmation dialog.
  // The delete commits only when the snackbar closes without Ångra.
  void _deleteMenuWithUndo(dynamic menu) {
    final index = _savedMenus.indexOf(menu);
    if (index < 0) return;
    // A copy: savedMenus hands out an unmodifiable list.
    setState(() => _savedMenus = [..._savedMenus]..removeAt(index));

    void restore() {
      if (!mounted || _savedMenus.contains(menu)) return;
      setState(() {
        _savedMenus = [..._savedMenus]
          ..insert(index.clamp(0, _savedMenus.length), menu);
      });
    }

    // The sheet may be closed before the delete commits; the root navigator
    // outlives it, so a failure still reaches the user.
    final rootContext = Navigator.of(context, rootNavigator: true).context;
    SnackBarUtils.showUndoDeferred(
      context,
      context.l10n.menuDeletedSuccess((menu.name as String?).orEmpty()),
      onUndo: restore,
      onCommit: () async {
        final success = await widget.viewModel.deleteSavedMenu(menu.key);
        if (success) return;
        final target = mounted ? context : rootContext;
        if (!target.mounted) return;
        restore();
        SnackBarUtils.showFailure(
          target,
          what: widget.viewModel.error ?? target.l10n.menuDeleteFailed,
        );
      },
    );
  }
}
