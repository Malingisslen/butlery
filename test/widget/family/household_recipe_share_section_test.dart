/// BUT-2561 del 3b: the "Dela mina recept med hushållet" section of Mitt
/// hushåll, drawn from a view model that answers what the test says.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/models/household.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/family/household_recipe_share_viewmodel.dart';
import 'package:butlery/widgets/family/household_recipe_share_section.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/base_unit_test.dart';

class _MockHouseholds extends Mock implements HouseholdRepository {}

class _MockProfile extends Mock implements OwnProfileReader {}

class _FakeShareViewModel extends HouseholdRecipeShareViewModel {
  _FakeShareViewModel({
    this.visible = true,
    this.count,
    this.sharing = false,
    this.pending = false,
    this.failed = false,
    this.saving = false,
  });

  final bool visible;
  final int? count;
  final bool sharing;
  final bool pending;
  final bool failed;
  final bool saving;
  final taps = <bool>[];

  @override
  bool get isVisible => visible;

  @override
  int? get sharedWithMeCount => count;

  @override
  bool get isSharing => sharing;

  @override
  bool get indexPending => pending;

  @override
  bool get saveFailed => failed;

  @override
  bool get isSaving => saving;

  @override
  Future<void> setSharing(bool on) async => taps.add(on);
}

Widget _app(_FakeShareViewModel vm) => createLocalizedTestApp(
  child: ChangeNotifierProvider<HouseholdRecipeShareViewModel>.value(
    value: vm,
    child: const HouseholdRecipeShareContent(),
  ),
);

void main() {
  setUp(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  testWidgets('draws nothing while the view model says hidden', (tester) async {
    await tester.pumpWidget(_app(_FakeShareViewModel(visible: false)));

    expect(
      find.textContaining(RegExp('dina recept', caseSensitive: false)),
      findsNothing,
    );
    expect(find.text('Dela mina recept med hushållet'), findsNothing);
  });

  testWidgets('shows the section and the off text when visible', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_FakeShareViewModel()));

    expect(find.text('DINA RECEPT'), findsOneWidget);
    expect(find.text('Dela mina recept med hushållet'), findsOneWidget);
    expect(
      find.text('Av: bara rätterna i veckan går att öppna.'),
      findsOneWidget,
    );
  });

  testWidgets('tapping the row asks the view model to turn sharing on', (
    tester,
  ) async {
    final vm = _FakeShareViewModel();
    await tester.pumpWidget(_app(vm));

    await tester.tap(find.text('Dela mina recept med hushållet'));
    await tester.pump();

    expect(vm.taps, [true]);
  });

  testWidgets('no count row when nobody else shares', (tester) async {
    await tester.pumpWidget(_app(_FakeShareViewModel()));

    expect(find.textContaining('kan komma med'), findsNothing);
    expect(find.textContaining('klarar hushållets'), findsNothing);
  });

  testWidgets('a count row says how many recipes can come up', (tester) async {
    await tester.pumpWidget(_app(_FakeShareViewModel(count: 3)));

    expect(
      find.text('3 recept från hushållet kan komma med i dina förslag'),
      findsOneWidget,
    );
  });

  testWidgets('a count of zero says no shared recipe passes yet', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_FakeShareViewModel(count: 0)));

    expect(
      find.text('Inga delade recept klarar hushållets allergier än'),
      findsOneWidget,
    );
  });

  testWidgets('on: says so, and tapping the row turns sharing off', (
    tester,
  ) async {
    final vm = _FakeShareViewModel(sharing: true);
    await tester.pumpWidget(_app(vm));

    expect(find.textContaining('De andra vuxna'), findsOneWidget);
    expect(find.textContaining('Av:'), findsNothing);
    await tester.tap(find.text('Dela mina recept med hushållet'));
    await tester.pump();

    expect(vm.taps, [false]);
  });

  testWidgets('on but the server index is pending: says it takes a few '
      'minutes', (tester) async {
    await tester.pumpWidget(
      _app(_FakeShareViewModel(sharing: true, pending: true)),
    );

    expect(find.textContaining('inom några minuter'), findsOneWidget);
    expect(find.textContaining('De andra vuxna'), findsNothing);
  });

  testWidgets('a failed save shows the failure caption in the error colour', (
    tester,
  ) async {
    late ColorScheme cs;
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) {
            cs = Theme.of(context).colorScheme;
            return ChangeNotifierProvider<HouseholdRecipeShareViewModel>.value(
              value: _FakeShareViewModel(failed: true),
              child: const HouseholdRecipeShareContent(),
            );
          },
        ),
      ),
    );

    final caption = find.text('Det gick inte att ändra. Försök igen.');
    expect(caption, findsOneWidget);
    expect(tester.widget<Text>(caption).style?.color, cs.error);
  });

  testWidgets('no failure caption when the save did not fail', (tester) async {
    await tester.pumpWidget(_app(_FakeShareViewModel()));

    expect(find.text('Det gick inte att ändra. Försök igen.'), findsNothing);
  });

  testWidgets('while saving the row ignores taps', (tester) async {
    final vm = _FakeShareViewModel(saving: true);
    await tester.pumpWidget(_app(vm));

    await tester.tap(
      find.text('Dela mina recept med hushållet'),
      warnIfMissed: false,
    );
    await tester.pump();

    expect(vm.taps, isEmpty);
  });

  group('the real section creates and loads its own view model', () {
    setUp(() {
      final households = _MockHouseholds();
      when(() => households.read('h1')).thenAnswer(
        (_) async => Household(
          id: 'h1',
          name: 'Vi',
          members: [
            HouseholdMember(
              userId: 'u1',
              permission: SharedListPermission.edit,
              addedAt: DateTime(2026),
            ),
          ],
          createdBy: 'u1',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );
      final profile = _MockProfile();
      when(
        () => profile.currentUserProfile,
      ).thenReturn(MockFactory.createUserProfile(userId: 'u1'));
      TestServiceLocator.registerSingleton<HouseholdRepository>(households);
      TestServiceLocator.registerSingleton<OwnProfileReader>(profile);
      TestServiceLocator.registerSingleton<HouseholdWeekScope>(
        HouseholdWeekScope(enabled: () => true, resolve: (_) async => 'h1'),
      );
    });

    testWidgets('an adult in a household week sees the row', (tester) async {
      await tester.pumpWidget(
        createLocalizedTestApp(child: const HouseholdRecipeShareSection()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Dela mina recept med hushållet'), findsOneWidget);
    });
  });
}
