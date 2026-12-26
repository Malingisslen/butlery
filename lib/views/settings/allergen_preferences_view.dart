import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/tagging/retag_own_recipes.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/allergen_preferences_viewmodel.dart';
import 'package:butlery/views/settings/widgets/share_food_corrections_tile.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/theme/error_text_style.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/views/more/more_area_scaffold.dart';
import 'package:butlery/widgets/common/dialogs/retag_progress_dialog.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_checkbox_grid.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/navigation/underline_tabs.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/consent/own_allergen_consent.dart';
import 'package:butlery/widgets/consent/usually_free_sheet.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';

/// Allergens and diets the user wants status for, and where it is shown.
/// Every change is saved at once.
class AllergenPreferencesView extends StatelessWidget {
  const AllergenPreferencesView({this.backTo, super.key});

  /// Where Back leads, given only by the Mer row; the banners and empty
  /// states that also open this page leave it null.
  final String? backTo;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => AllergenPreferencesViewModel(),
      child: _AllergenPreferencesContent(backTo: backTo),
    );
  }
}

/// The headings the allergens tab draws its checkboxes under. The grouping
/// is the page's own (picture 29, Malin's choice A); the stored keys and
/// their words come from [AllergenPreferenceOptions.allergens].
enum AllergenGroup {
  milkEgg(['mjölk', 'laktos', 'ägg']),
  nutsSeeds(['nötter', 'jordnötter', 'trädnötter', 'sesam', 'lupin']),
  fishShellfish(['fisk', 'skaldjur', 'kräftdjur', 'blötdjur']),
  other(['gluten', 'soja', 'selleri', 'senap', 'sulfiter']),
  meatAlcohol(['kött', 'fläsk', 'nötkött', 'alkohol']);

  const AllergenGroup(this.keys);

  final List<String> keys;

  String title(AppLocalizations l10n) => switch (this) {
    milkEgg => l10n.allergenGroupMilkEgg,
    nutsSeeds => l10n.allergenGroupNutsSeeds,
    fishShellfish => l10n.allergenGroupFishShellfish,
    other => l10n.allergenGroupOther,
    meatAlcohol => l10n.allergenGroupMeatAlcohol,
  };

  /// Stored key to the word shown, for the grid under this heading. An
  /// allergen added to the option list without a group lands under Övrigt,
  /// so it can still be chosen.
  Map<String, String> get options {
    final grouped = {for (final group in values) ...group.keys};
    return {
      for (final key in keys)
        key: AllergenPreferenceOptions.getAllergenLabel(key),
      if (this == other)
        for (final entry in AllergenPreferenceOptions.allergens.entries)
          if (!grouped.contains(entry.key)) entry.key: entry.value,
    };
  }
}

enum _AllergenTab { allergens, dietary, display }

class _AllergenPreferencesContent extends StatefulWidget {
  const _AllergenPreferencesContent({required this.backTo});

  final String? backTo;

  @override
  State<_AllergenPreferencesContent> createState() =>
      _AllergenPreferencesContentState();
}

class _AllergenPreferencesContentState
    extends State<_AllergenPreferencesContent> {
  _AllergenTab _tab = _AllergenTab.allergens;

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<AllergenPreferencesViewModel>();
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;

    if (viewModel.settingsUnread) {
      return MoreAreaScaffold.backTo(
        widget.backTo,
        title: l10n.moreAllergens,
        sections: [
          Padding(
            padding: const EdgeInsets.only(top: AppDimensions.space24),
            child: StateWidget.error(
              message: l10n.ownAllergenUnread,
              onAction: viewModel.reload,
            ),
          ),
        ],
      );
    }

    Future<void> change(VoidCallback apply) async {
      apply();
      final isFirstAllergen =
          viewModel.stored.trackedAllergens.isEmpty &&
          viewModel.trackedAllergens.isNotEmpty;
      if (viewModel.needsConsentToSave &&
          !await _askForConsent(context, viewModel)) {
        viewModel.discardChanges();
        return;
      }
      final success = await viewModel.save();
      if (success && context.mounted) {
        SnackBarUtils.showSuccess(context, l10n.allergenSettingsSaved);
        if (isFirstAllergen) await UsuallyFreeSheet.show(context);
      }
    }

    return MoreAreaScaffold.backTo(
      widget.backTo,
      title: l10n.moreAllergens,
      sections: [
        // Above the tabs, so what is chosen on one tab can be read from the
        // others.
        Padding(
          padding: const EdgeInsets.only(top: AppDimensions.space16),
          child: AllergenSummary(
            allergens: viewModel.trackedAllergens,
            dietary: viewModel.trackedDietary,
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: AppDimensions.space8),
          child: UnderlineTabs<_AllergenTab>(
            values: _AllergenTab.values,
            labelOf: (tab) => switch (tab) {
              _AllergenTab.allergens => l10n.allergenSectionAllergens,
              _AllergenTab.dietary => l10n.allergenSectionDietary,
              _AllergenTab.display => l10n.allergenTabDisplay,
            },
            selected: _tab,
            onChanged: (tab) => setState(() => _tab = tab),
          ),
        ),
        ...switch (_tab) {
          _AllergenTab.allergens => [
            Padding(
              padding: const EdgeInsets.only(top: AppDimensions.space16),
              child: Text(
                l10n.allergenIntro,
                style: AppTextStyles.captionText.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
            for (final group in AllergenGroup.values)
              ButleryListSection(
                title: group.title(l10n),
                rows: [
                  ButleryCheckboxGrid(
                    options: group.options,
                    isSelected: viewModel.isAllergenTracked,
                    onToggle: (key) =>
                        change(() => viewModel.toggleAllergen(key)),
                  ),
                ],
              ),
          ],
          _AllergenTab.dietary => [
            ButleryListSection(
              rows: [
                ButleryCheckboxGrid(
                  options: AllergenPreferenceOptions.dietary,
                  isSelected: viewModel.isDietaryTracked,
                  onToggle: (key) => change(() => viewModel.toggleDietary(key)),
                ),
              ],
            ),
          ],
          _AllergenTab.display => [
            ButleryListSection(
              title: l10n.allergenDisplayTitle,
              rows: [
                ButleryListRow.toggle(
                  label: l10n.allergenDisplayOnDetailTitle,
                  subtitle: l10n.allergenDisplayOnDetailSubtitle,
                  checked: viewModel.showOnDetail,
                  onChanged: (v) => change(() => viewModel.setShowOnDetail(v)),
                ),
                ButleryListRow.toggle(
                  label: l10n.allergenDisplayCoverageLabel,
                  subtitle: l10n.allergenDisplayCoverageSubtitle,
                  checked: viewModel.showCoverage,
                  onChanged: (v) => change(() => viewModel.setShowCoverage(v)),
                ),
                ButleryListRow.toggle(
                  label: l10n.allergenDisplayUnknownLabel,
                  subtitle: l10n.allergenIncludeUnknownSubtitle,
                  checked: viewModel.includeUnknownInMenu,
                  onChanged: (v) =>
                      change(() => viewModel.setIncludeUnknownInMenu(v)),
                ),
              ],
            ),
            const ShareFoodCorrectionsTile(),
          ],
        },
        // The label note and the guidance-only, not-medical-advice line sit
        // outside the tab switch, so they stay in view whichever tab is open,
        // the one where the allergies are chosen included.
        Padding(
          padding: const EdgeInsets.only(top: AppDimensions.space16),
          child: Text(
            l10n.allergenLabelNote,
            style: AppTextStyles.captionBase.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(top: AppDimensions.space8),
          child: AllergenDisclaimer(),
        ),
        ButleryListSection(
          rows: [
            ButleryListRow(
              label: l10n.allergenUsuallyTitle,
              onTap: () => UsuallyFreeSheet.show(context),
            ),
          ],
        ),
        if (_tab == _AllergenTab.display) ...[
          Padding(
            padding: const EdgeInsets.only(top: AppDimensions.space16),
            child: ActionButtons.outlinedButton(
              context,
              label: l10n.allergenRetagRow,
              icon: ButleryIcons.refreshCw,
              onPressed: () => _showRetagDialog(context),
            ),
          ),
          ButleryListSection(
            title: l10n.allergenSectionMaintenance,
            rows: [
              ButleryListRow.danger(
                label: l10n.ownAllergenRemoveRow,
                onTap: () => _confirmRemoval(context, viewModel),
              ),
            ],
          ),
        ],
        if (viewModel.hasError)
          Padding(
            padding: const EdgeInsets.only(top: AppDimensions.space16),
            child: _ErrorMessage(message: viewModel.error!),
          ),
      ],
    );
  }

  void _showRetagDialog(BuildContext context) {
    showButleryDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => RetagProgressDialog(
        retagFunction: (onProgress) async {
          final authService = ServiceLocator.get<AuthService>();
          final recipeService = ServiceLocator.get<UnifiedRecipeService>();
          final userId = authService.currentUser!.uid;
          // Memory may hold only the latest recipes, so one that is missing
          // there was deleted only if it was there when the run began.
          final heldAtStart = {for (final r in recipeService.recipes) r.id};

          return await retagOwnRecipes(
            tagging: ServiceLocator.get<TaggingService>(),
            userId: userId,
            isSameAccount: () => authService.currentUser?.uid == userId,
            getRecipes: () =>
                recipeService.personal.fetchAllUserRecipes(userId),
            now: (recipe) =>
                recipeService.getRecipeById(recipe.id) ??
                (heldAtStart.contains(recipe.id) ? null : recipe),
            saveRecipe: recipeService.personal.saveRetagged,
            onProgress: onProgress,
          );
        },
      ),
    );
  }

  /// Whether the change may be saved.
  Future<bool> _askForConsent(
    BuildContext context,
    AllergenPreferencesViewModel viewModel,
  ) async {
    if (!await OwnAllergenConsent.ask(context)) return false;
    viewModel.grantConsent();
    return true;
  }

  Future<void> _confirmRemoval(
    BuildContext context,
    AllergenPreferencesViewModel viewModel,
  ) async {
    if (!await OwnAllergenConsent.confirmRemoval(context)) return;
    if (context.mounted) await _remove(context, viewModel);
  }

  Future<void> _remove(
    BuildContext context,
    AllergenPreferencesViewModel viewModel,
  ) async {
    final removed = await viewModel.removeAll();
    if (!context.mounted) return;
    if (removed) {
      SnackBarUtils.showSuccess(context, context.l10n.ownAllergenRemoved);
    } else {
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.errorCouldNotUpdateAllergenSettings,
      );
    }
  }
}

/// What the user sees status for, in words: the chosen allergens, then the
/// chosen diets.
class AllergenSummary extends StatelessWidget {
  const AllergenSummary({
    required this.allergens,
    required this.dietary,
    super.key,
  });

  final Set<String> allergens;
  final Set<String> dietary;

  /// The words for [chosen] in option order. A stored key the option list
  /// does not name is written as its key, so the summary never leaves out
  /// something the user tracks.
  static List<String> wordsFor(
    Set<String> chosen,
    Map<String, String> options,
  ) => [
    for (final entry in options.entries)
      if (chosen.contains(entry.key)) _inSentence(entry.value),
    for (final key in chosen)
      if (!options.containsKey(key)) _inSentence(key),
  ];

  // Lower case inside a sentence, except a word that opens with an acronym
  // ("AIP-vänlig").
  static String _inSentence(String word) {
    if (word.isEmpty) return word;
    if (word.length > 1 && word[1] != word[1].toLowerCase()) return word;
    return word[0].toLowerCase() + word.substring(1);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;

    Widget line(String lead, List<String> words) => Text.rich(
      TextSpan(
        style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
        children: [
          TextSpan(text: lead, style: AppTextStyles.bodyBold),
          TextSpan(
            text:
                ' ${words.isEmpty ? l10n.allergenSummaryNone : words.join(', ')}.',
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        line(
          l10n.allergenSummaryAllergens,
          wordsFor(allergens, AllergenPreferenceOptions.allergens),
        ),
        line(
          l10n.allergenSummaryDietary,
          wordsFor(dietary, AllergenPreferenceOptions.dietary),
        ),
      ],
    );
  }
}

class _ErrorMessage extends StatelessWidget {
  const _ErrorMessage({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(AppDimensions.space12),
      decoration: BoxDecoration(
        color: context.modeColors.surfaceTintDanger,
        borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
      ),
      child: Row(
        children: [
          ButleryIcon(ButleryIcons.triangleAlert, color: cs.onErrorContainer),
          const SizedBox(width: AppDimensions.space4),
          Expanded(
            child: Text(
              message,
              style: errorTextStyle(cs, onRaised: true),
            ),
          ),
        ],
      ),
    );
  }
}
