/// The guests' needs (V-257) on a recipe page that was not opened from the
/// week, where nothing says whether the dish stands on a party.
library;

import 'package:flutter/widgets.dart';

import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/recipe_guest_needs.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';

/// What the week's parties need of [recipe], or null when it stands on none.
/// Nothing is read while parties cannot be made.
Future<GuestNeeds?> guestNeedsFromWeek(Recipe recipe) async {
  if (!partyDinnerEnabled()) return null;
  return guestNeedsOfRecipe(
    // The week still names a kept recipe as it was in the invitation.
    {recipe.id, ?recipe.core.origin?.invitedFromId},
    readServer: (date) =>
        ServiceLocator.get<WeeklyMenuPlanService>().readWeekFromServer(date),
    readCopy: (date) =>
        ServiceLocator.get<WeeklyMenuPlanService>().readWeekCopy(date),
  );
}

mixin RecipeGuestLookup<T extends StatefulWidget> on State<T> {
  Future<void>? _finding;

  /// The lookup under way, for "Börja laga" to wait for; null otherwise.
  Future<void>? get findingGuests => _finding;

  void findGuests(RecipeDetailViewModel page) {
    if (!partyDinnerEnabled()) return;
    _finding ??= _find(page).whenComplete(() => _finding = null);
  }

  Future<void> _find(RecipeDetailViewModel page) async {
    final needs = await guestNeedsFromWeek(page.recipe);
    if (!mounted) return;
    // What the page already knows is not lost to a week that stops answering.
    final known = page.guestNeeds;
    if (needs == null || needs.isRead || known == null) {
      page.showGuestNeeds(needs);
    } else if (needs.keys.isNotEmpty) {
      page.showGuestNeeds(GuestNeeds.joined([known, needs], isRead: false));
    }
  }
}
