/// The three ways into an import gap. Each writes to that gap alone.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/router/photo_part_route.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/import/gap_text_reader.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/utils/text/import_fractions.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';
import 'package:butlery/widgets/import/photo_part_handback.dart';

/// The word for [gap] inside a sentence.
String importGapPart(AppLocalizations l10n, ImportGap gap) => switch (gap) {
  ImportGap.title => l10n.importGapPartTitle,
  ImportGap.ingredients => l10n.importGapPartIngredients,
  ImportGap.steps => l10n.importGapPartSteps,
  ImportGap.portions => l10n.importGapPartPortions,
};

const _reader = GapTextReader();

class ImportGapFill {
  const ImportGapFill({
    required this.gap,
    required this.viewModel,
    required this.writeHere,
    this.titleController,
    this.yieldController,
  });

  final ImportGap gap;
  final RecipeFormViewModel viewModel;

  /// Opens the field itself for typing.
  final VoidCallback writeHere;
  final TextEditingController? titleController;
  final TextEditingController? yieldController;

  /// Servings have only plus and minus in the form, so a number is typed in a
  /// sheet.
  Future<void> write(BuildContext context) async {
    if (gap != ImportGap.portions) {
      writeHere();
      return;
    }
    await _sheet(context, initial: '', number: true);
  }

  Future<void> paste(BuildContext context) async {
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    if (!context.mounted) return;
    await _sheet(context, initial: (clipboard?.text).orEmpty());
  }

  Future<void> photo(BuildContext context) async {
    final outcome = await PhotoPartHandback.openForGap(context, gap);
    if (outcome == null || !context.mounted) return;
    switch (outcome) {
      case PhotoGapWriteIn():
        await write(context);
      case PhotoGapRead(:final recipe, :final text):
        final added =
            recipe != null &&
            switch (gap) {
              ImportGap.title =>
                !isPlaceholderTitle(recipe.title) &&
                    _addTitle(context, _reader.title(recipe.title)),
              ImportGap.portions =>
                _addPortions(context, recipe.portions) ||
                    _addYield(context, recipe.core.yieldText),
              ImportGap.ingredients => _addLines(context, recipe.ingredients),
              ImportGap.steps => _addLines(context, recipe.instructions),
            };
        if (added || !context.mounted) return;
        // Nothing for this gap in the recipe that was read: the user picks it
        // out of the picture's text.
        await _sheet(context, initial: text);
    }
  }

  Future<void> _sheet(
    BuildContext context, {
    required String initial,
    bool number = false,
  }) => showButlerySheet<void>(
    context: context,
    builder: (_) => _GapTextSheet(
      gap: gap,
      initial: initial,
      number: number,
      onAdd: (text) => _addText(context, text),
    ),
  );

  bool _addText(BuildContext context, String text) {
    switch (gap) {
      case ImportGap.title:
        return _addTitle(context, _reader.title(text));
      case ImportGap.portions:
        return _addPortions(context, _reader.portions(text)) ||
            _addYield(context, _reader.makes(text));
      case ImportGap.ingredients || ImportGap.steps:
        return _addLines(context, _reader.lines(gap, text));
    }
  }

  bool _addTitle(BuildContext context, String? title) {
    if (title == null) return false;
    titleController?.text = title;
    viewModel.setTitle(title);
    SnackBarUtils.showSuccess(context, context.l10n.importGapTitleAdded);
    return true;
  }

  bool _addPortions(BuildContext context, int? portions) {
    if (portions == null || portions < 1 || portions > 100) return false;
    viewModel.setPortions(portions);
    SnackBarUtils.showSuccess(context, context.l10n.importGapPortionsAdded);
    return true;
  }

  bool _addYield(BuildContext context, String? makes) {
    if (makes == null) return false;
    yieldController?.text = makes;
    viewModel.setYieldText(makes);
    SnackBarUtils.showSuccess(context, context.l10n.importGapYieldAdded);
    return true;
  }

  bool _addLines(BuildContext context, List<String> lines) {
    final steps = gap == ImportGap.steps;
    final written = steps
        ? viewModel.state.appendSpokenInstructions(lines)
        : viewModel.state.appendSpokenIngredients([
            for (final line in lines) ImportFractions.line(line),
          ]);
    if (written.lines.isEmpty) return false;
    if (written.skipped > 0) {
      SnackBarUtils.showWarning(context, context.l10n.importGapAddedPartly);
    } else {
      SnackBarUtils.showSuccess(
        context,
        steps
            ? context.l10n.importGapStepsAdded
            : context.l10n.importGapIngredientsAdded,
      );
    }
    return true;
  }
}

class _GapTextSheet extends StatefulWidget {
  const _GapTextSheet({
    required this.gap,
    required this.initial,
    required this.number,
    required this.onAdd,
  });

  final ImportGap gap;
  final String initial;

  /// The user types the servings rather than pastes a text.
  final bool number;
  final bool Function(String text) onAdd;

  @override
  State<_GapTextSheet> createState() => _GapTextSheetState();
}

class _GapTextSheetState extends State<_GapTextSheet> {
  late final _text = TextEditingController(text: widget.initial);
  bool _nothingFound = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _add() {
    if (widget.onAdd(_text.text)) {
      Navigator.pop(context);
      return;
    }
    setState(() => _nothingFound = true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final gap = widget.gap;
    final part = importGapPart(l10n, gap);
    final long = gap == ImportGap.ingredients || gap == ImportGap.steps;
    return ButlerySheetFrame(
      title: widget.number
          ? l10n.importGapPortionsSheetTitle
          : l10n.importGapPasteSheetTitle(part),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StyledInput(
            key: const ValueKey('importGapText'),
            controller: _text,
            semanticLabel: l10n.importGapPasteSheetTitle(part),
            autofocus: true,
            minLines: long ? 5 : 1,
            maxLines: long ? 10 : 2,
            keyboardType: widget.number
                ? TextInputType.number
                : TextInputType.multiline,
            errorText: _nothingFound
                ? switch (gap) {
                    ImportGap.title => l10n.importGapNotFoundTitle,
                    ImportGap.ingredients => l10n.importGapNotFoundIngredients,
                    ImportGap.steps => l10n.importGapNotFoundSteps,
                    ImportGap.portions => l10n.importGapNotFoundPortions,
                  }
                : null,
          ),
          const SizedBox(height: AppDimensions.space12),
          FormButton(
            key: const ValueKey('importGapAdd'),
            label: l10n.importGapAdd,
            expand: true,
            onPressed: _add,
          ),
          Center(
            child: ButleryTextButton(
              label: l10n.commonCancel,
              onPressed: () => Navigator.pop(context),
            ),
          ),
          const SizedBox(height: AppDimensions.space8),
        ],
      ),
    );
  }
}
