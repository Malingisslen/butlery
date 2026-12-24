import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/recipe/original_diff.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/utils/text/ingredient_parser.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';
import 'package:butlery/widgets/recipe/dashed_outline.dart';
import 'package:butlery/widgets/recipe/recipe_section_heading.dart';
import 'package:flutter/material.dart';

/// A recipe's ingredients and steps for reading beside its original. Rows that
/// differ are marked where they stand, each with its own button.
class ComparedRecipe extends StatelessWidget {
  const ComparedRecipe({
    required this.ingredients,
    required this.steps,
    this.about = const [],
    this.intro,
    this.isChosen,
    this.onChoose,
    super.key,
  });

  /// The recipe alone, with nothing marked.
  factory ComparedRecipe.plain(Recipe recipe, {Key? key}) {
    final sections = recipe.core.alignedInstructionSections;
    return ComparedRecipe(
      key: key,
      ingredients: [
        for (final entry in recipe.structuredIngredients)
          ComparedRow(text: entry.raw, section: entry.section),
      ],
      steps: [
        for (var i = 0; i < recipe.instructions.length; i++)
          ComparedRow(
            text: recipe.instructions[i],
            section: RecipeIngredient.normalizeSection(sections?[i]),
            mineIndex: i,
          ),
      ],
    );
  }

  final List<ComparedRow> ingredients;
  final List<ComparedRow> steps;

  /// Title, description, portions and time, when they differ.
  final List<OriginalDifference> about;
  final String? intro;
  final bool Function(OriginalDifference difference)? isChosen;
  final void Function(OriginalDifference difference, {required bool chosen})?
  onChoose;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(AppDimensions.space16),
      children: [
        if (intro case final text?)
          Text(
            text,
            style: AppTextStyles.bodyMedium.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        if (about.isNotEmpty) ...[
          _Heading(l.recipeDiffAbout),
          for (final d in about)
            _marked(
              d,
              mine: d.mine == null ? null : _fieldText(context, d, d.mine!),
              original: _fieldText(context, d, d.original),
            ),
        ],
        if (ingredients.isNotEmpty) _Heading(l.recipeIngredients),
        ..._rows(
          ingredients,
          plain: (row) => _PlainRow(child: IngredientLineText(row.text)),
        ),
        if (steps.isNotEmpty) _Heading(l.recipeMethodHeading),
        ..._rows(
          steps,
          plain: (row) => _PlainRow(
            number: row.mineIndex! + 1,
            child: Text(row.text, style: AppTextStyles.bodyMedium),
          ),
        ),
      ],
    );
  }

  List<Widget> _rows(
    List<ComparedRow> rows, {
    required Widget Function(ComparedRow row) plain,
  }) {
    final widgets = <Widget>[];
    String? section;
    for (final row in rows) {
      if (row.section != section) {
        section = row.section;
        if (section != null && section.isNotEmpty) {
          widgets.add(RecipeSectionHeading(label: section));
        }
      }
      final d = row.difference;
      widgets.add(
        d == null ? plain(row) : _marked(d, mine: d.mine, original: d.original),
      );
    }
    return widgets;
  }

  Widget _marked(
    OriginalDifference d, {
    required String? mine,
    required String original,
  }) => MarkedDifference(
    key: ObjectKey(d),
    mine: mine,
    original: original,
    isIngredient: d.field == DifferenceField.ingredient,
    chosen: isChosen?.call(d) ?? false,
    onChanged: (chosen) => onChoose?.call(d, chosen: chosen),
  );

  static String _fieldText(
    BuildContext context,
    OriginalDifference d,
    String value,
  ) {
    final l = context.l10n;
    return switch (d.field) {
      DifferenceField.title => l.recipeDiffTitleRow(value),
      DifferenceField.description => l.recipeDiffDescriptionRow(value),
      DifferenceField.portions => l.recipeFormatPortions(int.parse(value)),
      DifferenceField.time => l.recipeRowMinutes(int.parse(value)),
      DifferenceField.ingredient || DifferenceField.step => value,
    };
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(
      top: AppDimensions.space16,
      bottom: AppDimensions.space8,
    ),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: AppTextStyles.titleBold.copyWith(
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    ),
  );
}

class _PlainRow extends StatelessWidget {
  const _PlainRow({required this.child, this.number});

  final Widget child;
  final int? number;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(
        minHeight: AppDimensions.minTouchTarget,
      ),
      // In line with the section headings and the text of the marked rows.
      margin: const EdgeInsets.symmetric(horizontal: AppDimensions.space12),
      padding: const EdgeInsets.symmetric(vertical: AppDimensions.space8),
      alignment: AlignmentDirectional.centerStart,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: number == null
          ? child
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$number',
                  style: AppTextStyles.bodyBold.copyWith(color: cs.onSurface),
                ),
                const SizedBox(width: AppDimensions.space12),
                Expanded(child: child),
              ],
            ),
    );
  }
}

/// An ingredient as it was written, its amount in bold.
class IngredientLineText extends StatelessWidget {
  const IngredientLineText(this.line, {this.struck = false, super.key});

  final String line;
  final bool struck;

  static final _number = RegExp(r'^[\d½¼¾⅓⅔⅛][\d½¼¾⅓⅔⅛.,/ ]*(?=\s)');

  static int _amountEnd(String line) {
    final amount =
        IngredientParser.writtenAmount(line) ?? _number.stringMatch(line);
    if (amount == null || !line.startsWith(amount)) return 0;
    final unit = IngredientParser.parseIngredient(line).unit;
    final withUnit = '$amount $unit ';
    return unit.isNotEmpty && line.startsWith(withUnit)
        ? withUnit.length
        : amount.length;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final end = _amountEnd(line);
    final color = struck ? cs.onSurfaceVariant : cs.onSurface;
    final decoration = struck ? TextDecoration.lineThrough : null;
    return Text.rich(
      TextSpan(
        style: AppTextStyles.bodyMedium.copyWith(
          color: color,
          decoration: decoration,
        ),
        children: [
          if (end > 0)
            TextSpan(
              text: line.substring(0, end),
              style: AppTextStyles.bodyBold.copyWith(
                color: color,
                decoration: decoration,
              ),
            ),
          TextSpan(text: line.substring(end)),
        ],
      ),
    );
  }
}

/// One thing the original has or says otherwise. The button shows at once what
/// the row becomes; nothing is saved here.
class MarkedDifference extends StatelessWidget {
  const MarkedDifference({
    required this.mine,
    required this.original,
    required this.isIngredient,
    required this.chosen,
    required this.onChanged,
    super.key,
  });

  /// Null when only the original has it.
  final String? mine;
  final String original;
  final bool isIngredient;
  final bool chosen;
  final ValueChanged<bool> onChanged;

  Widget _text(BuildContext context, String text, {bool struck = false}) {
    if (isIngredient) return IngredientLineText(text, struck: struck);
    final cs = Theme.of(context).colorScheme;
    return Text(
      text,
      style: AppTextStyles.bodyMedium.copyWith(
        color: struck ? cs.onSurfaceVariant : cs.onSurface,
        decoration: struck ? TextDecoration.lineThrough : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final own = mine;
    final note = switch ((own, chosen)) {
      (null, false) => l.recipeDiffInOriginal,
      (null, true) => l.recipeDiffWillBeAdded,
      (_, false) => l.recipeDiffOriginal(original),
      (_, true) => l.recipeDiffWillBeSwapped,
    };
    final content = Padding(
      padding: const EdgeInsets.all(AppDimensions.space12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The line under says that it is swapped, which a screen reader
          // cannot hear from the strike.
          if (own != null && chosen)
            ExcludeSemantics(child: _text(context, own, struck: true)),
          _text(context, chosen ? original : own ?? original),
          const SizedBox(height: AppDimensions.space4),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppDimensions.space12,
            runSpacing: AppDimensions.space4,
            children: [
              Text(
                note,
                style: AppTextStyles.bodySmall.copyWith(color: cs.onSurface),
              ),
              ActionButtons.outlinedButton(
                context,
                label: chosen
                    ? l.commonUndo
                    : own == null
                    ? l.commonAdd
                    : l.recipeDiffSwap,
                semanticLabel: chosen
                    ? l.a11yRecipeDiffUndo(original)
                    : own == null
                    ? l.a11yRecipeDiffAdd(original)
                    : l.a11yRecipeDiffSwap(own, original),
                onPressed: () => onChanged(!chosen),
              ),
            ],
          ),
        ],
      ),
    );
    final marker = AppModeColors.actionPrimary(cs.brightness);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimensions.space4),
      child: ButleryOutlinedBox(
        paintOnly: true,
        color: chosen
            ? context.modeColors.surfaceCard
            : context.modeColors.surfaceTintAccent,
        borderColor: chosen
            ? cs.outline
            : own == null
            ? null
            : marker,
        child: own == null && !chosen
            ? DashedOutline(
                color: marker,
                radius: AppDimensions.radiusCard,
                child: content,
              )
            : content,
      ),
    );
  }
}
