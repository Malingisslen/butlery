/// Hushållet del 6b: the wishes page under ⋮ in the household week, the
/// "Önska en rätt" sheet, and the line "N önskningar kommer med".
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/services/family/household_dish_wish_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/family/household_dish_wishes_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';
import 'package:butlery/widgets/menu/dish_wishes/dish_wish_sheet.dart';
import 'package:butlery/widgets/menu/dish_wishes/dish_wishes_coming_along_line.dart';
import 'package:butlery/widgets/menu/dish_wishes/household_dish_wishes_page.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

class _MockService extends Mock implements HouseholdDishWishService {}

const _hid = 'h1';
const _me = 'malin';

HouseholdDishWish _wish(
  String recipe, {
  List<String> votes = const ['erik'],
  List<String> profiles = const [],
  String? proposedBy = 'erik',
}) => HouseholdDishWish(
  id: HouseholdDishWish.idFor('erik', recipe),
  recipeId: recipe,
  recipeOwnerId: 'erik',
  recipeTitle: 'Rätt $recipe',
  proposedBy: proposedBy,
  votedInBy: votes,
  forProfileIds: profiles,
  createdAt: DateTime(2026, 12, 20),
);

HouseholdRosterMember _member(String id, String name, {bool child = false}) =>
    HouseholdRosterMember(
      memberId: id,
      type: child ? HouseholdMemberType.profile : HouseholdMemberType.user,
      displayName: name,
      isMinor: child,
    );

void main() {
  late _MockService service;

  setUpAll(
    () => registerFallbackValue((ownerId: 'a', recipeId: 'b', title: 'c')),
  );
  setUp(() => service = _MockService());

  HouseholdDishWishesViewModel vm({bool adult = true}) =>
      HouseholdDishWishesViewModel(
        householdId: _hid,
        currentUserId: _me,
        isAdult: adult,
        roster: [
          _member(_me, 'Malin'),
          _member('erik', 'Erik'),
          _member('elsa', 'Elsa', child: true),
        ],
        service: service,
      );

  Future<void> pumpApp(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: home,
      ),
    );
    await tester.pumpAndSettle();
  }

  final recipes = DishWishRecipes(
    own: () => [RecipeFactory.build(id: 'm1', title: 'Pannkakor')],
    shared: () async => [
      RecipeFactory.build(id: 'e1', title: 'Kycklinggryta', createdBy: 'erik'),
    ],
  );

  group('the wishes page', () {
    testWidgets('the wishes lie in a white card (U-06), and the heart I gave '
        'is seen on dark', (tester) async {
      when(() => service.list(_hid)).thenAnswer(
        (_) async => [
          _wish('a', votes: const ['erik', _me]),
        ],
      );
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          locale: const Locale('sv'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: HouseholdDishWishesPage(viewModel: vm(), recipes: recipes),
        ),
      );
      await tester.pumpAndSettle();

      final title = find.text('Rätt a');
      final card = find.ancestor(
        of: title,
        matching: find.byType(ButleryCardSurface),
      );
      expect(card, findsOneWidget);
      expect(tester.getRect(title).left, tester.getRect(card).left + 16);

      final heart = tester
          .widgetList<CustomPaint>(
            find.descendant(
              of: find.descendant(
                of: card,
                matching: find.byIcon(ButleryIcons.heart),
              ),
              matching: find.byType(CustomPaint),
            ),
          )
          .map((paint) => paint.painter)
          .whereType<ButleryGlyphPainter>()
          .single;
      final count = tester.widget<RichText>(
        find.descendant(of: find.text('2'), matching: find.byType(RichText)),
      );
      expect(heart.color, count.text.style?.color);
    });

    testWidgets('explains, lists dishes with who wished and the heart count, '
        'and fills the heart I gave', (tester) async {
      when(() => service.list(_hid)).thenAnswer(
        (_) async => HouseholdDishWish.ordered([
          _wish('a', votes: const ['erik', _me], profiles: const ['elsa']),
          _wish('b'),
        ]),
      );
      await pumpApp(
        tester,
        HouseholdDishWishesPage(viewModel: vm(), recipes: recipes),
      );

      expect(find.text('Önskat till nästa vecka'), findsWidgets);
      expect(
        find.text(
          'Önskningarna kommer med i nästa förslag, flest hjärtan först. '
          'Sedan försvinner de.',
        ),
        findsOneWidget,
      );
      expect(find.text('Rätt a'), findsOneWidget);
      expect(find.text('Önskad av Erik, dig och Elsa'), findsOneWidget);
      expect(find.text('Önskad av Erik'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      // One filled heart (mine on "a"), one outline (not mine on "b"), and
      // the button's own filled heart.
      expect(find.byIcon(ButleryIcons.heartOutline), findsOneWidget);
      // Mine on "a" is filled; the other filled heart is the button's.
      expect(find.byIcon(ButleryIcons.heart), findsNWidgets(2));
      expect(find.text('Önska en rätt'), findsOneWidget);
      verify(() => service.list(_hid)).called(1);
    });

    testWidgets('a tap on a row toggles my heart and the count follows', (
      tester,
    ) async {
      when(() => service.list(_hid)).thenAnswer((_) async => [_wish('b')]);
      when(() => service.toggleMyHeart(_hid, any())).thenAnswer(
        (_) async => DishWishHeartOutcome.hearted,
      );
      await pumpApp(
        tester,
        HouseholdDishWishesPage(viewModel: vm(), recipes: recipes),
      );
      expect(find.byIcon(ButleryIcons.heartOutline), findsOneWidget);

      await tester.tap(find.text('Rätt b'));
      await tester.pumpAndSettle();

      expect(find.text('2'), findsOneWidget);
      expect(find.byIcon(ButleryIcons.heartOutline), findsNothing);
      verify(() => service.toggleMyHeart(_hid, any())).called(1);
      verify(() => service.list(_hid)).called(1);
    });

    testWidgets('offline says so and leaves the heart as it was', (
      tester,
    ) async {
      when(() => service.list(_hid)).thenAnswer((_) async => [_wish('b')]);
      when(
        () => service.toggleMyHeart(_hid, any()),
      ).thenThrow(const DishWishOfflineException());
      await pumpApp(
        tester,
        HouseholdDishWishesPage(viewModel: vm(), recipes: recipes),
      );
      await tester.tap(find.text('Rätt b'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.text('Du behöver vara uppkopplad för att önska'),
        findsOneWidget,
      );
      expect(find.byIcon(ButleryIcons.heartOutline), findsOneWidget);
    });

    testWidgets('no wishes shows "Inga önskningar än"', (tester) async {
      when(() => service.list(_hid)).thenAnswer((_) async => const []);
      await pumpApp(
        tester,
        HouseholdDishWishesPage(viewModel: vm(), recipes: recipes),
      );
      expect(find.text('Inga önskningar än'), findsOneWidget);
    });

    testWidgets('a failed read says so and "Försök igen" reads again', (
      tester,
    ) async {
      when(() => service.list(_hid)).thenThrow(StateError('down'));
      await pumpApp(
        tester,
        HouseholdDishWishesPage(viewModel: vm(), recipes: recipes),
      );
      expect(find.text('Önskningarna kunde inte hämtas'), findsOneWidget);

      when(() => service.list(_hid)).thenAnswer((_) async => [_wish('a')]);
      await tester.tap(find.text('Försök igen'));
      await tester.pumpAndSettle();

      expect(find.text('Rätt a'), findsOneWidget);
      verify(() => service.list(_hid)).called(2);
    });

    testWidgets('loading shows the loading line while the read is out', (
      tester,
    ) async {
      final gate = Completer<List<HouseholdDishWish>>();
      when(() => service.list(_hid)).thenAnswer((_) => gate.future);
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          locale: const Locale('sv'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: HouseholdDishWishesPage(viewModel: vm(), recipes: recipes),
        ),
      );
      await tester.pump();
      expect(find.text('Hämtar önskningar …'), findsOneWidget);
      gate.complete(const []);
      await tester.pumpAndSettle();
      expect(find.text('Hämtar önskningar …'), findsNothing);
    });

    testWidgets('"Önska en rätt" opens the sheet, a wish closes it and the '
        'page lists the dish', (tester) async {
      when(() => service.list(_hid)).thenAnswer((_) async => const []);
      when(() => service.create(_hid, any())).thenAnswer(
        (_) async => DishWishHeartOutcome.created,
      );
      await pumpApp(
        tester,
        HouseholdDishWishesPage(viewModel: vm(), recipes: recipes),
      );
      await tester.tap(find.byKey(const ValueKey('dish-wishes-wish-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pannkakor'));
      await tester.pumpAndSettle();

      expect(find.text('Rätt a'), findsNothing);
      expect(find.text('Pannkakor'), findsOneWidget);
      expect(find.text('Önskningen sparades'), findsOneWidget);
    });
  });

  group('the sheet', () {
    Future<void> openSheet(
      WidgetTester tester,
      HouseholdDishWishesViewModel model, {
      Set<String> planned = const {},
    }) async {
      await pumpApp(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDishWishSheet(
                context,
                viewModel: model,
                recipes: recipes,
                plannedIds: planned,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('an adult searches own and shared recipes and chooses who '
        'wishes: me or a child', (tester) async {
      when(
        () => service.addChildHeart(_hid, any(), 'elsa'),
      ).thenAnswer((_) async => DishWishHeartOutcome.created);
      final model = vm();
      await openSheet(tester, model);

      expect(find.text('Vem önskar?'), findsOneWidget);
      expect(find.text('Jag'), findsOneWidget);
      expect(find.text('Elsa'), findsOneWidget);
      expect(find.text('Pannkakor'), findsOneWidget);
      expect(find.text('Kycklinggryta'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'kyckling');
      await tester.pumpAndSettle();
      expect(find.text('Pannkakor'), findsNothing);
      expect(find.text('Kycklinggryta'), findsOneWidget);

      await tester.tap(find.text('Elsa'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kycklinggryta'));
      await tester.pumpAndSettle();

      verify(
        () => service.addChildHeart(
          _hid,
          (ownerId: 'erik', recipeId: 'e1', title: 'Kycklinggryta'),
          'elsa',
        ),
      ).called(1);
      verifyNever(() => service.create(any(), any()));
      expect(find.text('Vem önskar?'), findsNothing);
    });

    testWidgets('a no the search cannot read is asked about', (tester) async {
      await openSheet(tester, vm());
      await tester.enterText(find.byType(TextField), 'räkor kliar');
      await tester.pumpAndSettle();
      expect(find.textContaining('Vi är osäkra på ”kliar”'), findsOneWidget);
    });

    testWidgets('a teen sees own recipes only and no "Vem önskar?"', (
      tester,
    ) async {
      await openSheet(tester, vm(adult: false));

      expect(find.text('Vem önskar?'), findsNothing);
      expect(find.text('Pannkakor'), findsOneWidget);
      expect(find.text('Kycklinggryta'), findsNothing);
    });

    testWidgets('a dish already in the week is not offered', (tester) async {
      await openSheet(
        tester,
        vm(),
        planned: {HouseholdDishWish.idFor(_me, 'm1')},
      );
      expect(find.text('Pannkakor'), findsNothing);
      expect(find.text('Kycklinggryta'), findsOneWidget);
    });

    testWidgets('offline keeps the sheet open and says why', (tester) async {
      when(
        () => service.create(_hid, any()),
      ).thenThrow(const DishWishOfflineException());
      await openSheet(tester, vm());
      await tester.tap(find.text('Pannkakor'));
      await tester.pumpAndSettle();

      expect(
        find.text('Du behöver vara uppkopplad för att önska'),
        findsOneWidget,
      );
      expect(find.text('Vem önskar?'), findsOneWidget);
    });

    testWidgets('a full household says there are already 30 wishes', (
      tester,
    ) async {
      when(
        () => service.create(_hid, any()),
      ).thenThrow(const DishWishCapReachedException());
      await openSheet(tester, vm());
      await tester.tap(find.text('Pannkakor'));
      await tester.pumpAndSettle();

      expect(find.text('Det finns redan 30 önskningar'), findsOneWidget);
    });
  });

  group('"N önskningar kommer med"', () {
    Future<void> pumpLine(WidgetTester tester, int count, bool empty) =>
        pumpApp(
          tester,
          Scaffold(
            body: DishWishesComingAlongLine(count: count, weekIsEmpty: empty),
          ),
        );

    testWidgets('shows the count after a suggestion filled the week', (
      tester,
    ) async {
      await pumpLine(tester, 3, false);
      expect(find.text('3 önskningar kommer med'), findsOneWidget);
    });

    testWidgets('says one wish in the singular', (tester) async {
      await pumpLine(tester, 1, false);
      expect(find.text('1 önskning kommer med'), findsOneWidget);
    });

    testWidgets('shows nothing at zero and never in the empty week', (
      tester,
    ) async {
      await pumpLine(tester, 0, false);
      expect(find.byKey(DishWishesComingAlongLine.lineKey), findsNothing);
      await pumpLine(tester, 3, true);
      expect(find.byKey(DishWishesComingAlongLine.lineKey), findsNothing);
    });
  });
}
