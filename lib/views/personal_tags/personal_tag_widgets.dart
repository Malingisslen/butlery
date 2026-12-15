/// Rows and sections for the PersonalTagsView, built from the shared list
/// widgets every page under Mer uses.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/tagging/personal_tag.dart';
import 'package:butlery/models/tagging/personal_tag_group.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tags/personal_tag_selection_manager.dart';
import 'package:butlery/views/personal_tags/personal_tag_dialogs.dart';
import 'package:butlery/views/tag_detail_view.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/list/butlery_list_sheet.dart';

/// One tag as a row that opens the tag's page; in selection mode it toggles.
class PersonalTagRow extends StatelessWidget {
  const PersonalTagRow({super.key, required this.tag, required this.viewModel});

  final PersonalTag tag;
  final PersonalTagViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final selection = context.watch<PersonalTagSelectionManager>();
    final inSelectionMode = selection.isSelectionMode;
    final isSelected = selection.isSelected(tag.id);
    // Until the counts are in every tag would read 0, so none is drawn.
    final usageCount = viewModel.isLoadingStats
        ? null
        : viewModel.getUsageCount(tag.name);
    final ruleCount = tag.rules.length;
    final enabledRuleCount = tag.rules.where((r) => r.isEnabled).length;

    final cs = Theme.of(context).colorScheme;
    final summary = subtitleFor(
      context,
      ruleCount: ruleCount,
      enabledRuleCount: enabledRuleCount,
    );
    return Semantics(
      selected: inSelectionMode ? isSelected : null,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        // BUT-948: long-press stays a shortcut into multi-select; the Välj
        // button in the top bar is the way in that needs no gesture.
        onLongPress: inSelectionMode
            ? null
            : () => selection.enterSelection(tag.id),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: cs.outlineVariant)),
          ),
          child: PressFill(
            surface: PressSurface.base,
            child: InkWell(
              onTap: inSelectionMode
                  ? () => selection.toggle(tag.id)
                  : () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => TagDetailView(tagId: tag.id),
                      ),
                    ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: AppDimensions.minTouchTarget,
                ),
                child: Row(
                  children: [
                    if (inSelectionMode) ...[
                      ButleryIcon(
                        isSelected
                            ? ButleryIcons.circleCheck
                            : ButleryIcons.circle,
                      ),
                      const SizedBox(width: AppDimensions.space12),
                    ],
                    _nameAndSummary(cs, summary),
                    if (usageCount != null) ...[
                      const SizedBox(width: AppDimensions.space8),
                      Semantics(
                        label: context.l10n.personalTagRecipeCount(usageCount),
                        excludeSemantics: true,
                        child: Text(
                          '$usageCount',
                          style: AppTextStyles.captionText.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                    if (!inSelectionMode) ...[
                      const SizedBox(width: AppDimensions.space8),
                      const ButleryChevron(),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Name over summary in one column, so a large text size wraps inside it and
  // never squeezes the count and chevron beside it.
  Widget _nameAndSummary(ColorScheme cs, String summary) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppDimensions.space8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tag.name,
              style: AppTextStyles.bodySmallBold.copyWith(color: cs.onSurface),
            ),
            Text(
              summary,
              style: AppTextStyles.captionText.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String subtitleFor(
    BuildContext context, {
    required int ruleCount,
    required int enabledRuleCount,
  }) {
    if (ruleCount == 0) return context.l10n.personalTagNoRules;
    return enabledRuleCount == ruleCount
        ? context.l10n.personalTagRuleCount(ruleCount)
        : context.l10n.personalTagRuleCountActive(
            enabledRuleCount,
            ruleCount,
          );
  }
}

/// A titled section of tag rows. [extraRows] come after the tags.
class PersonalTagSection extends StatelessWidget {
  const PersonalTagSection({
    super.key,
    this.title,
    required this.tags,
    required this.viewModel,
    this.extraRows = const [],
  });

  final String? title;
  final List<PersonalTag> tags;
  final PersonalTagViewModel viewModel;
  final List<Widget> extraRows;

  @override
  Widget build(BuildContext context) {
    return ButleryListSection(
      title: title,
      rows: [
        for (final tag in tags)
          PersonalTagRow(key: ValueKey(tag.id), tag: tag, viewModel: viewModel),
        ...extraRows,
      ],
    );
  }
}

/// A group's tags, ended by one row that holds the group's own actions.
class PersonalTagGroupSection extends StatelessWidget {
  const PersonalTagGroupSection({
    super.key,
    required this.group,
    required this.tags,
    required this.viewModel,
  });

  final PersonalTagGroup group;
  final List<PersonalTag> tags;
  final PersonalTagViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    return PersonalTagSection(
      title: group.name,
      tags: tags,
      viewModel: viewModel,
      extraRows: [
        ButleryListRow(
          label: context.l10n.personalTagManageGroup,
          onTap: () => showButleryListSheet<void>(
            context,
            title: group.name,
            rows: (sheetContext) => [
              ButleryListRow(
                label: context.l10n.commonRename,
                onTap: () {
                  Navigator.pop(sheetContext);
                  PersonalTagDialogs.handleGroupAction(
                    context,
                    'rename',
                    group,
                  );
                },
              ),
              ButleryListRow.danger(
                label: context.l10n.personalTagDeleteGroup,
                onTap: () {
                  Navigator.pop(sheetContext);
                  PersonalTagDialogs.handleGroupAction(
                    context,
                    'delete',
                    group,
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The one row that leads to the tags no recipe uses.
class UnusedTagsRow extends StatelessWidget {
  const UnusedTagsRow({super.key, required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ButleryListSection(
      rows: [
        ButleryListRow(
          label: context.l10n.personalTagUnusedTitle,
          subtitle: context.l10n.personalTagUnusedRowSubtitle(count),
          onTap: onTap,
        ),
      ],
    );
  }
}
