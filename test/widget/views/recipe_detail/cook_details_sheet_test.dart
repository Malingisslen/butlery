/// "Hur blev det?" after a cook: one sheet with a star row per person who ate,
/// a note and a photo row. It returns what was filled in and null when skipped.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/family/family_rating_entry_viewmodel.dart';
import 'package:butlery/views/recipe_detail/cook_details_sheet.dart';
import 'package:butlery/widgets/common/star_rating_row.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';

class _FakeDiners extends Fake
    with ChangeNotifier
    implements FamilyRatingEntryViewModel {
  _FakeDiners(this.present, [Map<String, int>? stars]) : _stars = stars ?? {};

  @override
  final List<HouseholdRosterMember> present;
  final Map<String, int> _stars;

  @override
  int starsFor(String memberId) => _stars[memberId] ?? 0;

  @override
  bool isHolder(String memberId) => memberId == 'anna';

  @override
  void setStars(String memberId, int stars) {
    _stars[memberId] = stars;
    notifyListeners();
  }
}

HouseholdRosterMember _member(String id, String name, HouseholdMemberType t) =>
    HouseholdRosterMember(
      memberId: id,
      type: t,
      displayName: name,
      isMinor: false,
    );

void main() {
  CookDetails? result;
  var closed = false;
  late Recipe recipe;

  setUpAll(() => production.ServiceLocator.initialize(DIContainer()));
  setUp(() async {
    await TestServiceLocator.initialize();
    recipe = RecipeFactory.build(title: 'Linsgryta');
  });
  tearDown(() async => TestServiceLocator.reset());

  Future<AppLocalizations> open(
    WidgetTester tester, {
    FamilyRatingEntryViewModel? diners,
    bool photoOnlyMe = false,
  }) async {
    result = null;
    closed = false;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv', 'SE'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.lightTheme,
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await showCookDetailsSheet(
                context,
                recipe: recipe,
                diners: diners,
                photoOnlyMe: photoOnlyMe,
              );
              closed = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return AppLocalizations.of(tester.element(find.text('open')));
  }

  final family = [
    _member('anna', 'Anna', HouseholdMemberType.user),
    _member('kid', 'Kalle', HouseholdMemberType.profile),
  ];

  testWidgets('one row per person with a name, "inte satt" and the holder '
      'marked', (tester) async {
    final l10n = await open(tester, diners: _FakeDiners(family, {'kid': 3}));

    expect(find.text('Hur blev det?'), findsOneWidget);
    expect(find.text('Anna (${l10n.familyRatingYou})'), findsOneWidget);
    expect(find.text('Kalle'), findsOneWidget);
    expect(find.byType(StarRatingRow), findsNWidgets(2));
    expect(find.text(l10n.familyRatingNotSet), findsOneWidget);
    expect(find.text('3/5'), findsOneWidget);
    expect(find.text(l10n.cookDetailsAddPhoto), findsOneWidget);
    // U-13: the rows stand in the sheet's white card.
    expect(
      find.ancestor(
        of: find.text('Kalle'),
        matching: find.byType(ButlerySheetCard),
      ),
      findsOneWidget,
    );
  });

  testWidgets('setting stars and a note, then Spara, returns them', (
    tester,
  ) async {
    final l10n = await open(tester, diners: _FakeDiners(family));

    await tester.tap(find.byType(StarRatingRow).first);
    await tester.pump();
    expect(find.text(l10n.familyRatingNotSet), findsOneWidget);
    await tester.enterText(find.byType(TextField), '  mer lime  ');
    await tester.tap(find.text(l10n.cookDetailsSave));
    await tester.pumpAndSettle();

    expect(closed, isTrue);
    expect(result?.note, 'mer lime');
    expect(result?.starsByMember.keys, ['anna']);
    expect(result?.rating, isNull);
    expect(result?.photoSource, isNull);
  });

  testWidgets('Hoppa över returns null', (tester) async {
    final l10n = await open(tester, diners: _FakeDiners(family));

    await tester.tap(find.text(l10n.cookDetailsSkip));
    await tester.pumpAndSettle();

    expect(closed, isTrue);
    expect(result, isNull);
  });

  testWidgets('with no diners one rating row asks for the holder', (
    tester,
  ) async {
    final l10n = await open(tester);

    expect(find.byType(StarRatingRow), findsOneWidget);
    expect(find.text(l10n.cookDetailsRatingLabel), findsOneWidget);
    await tester.tap(find.byType(StarRatingRow));
    await tester.tap(find.text(l10n.cookDetailsSave));
    await tester.pumpAndSettle();

    expect(result?.rating, isNotNull);
    expect(result?.starsByMember, isEmpty);
  });

  testWidgets('a chosen photo shows who sees it and is returned on save', (
    tester,
  ) async {
    final l10n = await open(tester, diners: _FakeDiners(family));

    await tester.tap(find.text(l10n.cookDetailsAddPhoto));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.commonTakePhoto));
    await tester.pumpAndSettle();

    // A private recipe has no audience dialog: only the author sees it.
    expect(find.text(l10n.cookSnapVisibilityChoiceOnlyMe), findsOneWidget);
    await tester.tap(find.text(l10n.cookDetailsSave));
    await tester.pumpAndSettle();

    expect(result?.photoSource, ImageSource.camera);
  });

  testWidgets('a photo of a household member\'s dish is kept to the cook, '
      'without asking', (tester) async {
    // Public, so the audience dialog would open if the sheet asked.
    recipe = RecipeFactory.build(title: 'Linsgryta', isPublic: true);
    final l10n = await open(tester, photoOnlyMe: true);

    await tester.tap(find.text(l10n.cookDetailsAddPhoto));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.commonTakePhoto));
    await tester.pumpAndSettle();
    expect(find.text(l10n.cookSnapVisibilityChoiceOnlyMe), findsOneWidget);
    await tester.tap(find.text(l10n.cookDetailsSave));
    await tester.pumpAndSettle();

    expect(result?.photoSource, ImageSource.camera);
    expect(result?.visibility, CookSnapVisibility.onlyMe);
  });
}
