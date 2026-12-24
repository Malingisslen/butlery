import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/sent_recipe_invitations_viewmodel.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/recipe/recipe_fold_section.dart';

/// "Delat med" on the user's own recipe while recipe invitations are on
/// (BUT-2660): who is invited, and [others], the sharing made the older way.
class RecipeSharedWithSection extends StatefulWidget {
  const RecipeSharedWithSection({
    required this.recipeId,
    this.others,
    this.othersCount = 0,
    super.key,
  });

  final String recipeId;
  final Widget? others;
  final int othersCount;

  @override
  State<RecipeSharedWithSection> createState() =>
      _RecipeSharedWithSectionState();
}

class _RecipeSharedWithSectionState extends State<RecipeSharedWithSection> {
  late SentRecipeInvitationsViewModel _viewModel;

  @override
  void initState() {
    super.initState();
    _viewModel = SentRecipeInvitationsViewModel.fromServices(widget.recipeId);
  }

  @override
  void didUpdateWidget(RecipeSharedWithSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.recipeId != widget.recipeId) {
      _viewModel.dispose();
      _viewModel = SentRecipeInvitationsViewModel.fromServices(widget.recipeId);
    }
  }

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _viewModel,
    builder: (context, _) => _section(context),
  );

  Widget _section(BuildContext context) {
    final l10n = context.l10n;
    final unreadable = _viewModel.unreadable;
    final rows = _viewModel.rows;
    // Nothing until there is something to list, so a recipe nobody is invited
    // to never flashes a section while the first answer is on its way.
    if (!unreadable && rows.isEmpty && widget.others == null) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: AppDimensions.responsiveContentPadding(context),
      child: RecipeFoldSection(
        title: l10n.recipeSharedWithTitle,
        initiallyExpanded: true,
        summary: unreadable
            ? l10n.recipeInviteUnreadableShort
            : l10n.recipeSharedWithSummary(rows.length + widget.othersCount),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (unreadable)
              InlineError(
                what: l10n.recipeInviteUnreadable,
                actionLabel: l10n.commonRetry,
                onAction: _viewModel.retry,
              ),
            for (final row in rows) _row(context, row),
            ?widget.others,
          ],
        ),
      ),
    );
  }

  String _name(BuildContext context, SentInviteRow row) =>
      row.name ??
      (row.kind == SentInviteKind.group
          ? context.l10n.recipeInviteUnknownGroup
          : context.l10n.recipeInviteUnknownPerson);

  String _status(BuildContext context, SentInviteRow row) {
    final l10n = context.l10n;
    switch (row.kind) {
      case SentInviteKind.waiting:
        return l10n.recipeInviteWaiting;
      case SentInviteKind.group:
        return l10n.recipeInviteGroupCount(row.invitedCount);
      case SentInviteKind.accepted:
        final since = row.since?.toLocal();
        if (since == null) return l10n.recipeInviteMember;
        final now = DateTime.now();
        if (DateUtils.isSameDay(since, now)) return l10n.recipeInviteSinceToday;
        final format = since.year == now.year
            ? DateFormat.MMMMd(l10n.localeName)
            : DateFormat.yMMMMd(l10n.localeName);
        return l10n.recipeInviteSince(format.format(since));
    }
  }

  Widget _row(BuildContext context, SentInviteRow row) {
    final cs = Theme.of(context).colorScheme;
    final name = _name(context, row);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, style: AppTextStyles.bodyBold.copyWith(color: cs.onSurface)),
        Text(
          _status(context, row),
          style: AppTextStyles.bodySmall.copyWith(color: cs.onSurfaceVariant),
        ),
      ],
    );
    final takeBack = ButleryTextButton(
      key: ValueKey('take-back-${row.kind.name}-${row.id}'),
      label: context.l10n.recipeInviteTakeBack,
      busy: _viewModel.isTakingBack(row),
      onPressed: _viewModel.isTakingBack(row)
          ? null
          : () => _confirmTakeBack(context, row),
    );
    // Large text leaves no room for the button beside the name.
    final stacked = isLargeText(context);
    return Padding(
      key: ValueKey('invited-${row.kind.name}-${row.id}'),
      padding: const EdgeInsets.symmetric(vertical: AppDimensions.space8),
      child: Row(
        children: [
          AvatarCircle(
            imageUrl: row.avatarUrl,
            displayName: name,
            announceName: false,
          ),
          const SizedBox(width: AppDimensions.space12),
          Expanded(
            child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [words, takeBack],
                  )
                : words,
          ),
          if (!stacked) takeBack,
        ],
      ),
    );
  }

  Future<void> _confirmTakeBack(BuildContext context, SentInviteRow row) async {
    final l10n = context.l10n;
    final name = _name(context, row);
    final viewModel = _viewModel;
    final confirmed = await showButleryDialog<bool>(
      context: context,
      builder: (context) => ButleryDialog.confirm(
        title: l10n.recipeInviteTakeBackTitle,
        primaryLabel: l10n.recipeInviteTakeBack,
        message: switch (row.kind) {
          SentInviteKind.accepted => l10n.recipeInviteTakeBackBody(name),
          SentInviteKind.waiting => l10n.recipeInviteTakeBackWaitingBody(name),
          SentInviteKind.group => l10n.recipeInviteTakeBackGroupBody,
        },
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final done = await viewModel.takeBack(row);
    if (!context.mounted) return;
    if (done) {
      SnackBarUtils.showSuccess(context, l10n.recipeInviteTakenBack);
    } else {
      SnackBarUtils.showWarning(context, l10n.recipeInviteTakeBackFailed);
    }
  }
}
