// BUT-2488 del 5: "När någon inte äter samma" on Mitt hushåll.

library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/family/meal_fit_viewmodel.dart';
import 'package:butlery/viewmodels/menu/portion_household_reader.dart';
import 'package:butlery/widgets/family/meal_fit_section.dart';

class _MockHouseholds extends Mock implements HouseholdRepository {}

class _MockProfile extends Mock implements OwnProfileReader {}

class _MockUser extends Mock implements UserProfile {}

class _MockFlags extends Mock implements FeatureFlagService {}

class _MockReader extends Mock implements PortionHouseholdReader {}

void main() {
  late _MockHouseholds households;
  late _MockReader reader;

  setUpAll(() => registerFallbackValue(MealFit.allFit));

  setUp(() {
    households = _MockHouseholds();
    reader = _MockReader();
    when(() => households.read('h1')).thenAnswer(
      (_) async => Household(
        id: 'h1',
        name: 'Hemma',
        members: const [],
        createdBy: 'u1',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    when(
      () => households.setMealFit(any(), any()),
    ).thenAnswer((_) async {});
  });

  Future<void> open(
    WidgetTester tester, {
    bool adult = true,
    bool on = true,
  }) async {
    final user = _MockUser();
    when(() => user.isAccountAdult).thenReturn(adult);
    final profile = _MockProfile();
    when(() => profile.currentUserProfile).thenReturn(user);
    final flags = _MockFlags();
    when(
      () => flags.isEnabled(FeatureFlags.enablePortionSwaps),
    ).thenReturn(on);
    final vm = MealFitViewModel(
      householdId: 'h1',
      households: households,
      profile: profile,
      flags: flags,
      reader: reader,
    );
    addTearDown(vm.dispose);
    await vm.load();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ChangeNotifierProvider<MealFitViewModel>.value(
            value: vm,
            child: const SingleChildScrollView(child: MealFitContent()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  MealFit? chosen(WidgetTester tester) => tester
      .widget<RadioGroup<MealFit>>(find.byType(RadioGroup<MealFit>))
      .groupValue;

  const person = 'Byte för den personen';
  const question = 'Byta bara för den personen?';

  testWidgets('swapping for one person is asked first, then saved', (
    tester,
  ) async {
    await open(tester);
    expect(chosen(tester), MealFit.allFit);

    await tester.tap(find.text(person));
    await tester.pumpAndSettle();
    expect(find.text(question), findsOneWidget);
    verifyNever(() => households.setMealFit(any(), any()));

    await tester.tap(find.text('Slå på'));
    await tester.pumpAndSettle();
    verify(() => households.setMealFit('h1', MealFit.personSwap)).called(1);
    verify(() => reader.invalidate()).called(1);
    expect(chosen(tester), MealFit.personSwap);

    // Back to the careful choice saves at once.
    await tester.tap(find.text('Allt ska passa alla'));
    await tester.pumpAndSettle();
    expect(find.text(question), findsNothing);
    verify(() => households.setMealFit('h1', MealFit.allFit)).called(1);
  });

  testWidgets('Avbryt leaves it', (tester) async {
    await open(tester);
    await tester.tap(find.text(person));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avbryt'));
    await tester.pumpAndSettle();
    verifyNever(() => households.setMealFit(any(), any()));
    expect(chosen(tester), MealFit.allFit);
  });

  testWidgets('a teen sees it and cannot change it', (tester) async {
    await open(tester, adult: false);
    expect(find.text('En vuxen i hushållet ändrar det här.'), findsOneWidget);
    await tester.tap(find.text(person), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text(question), findsNothing);
    verifyNever(() => households.setMealFit(any(), any()));
  });

  testWidgets('with the flag off there is nothing', (tester) async {
    await open(tester, on: false);
    expect(find.text(person), findsNothing);
    verifyNever(() => households.read(any()));
  });

  testWidgets('a save that fails puts the choice back and says so', (
    tester,
  ) async {
    when(
      () => households.setMealFit(any(), any()),
    ).thenThrow(Exception('offline'));
    await open(tester);
    await tester.tap(find.text(person));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Slå på'));
    await tester.pumpAndSettle();
    expect(chosen(tester), MealFit.allFit);
    expect(find.byType(SnackBar), findsOneWidget);
    verifyNever(() => reader.invalidate());
  });
}
