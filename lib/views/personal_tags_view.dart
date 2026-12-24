/// Full-screen view for managing personal tags and automation rules.
///
/// Tags are rows grouped in sections; a tag's own actions live on its page
/// (TagDetailView). Dialogs live in [PersonalTagDialogs], rows in
/// personal_tag_widgets.
library;

import 'package:butlery/services/search/typo_search.dart';
import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/layout_components.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/tagging/personal_tag.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tags/personal_tag_selection_manager.dart';
import 'package:butlery/widgets/common/butlery_search_box.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/layout_containers.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/tagging/personal_tags_partial_outcome.dart';
import 'package:butlery/widgets/tagging/unused_tags_page.dart';
import 'package:butlery/views/personal_tags/personal_tag_dialogs.dart';
import 'package:butlery/views/personal_tags/personal_tag_widgets.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/list/butlery_list_sheet.dart';

/// Sort order for personal tags.
enum TagSortOrder { byName, byUsage, byRuleCount }

/// Full-screen view for managing personal tags.
class PersonalTagsView extends StatefulWidget {
  const PersonalTagsView({this.backTo, super.key});

  /// Where Back leads, given only by the Mer row; the recipe list, recipe
  /// page and tag picker that also open this page leave it null.
  final String? backTo;

  @override
  State<PersonalTagsView> createState() => _PersonalTagsViewState();
}

class _PersonalTagsViewState extends State<PersonalTagsView> {
  // BUT-1185: selection manager is view-local UI state — created and disposed
  // here (not DI-registered) per views/CLAUDE.md.
  final PersonalTagSelectionManager _selectionManager =
      PersonalTagSelectionManager();

  @override
  void dispose() {
    _selectionManager.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<PersonalTagViewModel>.value(
          value: ServiceLocator.get<PersonalTagViewModel>(),
        ),
        ChangeNotifierProvider<PersonalTagSelectionManager>.value(
          value: _selectionManager,
        ),
      ],
      child: _PersonalTagsViewContent(backTo: widget.backTo),
    );
  }
}

class _PersonalTagsViewContent extends StatefulWidget {
  const _PersonalTagsViewContent({required this.backTo});

  final String? backTo;

  @override
  State<_PersonalTagsViewContent> createState() =>
      _PersonalTagsViewContentState();
}

class _PersonalTagsViewContentState extends State<_PersonalTagsViewContent> {
  TagSortOrder _sortOrder = TagSortOrder.byUsage;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  /// Cached sorted tags per group key (null = ungrouped)
  final Map<String?, List<PersonalTag>> _sortedTagsCache = {};
  TagSortOrder? _lastSortOrder;
  int _lastTagHash = 0;

  @override
  void initState() {
    super.initState();
    _invalidateSortCache();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final viewModel = context.read<PersonalTagViewModel>();
      if (viewModel.hasTags && !viewModel.isLoadingStats) {
        viewModel.loadTagStatistics();
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _invalidateSortCache() {
    _sortedTagsCache.clear();
  }

  int _computeTagHash(List<PersonalTag> tags) => Object.hashAll(
    tags.map((t) => Object.hash(t.id, t.name, t.groupId, t.sortOrder)),
  );

  List<PersonalTag> _sortTags(
    List<PersonalTag> tags,
    PersonalTagViewModel vm,
    String? groupId,
  ) {
    final currentHash = _computeTagHash(vm.tags);
    if (_lastSortOrder != _sortOrder || currentHash != _lastTagHash) {
      _invalidateSortCache();
      _lastSortOrder = _sortOrder;
      _lastTagHash = currentHash;
    }

    final cached = _sortedTagsCache[groupId];
    if (cached != null) return cached;

    final sorted = List<PersonalTag>.from(tags);
    switch (_sortOrder) {
      case TagSortOrder.byName:
        sorted.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
      case TagSortOrder.byUsage:
        sorted.sort((a, b) {
          final aCount = vm.getUsageCount(a.name);
          final bCount = vm.getUsageCount(b.name);
          return bCount.compareTo(aCount);
        });
      case TagSortOrder.byRuleCount:
        sorted.sort((a, b) {
          final aRules = a.rules.where((r) => r.isEnabled).length;
          final bRules = b.rules.where((r) => r.isEnabled).length;
          return bRules.compareTo(aRules);
        });
    }
    _sortedTagsCache[groupId] = sorted;
    return sorted;
  }

  @override
  Widget build(BuildContext context) {
    final selection = context.watch<PersonalTagSelectionManager>();
    final selecting = selection.isSelectionMode;
    final hasTags = context.watch<PersonalTagViewModel>().hasTags;
    final page = selecting
        ? _selectionBarParts(context, selection)
        : _defaultBarParts(context);
    return ButleryPage.undersida(
      title: page.title,
      backTo: selecting ? null : widget.backTo,
      leading: page.leading,
      titleStyle: page.titleStyle,
      actions: page.actions,
      bottomNavigationBar: selecting || !hasTags
          ? null
          : BottomActionContainer(
              child: FormButton(
                key: const ValueKey('personal-tags-create'),
                label: context.l10n.personalTagNewTag,
                icon: ButleryIcons.plus,
                expand: true,
                onPressed: () => _showCreateSheet(context),
              ),
            ),
      body: FocusTraversalGroup(
        child: Column(
          children: [
            LayoutComponents.offlineIndicator(),
            if (hasTags) _buildSearchAndSort(context),
            Expanded(
              child: Consumer<PersonalTagViewModel>(
                builder: (context, viewModel, _) {
                  if (viewModel.isLoading && !viewModel.hasTags) {
                    return StateWidget.loading(
                      message: context.l10n.loadingPersonalTags,
                    );
                  }

                  if (viewModel.hasError) {
                    return StateWidget.error(
                      message:
                          viewModel.error ?? context.l10n.commonErrorOccurred,
                      onAction: viewModel.initialize,
                    );
                  }

                  if (!viewModel.hasTags) {
                    return _buildEmptyState(context);
                  }

                  return _buildTagList(context, viewModel);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  ({String title, Widget? leading, TextStyle? titleStyle, List<Widget> actions})
  _defaultBarParts(BuildContext context) {
    final tagCount = context.watch<PersonalTagViewModel>().tags.length;
    return (
      title: context.l10n.morePersonalTags,
      leading: null,
      titleStyle: null,
      actions: <Widget>[
        // Long-press stays as a shortcut.
        if (ButlerySelectButton.shownFor(tagCount))
          ButlerySelectButton(
            key: const ValueKey('personal-tags-select-enter'),
            semanticLabel: context.l10n.selectionEnterTags,
            onPressed: context
                .read<PersonalTagSelectionManager>()
                .startSelection,
          ),
        AppIconButton(
          key: const ValueKey('personal-tags-more'),
          icon: ButleryIcons.moreVertical,
          semanticLabel: context.l10n.rootBarMoreActions,
          onPressed: () => PersonalTagDialogs.showMoreActions(
            context,
            onSort: () => _pickSortOrder(context),
          ),
        ),
      ],
    );
  }

  ({String title, Widget? leading, TextStyle? titleStyle, List<Widget> actions})
  _selectionBarParts(
    BuildContext context,
    PersonalTagSelectionManager selection,
  ) {
    final viewModel = context.read<PersonalTagViewModel>();
    final count = selection.selectedCount;
    final selectedTags = selection.selectedTagIds
        .map(viewModel.getTagById)
        .whereType<PersonalTag>()
        .toList();

    return (
      leading: ButleryCancelSelectionButton(onPressed: selection.exitSelection),
      // "{n} valda" in tabular figures.
      title: context.l10n.bulkSelectedCount(count),
      titleStyle: ButleryTopBar.selectionCountStyle,
      actions: <Widget>[
        AppIconButton(
          icon: ButleryIcons.merge,
          semanticLabel: context.l10n.personalTagMergeAction,
          onPressed: count >= 2
              ? () => PersonalTagDialogs.showMergeSheet(context, selectedTags)
              : null,
        ),
        AppIconButton(
          icon: ButleryIcons.trash2,
          semanticLabel: context.l10n.commonDelete,
          onPressed: count >= 1
              ? () => PersonalTagDialogs.showBulkDeleteDialog(
                  context,
                  selectedTags,
                )
              : null,
        ),
      ],
    );
  }

  String _sortName(BuildContext context, TagSortOrder order) {
    final l10n = context.l10n;
    return switch (order) {
      TagSortOrder.byName => l10n.personalTagSortByName,
      TagSortOrder.byUsage => l10n.personalTagSortByUsage,
      TagSortOrder.byRuleCount => l10n.personalTagSortByRuleCount,
    };
  }

  Widget _buildSearchAndSort(BuildContext context) {
    final margin = ButleryPageBody.margin(context).start;
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: margin,
        end: margin,
        top: AppDimensions.space8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ButlerySearchBox(
            key: const ValueKey('personal-tags-search'),
            controller: _searchController,
            hintText: context.l10n.personalTagSearchHint,
            onChanged: (value) => setState(() => _query = value.trim()),
            onClear: () => setState(() => _query = ''),
          ),
          ButleryTextButton(
            key: const ValueKey('personal-tags-sort'),
            label: context.l10n.personalTagSortLabel(
              _sortName(context, _sortOrder),
            ),
            tone: ButleryTextButtonTone.link,
            onPressed: () => _pickSortOrder(context),
          ),
        ],
      ),
    );
  }

  Future<void> _pickSortOrder(BuildContext context) async {
    final l10n = context.l10n;
    final picked = await showButleryChoiceSheet<TagSortOrder>(
      context,
      title: l10n.commonSort,
      options: [
        (TagSortOrder.byName, l10n.personalTagSortByName),
        (TagSortOrder.byUsage, l10n.personalTagSortByUsage),
        (TagSortOrder.byRuleCount, l10n.personalTagSortByRuleCount),
      ],
      selected: _sortOrder,
    );
    if (picked == null || picked == _sortOrder) return;
    setState(() {
      _sortOrder = picked;
      _invalidateSortCache();
    });
  }

  void _showCreateSheet(BuildContext context) {
    showButleryListSheet<void>(
      context,
      title: context.l10n.commonCreate,
      rows: (sheetContext) => [
        ButleryListRow(
          label: context.l10n.personalTagNewTag,
          onTap: () {
            Navigator.pop(sheetContext);
            PersonalTagDialogs.showCreateTagSheet(context);
          },
        ),
        ButleryListRow(
          label: context.l10n.personalTagNewGroup,
          onTap: () {
            Navigator.pop(sheetContext);
            PersonalTagDialogs.showCreateGroupSheet(context);
          },
        ),
      ],
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return StateWidget.empty(
      icon: ButleryIcons.tag,
      title: context.l10n.personalTagEmptyTitle,
      subtitle: context.l10n.personalTagEmptySubtitle,
      actionLabel: context.l10n.personalTagCreateTag,
      onAction: () => PersonalTagDialogs.showCreateTagSheet(context),
    );
  }

  Widget _buildTagList(BuildContext context, PersonalTagViewModel viewModel) {
    final groups = viewModel.groups;
    // While the counts load every tag would read as unused, so none is
    // moved to that section until they are in.
    // A search looks through every tag, unused ones included.
    final searching = _query.isNotEmpty;
    final unused = viewModel.isLoadingStats || searching
        ? const <PersonalTag>[]
        : viewModel.unusedTags;
    final unusedIds = {for (final t in unused) t.id};
    final needle = _query.toLowerCase();
    // Guessed across every group at once, so a tag spelled right in one group
    // keeps the others from filling with near ones.
    final found = !searching
        ? null
        : TypoSearch.filter<PersonalTag>(
            [
              for (final id in [null, for (final g in groups) g.id])
                ...viewModel
                    .getTagsForGroup(id)
                    .where((t) => !unusedIds.contains(t.id)),
            ],
            _query,
            exact: (t) => t.name.toLowerCase().contains(needle),
            texts: (t) => [t.name],
          ).map((t) => t.id).toSet();
    List<PersonalTag> used(String? groupId) =>
        _sortTags(
              viewModel.getTagsForGroup(groupId),
              viewModel,
              groupId,
            )
            .where((t) => !unusedIds.contains(t.id))
            .where((t) => found?.contains(t.id) ?? true)
            .toList();
    final ungrouped = used(null);
    final groupTags = {for (final g in groups) g.id: used(g.id)};
    final nothingFound =
        searching &&
        ungrouped.isEmpty &&
        groupTags.values.every((tags) => tags.isEmpty);
    final margin = ButleryPageBody.margin(context).start;

    return RefreshIndicator(
      onRefresh: () async {
        await viewModel.initialize();
        await viewModel.loadTagStatistics();
      },
      child: ListView(
        padding: EdgeInsetsDirectional.only(
          start: margin,
          end: margin,
          bottom: AppDimensions.space24,
        ),
        children: [
          PersonalTagsPartialOutcome(viewModel: viewModel),
          if (nothingFound)
            Padding(
              padding: const EdgeInsets.only(top: AppDimensions.space24),
              child: Text(
                context.l10n.personalTagNoSearchMatch,
                key: const ValueKey('personal-tags-no-match'),
                textAlign: TextAlign.center,
              ),
            ),
          if (ungrouped.isNotEmpty)
            PersonalTagSection(
              title: groups.isEmpty
                  ? context.l10n.personalTagSectionTags
                  : context.l10n.personalTagUngroupedSection,
              tags: ungrouped,
              viewModel: viewModel,
            ),
          for (final group in groups)
            if (!searching || groupTags[group.id]!.isNotEmpty)
              PersonalTagGroupSection(
                key: ValueKey(group.id),
                group: group,
                tags: groupTags[group.id]!,
                viewModel: viewModel,
              ),
          if (unused.isNotEmpty)
            UnusedTagsRow(
              count: unused.length,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const UnusedTagsPage()),
              ),
            ),
        ],
      ),
    );
  }
}
