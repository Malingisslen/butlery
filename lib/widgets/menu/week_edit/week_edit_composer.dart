import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/manual_add_check.dart';
import 'package:butlery/viewmodels/menu/week_edit_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/tinted_note.dart';
import 'package:butlery/widgets/menu/week_edit/week_edit_apply.dart';
import 'package:butlery/widgets/menu/week_edit/week_edit_preview_card.dart';

/// The answer to a change typed in the week menu's one field (V-53, V-136):
/// a sentence is read and shown as a card; the week is written only when the
/// card's button is tapped. The field is the wish field in the week's top
/// ([controller]); this widget holds no field of its own. Not shown in Lista,
/// on a live menu, to a teen (who cannot change the household week), on an
/// empty week or on a week that has passed.
class WeekEditComposer extends StatefulWidget {
  const WeekEditComposer({
    required this.asList,
    required this.liveMenu,
    required this.controller,
    this.hidden = false,
    this.replanLabel,
    this.onReplan,
    this.createField,
    this.findingsFor,
    super.key,
  });

  final bool asList;
  final bool liveMenu;

  /// The wish field's text: read when the person asks for it, cleared when
  /// the card is dismissed or the change is written.
  final TextEditingController controller;

  /// The wish box lies open over the week: the card under its scrim is not
  /// offered.
  final bool hidden;

  /// "Planera om hela veckan i stället": takes the text as a wish instead of
  /// a change. Null leaves the card without it.
  final String? replanLabel;
  final VoidCallback? onReplan;

  /// Tests inject the field's recipe, allergen and lexicon sources.
  @visibleForTesting
  final WeekEditViewModel Function(WeeklyMenuPlanViewModel week)? createField;

  @visibleForTesting
  final Future<List<ManualAddFinding>> Function(List<Recipe>)? findingsFor;

  @override
  State<WeekEditComposer> createState() => WeekEditComposerState();
}

class WeekEditComposerState extends State<WeekEditComposer> {
  late final WeekEditViewModel _field;

  @override
  void initState() {
    super.initState();
    final week = context.read<WeeklyMenuPlanViewModel>();
    _field = widget.createField?.call(week) ?? WeekEditViewModel(week: week);
    widget.controller.addListener(_onTextChanged);
  }

  // Clearing the wish field (its own clear button) takes the card away too.
  bool _clearingAfterApply = false;

  void _onTextChanged() {
    if (!_clearingAfterApply &&
        widget.controller.text.isEmpty &&
        _field.preview != null) {
      _field.dismiss();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    _field.dispose();
    super.dispose();
  }

  bool _offered(WeeklyMenuPlanViewModel week) {
    final teen = context.read<HouseholdWeekViewModel?>()?.isTeen ?? false;
    return !(widget.asList ||
        widget.liveMenu ||
        teen ||
        !WeekEditViewModel.offersField(week.plan, clock.now()));
  }

  /// Reads [text] as a change to the week on screen. True when a card now
  /// answers it. A sentence the reader does not understand gets its card only
  /// with [keepWhenNotUnderstood]; otherwise it is dropped and false returned,
  /// so the caller can take the text as a wish.
  Future<bool> readChange(
    String text, {
    required bool keepWhenNotUnderstood,
  }) async {
    final week = context.read<WeeklyMenuPlanViewModel>();
    if (text.trim().isEmpty || !_offered(week)) return false;
    FocusScope.of(context).unfocus();
    await _field.submit(text);
    if (!mounted) return false;
    final preview = _field.preview;
    if (preview == null) return false;
    if (preview is NotUnderstoodPreview && !keepWhenNotUnderstood) {
      _field.dismiss();
      return false;
    }
    return true;
  }

  /// Whether the last sentence was read as a change.
  bool get isUnderstood =>
      _field.preview != null && _field.preview is! NotUnderstoodPreview;

  void _fill(String text) {
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    unawaited(_field.submit(text));
  }

  void _dismiss() {
    widget.controller.clear();
    _field.dismiss();
  }

  void _replanInstead() {
    _field.dismiss();
    widget.onReplan?.call();
  }

  Future<void> _apply() async {
    final week = context.read<WeeklyMenuPlanViewModel>();
    final written = await applyWeekEdit(
      context,
      _field,
      week,
      findingsFor: widget.findingsFor,
    );
    if (written) {
      // A queued next card stays: only the text goes.
      _clearingAfterApply = true;
      widget.controller.clear();
      _clearingAfterApply = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final week = context.watch<WeeklyMenuPlanViewModel>();
    context.watch<HouseholdWeekViewModel?>();
    if (widget.hidden || !_offered(week)) return const SizedBox.shrink();
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: _field,
      builder: (_, _) {
        final showsCard = _field.preview != null;
        if (!showsCard && !_field.showsListBand) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(top: AppDimensions.space12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppDimensions.space8,
            children: [
              if (_field.showsListBand)
                TintedNote.band(
                  child: Row(
                    spacing: AppDimensions.space8,
                    children: [
                      const ButleryIcon(
                        ButleryIcons.refreshCw,
                        size: AppDimensions.iconSizeM,
                      ),
                      Expanded(child: Text(l10n.weekEditListBand)),
                    ],
                  ),
                ),
              WeekEditPreviewCard(
                field: _field,
                onApply: _apply,
                onDismiss: _dismiss,
                onSubmitText: _fill,
              ),
              if (showsCard && widget.onReplan != null)
                ActionButtons.outlinedButton(
                  context,
                  key: const ValueKey('week-edit-replan-instead'),
                  label: widget.replanLabel ?? l10n.weekEditReplanInstead,
                  isExpanded: true,
                  onPressed: _replanInstead,
                ),
            ],
          ),
        );
      },
    );
  }
}
