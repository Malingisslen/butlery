// lib/widgets/recipe/recipe_about_section.dart
//
// "Om receptet" on the recipe page (spår B 3c): the description and the full
// allergen and diet assessment, collapsed under the lists. The
// RecipeAllergenRow under the fact row opens it.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/reduced_motion.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/missing_part_guard.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/recipe/recipe_choice_reading.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/butlery_control_focus.dart';
import 'package:butlery/widgets/common/feedback/inline_warning.dart';
import 'package:butlery/widgets/common/icons/butlery_expansion_chevron.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/recipe/recipe_allergen_row.dart'
    show choiceTrackedAllergens, containedTrackedAllergens;
import 'package:butlery/widgets/tagging/allergen_status_badge.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart';

/// Ties the allergen row at the top of the page to "Om receptet" further
/// down, which may sit in another column on a tablet. Wrap the page body in
/// it; both widgets find it through [maybeOf].
class RecipeAboutScope extends StatefulWidget {
  const RecipeAboutScope({required this.child, super.key});

  final Widget child;

  static RecipeAboutScopeState? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_RecipeAboutScopeMarker>()?.state;

  @override
  State<RecipeAboutScope> createState() => RecipeAboutScopeState();
}

class RecipeAboutScopeState extends State<RecipeAboutScope> {
  /// Owned here rather than by the section so the row can open it.
  final ExpansibleController controller = ExpansibleController();

  /// On the section, so [reveal] can scroll to it.
  final GlobalKey sectionKey = GlobalKey();

  /// Opens "Om receptet" and scrolls it into view.
  void reveal() {
    controller.expand();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = sectionKey.currentContext;
      if (!mounted || target == null || !target.mounted) return;
      Scrollable.ensureVisible(
        target,
        duration: AppMotion.standard.respectingMotion(context),
        curve: AppMotion.curve,
      );
    });
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _RecipeAboutScopeMarker(state: this, child: widget.child);
}

class _RecipeAboutScopeMarker extends InheritedWidget {
  const _RecipeAboutScopeMarker({required this.state, required super.child});

  final RecipeAboutScopeState state;

  @override
  bool updateShouldNotify(_RecipeAboutScopeMarker oldWidget) =>
      state != oldWidget.state;
}

/// The collapsible "Om receptet" section. Collapsed until opened; hidden when
/// it would be empty (no description and allergens hidden on recipe pages).
class RecipeAboutSection extends StatefulWidget {
  const RecipeAboutSection({
    required this.recipe,
    required this.prefs,
    this.onResetAllergenOverride,
    this.isTaggingDegraded = false,
    this.choices,
    super.key,
  });

  final Recipe recipe;
  final UserAllergenPreferences prefs;

  /// Removes the user's override for one allergen. Null hides the button.
  final ValueChanged<String>? onResetAllergenOverride;

  final bool isTaggingDegraded;

  /// What the page reads as "Blir … om du väljer …" (BUT-2483); null shows every key by
  /// its status.
  final RecipeChoiceReading? choices;

  @override
  State<RecipeAboutSection> createState() => _RecipeAboutSectionState();
}

class _RecipeAboutSectionState extends State<RecipeAboutSection> {
  /// Used only when no [RecipeAboutScope] is above the section.
  ExpansibleController? _ownController;

  ExpansibleController _controller(RecipeAboutScopeState? scope) =>
      scope?.controller ?? (_ownController ??= ExpansibleController());

  @override
  void dispose() {
    _ownController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final recipe = widget.recipe;
    if (!widget.prefs.showOnDetail && recipe.description.isEmpty) {
      return const SizedBox.shrink();
    }
    final scope = RecipeAboutScope.maybeOf(context);
    final controller = _controller(scope);

    return Column(
      key: scope?.sectionKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ButleryDivider(),
        Expansible(
          controller: controller,
          // Collapsed means gone: nothing in it is read or announced.
          maintainState: false,
          animationStyle: AnimationStyle(
            duration: AppMotion.standard.respectingMotion(context),
            curve: AppMotion.curve,
          ),
          headerBuilder: (context, _) => _header(context, controller),
          bodyBuilder: (context, _) => _body(context),
        ),
      ],
    );
  }

  Widget _header(BuildContext context, ExpansibleController controller) {
    final cs = Theme.of(context).colorScheme;
    final expanded = controller.isExpanded;
    return Semantics(
      container: true,
      button: true,
      expanded: expanded,
      label: context.l10n.a11yRecipeAboutToggle,
      child: ButleryControlFocus(
        child: Material(
          type: MaterialType.transparency,
          child: PressFill(
            surface: PressSurface.base,
            child: InkWell(
              onTap: expanded ? controller.collapse : controller.expand,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimensions.space16,
                  vertical: AppDimensions.space12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          context.l10n.recipeAboutTitle,
                          style: AppTextStyles.titleBold.copyWith(
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppDimensions.space8),
                    const ButleryExpansionChevron(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final recipe = widget.recipe;
    final hasDescription = recipe.description.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.space16,
        0,
        AppDimensions.space16,
        AppDimensions.space16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasDescription)
            Text(
              recipe.description,
              style: AppTextStyles.bodyMedium.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          if (widget.prefs.showOnDetail) ...[
            if (hasDescription) const SizedBox(height: AppDimensions.space12),
            _assessment(context),
          ],
        ],
      ),
    );
  }

  Widget _assessment(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final recipe = widget.recipe;
    final prefs = widget.prefs;
    final tagResult = recipe.tagResult;
    if (tagResult == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.isTaggingDegraded) ...[
            InlineWarning(
              icon: ButleryIcons.triangleAlert,
              color: cs.error,
              text: context.l10n.taggingDegradedWarning,
            ),
            const SizedBox(height: AppDimensions.space8),
          ],
          const AllergenUncheckedMark(),
          const SizedBox(height: AppDimensions.space4),
          Text(
            context.l10n.allergenUncheckedDetail,
            style: AppTextStyles.bodySmall.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      );
    }
    return TagResultDisplay(
      tagResult: MissingPartGuard.capResult(recipe, tagResult),
      userAllergenPrefs: prefs.trackedAllergens,
      userDietaryPrefs: prefs.trackedDietary,
      allergenStatusOf: (key) =>
          AllergenVerdict.forAllergen(recipe, key).effective,
      dietaryStatusOf: (key) =>
          AllergenVerdict.forDietary(recipe, key).effective,
      tagOverrides: recipe.tagOverrides,
      onResetAllergenOverride: widget.onResetAllergenOverride,
      choiceOf: widget.choices?.choiceOf,
      showCoverage: tagResult.coverage < 1.0,
      isDegraded: widget.isTaggingDegraded,
      // Where RecipeAllergenRow draws, it carries the disclaimer.
      showDisclaimer:
          containedTrackedAllergens(
            recipe,
            prefs.trackedAllergens,
            freeWithChoice: widget.choices?.allergensFreeWithChoice ?? const {},
          ).isEmpty &&
          choiceTrackedAllergens(
            prefs.trackedAllergens,
            widget.choices?.allergensFreeWithChoice ?? const {},
          ).isEmpty,
    );
  }
}
