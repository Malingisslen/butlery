import 'dart:ui' show CheckedState, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod_di;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/views/family/family_member_form_view.dart';
import 'package:butlery/views/family/profile_colors.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:butlery/widgets/common/layout/tinted_note.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/fake_own_profile.dart';
import '../../../test_support/base_unit_test.dart';

class _MockHouseholdRepository extends Mock implements HouseholdRepository {}

class _MockDinerProfileRepository extends Mock
    implements DinerProfileRepository {}

class _MockHouseholdRosterService extends Mock
    implements HouseholdRosterService {}

late _MockDinerProfileRepository _dinerRepo;

/// Whether a screen reader is told that the row called [label] is ticked.
bool ticked(WidgetTester tester, String label) =>
    tester
        .getSemantics(find.text(label))
        .getSemanticsData()
        .flagsCollection
        .isChecked ==
    CheckedState.isTrue;

void main() {
  setUpAll(() {
    registerFallbackValue(
      DinerProfile.create(
        householdId: 'h',
        name: 'n',
        ageBand: DinerAgeBand.adult,
        createdBy: 'u',
      ),
    );
  });

  setUp(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();

    TestServiceLocator.registerSingleton<OwnProfileReader>(
      FakeOwnProfile.adult(),
    );
    final householdRepo = _MockHouseholdRepository();
    when(
      () => householdRepo.ensureForUser(any()),
    ).thenAnswer((_) async => Household.create(creatorId: 'test-user-123'));
    TestServiceLocator.registerSingleton<HouseholdRepository>(householdRepo);

    final dinerRepo = _dinerRepo = _MockDinerProfileRepository();
    when(
      () => dinerRepo.getByHousehold(any()),
    ).thenAnswer((_) async => <DinerProfile>[]);
    when(() => dinerRepo.update(any())).thenAnswer((_) async {});
    TestServiceLocator.registerSingleton<DinerProfileRepository>(dinerRepo);

    final rosterService = _MockHouseholdRosterService();
    when(() => rosterService.getRoster(any())).thenAnswer((_) async => []);
    TestServiceLocator.registerSingleton<HouseholdRosterService>(rosterService);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    prod_di.ServiceLocator.reset();
  });

  testWidgets('a teenager is offered an adult guest only (BUT-2751)', (
    tester,
  ) async {
    TestServiceLocator.registerSingleton<OwnProfileReader>(
      FakeOwnProfile.teen(),
    );
    final sv = AppLocalizationsSv();
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const FamilyMemberFormView(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(sv.familyChildrenAdultsOnly), findsOneWidget);
    expect(find.text('Vuxen'), findsOneWidget);
    expect(find.text(sv.ageBandChild), findsNothing);
    expect(find.text(sv.familyConsentSectionTitle), findsNothing);
  });

  testWidgets('a short add form starts right under the top bar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const FamilyMemberFormView(),
      ),
    );
    await tester.pumpAndSettle();

    final scaffoldRect = tester.getRect(find.byType(Scaffold).first);
    final appBarRect = tester.getRect(find.byType(ButleryTopBar).first);
    final bodyHeight = scaffoldRect.bottom - appBarRect.bottom;
    final formHeight = tester
        .getSize(find.byType(SingleChildScrollView).first)
        .height;
    expect(
      formHeight,
      lessThan(bodyHeight),
      reason: 'the form must be shorter than the body or centring is invisible',
    );

    final firstHeading = tester.getRect(find.byType(SectionHeading).first);
    expect(
      firstHeading.top - appBarRect.bottom,
      lessThanOrEqualTo(AppDimensions.space16 + 4),
      reason: 'no empty band between the top bar and the first heading',
    );
  });

  testWidgets(
    'leaving with a typed name asks first; untouched leaves at once',
    (
      tester,
    ) async {
      final sv = AppLocalizationsSv();
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScaffold: false,
          child: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const FamilyMemberFormView(),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(FamilyMemberFormView), findsNothing, reason: 'clean');

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Siri');
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text(sv.unsavedChangesTitle), findsOneWidget);
      expect(find.byType(FamilyMemberFormView), findsOneWidget);

      await tester.tap(find.text(sv.cancelWithoutSaving));
      await tester.pumpAndSettle();
      expect(find.byType(FamilyMemberFormView), findsNothing);
    },
  );

  group('colour picker', () {
    final sv = AppLocalizationsSv();

    Future<void> openWith(WidgetTester tester, String avatarColor) async {
      tester.view.physicalSize = const Size(420, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScaffold: false,
          child: FamilyMemberFormView(
            existing: DinerProfile(
              id: 'd1',
              householdId: 'h1',
              name: 'Siri',
              ageBand: DinerAgeBand.adult,
              avatarColor: avatarColor,
              createdBy: 'test-user-123',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a stored legacy colour opens on its new shade and saves it', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openWith(tester, '#B07A3C');

      for (var i = 1; i <= kProfileColors.length; i++) {
        final node = tester.getSemantics(
          find.bySemanticsLabel(sv.a11yColorSwatch(i)),
        );
        expect(
          node.flagsCollection.isSelected,
          i == 3 ? Tristate.isTrue : Tristate.isFalse,
          reason: 'swatch $i',
        );
      }

      await tester.tap(find.widgetWithText(ElevatedButton, sv.commonSave));
      await tester.pumpAndSettle();

      final saved =
          verify(() => _dinerRepo.update(captureAny())).captured.single
              as DinerProfile;
      expect(saved.avatarColor, '#B87F3F');
      handle.dispose();
    });

    testWidgets(
      'every swatch is a tap target that picks its colour',
      (
        tester,
      ) async {
        await openWith(tester, '#B07A3C');

        final targets = find.byType(ButleryTapTarget);
        expect(targets, findsNWidgets(kProfileColors.length));

        await tester.tap(targets.at(0));
        await tester.pump();
        await tester.tap(find.widgetWithText(ElevatedButton, sv.commonSave));
        await tester.pumpAndSettle();
        final saved =
            verify(() => _dinerRepo.update(captureAny())).captured.single
                as DinerProfile;
        expect(saved.avatarColor, isNot('#B87F3F'));
      },
    );

    testWidgets('one swatch per palette colour, painted in palette order', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openWith(tester, kProfileColors.first);
      for (final (index, hex) in kProfileColors.indexed) {
        final swatch = find.descendant(
          of: find.bySemanticsLabel(sv.a11yColorSwatch(index + 1)),
          matching: find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).color != null,
          ),
        );
        expect(
          (tester.widget<DecoratedBox>(swatch).decoration as BoxDecoration)
              .color,
          Color(int.parse('FF${hex.substring(1)}', radix: 16)),
          reason: 'swatch ${index + 1}',
        );
      }
      expect(
        find.bySemanticsLabel(RegExp('^Avatarfärg ')),
        findsNWidgets(kProfileColors.length),
      );
      handle.dispose();
    });
  });

  group('allergen consent renewal (BUT-2494)', () {
    final sv = AppLocalizationsSv();

    DinerProfile diner(
      String version, {
      Set<String> diets = const {},
    }) => DinerProfile(
      id: 'd1',
      householdId: 'h1',
      name: 'Siri',
      ageBand: DinerAgeBand.child,
      avatarColor: kProfileColors.first,
      createdBy: 'test-user-123',
      allergenPreferences: UserAllergenPreferences(
        trackedAllergens: const {'ägg'},
        trackedDietary: diets,
      ),
      guardianConsent: GuardianConsent(
        byUid: 'test-user-123',
        at: DateTime.utc(2026, 5, 1),
        consentVersion: version,
        includesAllergenConsent: true,
      ),
    );

    Future<void> open(WidgetTester tester, DinerProfile? existing) async {
      tester.view.physicalSize = const Size(420, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScaffold: false,
          child: FamilyMemberFormView(existing: existing),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(sv.familyAllergenSectionTitle));
      await tester.pumpAndSettle();
    }

    Future<DinerProfile> save(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(ElevatedButton, sv.commonSave));
      await tester.pumpAndSettle();
      return verify(() => _dinerRepo.update(captureAny())).captured.single
          as DinerProfile;
    }

    final renewRow = find.text(sv.familyAllergenConsentRenewText('Siri'));

    testWidgets('a v1 consent keeps its old wording and offers the new', (
      tester,
    ) async {
      await open(tester, diner('v1'));

      expect(find.text(sv.familyAllergenConsentText('Siri')), findsOneWidget);
      expect(
        find.text(sv.familyAllergenConsentTextV2('Siri')),
        findsNothing,
      );
      expect(renewRow, findsOneWidget);
    });

    testWidgets(
      'a v1 consent shows the renewal offer without opening the section',
      (
        tester,
      ) async {
        tester.view.physicalSize = const Size(420, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          createLocalizedTestApp(
            wrapInScaffold: false,
            child: FamilyMemberFormView(existing: diner('v1')),
          ),
        );
        await tester.pumpAndSettle();

        expect(renewRow, findsOneWidget);
      },
    );

    Future<void> tapText(WidgetTester tester, String text) async {
      await tester.ensureVisible(find.text(text).last);
      await tester.tap(find.text(text).last);
      await tester.pumpAndSettle();
    }

    testWidgets('a child with allergies becomes an adult only after a yes', (
      tester,
    ) async {
      await open(tester, diner('v2', diets: {'vegetarisk'}));

      await tapText(tester, sv.ageBandAdult);
      expect(find.text(sv.familyAdultSwitchBody), findsOneWidget);
      await tapText(tester, sv.commonCancel);
      expect(ticked(tester, 'Ägg'), isTrue);
      expect(find.text(sv.familyAdultAllergenNote), findsNothing);

      await tapText(tester, sv.ageBandAdult);
      await tapText(tester, sv.familyAdultSwitchConfirm);
      expect(find.text(sv.familyAdultAllergenNote), findsOneWidget);
      expect(find.text(sv.familyAllergenSectionTitle), findsNothing);
      expect(find.textContaining(sv.familyConsentGivenPrefix), findsNothing);

      final saved = await save(tester);
      expect(saved.ageBand, DinerAgeBand.adult);
      expect(saved.allergenPreferences, isNull);
      expect(saved.guardianConsent, isNull);
    });

    testWidgets('a child without allergies becomes an adult unasked', (
      tester,
    ) async {
      await open(tester, null);
      await tapText(tester, sv.ageBandAdult);

      expect(find.text(sv.familyAdultSwitchBody), findsNothing);
      expect(find.text(sv.familyAdultAllergenNote), findsOneWidget);
    });

    Future<void> openAdult(WidgetTester tester, String version) async {
      tester.view.physicalSize = const Size(420, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScaffold: false,
          child: FamilyMemberFormView(
            existing: diner(
              version,
              diets: {'vegetarisk'},
            ).copyWith(ageBand: DinerAgeBand.adult),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(sv.familyAllergenSectionTitle), findsNothing);
    }

    testWidgets("an adult's old consent does not carry over to a child", (
      tester,
    ) async {
      await openAdult(tester, 'v1');

      await tapText(tester, sv.ageBandChild);
      await tapText(tester, sv.familyAllergenSectionTitle);
      expect(ticked(tester, sv.familyGuardianConsentText('Siri')), isFalse);
      expect(ticked(tester, sv.familyAllergenConsentTextV2('Siri')), isFalse);

      await tapText(tester, sv.familyAllergenConsentTextV2('Siri'));
      expect(find.text(sv.familyAllergenConsentText('Siri')), findsNothing);
      expect(renewRow, findsNothing);
      expect(find.text(sv.familyWithdrawAllergenConsent), findsNothing);
      expect(find.textContaining('Samtycke givet'), findsNothing);
    });

    testWidgets('saving an adult stored with allergies clears them', (
      tester,
    ) async {
      await openAdult(tester, 'v2');

      final saved = await save(tester);

      expect(saved.allergenPreferences, isNull);
      expect(saved.guardianConsent, isNull);
    });

    testWidgets('the consent note is rounded, dated as the app writes dates '
        'and names no version', (tester) async {
      await open(tester, diner('v2'));

      final note = find.text('${sv.familyConsentGivenPrefix} 1 maj 2026');
      expect(note, findsOneWidget);
      expect(
        find.ancestor(of: note, matching: find.byType(TintedNote)),
        findsOneWidget,
      );
    });

    testWidgets('the name heading is drawn like the other headings', (
      tester,
    ) async {
      await open(tester, diner('v2'));

      TextStyle style(String label) =>
          tester.widget<Text>(find.text(label.toUpperCase())).style!;
      expect(style(sv.familyNameLabel), style(sv.familyColorLabel));
      expect(style(sv.familyNameLabel), style(sv.familyAgeBandLabel));
    });

    testWidgets('the name field says its name, empty and filled', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      tester.view.physicalSize = const Size(420, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScaffold: false,
          child: const FamilyMemberFormView(),
        ),
      );
      await tester.pumpAndSettle();

      SemanticsData field() => tester
          .getSemantics(find.byType(EditableText).first)
          .getSemanticsData();
      for (final typed in ['', 'Siri']) {
        await tester.enterText(find.byType(EditableText).first, typed);
        await tester.pumpAndSettle();
        expect(field().hasAction(SemanticsAction.tap), isTrue);
        expect(
          sv.familyNameLabel.allMatches(field().label),
          hasLength(1),
          reason: typed,
        );
      }
      handle.dispose();
    });

    testWidgets('a v2 consent offers no renewal', (tester) async {
      await open(tester, diner('v2'));

      expect(
        find.text(sv.familyAllergenConsentTextV2('Siri')),
        findsOneWidget,
      );
      expect(renewRow, findsNothing);
    });

    testWidgets('a new diner sees the v2 text and no renewal', (tester) async {
      await open(tester, null);
      await tester.enterText(find.byType(TextField).first, 'Siri');
      await tester.pump();

      expect(
        find.text(sv.familyAllergenConsentTextV2('Siri')),
        findsOneWidget,
      );
      expect(find.text(sv.familyAllergenConsentText('Siri')), findsNothing);
      expect(renewRow, findsNothing);
    });

    testWidgets('a diet is chosen under the consent and saved', (tester) async {
      await open(tester, diner('v2'));

      expect(
        find.text(sv.allergenSectionDietary.toUpperCase()),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Vegetarisk'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vegetarisk'));
      await tester.pump();
      final saved = await save(tester);

      expect(saved.allergenPreferences?.trackedAllergens, {'ägg'});
      expect(saved.allergenPreferences?.trackedDietary, {'vegetarisk'});
    });

    testWidgets('the choices lie in white cards, as in Allergener & kost', (
      tester,
    ) async {
      await open(tester, diner('v2'));

      for (final choice in ['Ägg', 'Vegetarisk']) {
        expect(
          find.ancestor(
            of: find.text(choice),
            matching: find.byType(ButleryCardSurface),
          ),
          findsOneWidget,
          reason: choice,
        );
      }
      final consent = tester.widget<Text>(
        find.text(sv.familyAllergenConsentTextV2('Siri')),
      );
      expect(consent.style?.fontWeight, FontWeight.w400);
    });

    testWidgets('the first saved allergy of a child explains usually free', (
      tester,
    ) async {
      final child = diner('v2').copyWith(
        allergenPreferences: UserAllergenPreferences(
          trackedAllergens: const {},
          trackedDietary: const {'vegetarisk'},
        ),
      );
      await open(tester, child);
      await tapText(tester, 'Ägg');
      final saved = await save(tester);
      expect(saved.allergenPreferences?.trackedAllergens, {'ägg'});
      expect(find.text(sv.allergenUsuallyTitle), findsOneWidget);
      await tapText(tester, sv.allergenUsuallyUnderstood);
      expect(find.text(sv.allergenUsuallyTitle), findsNothing);
    });

    testWidgets('a stored diet is ticked and survives another edit', (
      tester,
    ) async {
      await open(tester, diner('v2', diets: {'vegetarisk'}));

      expect(ticked(tester, 'Ägg'), isTrue);
      expect(ticked(tester, 'Vegetarisk'), isTrue);
      expect(ticked(tester, 'Vegansk'), isFalse);
      await tester.enterText(find.byType(TextField).first, 'Siri B');
      await tester.pump();
      final saved = await save(tester);

      expect(saved.name, 'Siri B');
      expect(saved.allergenPreferences?.trackedDietary, {'vegetarisk'});
    });

    testWidgets('a ticked diet can be unticked again', (tester) async {
      await open(tester, diner('v2', diets: {'vegetarisk', 'vegansk'}));

      await tester.ensureVisible(find.text('Vegansk'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vegansk'));
      await tester.pump();
      final saved = await save(tester);

      expect(saved.allergenPreferences?.trackedDietary, {'vegetarisk'});
    });

    testWidgets('leaving with only a diet changed asks first', (tester) async {
      await open(tester, diner('v2'));

      await tester.ensureVisible(find.text('Vegetarisk'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vegetarisk'));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text(sv.unsavedChangesTitle), findsOneWidget);
    });

    testWidgets('the folded row counts allergens and diets together', (
      tester,
    ) async {
      await open(tester, diner('v2', diets: {'vegetarisk'}));

      expect(
        find.text(sv.familyFoldedSummary(sv.familyOptionalBadge, 2)),
        findsOneWidget,
      );
    });

    testWidgets('no diet can be chosen before the consent is ticked', (
      tester,
    ) async {
      await open(tester, null);

      expect(find.text(sv.familyAllergenHealthNote), findsOneWidget);
      expect(
        find.text(sv.allergenSectionDietary.toUpperCase()),
        findsNothing,
      );
      expect(find.text('Vegetarisk'), findsNothing);
    });

    testWidgets('unticking the consent clears allergens and diets', (
      tester,
    ) async {
      await open(tester, diner('v2', diets: {'vegetarisk'}));

      await tester.tap(find.text(sv.familyAllergenConsentTextV2('Siri')));
      await tester.pump();
      expect(find.text('Vegetarisk'), findsNothing);
      final saved = await save(tester);

      expect(saved.allergenPreferences, isNull);
      expect(saved.hasAllergenConsent, isFalse);
    });

    testWidgets('withdrawing leaves no old choice behind a new consent', (
      tester,
    ) async {
      await open(tester, diner('v2', diets: {'vegetarisk'}));

      final withdraw = find.text(sv.familyWithdrawAllergenConsent);
      await tester.ensureVisible(withdraw);
      await tester.pumpAndSettle();
      await tester.tap(withdraw);
      await tester.pumpAndSettle();
      final erased =
          verify(() => _dinerRepo.update(captureAny())).captured.single
              as DinerProfile;
      expect(erased.allergenPreferences, isNull);

      final consent = find.text(sv.familyAllergenConsentTextV2('Siri'));
      await tester.ensureVisible(consent);
      await tester.pumpAndSettle();
      await tester.tap(consent);
      await tester.pumpAndSettle();

      expect(find.text('Vegetarisk'), findsOneWidget);
      expect(ticked(tester, 'Vegetarisk'), isFalse);
      expect(ticked(tester, 'Ägg'), isFalse);
      expect(
        ticked(tester, sv.familyAllergenConsentTextV2('Siri')),
        isTrue,
      );

      await tester.ensureVisible(find.text('Vegansk'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vegansk'));
      await tester.pump();
      final again = await save(tester);
      expect(again.allergenPreferences?.trackedDietary, {'vegansk'});
      expect(
        again.guardianConsent!.at.isAfter(DateTime.utc(2026, 5, 1)),
        isTrue,
        reason: 'the withdrawn consent must not be the one that is stored',
      );
    });

    testWidgets('a consent given after withdrawing v1 is asked with the v2 '
        'text', (tester) async {
      await open(tester, diner('v1'));

      final withdraw = find.text(sv.familyWithdrawAllergenConsent);
      await tester.ensureVisible(withdraw);
      await tester.pumpAndSettle();
      await tester.tap(withdraw);
      await tester.pumpAndSettle();
      clearInteractions(_dinerRepo);

      expect(find.text(sv.familyAllergenConsentText('Siri')), findsNothing);
      final consent = find.text(sv.familyAllergenConsentTextV2('Siri'));
      await tester.ensureVisible(consent);
      await tester.pumpAndSettle();
      await tester.tap(consent);
      await tester.pumpAndSettle();

      expect(consent, findsOneWidget);
      expect(renewRow, findsNothing);
      await tester.ensureVisible(find.text('Vegansk'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vegansk'));
      await tester.pump();
      final saved = await save(tester);
      expect(saved.guardianConsent?.consentVersion, 'v2');
    });

    testWidgets('ticking the renewal saves the consent as v2', (tester) async {
      await open(tester, diner('v1'));

      await tester.tap(renewRow);
      await tester.pump();
      final saved = await save(tester);

      expect(saved.guardianConsent?.consentVersion, 'v2');
      expect(saved.allergensCoverShoppingList, isTrue);
    });

    testWidgets('saving without ticking it leaves the consent at v1', (
      tester,
    ) async {
      await open(tester, diner('v1'));

      final saved = await save(tester);

      expect(saved.guardianConsent?.consentVersion, 'v1');
      expect(saved.allergensCoverShoppingList, isFalse);
    });
  });

  group('folded sections (slice 64)', () {
    final sv = AppLocalizationsSv();

    Future<void> openNew(WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScaffold: false,
          child: const FamilyMemberFormView(),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'allergens and dislikes fold to a row that says what is chosen',
      (
        tester,
      ) async {
        await openNew(tester);

        expect(find.text(sv.familyAllergenSectionTitle), findsOneWidget);
        expect(find.text(sv.familyDislikesNote), findsNothing);
        expect(find.text(sv.familyAllergenHealthNote), findsNothing);
        expect(
          find.text(sv.familyFoldedSummary(sv.familyOptionalBadge, 0)),
          findsNWidgets(2),
        );

        await tester.tap(find.text(sv.familyDislikesSectionTitle));
        await tester.pumpAndSettle();
        expect(find.text(sv.familyDislikesNote), findsOneWidget);
        await tester.tap(find.text('Svamp'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(sv.familyDislikesSectionTitle));
        await tester.pumpAndSettle();

        expect(find.text(sv.familyDislikesNote), findsNothing);
        expect(
          find.text(sv.familyFoldedSummary(sv.familyOptionalBadge, 1)),
          findsOneWidget,
        );
      },
    );

    testWidgets('a required guardian consent stays open until it is given', (
      tester,
    ) async {
      await openNew(tester);
      await tester.tap(find.text(sv.ageBandChild));
      await tester.pumpAndSettle();

      final consent = find.text(
        sv.familyGuardianConsentText(sv.familyConsentChildWord),
      );
      expect(consent, findsOneWidget);

      await tester.tap(consent);
      await tester.pumpAndSettle();
      expect(consent, findsOneWidget);
    });
  });
}
