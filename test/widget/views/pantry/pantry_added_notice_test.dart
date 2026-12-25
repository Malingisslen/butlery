/// The receipt after a pantry add, from the button in the pantry to the
/// snackbar and its Ångra (mockup approved by Malin 2026-12-24).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/viewmodels/pantry/pantry_viewmodel.dart';
import 'package:butlery/views/pantry/pantry_view.dart';
import 'package:butlery/widgets/common/buttons/saffron_square_button.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/field_finder.dart';
import '../../../infrastructure/helpers/offline_banner_support.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/base_unit_test.dart';

class _MockPantryViewModel extends Mock implements PantryViewModel {}

PantryItem _row(String name) => PantryItem(
  id: 'row',
  ingredientName: name,
  quantity: 1,
  unit: 'st',
  location: PantryLocation.pantry,
  addedAt: DateTime(2026),
);

void main() {
  late _MockPantryViewModel vm;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(_row('any'));
    registerFallbackValue(PantryLocation.pantry);
  });

  tearDown(() async => TestServiceLocator.reset());
  tearDownAll(BaseUnitTest.teardownUnit);

  setUp(() async {
    await TestServiceLocator.initialize();
    ensureOfflineService();
    vm = _MockPantryViewModel();
    TestServiceLocator.registerFactory<PantryViewModel>(() => vm);
    final salt = _row('Salt');
    when(() => vm.error).thenReturn(null);
    when(() => vm.loadPantry()).thenAnswer((_) async {});
    when(() => vm.items).thenReturn([salt]);
    when(() => vm.expiringItems).thenReturn(const []);
    when(() => vm.itemsByLocation(any())).thenReturn(const []);
    when(() => vm.itemsByLocation(salt.location)).thenReturn([salt]);
    when(() => vm.ownItemsToMerge).thenReturn(0);
    when(() => vm.ownBoxesToMerge).thenReturn(0);
    when(() => vm.searchResults).thenReturn(const []);
    when(() => vm.isLoading).thenReturn(false);
    when(() => vm.hasError).thenReturn(false);
    when(
      () => vm.addItemFromText(
        any(),
        quantity: any(named: 'quantity'),
        unit: any(named: 'unit'),
        location: any(named: 'location'),
        expiryDate: any(named: 'expiryDate'),
        note: any(named: 'note'),
        isStaple: any(named: 'isStaple'),
      ),
    ).thenAnswer(
      (call) async => _row(call.positionalArguments.first as String),
    );
    when(() => vm.undoAdd(any())).thenAnswer((_) async => true);
    when(() => vm.putBackName(any(), any())).thenAnswer((_) async => true);
  });

  Future<void> add(WidgetTester tester, String name) async {
    await tester.pumpWidget(createLocalizedTestApp(child: const PantryView()));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SaffronSquareButton));
    await tester.pumpAndSettle();
    await tester.enterText(fieldLabelled('Ingrediens', type: TextField), name);
    await tester.pump();
    await tester.ensureVisible(find.text('Lägg till'));
    await tester.tap(find.text('Lägg till'));
    await tester.pumpAndSettle();
  }

  testWidgets('a slip is put right, and Ångra puts back what was typed', (
    tester,
  ) async {
    when(() => vm.correctedName('mjökl')).thenReturn('Mjölk');
    await add(tester, 'mjökl');

    expect(find.text('”mjökl” blev Mjölk'), findsOneWidget);
    await tester.tap(find.text('Ångra'));
    await tester.pump();

    final put = verify(() => vm.putBackName(captureAny(), 'mjökl')).captured;
    expect((put.single as PantryItem).ingredientName, 'Mjölk');
    verifyNever(() => vm.undoAdd(any()));
  });

  testWidgets('a right name says it was added, and Ångra takes it off', (
    tester,
  ) async {
    await add(tester, 'Mjölk');

    expect(find.text('La till ”Mjölk”'), findsOneWidget);
    await tester.tap(find.text('Ångra'));
    await tester.pump();

    verify(() => vm.undoAdd(any())).called(1);
    verifyNever(() => vm.putBackName(any(), any()));
  });

  testWidgets('an Ångra that fails is said', (tester) async {
    when(() => vm.correctedName('mjökl')).thenReturn('Mjölk');
    when(() => vm.putBackName(any(), any())).thenAnswer((_) async => false);
    await add(tester, 'mjökl');

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Varan kunde inte uppdateras'), findsOneWidget);
  });
}
