/// BUT-1185: the merge sheet and the bulk-delete dialog for the multi-select
/// flow on the personal-tags screen.
///
/// Kept in a separate file from [PersonalTagDialogs] to stay under the
/// 500-line limit. The public API is re-exposed via thin delegators on
/// [PersonalTagDialogs].
library;

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/list/butlery_radio_row.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/dialogs/destructive_confirmation_dialog.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';
import 'package:butlery/models/tagging/personal_tag_bulk_delete_result.dart';
import 'package:butlery/models/tagging/personal_tag.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tags/personal_tag_selection_manager.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';

/// Static helpers for the bulk merge sheet and delete dialog.
abstract final class PersonalTagBulkDialogs {
  /// Merge sheet: the user picks ONE selected tag as the "keep" target; every
  /// other selected tag is merged into it (recipes retagged, source deleted).
  /// A choice, so a sheet (regel 72).
  static Future<void> showMergeSheet(
    BuildContext context,
    List<PersonalTag> selectedTags,
  ) async {
    if (selectedTags.length < 2) return;

    final viewModel = context.read<PersonalTagViewModel>();
    final selection = context.read<PersonalTagSelectionManager>();

    await showButlerySheet<void>(
      context: context,
      builder: (sheetContext) => _MergeSheet(
        selectedTags: selectedTags,
        onMerge: (targetId) async {
          // BUT-1188: the N-into-1 merge loop lives in the VM
          // (mergeTagsInto) so it's unit-testable; the success
          // metric is tags-merged, not a recipe count (the old
          // per-merge sum over-reported recipes carrying two
          // merged tags).
          final sources = selectedTags
              .where((t) => t.id != targetId)
              .map((t) => t.id)
              .toList();
          try {
            final merged = await viewModel.mergeTagsInto(targetId, sources);
            await viewModel.loadTagStatistics();

            if (!sheetContext.mounted) return;
            Navigator.pop(sheetContext);
            selection.exitSelection();

            if (!context.mounted) return;
            SnackBarUtils.showSuccess(
              context,
              context.l10n.personalTagMergeSuccessCount(merged),
            );
          } catch (e) {
            if (!sheetContext.mounted) return;
            Navigator.pop(sheetContext);

            if (!context.mounted) return;
            SnackBarUtils.showUserFriendlyError(context, e);
          }
        },
      ),
    );
  }

  /// Bulk-delete confirmation for the selected tags.
  static Future<void> showBulkDeleteDialog(
    BuildContext context,
    List<PersonalTag> selectedTags,
  ) async {
    if (selectedTags.isEmpty) return;

    final viewModel = context.read<PersonalTagViewModel>();
    final selection = context.read<PersonalTagSelectionManager>();
    final ids = selectedTags.map((t) => t.id).toList();
    PersonalTagBulkDeleteResult? result;
    final confirmed = await DestructiveConfirmationDialog.show(
      context,
      title: context.l10n.personalTagBulkDeleteTitle(ids.length),
      message: context.l10n.personalTagBulkDeleteMessage(ids.length),
      warning: selectedTags.any((t) => t.isCookbook)
          ? context.l10n.cookbookDeleteTagWarning
          : null,
      primaryActionText: context.l10n.personalTagBulkDeleteAction(ids.length),
      onConfirm: () async {
        selection.clearPartialDelete();
        result = await viewModel.bulkDeleteTags(ids);
        await viewModel.loadTagStatistics();
      },
    );
    final outcome = result;
    if (confirmed != true || outcome == null || !context.mounted) return;

    // P5-U33: all went is a success; some went is
    // the third outcome, shown by the list with the rest still selected; none
    // went is a failure that keeps the selection.
    if (outcome.isComplete) {
      selection.exitSelection();
      SnackBarUtils.showSuccess(
        context,
        context.l10n.personalTagBulkDeleted(outcome.deletedIds.length),
      );
    } else if (outcome.isPartial) {
      final deleted = outcome.deletedIds.toSet();
      selection.showPartialDelete(
        outcome,
        deletedNames: [
          for (final t in selectedTags)
            if (deleted.contains(t.id)) t.name,
        ],
      );
    } else {
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.personalTagBulkDeleteNone,
        preserved: context.l10n.selectionFailedKept,
      );
    }
  }
}

class _MergeSheet extends StatefulWidget {
  const _MergeSheet({required this.selectedTags, required this.onMerge});

  final List<PersonalTag> selectedTags;

  /// Merges into the kept tag and closes the sheet.
  final Future<void> Function(String targetId) onMerge;

  @override
  State<_MergeSheet> createState() => _MergeSheetState();
}

class _MergeSheetState extends State<_MergeSheet> {
  // The first selected tag is kept unless the user picks another.
  late String _targetId = widget.selectedTags.first.id;
  bool _busy = false;

  Future<void> _merge() async {
    if (_busy) return;
    setState(() => _busy = true);
    await widget.onMerge(_targetId);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tags = widget.selectedTags;
    final target = tags.firstWhere((t) => t.id == _targetId);
    return PopScope(
      canPop: !_busy,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ButlerySheetHeader(
              title: l10n.personalTagMergeTitle,
            ),
            ButlerySheetBody(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l10n.personalTagMergeMessage(tags.length, target.name)),
                  const SizedBox(height: AppDimensions.space8),
                  Text(l10n.personalTagMergeKeepLabel),
                  const SizedBox(height: AppDimensions.space4),
                  RadioGroup<String>(
                    groupValue: _targetId,
                    onChanged: (v) {
                      if (_busy || v == null) return;
                      setState(() => _targetId = v);
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // The tag is chosen by id.
                        ButlerySheetCard(
                          margin: false,
                          rows: [
                            for (final tag in tags)
                              ButleryRadioRow<String>(
                                key: ValueKey('merge-keep-${tag.id}'),
                                value: tag.id,
                                title: tag.name,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppDimensions.space16),
                  ActionButtons.primaryButton(
                    context,
                    label: l10n.personalTagMergeConfirm,
                    isLoading: _busy,
                    isExpanded: true,
                    onPressed: _merge,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
