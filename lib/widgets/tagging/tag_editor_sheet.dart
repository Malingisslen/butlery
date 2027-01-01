// lib/widgets/tagging/tag_editor_sheet.dart
//
// "Hantera taggar": the recipe's tags, its allergens and its diets, corrected
// for this recipe only (BUT-2483, sketch 3).
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/recipe/meal_types.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:butlery/services/tagging/tag_editing_service.dart';
import 'package:butlery/services/tagging/tag_override_draft.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/utils/allergen_label.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/chips/butlery_action_chip.dart';
import 'package:butlery/widgets/common/dialogs/confirmation_dialogs.dart';
import 'package:butlery/widgets/common/feedback/partial_outcome.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';
import 'package:butlery/widgets/tagging/tag_editor_status_card.dart';
import 'package:butlery/widgets/tagging/tag_editor_tags.dart';

/// Result returned when the user saves in [TagEditorSheet]: both the updated
/// [overrides] and the chosen [mealType] (BUT-2793).
class TagEditorResult {
  const TagEditorResult({
    required this.overrides,
    required this.mealType,
  });

  final TagOverrides overrides;
  final String mealType;
}

/// Closes with [TagEditorResult] when saved, or null.
class TagEditorSheet extends StatefulWidget {
  const TagEditorSheet({required this.recipe, super.key});

  final Recipe recipe;

  static Future<TagEditorResult?> show(BuildContext context, Recipe recipe) =>
      showButlerySheet<TagEditorResult>(
        context: context,
        maxHeightFraction: 0.9,
        builder: (_) => TagEditorSheet(recipe: recipe),
      );

  @override
  State<TagEditorSheet> createState() => _TagEditorSheetState();
}

class _TagEditorSheetState extends State<TagEditorSheet> {
  late final TagOverrideDraft _draft;
  late String _mealType;

  @override
  void initState() {
    super.initState();
    _mealType = widget.recipe.core.mealType;
    final prefs = ServiceLocator.tryGet<OwnProfileReader>()
        ?.currentUserProfile
        ?.allergenPreferences;
    _draft = TagOverrideDraft(
      widget.recipe,
      trackedAllergens: prefs?.trackedAllergens ?? const {},
      trackedDiets: prefs?.trackedDietary ?? const {},
    );
  }

  List<String> get _mealTypeOptions {
    final normalized = MealTypes.normalize(_mealType);
    return [
      if (normalized.isNotEmpty && !MealTypes.all.contains(normalized))
        normalized,
      ...MealTypes.all,
    ];
  }

  Future<void> _save() async {
    final removed = _draft.removedWarnings;
    if (removed.isNotEmpty && !await _confirmRemoval(removed)) return;
    final unchecked = _draft.uncheckedCleared;
    if (unchecked.isNotEmpty) {
      if (!mounted || !await _confirmUnchecked(unchecked)) return;
    }
    for (final diet in _draft.unprovenDiets) {
      if (!mounted || !await _confirmDiet(diet)) return;
    }
    if (!mounted) return;
    _logAllergenChanges(_draft.allergenCorrections);
    Navigator.of(context).pop(
      TagEditorResult(
        overrides: _draft.toOverrides(clock.now()),
        mealType: _mealType,
      ),
    );
  }

  /// One question for every allergen this save stops warning of.
  Future<bool> _confirmRemoval(List<String> removed) {
    final l10n = context.l10n;
    String name(String key) => allergenLabel(l10n, key).toLowerCase();
    final names = _joined(removed);
    final lines = [
      for (final key in removed)
        if (_draft.app(ChoiceKeyKind.allergen, key) != TriState.contains)
          l10n.tagAllergenRemoveMarked(name(key))
        else
          switch (TagEditingService.triggeringIngredients(widget.recipe, key)) {
            [final ingredient, ...] => l10n.tagAllergenRemoveFoundIn(
              name(key),
              ingredient,
            ),
            _ => l10n.tagAllergenRemoveFound(name(key)),
          },
      l10n.tagAllergenRemoveConsequence(removed.length, names),
    ];
    return ConfirmationDialogs.showDestructiveConfirmationDialog(
      context,
      title: l10n.tagAllergenRemoveTitle(names),
      message: lines.join(' '),
      confirmText: l10n.tagAllergenRemoveConfirm,
    );
  }

  /// One question for every allergen this save calls "Innehåller inte" without
  /// the app having checked it. It never says the app found one.
  Future<bool> _confirmUnchecked(List<String> unchecked) {
    final l10n = context.l10n;
    final names = _joined(unchecked);
    return ConfirmationDialogs.showDestructiveConfirmationDialog(
      context,
      title: l10n.tagAllergenUncheckedTitle(names),
      message: [
        l10n.tagAllergenUncheckedReason(names),
        l10n.tagAllergenUncheckedConsequence(names),
      ].join(' '),
      confirmText: l10n.tagDietConfirmAction,
    );
  }

  /// The allergens as they stand in a sentence: "mjölk och selleri".
  String _joined(List<String> allergens) => PartialOutcome.joinNames([
    for (final key in allergens) allergenLabel(context.l10n, key).toLowerCase(),
  ], context.l10n.partialOutcomeListAnd);

  /// A diet the app does not say yes to is asked about by itself.
  Future<bool> _confirmDiet(String key) {
    final l10n = context.l10n;
    final diet = DietaryConfig.getByKey(key)?.tagSv ?? key;
    return ConfirmationDialogs.showConfirmationDialog(
      context,
      title: l10n.tagDietConfirmTitle(diet),
      message: [
        _draft.app(ChoiceKeyKind.diet, key) == TriState.contains
            ? l10n.tagDietConfirmAppSaysNot
            : l10n.tagDietConfirmAppUnsure,
        l10n.tagDietConfirmConsequence(diet),
      ].join(' '),
      confirmText: l10n.tagDietConfirmAction,
    );
  }

  /// Records each changed allergen choice through the editing service, which
  /// keeps the correction log; signed out, nothing is recorded.
  void _logAllergenChanges(Map<String, TriState> changed) {
    final service = ServiceLocator.tryGet<TagEditingService>();
    final uid = ServiceLocator.tryGet<PermissionService>()?.currentUserId;
    if (service == null || uid == null) return;
    for (final e in changed.entries) {
      service.applyAllergenOverride(
        recipe: widget.recipe,
        allergenKey: e.key,
        newStatus: e.value,
        editedBy: uid,
        userConfirmed: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    void changed() => setState(() {});
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ButlerySheetHeader(title: l10n.tagManageTags),
          Flexible(
            child: SingleChildScrollView(
              child: ButlerySheetBody(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TagEditorTags(draft: _draft, onChanged: changed),
                    const SizedBox(height: AppDimensions.space16),
                    SectionHeading(l10n.tagMealTypeSection),
                    const SizedBox(height: AppDimensions.space4),
                    ButlerySheetCard(
                      margin: false,
                      rows: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppDimensions.space12,
                          ),
                          child: Wrap(
                            spacing: AppDimensions.space8,
                            runSpacing: AppDimensions.space4,
                            children: [
                              for (final type in _mealTypeOptions)
                                ButleryChoiceChip(
                                  key: ValueKey('tag-editor-meal-type-$type'),
                                  label: type,
                                  selected:
                                      MealTypes.normalize(_mealType) == type,
                                  onSelected: (_) =>
                                      setState(() => _mealType = type),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (_draft.allergens.isNotEmpty ||
                        _draft.diets.isNotEmpty) ...[
                      const SizedBox(height: AppDimensions.space16),
                      SectionHeading(l10n.tagAllergenDietSection),
                      const SizedBox(height: AppDimensions.space4),
                      TagEditorStatusCard(draft: _draft, onChanged: changed),
                    ],
                    const SizedBox(height: AppDimensions.space8),
                    Text(
                      l10n.tagOnlyThisRecipe,
                      style: AppTextStyles.bodySmall.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const ButleryDivider(spacing: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppDimensions.layoutMargin,
              AppDimensions.space12,
              AppDimensions.layoutMargin,
              AppDimensions.space8,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ActionButtons.primaryButton(
                  context,
                  label: l10n.commonSave,
                  isExpanded: true,
                  onPressed: _save,
                ),
                ActionButtons.textButton(
                  context,
                  label: l10n.commonCancel,
                  isExpanded: true,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
