/// P8-U01 hosts: Hem (four rows), re-anchored to lib/views/hem/* (AGARE_NU).
///
/// Mina recept (lib/views/mina_recept_view.dart) stacks the offline banner,
/// then Hem's section over the library in HemLibraryScroll. That view needs
/// six view models and no test in the repo pumps it, so the harness stacks
/// the same parts the same way: the real banner
/// (LayoutComponents.offlineIndicator), the real HemSection with a real
/// HemViewModel over fake reads, and HemLibraryScroll with the library's
/// pinned header and a body that starts with the overlap injector.
///
/// The pinned slot is the real MinaReceptLibraryHeader over a stubbed
/// RecipeListViewModel where the library has recipes, and a Column with no
/// children where it is empty (#hemtom draws no library header, search or
/// filters). The library body is the empty state in an ownHeightBody where the
/// library is empty, and a sliverBody with no slivers otherwise: the
/// library's rows are not part of Hem's state.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/search_service.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/widgets/common/state/hem_empty_state.dart';
import 'package:butlery/views/hem/hem_library_scroll.dart';
import 'package:butlery/views/hem/hem_section.dart';
import 'package:butlery/views/mina_recept/library_header_row.dart';
import 'package:butlery/widgets/common/layout_components.dart';

import '../../../infrastructure/builders/recipe_builder.dart';
import '../state_host.dart';
import '../../../test_support/pantry_rows.dart';

/// Thursday 9 July 2026, 18:00: "God kväll".
final hemNow = DateTime(2026, 7, 9, 18);

Recipe _recipe() {
  final r =
      (RecipeBuilder()
            ..id = 'r1'
            ..title = 'Krämig svamppasta med timjan'
            ..timeMinutes = 45
            ..portions = 4
            ..ingredients = ['400 g svamp', '300 g pasta'])
          .build();
  return r;
}

WeeklyMenuPlan _plan() =>
    WeeklyMenuPlan.empty(userId: 'u1', date: hemNow).copyWith(
      entries: [
        WeeklyMenuPlanEntry.create(
          day: DayOfWeek.thu,
          slot: MealSlot.middag,
          recipeId: 'r1',
          recipeTitle: 'Krämig svamppasta med timjan',
        ),
      ],
    );

class _MockRecipeListViewModel extends Mock implements RecipeListViewModel {}

Widget _pinnedLibrary({required bool libraryEmpty}) {
  final recipes = libraryEmpty ? <Recipe>[] : [_recipe()];
  final library = _MockRecipeListViewModel();
  when(() => library.isSelectionMode).thenReturn(false);
  when(() => library.selectedCount).thenReturn(0);
  when(() => library.allSelected).thenReturn(false);
  when(() => library.recipes).thenReturn(recipes);
  when(() => library.libraryTotal).thenReturn(recipes.length);
  when(() => library.matchingCount).thenReturn(recipes.length);
  when(() => library.sortCriteria).thenReturn(SortCriteria.title);
  when(() => library.sortAscending).thenReturn(true);
  return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (!libraryEmpty) MinaReceptLibraryHeader(viewModel: library),
    ],
  );
}

Future<HemViewModel> _vm(
  HostContext ctx, {
  required bool online,
  bool loading = false,
  bool nothingPlanned = false,
}) async {
  final pending = Completer<WeeklyMenuPlanRead>();
  final vm = HemViewModel(
    readWeek: (_) async => loading
        ? pending.future
        : WeeklyMenuPlanRead(
            plan: nothingPlanned
                ? _plan().copyWith(entries: const [])
                : _plan(),
            readFailed: false,
          ),
    recipeById: (id) => id == 'r1' ? _recipe() : null,
    pantry: () async => [
      for (final name in ['svamp', 'pasta', 'salt']) pantryRow(name),
    ],
    isOnline: () => online,
  );
  if (!loading) await withClock(Clock.fixed(hemNow), vm.load);
  ctx.disposers.add(vm.dispose);
  return vm;
}

Widget _hemScreen(
  HemViewModel vm, {
  required bool online,
  required bool libraryEmpty,
}) => Scaffold(
  body: SafeArea(
    bottom: false,
    child: Column(
      children: [
        LayoutComponents.offlineIndicator(),
        Expanded(
          child: HemLibraryScroll(
            header: HemSection(
              viewModel: vm,
              now: hemNow,
              firstName: 'Malin',
              libraryEmpty: libraryEmpty,
              isOnline: online,
              onStartCooking: (_, _) {},
              onOpenMenu: () {},
            ),
            pinned: _pinnedLibrary(libraryEmpty: libraryEmpty),
            body: libraryEmpty
                ? HemLibraryScroll.ownHeightBody(const HemEmptyState())
                : HemLibraryScroll.sliverBody(slivers: const []),
          ),
        ),
      ],
    ),
  ),
);

final hemHosts = <String, StateHost>{
  'hem::DEFAULT': StateHost(
    build: (ctx) async => _hemScreen(
      await _vm(ctx, online: true),
      online: true,
      libraryEmpty: false,
    ),
  ),
  // A new account: no recipes and nothing planned.
  'hem::EMPTY': StateHost(
    build: (ctx) async => _hemScreen(
      await _vm(ctx, online: true, nothingPlanned: true),
      online: true,
      libraryEmpty: true,
    ),
  ),
  'hem::LOADING': StateHost(
    build: (ctx) async => _hemScreen(
      await _vm(ctx, online: true, loading: true),
      online: true,
      libraryEmpty: false,
    ),
    reach: (tester, ctx) async {
      // The first read is pending: HemViewModel starts in loading.
    },
  ),
  'hem::OFFLINE': StateHost(
    online: false,
    build: (ctx) async => _hemScreen(
      await _vm(ctx, online: false),
      online: false,
      libraryEmpty: false,
    ),
  ),
};
