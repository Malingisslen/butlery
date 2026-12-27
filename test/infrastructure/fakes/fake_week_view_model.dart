import 'package:flutter/foundation.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

/// The week a recipe page was opened from, as `WeekDishLink` reads it: a
/// plan that another household member can change under the page.
class FakeWeekViewModel extends ChangeNotifier
    implements WeeklyMenuPlanViewModel {
  FakeWeekViewModel(List<WeeklyMenuPlanEntry> entries)
    : _plan = _planOf(entries);

  FakeWeekViewModel.of(WeeklyMenuPlan plan) : _plan = plan;

  static WeeklyMenuPlan _planOf(List<WeeklyMenuPlanEntry> entries) =>
      WeeklyMenuPlan(
        id: 'u_2026-W50',
        userId: 'u',
        weekStartDate: DateTime(2026, 12, 7),
        entries: entries,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );

  WeeklyMenuPlan? _plan;
  bool _disposed = false;

  @override
  WeeklyMenuPlan? get plan => _plan;

  @override
  bool get isDisposed => _disposed;

  @override
  List<EntryVariant> variantsToShow(
    WeeklyMenuPlanEntry entry, {
    Recipe? recipe,
  }) => entry.variants;

  void change(List<WeeklyMenuPlanEntry> entries) {
    _plan = _planOf(entries);
    notifyListeners();
  }

  /// Null as when the week could not be read.
  void changePlan(WeeklyMenuPlan? plan) {
    _plan = plan;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
