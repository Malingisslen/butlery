/// The recipe page's part of "Anpassa" (BUT-2488): "Anpassa receptet" in the
/// menu and "Justera stegen" under the steps.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/services/menu/entry_choice_writer.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/adapt_dish_factory.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_profile_visibility.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/menu/adapt/adapt_recipe_sheet.dart';
import 'package:butlery/widgets/menu/adapt/dish_swap_actions.dart';
import 'package:butlery/widgets/menu/adapt/entry_swaps.dart';
import 'package:butlery/widgets/menu/calendar/dish_sheet.dart';
import 'package:butlery/widgets/menu/calendar/week_dish_link.dart';
import 'package:butlery/widgets/menu/calendar/week_recipe_route.dart';

class RecipeAdapt {
  RecipeAdapt({
    this.link,
    required this.fromWeek,
    this.presentServings,
    this.publicCopy = false,
    this.fromProfile = false,
  });

  /// The dish opened; null outside a week, and where the page was opened from
  /// one without a way to change it.
  final WeekDishLink? link;
  final bool fromWeek;
  final int? presentServings;

  /// As on the page: [publicCopy] leaves the owner's photos behind, and
  /// [fromProfile] is the copy they show on their profile.
  final bool publicCopy;
  final bool fromProfile;

  VoidCallback? _unfollow;

  /// Whether the menu offers "Anpassa receptet".
  bool get canAdapt => dishSwapsOn && (!fromWeek || canChangeWeek);

  bool get canChangeWeek => link?.mayChange ?? false;

  Future<UserAllergenPreferences> _avoided() async {
    final dish = link;
    final entry = dish?.entry;
    if (dish != null && entry != null) return dish.week.avoidedAt(entry);
    return ServiceLocator.get<OwnProfileReader>().allergenPreferences;
  }

  /// Once the page has changed the dish it was opened from, it reads the dish
  /// as it is now, an Ångra included.
  void _follow(RecipeDetailViewModel viewModel) {
    final dish = link;
    if (dish == null || _unfollow != null) return;
    void read() {
      final entry = dish.entry;
      if (entry != null && entry.recipeId == viewModel.recipe.id) {
        viewModel.showWeekVariants(dish.variantsFor(viewModel.recipe));
      }
    }

    dish.week.addListener(read);
    _unfollow = () => dish.week.removeListener(read);
  }

  void dispose() => _unfollow?.call();

  /// [cookOnce] opens cooking mode with swaps that are not stored anywhere.
  Future<void> open(
    BuildContext context,
    RecipeDetailViewModel viewModel, {
    required Future<void> Function(List<EntryVariant> variants) cookOnce,
  }) async {
    final recipe = viewModel.recipe;
    final entry = link?.entry;
    final variants = entry?.variants ?? const <EntryVariant>[];
    final adapt = newAdaptDishViewModel(
      recipe: recipe,
      variants: variants,
      avoided: _avoided,
      meal: entry == null
          ? null
          : () => link!.week.portionMealAt(entry, recipe),
    );
    if (adapt == null) return;
    final idle = entry == null ? null : idleSwaps(link!.week, entry, recipe);
    final result = await showButlerySheet<DishSheetResult>(
      context: context,
      builder: (_) => AdaptRecipeSheet(
        title: recipe.title,
        vm: adapt,
        swaps: ShownSwaps.all(recipe, link?.variantsFor(recipe) ?? variants),
        idleSwaps: idle?.shown ?? const [],
        forWeek: entry != null,
      ),
    );
    if (!context.mounted || result == null) return;
    if (result.action == DishAction.saveOwn) {
      final made = entry != null
          ? variants
          : EntryChoiceWriter.variantsWith(const [], recipe, result.swaps);
      if (made == null) {
        SnackBarUtils.showFailure(context, what: context.l10n.adaptSaveFailed);
        return;
      }
      await saveSwappedRecipe(
        context,
        recipe: _copySource(recipe),
        variants: made,
        avoided: _avoided,
        fromProfile: fromProfile,
      );
      return;
    }
    if (entry == null) {
      final once = EntryChoiceWriter.variantsWith(
        const [],
        recipe,
        result.swaps,
      );
      if (once == null) {
        SnackBarUtils.showFailure(context, what: context.l10n.adaptNotMade);
        return;
      }
      if (once.isEmpty) return;
      SnackBarUtils.showInfo(context, context.l10n.adaptOnlyThisTime);
      await cookOnce(once);
      return;
    }
    _follow(viewModel);
    final week = link!.week;
    if (result.action == DishAction.removeSwaps) {
      await removeDishSwaps(context, week, entry, keep: idle!.stored);
    } else if (result.action == DishAction.removeIdleSwaps) {
      await removeDishSwaps(context, week, entry, only: idle!.stored);
    } else {
      await useDishSwaps(
        context,
        week,
        entry,
        recipe,
        swaps: result.swaps,
        back: result.back,
        portionFor: result.portionFor,
      );
    }
  }

  Recipe _copySource(Recipe recipe) =>
      publicCopy ? withoutPublicPhotos(recipe) : recipe;

  /// "Justera stegen": the form on the dish's own version. Once saved, the
  /// week's dish is that recipe; a form left without saving changes nothing.
  Future<void> adjustSteps(
    BuildContext context,
    RecipeDetailViewModel viewModel,
  ) async {
    final dish = link;
    final entry = dish?.entry;
    if (dish == null || entry == null) return;
    final recipe = viewModel.recipe;
    final title = await swappedTitle(context, recipe, entry.variants, _avoided);
    if (!context.mounted) return;
    final saved = await Navigator.of(context).pushNamed<Object?>(
      Routes.manualEntry,
      arguments: {
        'initialRecipe': swappedCopy(
          _copySource(recipe),
          entry.variants,
          title,
        ),
        'isTemplate': true,
        'adjustSteps': true,
        'stepSwaps': ShownSwaps.of(recipe, entry.variants),
        'navigateToDetailOnSave': false,
      },
    );
    if (saved is! Recipe || !context.mounted) return;
    final replaced =
        dish.mayChange &&
        await dish.week.replaceEntryRecipe(
          entryId: entry.id,
          recipeId: saved.id,
          recipeTitle: saved.title,
          recipeImageUrl: saved.primaryImageUrl,
        );
    if (!context.mounted) return;
    if (!replaced) {
      SnackBarUtils.showWarning(context, context.l10n.adaptSavedNotInWeek);
      return;
    }
    SnackBarUtils.showSuccess(context, context.l10n.adaptSavedAs(saved.title));
    _showOwnVersion(context, saved, viewModel.guestNeeds);
  }

  /// [guests] is what the page knew the food must be.
  void _showOwnVersion(
    BuildContext context,
    Recipe saved,
    GuestNeeds? guests,
  ) {
    final dish = link!;
    final entry = dish.entry;
    final arguments = {
      ...WeekRecipeRoute.args(
        saved,
        entry: entry,
        presentServings: presentServings,
        week: dish,
        cookedPortions: entry == null
            ? null
            : dish.week.cookedPortionsOf(entry, saved),
      ),
      // The week on screen may have moved on; the dish is still the party's.
      // Its swaps are written into the own version.
      if (entry == null && guests != null) 'guestNeeds': guests.withoutVariants,
    };
    final pane = DetailPaneScope.maybeOf(context);
    if (pane != null && DetailPane.isInside(context)) {
      pane.open(
        RouteSettings(name: Routes.recipeDetail, arguments: arguments),
        key: saved.id,
      );
      return;
    }
    unawaited(
      Navigator.of(context).pushReplacementNamed(
        Routes.recipeDetail,
        arguments: arguments,
      ),
    );
  }
}

/// [RecipeAdapt] for the steps, where the page provides one.
RecipeAdapt? recipeAdaptOf(BuildContext context) =>
    context.read<RecipeAdapt?>();
