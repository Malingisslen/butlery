// "Lägg till nötter i dina allergier?" after a yes to the allergy question in
// the week's wish (Malin 2026-12-27), through the week screen's own loop. The
// wish may be about a child or a guest, so only a yes here, and the consent
// behind the list, may add anything to the user's own allergies.
import 'package:butlery/services/user_service/own_allergen_list_base.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_placement_flow.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_rewind_flow.dart';
import 'package:butlery/widgets/consent/own_allergen_offer.dart';
import 'package:butlery/widgets/menu/veckomeny_selection_widgets.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/own_preferences_stub.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';

class _WishReader extends Fake implements MenuViewModel {
  final _menu = MenuService(lexiconProvider: const CodeLexiconProvider());

  @override
  Future<List<AllergyDoubt>> allergyDoubtsFor(String prompt) async =>
      (await _menu.parsePrompt(prompt.trim()))?.trace.allergyDoubts ?? const [];

  @override
  Future<Set<String>> selfAllergensFor(String prompt) =>
      _menu.selfAllergensFor(prompt.trim());
}

class _Host extends StatefulWidget {
  const _Host(this.wish);
  final String wish;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host>
    with VeckomenyRewindFlow<_Host>, VeckomenyPlacementFlow<_Host> {
  @override
  late final TextEditingController promptController = TextEditingController(
    text: widget.wish,
  );
  @override
  final FocusNode promptFocusNode = FocusNode();

  Set<String>? answered;

  @override
  Future<void> setViewMode(VeckomenyViewMode mode) async {}
  @override
  void markRevealing() {}
  @override
  void markSuggestionPlaced(bool placed) {}
  @override
  Future<void> rememberReading(String text, {required bool isWish}) async {}
  @override
  bool get fillPantryFocus => false;
  @override
  Set<DayOfWeek> get usualDinnerDays => const {};
  @override
  Set<DayOfWeek> lunchboxDaysFor(ParsedMenuRequest? parsed) => const {};
  @override
  Future<void> afterMenuGenerated({
    required String text,
    required bool pantryFocus,
  }) async {}

  @override
  void dispose() {
    promptController.dispose();
    promptFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () async => answered = await answerAllergyDoubts(_WishReader()),
    child: const Text('Generera'),
  );
}

void main() {
  const offer = 'Lägg till nötter i dina allergier?';
  const consent = 'Får vi spara dina allergier och kostval?';
  const eggsWithConsent = UserAllergenPreferences(
    trackedAllergens: {'ägg'},
    trackedDietary: {'vegetarisk'},
    includeUnknownInMenu: false,
  );

  late MockUserService users;
  late List<UserAllergenPreferences> saved;
  late bool saveWorks;
  late VoidCallback refused;

  void store(UserAllergenPreferences prefs) => stubOwnPreferences(users, prefs);

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(UserAllergenPreferences.none);
    registerFallbackValue(OwnAllergenListBase(UserAllergenPreferences.none));
    await TestServiceLocator.initialize();
    prod.ServiceLocator.initialize(DIContainer());
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    users = MockUserService();
    saved = [];
    saveWorks = true;
    refused = () {};
    store(UserAllergenPreferences.none);
    when(
      () => users.updateAllergenPreferences(
        any(),
        builtOn: any(named: 'builtOn'),
      ),
    ).thenAnswer((call) async {
      if (!saveWorks) {
        refused();
        return false;
      }
      final prefs = call.positionalArguments.first as UserAllergenPreferences;
      saved.add(prefs);
      store(prefs);
      return true;
    });
    TestServiceLocator.registerMock<UserService>(users);
  });

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Future<_HostState> open(WidgetTester tester, String wish) async {
    await tester.pumpWidget(
      createLocalizedTestApp(child: Scaffold(body: _Host(wish))),
    );
    await tap(tester, 'Generera');
    return tester.state<_HostState>(find.byType(_Host));
  }

  testWidgets('a yes with consent given adds the allergen and keeps the rest '
      'of the list', (tester) async {
    store(eggsWithConsent.withOwnConsent(DateTime.utc(2026, 12, 1)));
    final host = await open(tester, '5 middagar, nöttfri');
    await tap(tester, 'Ja, utan nötter');
    expect(find.text(offer), findsOneWidget);
    expect(find.textContaining('ett barn eller en gäst'), findsOneWidget);
    await tap(tester, 'Ja, lägg till');

    expect(find.text(consent), findsNothing);
    expect(saved.single.trackedAllergens, {'ägg', 'nötter'});
    expect(saved.single.trackedDietary, {'vegetarisk'});
    expect(saved.single.includeUnknownInMenu, isFalse);
    expect(saved.single.consentGrantedAt, DateTime.utc(2026, 12, 1));
    expect(find.textContaining('Tillagt.'), findsOneWidget);
    expect(host.answered, {'nöttfri'});
  });

  testWidgets('the first allergy asks for consent, then says what "Innehåller '
      'inte" means', (tester) async {
    final host = await open(tester, '5 middagar, nöttfri');
    await tap(tester, 'Ja, utan nötter');
    await tap(tester, 'Ja, lägg till');
    expect(find.text(consent), findsOneWidget);
    expect(saved, isEmpty);
    await tap(tester, 'Jag samtycker');

    expect(saved.single.trackedAllergens, {'nötter'});
    expect(saved.single.hasOwnConsent, isTrue);
    expect(find.text('Så bedömer Butlery allergener'), findsOneWidget);
    await tap(tester, 'Jag förstår');
    expect(host.answered, {'nöttfri'});
  });

  testWidgets('"Inte nu" stores nothing, makes the menu and offers no more', (
    tester,
  ) async {
    final host = await open(tester, '5 middagar, nöttfri, sessamfri');
    await tap(tester, 'Ja, utan nötter');
    await tap(tester, 'Ja, lägg till');
    await tap(tester, 'Inte nu');
    final doubts = host.promptController.text;
    expect(doubts, contains('Tillägg: utan nötter'));
    var more = 0;
    while (find.textContaining('Ja, utan ').evaluate().isNotEmpty) {
      await tester.tap(find.textContaining('Ja, utan ').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('i dina allergier?'), findsNothing);
      more++;
    }
    expect(more, greaterThan(0));
    expect(host.answered, isNotNull);
    expect(saved, isEmpty);
  });

  testWidgets('a no stores nothing, and both questions come back next time', (
    tester,
  ) async {
    for (var week = 0; week < 2; week++) {
      await tester.pumpWidget(const SizedBox());
      final host = await open(tester, '5 middagar, nöttfri');
      await tap(tester, 'Ja, utan nötter');
      expect(find.text(offer), findsOneWidget, reason: 'week $week');
      await tap(tester, 'Nej, bara den här veckan');
      expect(host.answered, {'nöttfri'});
      expect(host.promptController.text, endsWith('Tillägg: utan nötter'));
    }
    expect(saved, isEmpty);
  });

  testWidgets('a no to one allergy still offers the next in the same wish', (
    tester,
  ) async {
    await open(tester, '5 middagar, nöttfri, sessamfri');
    var offers = 0;
    while (find.textContaining('Ja, utan ').evaluate().isNotEmpty) {
      await tester.tap(find.textContaining('Ja, utan ').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('i dina allergier?'), findsOneWidget);
      offers++;
      await tap(tester, 'Nej, bara den här veckan');
    }
    expect(offers, 2);
    expect(saved, isEmpty);
  });

  testWidgets('a dismissed offer stores nothing and does not stop the menu', (
    tester,
  ) async {
    final host = await open(tester, '5 middagar, nöttfri');
    await tap(tester, 'Ja, utan nötter');
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(host.answered, {'nöttfri'});
    expect(saved, isEmpty);
  });

  testWidgets('no offer for an allergen already in the list', (tester) async {
    store(
      const UserAllergenPreferences(
        trackedAllergens: {'nötter'},
        trackedDietary: {},
      ).withOwnConsent(DateTime.utc(2026, 12, 1)),
    );
    final host = await open(tester, '5 middagar, nöttfri');
    await tap(tester, 'Ja, utan nötter');
    expect(find.text(offer), findsNothing);
    expect(host.answered, {'nöttfri'});
  });

  testWidgets('no offer when the stored list was not read, so it is never '
      'replaced', (tester) async {
    when(() => users.currentUserProfile).thenReturn(
      UserProfile(
        uid: 'u1',
        displayName: 'Test',
        email: 'test@example.com',
        joinedAt: DateTime(2026),
        lastActiveAt: DateTime(2026),
      ),
    );
    final host = await open(tester, '5 middagar, nöttfri');
    await tap(tester, 'Ja, utan nötter');
    expect(find.text(offer), findsNothing);
    expect(host.answered, {'nöttfri'});
    expect(saved, isEmpty);
  });

  testWidgets('an allergy added on another device refuses the save, and the '
      'retry keeps it', (tester) async {
    final given = DateTime.utc(2026, 12, 1);
    store(eggsWithConsent.withOwnConsent(given));
    await open(tester, '5 middagar, nöttfri');
    await tap(tester, 'Ja, utan nötter');
    saveWorks = false;
    // What OwnAllergenSettingsWriter does with a refused save.
    refused = () =>
        store(eggsWithConsent.trackAllergen('fisk').withOwnConsent(given));
    await tap(tester, 'Ja, lägg till');
    expect(saved, isEmpty);
    saveWorks = true;
    await tap(tester, 'Försök igen');
    expect(saved.single.trackedAllergens, {'ägg', 'fisk', 'nötter'});
  });

  testWidgets('a failed save says so and the week still leaves nuts out', (
    tester,
  ) async {
    store(eggsWithConsent.withOwnConsent(DateTime.utc(2026, 12, 1)));
    saveWorks = false;
    final host = await open(tester, '5 middagar, nöttfri');
    await tap(tester, 'Ja, utan nötter');
    await tap(tester, 'Ja, lägg till');
    expect(find.text('Det gick inte att lägga till nötter'), findsOneWidget);
    expect(find.textContaining('Tillagt.'), findsNothing);
    await tap(tester, 'Stäng');
    expect(host.answered, {'nöttfri'});
    expect(host.promptController.text, endsWith('Tillägg: utan nötter'));
  });

  testWidgets('"Försök igen" after a failed save saves it', (tester) async {
    store(eggsWithConsent.withOwnConsent(DateTime.utc(2026, 12, 1)));
    saveWorks = false;
    await open(tester, '5 middagar, nöttfri');
    await tap(tester, 'Ja, utan nötter');
    await tap(tester, 'Ja, lägg till');
    saveWorks = true;
    await tap(tester, 'Försök igen');
    expect(saved.single.trackedAllergens, {'ägg', 'nötter'});
    expect(find.textContaining('Tillagt.'), findsOneWidget);
  });

  for (final allergen in ['kött', 'fläsk', 'nötkött', 'alkohol']) {
    testWidgets('$allergen is not offered as an allergy', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      bool? goOn;
      unawaited(
        OwnAllergenOffer.show(context, allergen).then((value) => goOn = value),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('i dina allergier?'), findsNothing);
      expect(goOn, isTrue);
    });
  }

  testWidgets('a diet is not offered', (tester) async {
    final host = await open(tester, '5 middagar, vegna');
    await tap(tester, 'Ja, veganskt');
    expect(host.answered, {'vegna'});
    expect(saved, isEmpty);
  });

  testWidgets('"inga nötter, jag är allergisk" asks before saving and keeps '
      'existing allergies on yes', (tester) async {
    store(eggsWithConsent.withOwnConsent(DateTime.utc(2026, 12, 1)));
    final host = await open(tester, 'inga nötter, jag är allergisk');
    expect(find.text(offer), findsOneWidget);
    await tap(tester, 'Ja, lägg till');
    expect(saved.single.trackedAllergens, {'ägg', 'nötter'});
    expect(host.answered, isEmpty);
  });

  testWidgets('"no" on "inga nötter, jag är allergisk" stores nothing and '
      'asks again on the next wish', (tester) async {
    for (var week = 0; week < 2; week++) {
      await tester.pumpWidget(const SizedBox());
      final host = await open(tester, 'inga nötter, jag är allergisk');
      expect(find.text(offer), findsOneWidget, reason: 'week $week');
      await tap(tester, 'Nej, bara den här veckan');
      expect(host.answered, isEmpty);
      expect(host.promptController.text, 'inga nötter, jag är allergisk');
    }
    expect(saved, isEmpty);
  });

  for (final wish in [
    'inga nötter, Lisa är allergisk',
    'inga nötter, min gäst är allergisk',
    'ingen kiwi, jag är allergisk',
  ]) {
    testWidgets('"$wish" never asks to save to own profile and has no doubt', (
      tester,
    ) async {
      final host = await open(tester, wish);
      expect(find.textContaining('i dina allergier?'), findsNothing);
      expect(find.textContaining('Vi förstod inte'), findsNothing);
      expect(host.answered, isEmpty);
      expect(saved, isEmpty);
    });
  }

  test('every allergen the wish can suggest is one the list can hold', () {
    final suggested = {
      ...CodeLexiconProvider.lexicon
          .of(LexiconCategory.allergenNounStems)
          .values,
      ...CodeLexiconProvider.lexicon
          .of(LexiconCategory.allergenFreeStems)
          .values,
    };
    expect(
      suggested.difference(AllergenPreferenceOptions.allergens.keys.toSet()),
      isEmpty,
    );
  });
}
