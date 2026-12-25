import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/household_answers_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/icons/butlery_expansion_chevron.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/settings/portion_size_tile.dart';
import 'package:butlery/widgets/tagging/household_answer_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';

/// Ingredients that could not be counted, each with the reason in words and,
/// when no food matched, a way to pick one.
class NutritionMissingList extends StatelessWidget {
  const NutritionMissingList({
    super.key,
    required this.lines,
    required this.onPick,
    required this.onEnterAmount,
    this.heading,
    this.answers,
  });

  /// The lines the household can say what they are; null where it is not
  /// asked.
  final HouseholdAnswersViewModel? answers;

  /// Replaces the default heading when the list is the way to a figure
  /// rather than a footnote to one.
  final String? heading;
  final List<NutritionLine> lines;
  final void Function(NutritionLine line) onPick;
  final void Function(NutritionLine line) onEnterAmount;

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            heading ?? l10n.nutritionMissingHeading,
            style: AppTextStyles.titleBold.copyWith(color: cs.onSurface),
          ),
        ),
        ButlerySheetCard(
          margin: false,
          rows: [
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppDimensions.space4,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.nutritionMissingLine(
                          line.name,
                          line.status == NutritionLineStatus.noMatch
                              ? l10n.nutritionReasonNoMatch
                              : l10n.nutritionReasonNoAmount,
                        ),
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                    if (line.status == NutritionLineStatus.noMatch)
                      ?_foodButton(context, line),
                    if (line.status == NutritionLineStatus.noAmount &&
                        line.storageKey != null &&
                        line.food != null)
                      Semantics(
                        label: l10n.a11yNutritionEnterAmountFor(line.name),
                        button: true,
                        excludeSemantics: true,
                        onTap: () => onEnterAmount(line),
                        child: ButleryTextButton(
                          onPressed: () => onEnterAmount(line),
                          label: l10n.nutritionEnterAmount,
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  /// "Säg vad varan är" for one the app does not know at all: that answer is
  /// also what the allergens rest on. A food the app knows but has no figures
  /// for gets the picker over the nutrition table.
  Widget? _foodButton(BuildContext context, NutritionLine line) {
    final l10n = context.l10n;
    final answers = this.answers;
    final unknown = answers?.lineFor(line.name);
    if (answers != null &&
        answers.canAnswer &&
        unknown != null &&
        unknown.current == null) {
      final saving = answers.isSaving(unknown);
      return ButleryTextButton(
        label: saving ? l10n.foodSaving : l10n.foodSayWhat,
        semanticLabel: saving ? null : l10n.a11yFoodSayWhat(line.name),
        onPressed: saving
            ? null
            : () => askWhatFoodIs(context, viewModel: answers, line: unknown),
      );
    }
    if (line.storageKey == null) return null;
    return Semantics(
      label: l10n.a11yNutritionPickFoodFor(line.name),
      button: true,
      excludeSemantics: true,
      onTap: () => onPick(line),
      child: ButleryTextButton(
        onPressed: () => onPick(line),
        label: l10n.nutritionPickFood,
      ),
    );
  }
}

/// Lines the recipe gives no amount for ("salt", "persilja till garnering"),
/// as one heading and one list: they are not counted and not missing.
class NutritionNotIncludedSection extends StatelessWidget {
  const NutritionNotIncludedSection({super.key, required this.lines});

  final List<NutritionLine> lines;

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return Column(
      key: const ValueKey('nutrition-not-included'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            l10n.nutritionNotIncludedHeading,
            style: AppTextStyles.titleBold.copyWith(color: cs.onSurface),
          ),
        ),
        const SizedBox(height: AppDimensions.space4),
        Text(
          lines.map(_asWritten).join(', '),
          style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
        ),
        const SizedBox(height: AppDimensions.space4),
        Text(
          l10n.nutritionNotIncludedExplain,
          style: AppTextStyles.bodySmall.copyWith(color: cs.onSurfaceVariant),
        ),
      ],
    );
  }

  /// The line as the recipe writes it, lowercased at the start so it reads
  /// inside a list ("Salt" → "salt"); "GI-mjöl" keeps its capitals.
  static String _asWritten(NutritionLine line) {
    final text = line.text.isEmpty ? line.name : line.text;
    if (text.length > 1 &&
        text[1] == text[1].toUpperCase() &&
        text[1] != text[1].toLowerCase()) {
      return text;
    }
    return text.isEmpty ? text : text[0].toLowerCase() + text.substring(1);
  }
}

/// The counted ingredients with the food each was matched to, and a way for
/// the household to change that food. A line counted as a nearest relative, or
/// as the edible part of a weight with bone or shell, is marked "Uppskattad";
/// a nearest relative offers another food; a line with an estimated
/// amount offers a change of its amount instead.
class NutritionIngredientsSection extends StatelessWidget {
  const NutritionIngredientsSection({
    super.key,
    required this.lines,
    required this.onChange,
    required this.onChangeAmount,
  });

  final List<NutritionLine> lines;
  final void Function(NutritionLine line) onChange;
  final void Function(NutritionLine line) onChangeAmount;

  @override
  Widget build(BuildContext context) {
    final counted = lines.where((l) => l.isCounted).toList();
    if (counted.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text(
        l10n.nutritionIngredientsHeading,
        style: AppTextStyles.titleBold.copyWith(color: cs.onSurface),
      ),
      trailing: const ButleryExpansionChevron(),
      shape: const Border(),
      collapsedShape: const Border(),
      children: [
        ButlerySheetCard(
          margin: false,
          rows: [
            for (final line in counted)
              Padding(
                key: ValueKey('nutrition-line-${line.storageKey ?? line.name}'),
                padding: const EdgeInsets.symmetric(
                  vertical: AppDimensions.space4,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            line.name,
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: cs.onSurface,
                            ),
                          ),
                          if (line.isEstimatedFood)
                            Semantics(
                              label: l10n.a11yNutritionCountedAsRelative(
                                line.food!.name,
                              ),
                              excludeSemantics: true,
                              child: Text.rich(
                                TextSpan(
                                  text: '${_countedAs(l10n, line)} ',
                                  children: [
                                    TextSpan(
                                      text: l10n.nutritionRelativeMark,
                                      style: AppTextStyles.labelLarge.copyWith(
                                        color: cs.onSurface,
                                      ),
                                    ),
                                  ],
                                ),
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            )
                          else
                            Text(
                              _countedAs(l10n, line),
                              style: AppTextStyles.bodySmall.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          if (line.status == NutritionLineStatus.estimated)
                            Text(
                              l10n.nutritionEstimatedAmountBadge,
                              style: AppTextStyles.labelLarge.copyWith(
                                color: cs.onSurface,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (line.storageKey != null)
                      _ChangeButton(
                        semanticLabel: _changesAmount(line)
                            ? l10n.a11yNutritionChangeAmountFor(line.name)
                            : l10n.a11yNutritionChangeFoodFor(line.name),
                        onPressed: () => _changesAmount(line)
                            ? onChangeAmount(line)
                            : onChange(line),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// The food of a nearest relative is the larger guess, so its Ändra opens
/// the food picker even when the amount is estimated too.
bool _changesAmount(NutritionLine line) =>
    line.status == NutritionLineStatus.estimated && !line.relative;

String _countedAs(AppLocalizations l10n, NutritionLine line) {
  final own =
      line.amountSource == NutritionAmountSource.household ||
      line.amountSource == NutritionAmountSource.thisRecipe;
  return own
      ? l10n.nutritionCountedAsOwn(line.food!.name)
      : l10n.nutritionCountedAs(line.food!.name);
}

class _ChangeButton extends StatelessWidget {
  const _ChangeButton({required this.semanticLabel, required this.onPressed});

  final String semanticLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel,
      button: true,
      excludeSemantics: true,
      onTap: onPressed,
      child: ButleryTextButton(
        onPressed: onPressed,
        label: context.l10n.nutritionChange,
      ),
    );
  }
}

/// Shown when a counted line follows the user's portion size: the size chosen
/// and a way to change it, through the same sheet as Appinställningar.
/// [onChanged] gets the size that was saved.
class NutritionPortionSizeSection extends StatefulWidget {
  const NutritionPortionSizeSection({super.key, required this.onChanged});

  final void Function(PortionSize size) onChanged;

  @override
  State<NutritionPortionSizeSection> createState() =>
      _NutritionPortionSizeSectionState();
}

class _NutritionPortionSizeSectionState
    extends State<NutritionPortionSizeSection> {
  late final OwnProfileReader _profile;
  late final OwnProfileEditor _editor;

  @override
  void initState() {
    super.initState();
    _profile = ServiceLocator.get<OwnProfileReader>();
    _editor = ServiceLocator.get<OwnProfileEditor>();
  }

  PortionSize get _current =>
      _profile.currentUserProfile?.portionSize ?? PortionSize.normal;

  Future<void> _change() async {
    final saved = await pickPortionSize(
      context,
      current: _current,
      editor: _editor,
    );
    if (saved == null || !mounted) return;
    setState(() {});
    widget.onChanged(saved);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ButleryListSection(
      title: l10n.nutritionPortionSizeChosen(portionSizeLabel(l10n, _current)),
      rows: [
        ButleryListRow(label: l10n.nutritionChangePortionSize, onTap: _change),
      ],
    );
  }
}
