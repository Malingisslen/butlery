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
import 'package:butlery/widgets/common/butlery_search_box.dart';
import 'package:butlery/widgets/common/buttons/app_icon_button.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/tinted_note.dart';
import 'package:butlery/widgets/menu/week_edit/week_edit_apply.dart';
import 'package:butlery/widgets/menu/week_edit/week_edit_preview_card.dart';
import 'package:butlery/widgets/voice/voice_prompt_button.dart';

/// "Vad vill du ändra?": the search field at the top of the Kalender week
/// (V-53). A sentence is read and shown as a card; the week is written only
/// when the card's button is tapped. Not shown in Lista, on a live menu, to a
/// teen (who cannot change the household week), on an empty week or on a
/// week that has passed.
class WeekEditComposer extends StatefulWidget {
  const WeekEditComposer({
    required this.asList,
    required this.liveMenu,
    this.hidden = false,
    this.createField,
    this.findingsFor,
    super.key,
  });

  final bool asList;
  final bool liveMenu;

  /// The wish box lies open over the week: the field under its scrim is not
  /// offered, and keeps its text for when the box closes.
  final bool hidden;

  /// Tests inject the field's recipe, allergen and lexicon sources.
  @visibleForTesting
  final WeekEditViewModel Function(WeeklyMenuPlanViewModel week)? createField;

  @visibleForTesting
  final Future<List<ManualAddFinding>> Function(List<Recipe>)? findingsFor;

  @override
  State<WeekEditComposer> createState() => _WeekEditComposerState();
}

class _WeekEditComposerState extends State<WeekEditComposer> {
  late final WeekEditViewModel _field;
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    final week = context.read<WeeklyMenuPlanViewModel>();
    _field = widget.createField?.call(week) ?? WeekEditViewModel(week: week);
  }

  @override
  void dispose() {
    _field.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _submit(String text) {
    FocusScope.of(context).unfocus();
    _field.submit(text);
  }

  void _fill(String text) {
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _submit(text);
  }

  void _dismiss() {
    _controller.clear();
    _field.dismiss();
  }

  Future<void> _apply() async {
    final week = context.read<WeeklyMenuPlanViewModel>();
    final written = await applyWeekEdit(
      context,
      _field,
      week,
      findingsFor: widget.findingsFor,
    );
    if (written) _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    final week = context.watch<WeeklyMenuPlanViewModel>();
    final teen = context.watch<HouseholdWeekViewModel?>()?.isTeen ?? false;
    if (widget.asList ||
        widget.hidden ||
        widget.liveMenu ||
        teen ||
        !WeekEditViewModel.offersField(week.plan, clock.now())) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(top: AppDimensions.space12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppDimensions.space8,
        children: [
          ListenableBuilder(
            listenable: Listenable.merge([_field, _controller]),
            builder: (_, _) =>
                _field.preview == null &&
                    !_field.isReading &&
                    _controller.text.isEmpty
                ? WeekEditExampleChips(onPick: _fill)
                : const SizedBox.shrink(),
          ),
          // Built from state that does not change per keystroke, so typing
          // never rebuilds the input; only the button inside it listens.
          ButlerySearchBox(
            controller: _controller,
            hintText: l10n.weekEditHint,
            onSubmitted: _submit,
            onClear: _field.dismiss,
            trailing: _Trailing(
              controller: _controller,
              onSend: () => _submit(_controller.text),
              onTranscript: (text) {
                _controller.value = TextEditingValue(
                  text: text,
                  selection: TextSelection.collapsed(offset: text.length),
                );
              },
            ),
          ),
          ListenableBuilder(
            listenable: _field,
            builder: (_, _) => Column(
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
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Trailing extends StatelessWidget {
  const _Trailing({
    required this.controller,
    required this.onSend,
    required this.onTranscript,
  });

  final TextEditingController controller;
  final VoidCallback onSend;
  final ValueChanged<String> onTranscript;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => controller.text.isEmpty
          // The transcript lands editable; the person sends it.
          ? VoicePromptButton(onTranscript: onTranscript)
          : AppIconButton(
              icon: ButleryIcons.send,
              iconSize: AppDimensions.iconSizeM,
              semanticLabel: context.l10n.commonSend,
              onPressed: onSend,
            ),
    );
  }
}
