/// The box above the tag list after a bulk delete that only partly went.
///
/// It says how many of how many went, names the tags that went, names each
/// tag that is still there with its reason, and those stay selected. "Klart"
/// leaves selection mode. Lives under widgets/ because it is a piece of the
/// tag list, split out to keep that view under its size limit.
///
/// Interpretations (recorded; no drawing shows the tag surface):
/// - The box sits above the tags, not below the rows as #flergrupp draws it
///   for members: a tag list can run long, and below it the outcome would
///   land out of sight.
/// - "Försök igen" is the way on. #flergrupp's first action fixes the
///   member's cause ("Ändra Saras roll"); a tag delete that was not saved has
///   no cause to fix, only the attempt to repeat. It asks again for the tags
///   selected now, not for the ids the outcome remembers.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/tagging/personal_tag.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tags/personal_tag_selection_manager.dart';
import 'package:butlery/views/personal_tags/personal_tag_dialogs.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/feedback/partial_outcome.dart';

class PersonalTagsPartialOutcome extends StatelessWidget {
  const PersonalTagsPartialOutcome({super.key, required this.viewModel});

  final PersonalTagViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final selection = context.watch<PersonalTagSelectionManager>();
    final result = selection.partialDelete;
    if (result == null) return const SizedBox.shrink();
    final l = context.l10n;
    final remaining = result.failedIds
        .map(viewModel.getTagById)
        .whereType<PersonalTag>()
        .toList(growable: false);
    final selectedNow = selection.selectedTagIds
        .map(viewModel.getTagById)
        .whereType<PersonalTag>()
        .toList(growable: false);
    final went = l.personalTagBulkDeletePartialDeleted(
      PartialOutcome.joinNames(
        selection.partialDeletedNames,
        l.partialOutcomeListAnd,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: AppDimensions.space16),
      child: PartialOutcome(
        key: const ValueKey('personal-tags-partial-outcome'),
        title: l.personalTagBulkDeletePartialTitle(
          result.deletedIds.length,
          result.deletedIds.length + result.failedIds.length,
        ),
        message: '$went ${l.personalTagBulkDeletePartialMessage}',
        items: [
          for (final tag in remaining)
            PartialOutcomeItem(
              id: tag.id,
              label: tag.name,
              reason: l.personalTagBulkDeleteNotSaved,
            ),
        ],
        actions: [
          if (selectedNow.isNotEmpty)
            ButleryTextButton(
              key: const ValueKey('personal-tags-partial-retry'),
              label: l.commonRetry,
              onPressed: () =>
                  PersonalTagDialogs.showBulkDeleteDialog(context, selectedNow),
            ),
          ButleryTextButton(
            key: const ValueKey('personal-tags-partial-done'),
            label: l.partialOutcomeDone,
            onPressed: selection.exitSelection,
          ),
        ],
      ),
    );
  }
}
