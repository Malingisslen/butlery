// lib/widgets/recipe/recipe_invite_share_sheet.dart
//
// What "Dela med vänner" opens on the user's own recipe while recipe
// invitations are on (BUT-2660): send a copy, or invite to the recipe.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/captured_snackbars.dart';
import 'package:butlery/core/utils/reduced_motion.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe_share_viewmodel.dart';
import 'package:butlery/widgets/common/butlery_search_box.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/list/butlery_radio_row.dart';
import 'package:butlery/widgets/common/navigation/underline_tabs.dart';
import 'package:butlery/widgets/common/share_dialog/share_dialog_helpers.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';
import 'package:butlery/widgets/common/universal_share_dialog.dart'
    show ShareMode;
import 'package:butlery/widgets/recipe/recipe_share_people.dart';
import 'package:butlery/widgets/recipe/utf16_length_limiter.dart';

/// What to say after the sheet has closed.
typedef _Said = ({String message, bool warning});

Future<void> showRecipeInviteShareSheet(
  BuildContext context,
  Recipe recipe,
) async {
  final said = await showButlerySheet<_Said>(
    context: context,
    // A drag closes past the PopScope that holds the sheet during a send.
    enableDrag: false,
    builder: (_) => RecipeInviteShareSheet(recipe: recipe),
  );
  if (said == null || !context.mounted) return;
  if (said.warning) {
    SnackBarUtils.showWarning(context, said.message);
  } else {
    SnackBarUtils.showSuccess(context, said.message);
  }
}

class RecipeInviteShareSheet extends StatefulWidget {
  const RecipeInviteShareSheet({required this.recipe, super.key});

  final Recipe recipe;

  @override
  State<RecipeInviteShareSheet> createState() => _RecipeInviteShareSheetState();
}

class _RecipeInviteShareSheetState extends State<RecipeInviteShareSheet> {
  late final RecipeShareViewModel _viewModel;
  final _message = TextEditingController();
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _searchKey = GlobalKey();
  String? _failure;

  @override
  void initState() {
    super.initState();
    _viewModel = RecipeShareViewModel.fromServices(widget.recipe);
    _searchFocus.addListener(_onSearchFocus);
  }

  @override
  void dispose() {
    _viewModel.dispose();
    _message.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// The search field goes to the top, so the matches have room above the
  /// keyboard.
  void _onSearchFocus() {
    setState(() {});
    if (!_searchFocus.hasFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final field = _searchKey.currentContext;
      if (!mounted || field == null) return;
      Scrollable.ensureVisible(
        field,
        duration: isReducedMotion(context) ? Duration.zero : AppMotion.standard,
        curve: AppMotion.curve,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight =
        (MediaQuery.sizeOf(context).height - inset) *
        AppDimensions.sheetMaxHeightFraction;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: ListenableBuilder(
          listenable: _viewModel,
          // A send under way keeps the sheet, so its failure is not lost.
          builder: (context, _) => PopScope(
            canPop: !_viewModel.sending,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ButlerySheetHeader(
                  title: context.l10n.shareRecipe,
                  subtitle: widget.recipe.title,
                ),
                Flexible(
                  child: SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    padding: const EdgeInsets.all(AppDimensions.space16),
                    child: _content(context),
                  ),
                ),
                _footer(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final l10n = context.l10n;
    final muted = AppTextStyles.bodySmall.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RadioGroup<RecipeShareChoice>(
          groupValue: _viewModel.choice,
          onChanged: (choice) {
            if (choice != null) _viewModel.choose(choice);
          },
          child: ButlerySheetCard(
            margin: false,
            rows: [
              ButleryRadioRow(
                title: l10n.recipeShareModeCopy,
                subtitle: l10n.recipeShareModeCopyHint,
                value: RecipeShareChoice.copy,
              ),
              ButleryRadioRow(
                title: l10n.recipeShareModeInvite,
                subtitle: l10n.recipeShareModeInviteHint,
                value: RecipeShareChoice.invite,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppDimensions.space16),
        StyledInput(
          label: l10n.shareMessageOptional,
          hint: l10n.shareWriteMessage,
          controller: _message,
          inputFormatters: const [
            Utf16LengthLimiter(kMaxInviteMessageLength),
          ],
          minLines: 1,
          maxLines: 3,
        ),
        const SizedBox(height: AppDimensions.space16),
        UnderlineTabs<RecipeShareTab>(
          asChoice: true,
          values: RecipeShareTab.values,
          labelOf: (tab) => tab == RecipeShareTab.friends
              ? l10n.shareTabFriends
              : l10n.shareTabGroups,
          selected: _viewModel.tab,
          onChanged: (tab) {
            _search.clear();
            _viewModel.showTab(tab);
          },
        ),
        const SizedBox(height: AppDimensions.space12),
        ButlerySearchBox(
          key: _searchKey,
          controller: _search,
          focusNode: _searchFocus,
          hintText: _viewModel.tab == RecipeShareTab.friends
              ? l10n.shareSearchFriends
              : l10n.shareSearchGroups,
          onChanged: _viewModel.search,
          onClear: () => _viewModel.search(''),
        ),
        const SizedBox(height: AppDimensions.space8),
        RecipeSharePicks(viewModel: _viewModel),
        if (_viewModel.tab == RecipeShareTab.groups)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppDimensions.space4),
            child: Text(
              _viewModel.isInvite
                  ? l10n.recipeShareGroupNoteInvite
                  : l10n.recipeShareGroupNoteCopy,
              style: muted,
            ),
          ),
        // Keeps the field at the top while few or no names match.
        ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: _searchFocus.hasFocus
                ? AppDimensions.shareTargetsMaxHeight
                : 0,
          ),
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: 1,
            child: SizedBox(
              width: double.infinity,
              child: RecipeSharePeople(viewModel: _viewModel),
            ),
          ),
        ),
      ],
    );
  }

  Widget _footer(BuildContext context) {
    final l10n = context.l10n;
    final limit = _viewModel.overFriendLimit
        ? l10n.recipeInvitePeopleLimit(kMaxFriendsPerInvite)
        : _viewModel.atGroupLimit
        ? l10n.recipeInviteGroupLimit(kMaxGroupsPerInvite)
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16,
        vertical: AppDimensions.space8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_failure != null)
            InlineError(
              what: _failure!,
              preserved: l10n.errorPreservedForm,
            ),
          if (limit != null) Text(limit, style: AppTextStyles.bodySmall),
          Row(
            children: [
              ButleryTextButton(
                label: l10n.commonCancel,
                onPressed: _viewModel.sending
                    ? null
                    : () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: AppDimensions.space8),
              Expanded(
                child: FormButton(
                  key: const ValueKey('recipe-share-send'),
                  label: _actionLabel(context),
                  busy: _viewModel.sending,
                  expand: true,
                  onPressed: _viewModel.canSend ? _send : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _actionLabel(BuildContext context) {
    final l10n = context.l10n;
    if (!_viewModel.isInvite) return l10n.recipeShareCopyAction;
    final groups = _viewModel.pickedGroups.length;
    final count = _viewModel.pickedCount;
    if (groups > 0) {
      return count == 1
          ? l10n.recipeInviteGroupAction
          : l10n.recipeInviteAllAction;
    }
    return count > 1
        ? l10n.recipeInviteCountAction(count)
        : l10n.recipeInviteAction;
  }

  Future<void> _send() async {
    setState(() => _failure = null);
    if (_viewModel.isInvite) {
      await _invite();
    } else {
      await _shareCopy();
    }
  }

  Future<void> _invite() async {
    final l10n = context.l10n;
    // A screen reader's tap on the handle closes past the PopScope.
    final bars = CapturedSnackBars.capture(context);
    final (receipt, failure) = await _viewModel.invite(_message.text);
    if (failure != null) {
      final words = failure == RecipeInviteFailure.offline
          ? l10n.recipeInviteOffline
          : l10n.recipeInviteSendFailed;
      if (mounted) {
        setState(() => _failure = words);
      } else {
        bars.show(words);
      }
    }
    if (receipt == null || !mounted) return;
    final sent = receipt.sentNames;
    final sentences = [
      if (sent.length == 1) l10n.recipeInviteSentOne(sent.single),
      if (sent.length > 1) l10n.recipeInviteSentMany(sent.length),
      if (receipt.groupSent > 0)
        '${l10n.recipeInviteGroupCount(receipt.groupSent)}.'
      // Says nothing about why: a skipped teenager stays invisible.
      else if (receipt.invitedGroups && sent.isEmpty)
        l10n.recipeInviteNoneNew,
      if (receipt.full > 0) l10n.recipeInviteFull(receipt.full),
      if (receipt.skippedNames.isNotEmpty)
        l10n.recipeInviteSkipped(receipt.skippedNames.join(', ')),
    ];
    Navigator.of(context).pop<_Said>((
      message: sentences.join(' '),
      warning: receipt.skippedNames.isNotEmpty || receipt.full > 0,
    ));
  }

  Future<void> _shareCopy() async {
    final friends = _viewModel.pickedFriends.length;
    final groups = _viewModel.pickedGroups.length;
    final bars = CapturedSnackBars.capture(context);
    final l10n = context.l10n;
    final shared = await _viewModel.shareCopy(_message.text);
    final notice = _viewModel.copyWasOffline
        ? l10n.recipeInviteOffline
        : _viewModel.copies.errorMessage;
    if (!shared) {
      final words = notice ?? l10n.shareCouldNotComplete;
      if (mounted) {
        setState(() => _failure = words);
      } else {
        bars.show(words);
      }
      return;
    }
    if (!mounted) return;
    final reached = _viewModel.copies.copiesReached;
    Navigator.of(context).pop<_Said>((
      message:
          notice ??
          (reached == null ? null : l10n.shareSuccessMessage(reached)) ??
          ShareDialogHelpers.getSuccessMessage(
            context,
            friendCount: friends,
            groupCount: groups,
            shareMode: ShareMode.staticCopy,
            sharedList: _viewModel.recipe,
          ),
      warning: notice != null,
    ));
  }
}
