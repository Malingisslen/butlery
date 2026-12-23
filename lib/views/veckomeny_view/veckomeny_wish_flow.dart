import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/viewmodels/menu_wishes_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/menu/menu_wishes_sheet.dart';
import 'package:butlery/widgets/menu/veckomeny_quick_picks.dart';
import 'package:butlery/widgets/menu/veckomeny_wish_top.dart';
import 'package:butlery/widgets/menu/week_edit/week_edit_composer.dart';

/// BUT-2529: what the week menu does with wishes around a generation, and
/// the "Mina önskemål" sheet.
mixin VeckomenyWishFlow<T extends StatefulWidget> on State<T> {
  late final MenuWishesViewModel wishesVm = MenuWishesViewModel();

  /// The wish the prompt field still holds; null once the text was edited.
  MenuWishFill? get activeFill;

  /// A fill into the prompt field, as the chips make it.
  void pickWish(MenuWishFill fill);

  void disposeWishFlow() => wishesVm.dispose();

  FocusNode get promptFocusNode;
  TextEditingController get promptController;

  /// The change card under the field (V-136).
  final GlobalKey<WeekEditComposerState> weekEditKey = GlobalKey();

  Future<void> runWeekAction(WeekAction action, {bool? pantryFocus});

  /// Meny A: the wish field opened into its box. Focus opens it, so the
  /// places that ask for the field (a refine tap, a voice transcript) do too.
  bool wishOpen = false;

  /// The field and the week keep their state when the box opens and they
  /// move in the tree (the calendar would otherwise reload its week).
  final GlobalKey wishTopKey = GlobalKey();
  final GlobalKey weekKey = GlobalKey();

  void onPromptFocus() {
    if (promptFocusNode.hasFocus && !wishOpen && mounted) {
      setState(() => wishOpen = true);
    }
  }

  void closeWish() {
    promptFocusNode.unfocus();
    if (wishOpen) setState(() => wishOpen = false);
  }

  /// "Avbryt" in the bar's place for the actions while the box is open.
  Widget wishCancelButton(BuildContext context) => ButleryTextButton(
    key: const ValueKey('veckomeny-wish-cancel'),
    label: context.l10n.commonCancel,
    tone: ButleryTextButtonTone.onInk,
    onPressed: closeWish,
  );

  /// The opened box's main button, in the page's floating slot so a snackbar
  /// lifts it instead of covering it; null where no button runs for [state].
  Widget? wishButton(BuildContext context, WeekFillState state, bool busy) {
    final l10n = context.l10n;
    // On a full week the text is a change first, so the button says it reads.
    final isChange = promptController.text.trim().isNotEmpty && !_isLastWish;
    final label = switch (state) {
      WeekFillState.empty => l10n.menuGenerate,
      WeekFillState.partial => l10n.menuFillRestButton,
      WeekFillState.full =>
        isChange ? l10n.weekEditSeeChange : l10n.menuReplanButton,
      _ => null,
    };
    if (label == null) return null;
    return VeckomenyWishButton(
      label: label,
      busy: busy,
      onPressed: () => unawaited(runWishAction(state)),
    );
  }

  bool get _isLastWish {
    final text = promptController.text.trim();
    return text.isNotEmpty &&
        text == context.read<MenuViewModel>().lastPrompt.trim();
  }

  /// The box's main button and the footer's run this for the week on screen.
  ///
  /// V-136: text typed on a week that already has dishes is read as a change
  /// first. A full week answers with the change card whatever the reader made
  /// of it; a partly filled week does only when the reader understood it, and
  /// otherwise takes the text as a wish for the open places.
  ///
  /// The wish stays in the field after a suggestion, so the text the last one
  /// was made from is that wish still, never a change.
  Future<void> runWishAction(WeekFillState state) async {
    closeWish();
    if (!_isLastWish &&
        (state == WeekFillState.partial || state == WeekFillState.full)) {
      final composer = weekEditKey.currentState;
      if (composer != null &&
          await composer.readChange(
            promptController.text,
            keepWhenNotUnderstood: state == WeekFillState.full,
          )) {
        return;
      }
      if (!mounted) return;
    }
    return runWeekAction(switch (state) {
      WeekFillState.partial => WeekAction.fillRest,
      WeekFillState.full => WeekAction.replan,
      _ => WeekAction.suggest,
    });
  }

  /// A live menu has no prompt field to remember a wish from.
  bool get remembersWishes => true;

  Future<void> openWishesSheet() async {
    final fill = await showMenuWishesSheet(context, viewModel: wishesVm);
    if (fill == null) return;
    // Filling the field in the frame that pops the sheet failed a semantics
    // assertion in the widget tests; one frame later it does not.
    await WidgetsBinding.instance.endOfFrame;
    // The opened box holds the focused field; filling it while the sheet is
    // still sliding out fails the same semantics assertion, so wait the exit.
    await Future<void>.delayed(AppMotion.standard);
    if (mounted) pickWish(fill);
  }

  /// Called once per successful generation from the prompt field. A built-in
  /// fill the user did not edit is neither remembered nor offered for saving:
  /// its dish count is worked out from the weekday, so it would be stale next
  /// week.
  Future<void> afterMenuGenerated({
    required String text,
    required bool pantryFocus,
  }) async {
    if (!remembersWishes) return;
    final fill = activeFill;
    final unchangedBuiltIn =
        fill != null &&
        fill.text == text.trim() &&
        (fill.sourceId == VeckomenyQuickPicks.fastSourceId ||
            fill.sourceId == VeckomenyQuickPicks.pantrySourceId);
    await wishesVm.rememberLast(
      text,
      pantryFocus: pantryFocus,
      unchangedBuiltIn: unchangedBuiltIn,
    );
    if (!mounted || unchangedBuiltIn) return;
    final clean = text.trim();
    if (clean.isEmpty || wishesVm.isSaved(clean) || wishesVm.isFull) return;
    SnackBarUtils.showInfo(
      context,
      context.l10n.menuWishSavePrompt,
      actionLabel: context.l10n.commonSave,
      onAction: () => unawaited(_saveWish(clean)),
    );
  }

  Future<void> _saveWish(String text) async {
    final ok = await wishesVm.save(text);
    if (!mounted) return;
    if (ok) {
      SnackBarUtils.showSuccess(context, context.l10n.menuWishSaved);
    } else {
      SnackBarUtils.showFailure(
        context,
        what: wishesVm.error ?? context.l10n.menuWishSaveFailed,
      );
    }
  }
}
