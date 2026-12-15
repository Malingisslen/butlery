/// The tags no recipe uses, reached from the "Oanvända" row of the tag list.
///
/// Lives under widgets/ because it only lists rows the tag list already
/// shows; the page itself is the sheet's destination, not a new flow.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/views/tag_detail_view.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:butlery/widgets/common/dialogs/destructive_confirmation_dialog.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';

class UnusedTagsPage extends StatelessWidget {
  const UnusedTagsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<PersonalTagViewModel>.value(
      value: ServiceLocator.get<PersonalTagViewModel>(),
      child: const _UnusedTagsContent(),
    );
  }
}

class _UnusedTagsContent extends StatelessWidget {
  const _UnusedTagsContent();

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<PersonalTagViewModel>();
    final unused = viewModel.unusedTags;
    final margin = ButleryTopBar.sideMargin(context);
    return ButleryPage.undersida(
      title: context.l10n.personalTagUnusedTitle,
      backTo: context.l10n.morePersonalTags,
      actions: [
        if (unused.isNotEmpty)
          ButleryTextButton(
            key: const ValueKey('unused-tags-delete-all'),
            label: context.l10n.personalTagDeleteAllShort,
            tone: ButleryTextButtonTone.danger,
            onPressed: () => _confirmDeleteAll(context, viewModel),
          ),
      ],
      body: ListView(
        padding: EdgeInsetsDirectional.only(
          start: margin,
          end: margin,
          bottom: AppDimensions.space24,
        ),
        children: [
          ButleryListSection(
            rows: [
              for (final tag in unused)
                ButleryListRow(
                  key: ValueKey(tag.id),
                  label: tag.name,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => TagDetailView(tagId: tag.id),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDeleteAll(
    BuildContext context,
    PersonalTagViewModel viewModel,
  ) async {
    final count = viewModel.unusedTags.length;
    final confirmed = await DestructiveConfirmationDialog.show(
      context,
      title: context.l10n.personalTagDeleteAllUnusedConfirm,
      message: context.l10n.personalTagDeleteAllUnusedMessage(count),
      primaryActionText: context.l10n.personalTagDeleteUnusedAction,
    );
    if (confirmed != true || !context.mounted) return;
    final deleted = await viewModel.deleteUnusedTags();
    if (!context.mounted) return;
    SnackBarUtils.showSuccess(
      context,
      context.l10n.personalTagUnusedDeleted(deleted),
    );
    Navigator.of(context).maybePop();
  }
}
