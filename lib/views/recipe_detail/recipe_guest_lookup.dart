/// The guests' needs (V-257) on a recipe page that was not opened from the
/// week, where nothing says whether the dish stands on a party.
library;

import 'package:flutter/widgets.dart';

import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/services/menu/recipe_guest_needs.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';

mixin RecipeGuestLookup<T extends StatefulWidget> on State<T> {
  Future<void>? _finding;

  /// The lookup under way, for "Börja laga" to wait for; null otherwise.
  Future<void>? get findingGuests => _finding;

  void findGuests(RecipeDetailViewModel page) {
    if (!partyDinnerEnabled()) return;
    _finding ??= _find(page).whenComplete(() => _finding = null);
  }

  Future<void> _find(RecipeDetailViewModel page) async {
    final needs = await guestNeedsOfRecipe(
      page.recipe.id,
      readWeek: (date) =>
          ServiceLocator.get<WeeklyMenuPlanService>().readWeek(date),
    );
    if (!mounted) return;
    // What the page already knows is not lost to a week that stops answering.
    final known = page.guestNeeds;
    if (needs == null || needs.isRead || known == null) {
      page.showGuestNeeds(needs);
    } else if (needs.keys.isNotEmpty) {
      page.showGuestNeeds(
        GuestNeeds.partlyRead({
          ...known.keys,
          ...needs.keys,
        }, variants: needs.variants),
      );
    }
  }
}
