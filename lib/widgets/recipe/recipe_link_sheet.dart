// The share sheet with open recipe links (BUT-681), behind `RecipeLinksGate`.
// Neither the code nor the address of a link is logged or kept here.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/captured_snackbars.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe/own_recipe_link.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/recipe/own_recipe_link_service.dart';
import 'package:butlery/services/share_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe_link_sheet_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';
import 'package:butlery/widgets/guest/guest_account_sheet.dart';

/// [canHaveLink] is what the app itself knows: the user's own recipe, with no
/// one else in it. The `onToday` callbacks are what the sheet without links
/// does, for when the server says links are off.
Future<void> showRecipeLinkSheet(
  BuildContext context, {
  required Recipe recipe,
  required bool canHaveLink,
  required bool isGuest,
  required VoidCallback? onFriends,
  required VoidCallback onText,
  required VoidCallback onTodayExternal,
  required VoidCallback onTodayCopy,
}) {
  final toasts = CapturedSnackBars.capture(context);
  final undo = UndoSnackBar.capture(context);
  return showButlerySheet<void>(
    context: context,
    builder: (_) => _RecipeLinkSheet(
      page: context,
      toasts: toasts,
      undo: undo,
      recipe: recipe,
      canHaveLink: canHaveLink,
      isGuest: isGuest,
      onFriends: onFriends,
      onText: onText,
      onTodayExternal: onTodayExternal,
      onTodayCopy: onTodayCopy,
    ),
  );
}

class _RecipeLinkSheet extends StatefulWidget {
  const _RecipeLinkSheet({
    required this.page,
    required this.toasts,
    required this.undo,
    required this.recipe,
    required this.canHaveLink,
    required this.isGuest,
    required this.onFriends,
    required this.onText,
    required this.onTodayExternal,
    required this.onTodayCopy,
  });

  final BuildContext page;
  final CapturedSnackBars toasts;
  final UndoSnackBar undo;
  final Recipe recipe;
  final bool canHaveLink;
  final bool isGuest;
  final VoidCallback? onFriends;
  final VoidCallback onText;
  final VoidCallback onTodayExternal;
  final VoidCallback onTodayCopy;

  @override
  State<_RecipeLinkSheet> createState() => _RecipeLinkSheetState();
}

class _RecipeLinkSheetState extends State<_RecipeLinkSheet> {
  late final RecipeLinkSheetViewModel _viewModel;
  late final ShareService _share = ServiceLocator.get<ShareService>();

  /// Whether the last call was "Stäng av länken".
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _viewModel = RecipeLinkSheetViewModel(
      service: ServiceLocator.get<OwnRecipeLinkService>(),
      // A guest has no link to read.
      recipeId: widget.canHaveLink && !widget.isGuest ? widget.recipe.id : null,
    );
    unawaited(_viewModel.load());
  }

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  /// Not when the user has already dismissed the sheet: that pop would take
  /// the recipe page with it.
  void _closeSheet() {
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.of(context).pop();
    }
  }

  void _leaveFor(VoidCallback action) {
    _closeSheet();
    action();
  }

  Future<void> _handOut({required bool copy}) async {
    if (widget.isGuest) return _leaveFor(_offerAccount);
    final l10n = context.l10n;
    final recipe = widget.recipe;
    final opened = await _viewModel.open();
    if (opened == null) {
      switch (_viewModel.failure) {
        case null:
          return;
        case OwnRecipeLinkFailure.linksOff:
          _leaveFor(copy ? widget.onTodayCopy : widget.onTodayExternal);
        case OwnRecipeLinkFailure.guest:
          _leaveFor(_offerAccount);
        case final failure:
          // The sheet says why, unless it has been dismissed.
          if (!mounted) {
            widget.toasts.showFailure(what: _reason(l10n, failure));
          }
      }
      return;
    }
    _closeSheet();
    try {
      await _share.shareOpenLink(recipe, opened.url, copy: copy);
      if (copy) {
        widget.toasts.showConfirmation(
          l10n.recipeLinkIsCopied,
          duration: SnackBarConfig.normalDuration,
        );
      }
    } catch (e) {
      // The error could repeat the address.
      AppLogger.warning('Recipe link not handed out: ${e.runtimeType}');
      widget.toasts.showFailure(what: l10n.recipeCouldNotShare);
    }
  }

  void _offerAccount() {
    if (!widget.page.mounted) return;
    unawaited(showGuestAccountSheet(widget.page, GuestAccountReason.share));
  }

  Future<void> _stop() async {
    final l10n = context.l10n;
    final viewModel = _viewModel;
    final toasts = widget.toasts;
    final result = await viewModel.close();
    if (!result.done) {
      final failure = viewModel.failure;
      if (!mounted && failure != null) {
        toasts.showFailure(what: _closeMessage(l10n, failure, viewModel.link));
      }
      return;
    }
    _closeSheet();
    final code = result.undoCode;
    if (code == null) {
      toasts.showConfirmation(
        l10n.recipeLinkStopped,
        duration: SnackBarConfig.normalDuration,
      );
      return;
    }
    widget.undo.show(
      l10n.recipeLinkStopped,
      onUndo: () => unawaited(_turnOnAgain(viewModel, toasts, l10n, code)),
    );
  }

  /// Runs from the toast, after the sheet is gone.
  static Future<void> _turnOnAgain(
    RecipeLinkSheetViewModel viewModel,
    CapturedSnackBars toasts,
    AppLocalizations l10n,
    String code,
  ) async {
    final failure = await viewModel.reopen(code);
    if (failure == null) return;
    toasts.showFailure(
      what: viewModel.link == RecipeLinkState.unknown
          ? l10n.recipeLinkReopenUnknown
          : '${l10n.recipeLinkReopenFailed} ${_reason(l10n, failure)}',
    );
  }

  static String _closeMessage(
    AppLocalizations l10n,
    OwnRecipeLinkFailure failure,
    RecipeLinkState link,
  ) {
    // With no read to go on, the link may as well be off already.
    if (link == RecipeLinkState.unknown) return l10n.recipeLinkCloseUnknown;
    return '${l10n.recipeLinkStillOn} ${_reason(l10n, failure)}';
  }

  static String _reason(AppLocalizations l10n, OwnRecipeLinkFailure failure) =>
      switch (failure) {
        OwnRecipeLinkFailure.linksOff => l10n.recipeLinkFailLinksOff,
        OwnRecipeLinkFailure.recipeGone => l10n.recipeLinkFailRecipeGone,
        OwnRecipeLinkFailure.recipeShared => l10n.recipeLinkFailRecipeShared,
        OwnRecipeLinkFailure.accountGone => l10n.recipeLinkFailAccountGone,
        OwnRecipeLinkFailure.linkBlocked => l10n.recipeLinkFailBlocked,
        OwnRecipeLinkFailure.coarseWords => l10n.recipeLinkFailCoarseWords,
        OwnRecipeLinkFailure.guest => l10n.recipeLinkFailGuest,
        OwnRecipeLinkFailure.accountTooNew => l10n.recipeLinkFailAccountTooNew,
        OwnRecipeLinkFailure.notAllowed => l10n.recipeLinkFailNotAllowed,
        OwnRecipeLinkFailure.rateLimited => l10n.recipeLinkFailRateLimited,
        OwnRecipeLinkFailure.offline => l10n.recipeLinkFailOffline,
        OwnRecipeLinkFailure.signedOut => l10n.recipeLinkFailSignedOut,
        OwnRecipeLinkFailure.other => l10n.recipeLinkFailOther,
      };

  /// What the sheet says under the rows about the last thing that happened.
  String? _message(AppLocalizations l10n) {
    final failure = _viewModel.failure;
    final link = _viewModel.link;
    if (failure != null && !_closing) {
      if (failure == OwnRecipeLinkFailure.offline &&
          link == RecipeLinkState.on) {
        return l10n.recipeLinkOnNotHandedOut;
      }
      return _reason(l10n, failure);
    }
    if (failure != null) return _closeMessage(l10n, failure, link);
    return link == RecipeLinkState.unknown ? l10n.recipeLinkStateUnknown : null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, _) {
        final linkRows = widget.canHaveLink && !_viewModel.refused;
        final offerStop =
            _viewModel.link == RecipeLinkState.on ||
            _viewModel.link == RecipeLinkState.unknown;
        final message = _message(l10n);
        ButleryItemRow row(String label, IconData icon, VoidCallback onTap) =>
            ButleryItemRow(
              title: label,
              leadingIcon: icon,
              enabled: !_viewModel.busy,
              onTap: onTap,
            );
        Widget note(String text, TextStyle style) => Padding(
          padding: const EdgeInsets.fromLTRB(
            AppDimensions.layoutMargin,
            AppDimensions.space8,
            AppDimensions.layoutMargin,
            0,
          ),
          child: Text(text, style: style),
        );
        return SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: AppDimensions.space16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ButlerySheetHeader(title: l10n.recipeShareSheetTitle),
              const SizedBox(height: AppDimensions.space8),
              ButlerySheetCard(
                rows: [
                  if (widget.onFriends != null)
                    row(
                      l10n.recipeShareWithFriends,
                      ButleryIcons.users,
                      () => _leaveFor(widget.onFriends!),
                    ),
                  if (linkRows) ...[
                    row(l10n.recipeShareSendLink, ButleryIcons.share2, () {
                      _closing = false;
                      unawaited(_handOut(copy: false));
                    }),
                    row(l10n.recipeCopyLink, ButleryIcons.link, () {
                      _closing = false;
                      unawaited(_handOut(copy: true));
                    }),
                  ],
                  if (!linkRows || _viewModel.failure != null)
                    row(
                      l10n.recipeShareAsText,
                      ButleryIcons.share2,
                      () => _leaveFor(widget.onText),
                    ),
                  if (offerStop)
                    row(l10n.recipeLinkStop, ButleryIcons.x, () {
                      _closing = true;
                      unawaited(_stop());
                    }),
                ],
              ),
              if (_viewModel.busy)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDimensions.layoutMargin,
                    vertical: AppDimensions.space8,
                  ),
                  child: PlateLine(semanticLabel: l10n.recipeLinkWorking),
                ),
              if (linkRows)
                note(
                  l10n.recipeLinkEveryone,
                  AppTextStyles.captionBase.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              if (message != null)
                Semantics(
                  liveRegion: true,
                  child: note(
                    message,
                    AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
