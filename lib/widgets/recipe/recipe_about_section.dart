// lib/widgets/recipe/recipe_about_section.dart
//
// "Om receptet" on the recipe page (spår B 3c): a row under the lists that
// opens the sheet with the assessment, the description and the tags. The
// RecipeAllergenRow under the fact row opens the same sheet (Malin
// 2026-12-20).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe/recipe_choice_reading.dart';
import 'package:butlery/widgets/common/butlery_control_focus.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart'
    show ButleryChevron;
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';
import 'package:butlery/widgets/common/sheets/sheet_notice.dart';
import 'package:butlery/widgets/recipe/recipe_about_sheet.dart';
import 'package:butlery/widgets/tagging/allergen_correction_line.dart'
    show ConfirmAllergen;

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
  /// Set by the section, which holds what the sheet shows.
  VoidCallback? _open;

  /// Opens the "Om receptet" sheet. Does nothing while the section draws
  /// nothing, which happens only with allergens hidden on recipe pages, when
  /// the allergen row is not drawn either.
  void reveal() => _open?.call();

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

/// The "Om receptet" row, which opens [RecipeAboutSheet]. Hidden when the
/// sheet would be empty (no description, no tags and allergens hidden on
/// recipe pages).
class RecipeAboutSection extends StatefulWidget {
  const RecipeAboutSection({
    required this.recipe,
    required this.prefs,
    this.onResetAllergenOverride,
    this.onConfirmAllergen,
    this.isTaggingDegraded = false,
    this.choices,
    this.canAnswerFoods = false,
    this.onManageTags,
    super.key,
  });

  final Recipe recipe;
  final UserAllergenPreferences prefs;

  /// Removes the user's override for one allergen. Null hides the button.
  final ValueChanged<String>? onResetAllergenOverride;

  /// Stores the user's yes to someone else's "free from", or takes it back.
  /// Null hides the buttons.
  final ConfirmAllergen? onConfirmAllergen;

  final bool isTaggingDegraded;

  /// What the page reads as "Blir … om du väljer …" (BUT-2483); null shows every key by
  /// its status.
  final RecipeChoiceReading? choices;

  /// See [RecipeAboutSheet.canAnswerFoods].
  final bool canAnswerFoods;

  /// See [RecipeAboutSheet.onManageTags].
  final void Function(BuildContext context)? onManageTags;

  @override
  State<RecipeAboutSection> createState() => _RecipeAboutSectionState();
}

class _RecipeAboutSectionState extends State<RecipeAboutSection> {
  /// What an open sheet shows. The sheet is its own route, so it does not
  /// rebuild with the page; it listens here, and a reset override or a
  /// retagged recipe reaches it.
  late final ValueNotifier<RecipeAboutSection> _shown = ValueNotifier(widget);

  RecipeAboutScopeState? _scope;

  @override
  void didUpdateWidget(RecipeAboutSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Notifying now would mark the sheet's route dirty in the middle of the
    // page's build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _shown.value = widget;
    });
  }

  @override
  void dispose() {
    _detach();
    // An open sheet may still remove its listener after this; ChangeNotifier
    // allows that on a disposed notifier.
    _shown.dispose();
    super.dispose();
  }

  void _detach() {
    if (_scope?._open == _openSheet) _scope?._open = null;
    _scope = null;
  }

  void _openSheet() {
    showButlerySheet<void>(
      context: context,
      maxHeightFraction: 0.9,
      builder: (context) => SheetNoticeHost(
        child: ButlerySheetFrame(
          title: context.l10n.recipeAboutTitle,
          child: ValueListenableBuilder<RecipeAboutSection>(
            valueListenable: _shown,
            builder: (context, about, _) => RecipeAboutSheet(
              recipe: about.recipe,
              prefs: about.prefs,
              onResetAllergenOverride: about.onResetAllergenOverride,
              onConfirmAllergen: about.onConfirmAllergen,
              isTaggingDegraded: about.isTaggingDegraded,
              choices: about.choices,
              canAnswerFoods: about.canAnswerFoods,
              onManageTags: about.onManageTags,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _detach();
    if (!RecipeAboutSheet.hasContent(
      widget.recipe,
      widget.prefs,
      canManageTags: widget.onManageTags != null,
    )) {
      return const SizedBox.shrink();
    }
    _scope = RecipeAboutScope.maybeOf(context)?.._open = _openSheet;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16,
        vertical: AppDimensions.space4,
      ),
      child: ButleryCardSurface(
        clipBehavior: Clip.antiAlias,
        child: _row(context),
      ),
    );
  }

  Widget _row(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      button: true,
      label: context.l10n.a11yRecipeAboutOpen,
      child: ButleryControlFocus(
        child: Material(
          type: MaterialType.transparency,
          child: PressFill(
            surface: PressSurface.base,
            child: InkWell(
              onTap: _openSheet,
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
                    const ButleryChevron(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
