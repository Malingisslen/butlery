/// "Dela veckan" sends the sender's days (Malin 2026-12-12): a shared menu
/// that carries them opens on a week table; one without them, or whose places
/// name no dish still in the share, is the list it always was.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/profile_lookup.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/shared_menu.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/shared_content/menu_dish_credit_viewmodel.dart';
import 'package:butlery/views/social/menu_preview/menu_preview_dishes.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

class _Profiles extends Fake implements UserService {
  _Profiles(this.profiles);
  final List<UserProfile> profiles;

  @override
  Future<ProfileBatchLookup> getUserProfiles(List<String> userIds) async =>
      ProfileBatchLookup(
        profiles: profiles.where((p) => userIds.contains(p.uid)).toList(),
        missingIds: const {},
        unavailableIds: const {},
      );
}

Recipe _dish(String id, String title, {String? createdBy}) => Recipe(
  core: RecipeCore(
    id: id,
    title: title,
    description: '',
    ingredients: const [],
    instructions: const [],
    imageUrls: const [],
    mealType: 'Middag',
    createdBy: createdBy,
  ),
  type: RecipeType.personal,
);

WeekTemplateEntry _place(DayOfWeek day, MealSlot slot, String id) =>
    WeekTemplateEntry(day: day, slot: slot, recipeId: id, recipeTitle: '');

SharedMenu _menu({
  List<WeekTemplateEntry> places = const [],
  String? lasagneBy,
}) => SharedMenu(
  id: 'menu-1',
  sharedByUserId: 'sharer',
  sharedByDisplayName: 'Erik',
  menuTitle: 'Vecka 51',
  menuSnapshot: {
    'Lunch': [_dish('soppa', 'Linssoppa')],
    'Middag': [
      _dish('lasagne', 'Lasagne', createdBy: lasagneBy),
      _dish('tacos', 'Tacos'),
    ],
  },
  templateEntries: places,
);

Future<MenuDishCreditViewModel> _credits(SharedMenu menu) async {
  final vm = MenuDishCreditViewModel(
    menu: menu,
    userService: _Profiles([
      UserProfile(
        uid: 'anna-uid',
        displayName: 'Anna',
        email: 'a@example.com',
        joinedAt: DateTime(2025, 1, 1),
        lastActiveAt: DateTime(2025, 1, 1),
        showNameOnSharedDishes: true,
      ),
    ]),
    blockedUserIds: () => const {},
    viewerId: 'viewer',
  );
  await vm.load();
  return vm;
}

Finder _cell(String title) => find.descendant(
  of: find.byType(CalendarDishCell),
  matching: find.text(title),
);

void main() {
  Future<List<Object?>> pump(WidgetTester tester, SharedMenu menu) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final credits = await _credits(menu);
    final opened = <Object?>[];
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Scaffold(
          body: CustomScrollView(
            slivers: [MenuPreviewDishes(sharedMenu: menu, credits: credits)],
          ),
        ),
        onGenerateRoute: (settings) {
          if (settings.name == '/receptDetalj') opened.add(settings.arguments);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('RECEPT')),
          );
        },
      ),
    );
    await tester.pump();
    return opened;
  }

  testWidgets('with days, the placed dishes sit in a week table and only '
      'the unplaced one keeps its row', (tester) async {
    await pump(
      tester,
      _menu(
        places: [
          _place(DayOfWeek.mon, MealSlot.middag, 'lasagne'),
          _place(DayOfWeek.tue, MealSlot.lunch, 'soppa'),
        ],
      ),
    );

    for (final heading in ['LUNCH', 'MIDDAG', 'ÖVRIGT', 'MÅN', 'SÖN']) {
      expect(find.text(heading), findsOneWidget, reason: heading);
    }
    expect(find.byType(CalendarDishCell), findsNWidgets(2));
    expect(_cell('Lasagne'), findsOneWidget);
    expect(find.text('Lasagne'), findsOneWidget);
    expect(_cell('Linssoppa'), findsOneWidget);
    expect(find.text('Linssoppa'), findsOneWidget);
    expect(_cell('Tacos'), findsNothing);
    expect(find.text('Tacos'), findsOneWidget);
    expect(find.text('Middag'), findsOneWidget);

    // A dish sits on its day's row and under its meal's heading.
    final monday = tester.getRect(find.text('MÅN')).top;
    final tuesday = tester.getRect(find.text('TIS')).top;
    final wednesday = tester.getRect(find.text('ONS')).top;
    final lunch = tester.getCenter(find.text('LUNCH')).dx;
    final middag = tester.getCenter(find.text('MIDDAG')).dx;
    final lasagne = tester.getRect(_cell('Lasagne'));
    final soppa = tester.getRect(_cell('Linssoppa'));
    expect(lasagne.top, inInclusiveRange(monday, tuesday));
    expect(soppa.top, inInclusiveRange(tuesday, wednesday));
    expect(soppa.right, lessThan(middag));
    expect(lasagne.left, greaterThan(lunch));
    expect(lasagne.right, lessThan(tester.getCenter(find.text('ÖVRIGT')).dx));
  });

  testWidgets('a cell opens the dish from the share', (tester) async {
    final opened = await pump(
      tester,
      _menu(places: [_place(DayOfWeek.fri, MealSlot.middag, 'tacos')]),
    );

    await tester.tap(_cell('Tacos'));
    await tester.pumpAndSettle();

    expect((opened.single as Recipe).id, 'tacos');
  });

  testWidgets('a placed dish with its creator\'s line keeps that line under '
      'the table', (tester) async {
    await pump(
      tester,
      _menu(
        places: [_place(DayOfWeek.mon, MealSlot.middag, 'lasagne')],
        lasagneBy: 'anna-uid',
      ),
    );

    expect(_cell('Lasagne'), findsOneWidget);
    expect(find.text('Lasagne'), findsNWidgets(2));
    expect(find.textContaining('Anna'), findsOneWidget);
  });

  testWidgets('without days the menu is the list, as before', (tester) async {
    await pump(tester, _menu());

    expect(find.byType(CalendarDishCell), findsNothing);
    expect(find.text('MÅN'), findsNothing);
    for (final title in ['Linssoppa', 'Lasagne', 'Tacos', 'Lunch', 'Middag']) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
  });

  testWidgets('places naming no dish left in the share fall back to the '
      'list', (tester) async {
    await pump(
      tester,
      _menu(places: [_place(DayOfWeek.mon, MealSlot.middag, 'taken-down')]),
    );

    expect(find.byType(CalendarDishCell), findsNothing);
    expect(find.text('MÅN'), findsNothing);
    expect(find.text('Lasagne'), findsOneWidget);
  });
}
