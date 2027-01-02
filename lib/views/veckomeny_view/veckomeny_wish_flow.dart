import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/wish_slips.dart';
import 'package:butlery/utils/text/one_slip.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/viewmodels/menu_wishes_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/menu/menu_wishes_sheet.dart';
import 'package:butlery/widgets/menu/veckomeny_quick_picks.dart';
import 'package:butlery/widgets/menu/veckomeny_wish_top.dart';
import 'package:butlery/widgets/menu/week_edit/week_edit_composer.dart';
import 'package:butlery/widgets/menu/wish_read_as_row.dart';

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
      WeekFillState.partial => fillRestLabel,
      WeekFillState.full =>
        !isChange
            ? l10n.menuReplanButton
            : _readsAsTwoWeeks
            ? l10n.menuGenerate
            : l10n.weekEditSeeChange,
      _ => null,
    };
    if (label == null) return null;
    return VeckomenyWishButton(
      label: label,
      busy: busy,
      onPressed: () => unawaited(runWishAction(state)),
    );
  }

  /// The button over a partly filled week, by how many weeks the field's wish
  /// fills: a trip is filled one week at a time.
  String get fillRestLabel =>
      !context.read<WeeklyMenuPlanViewModel>().onTrip && _readsAsTwoWeeks
      ? context.l10n.menuFillBothWeeksButton
      : context.l10n.menuFillRestButton;

  bool get _isLastWish {
    final text = promptController.text.trim();
    return text.isNotEmpty &&
        (text == context.read<MenuViewModel>().lastPrompt.trim() ||
            isFilledTwoWeekWish(text) ||
            _isLastWishPutRight);
  }

  /// Whether two weeks were filled from [text] (BUT-2548), which the
  /// suggestion on screen does not always tell.
  bool isFilledTwoWeekWish(String text) => false;

  /// The text last read for how many weeks it asks for; [two] is null until
  /// it has been read.
  ({String text, bool? two})? _weeksRead;

  /// Whether the text in the field asks for two weeks. Read once per text,
  /// and the button follows when the answer is there.
  bool get _readsAsTwoWeeks {
    final menuVm = context.read<MenuViewModel>();
    if (!menuVm.readsWeeks) return false;
    final text = promptController.text;
    if (_weeksRead?.text != text) {
      _weeksRead = (text: text, two: null);
      unawaited(
        menuVm.readTwoWeekWish(text).then((wish) {
          if (!mounted || _weeksRead?.text != text) return;
          setState(() => _weeksRead = (text: text, two: wish != null));
        }),
      );
    }
    return _weeksRead?.two ?? false;
  }

  /// The text the misspelled words were read in, and what they were read as.
  ({String text, List<WishSlip> slips, bool isWish})? _read;

  /// What stood around the word "Ändra" marked in the last wish. The wish with
  /// only that word changed is the wish put right, not a change of the week.
  ({String before, String after, String read})? _around;

  bool get _isLastWishPutRight {
    final around = _around;
    if (around == null) return false;
    final (:before, :after, :read) = around;
    final text = promptController.text;
    if (text.length < before.length + after.length ||
        !text.startsWith(before) ||
        !text.endsWith(after)) {
      return false;
    }
    final word = text
        .substring(before.length, text.length - after.length)
        .trim()
        .toLowerCase();
    return word == read || isOneSlip(word, read);
  }

  // Also asked for by VeckomenyPlacementFlow.
  Future<void> rememberReading(String text, {required bool isWish}) async {
    final slips = await context.read<MenuViewModel>().wishSlipsFor(text);
    if (!mounted) return;
    setState(() {
      _read = (text: text, slips: slips, isWish: isWish);
      _around = null;
    });
  }

  /// Null when nothing was misspelled or the text has changed since.
  Widget? wishReadAsRow() {
    final read = _read;
    if (read == null ||
        read.slips.isEmpty ||
        read.text != promptController.text) {
      return null;
    }
    return WishReadAsRow(slips: read.slips, onEdit: _editSlip);
  }

  void _editSlip(WishSlip slip) {
    final text = promptController.text;
    final place = WishSlips.placeOf(slip.typed, text);
    if (place == null) return;
    final (:start, :end) = place;
    if (_read?.isWish ?? false) {
      _around = (
        before: text.substring(0, start),
        after: text.substring(end),
        read: slip.read,
      );
    }
    // The field moves when the box opens, and in a browser the keyboard does
    // not follow it there, so it takes focus in its new place.
    setState(() => wishOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || promptController.text != text) return;
      promptController.selection = TextSelection(
        baseOffset: start,
        extentOffset: end,
      );
      promptFocusNode.requestFocus();
    });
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
  ///
  /// BUT-2548: nor is a wish for two weeks, which only fills what is open and
  /// so never replans a full week it was not made for.
  Future<void> runWishAction(WeekFillState state) async {
    closeWish();
    final menuVm = context.read<MenuViewModel>();
    if (menuVm.readsWeeks && !_isLastWish) {
      final wish = await menuVm.readTwoWeekWish(promptController.text);
      if (!mounted) return;
      if (wish != null) {
        return runWeekAction(
          state == WeekFillState.partial
              ? WeekAction.fillRest
              : WeekAction.suggest,
        );
      }
    }
    if (!_isLastWish &&
        (state == WeekFillState.partial || state == WeekFillState.full)) {
      final composer = weekEditKey.currentState;
      if (composer != null &&
          await composer.readChange(
            promptController.text,
            keepWhenNotUnderstood: state == WeekFillState.full,
          )) {
        if (mounted && composer.isUnderstood) {
          await rememberReading(promptController.text, isWish: false);
        }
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
