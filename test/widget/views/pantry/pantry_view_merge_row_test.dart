/// BUT-2561 del 4: the pantry tab itself carries the "Lägg ihop" row while own
/// rows wait, above the sections, and not otherwise.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/viewmodels/pantry/pantry_viewmodel.dart';
import 'package:butlery/views/pantry/household_pantry_merge_row.dart';
import 'package:butlery/views/pantry/pantry_view.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/offline_banner_support.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/base_unit_test.dart';

class _MockPantryViewModel extends Mock implements PantryViewModel {}

void main() {
  final milk = PantryItem(
    id: 'p_3',
    ingredientName: 'Mjölk',
    quantity: 1,
    unit: 'st',
    location: PantryLocation.fridge,
    addedAt: DateTime(2026, 1, 1),
  );

  late _MockPantryViewModel vm;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    production.ServiceLocator.initialize(DIContainer());
    ensureOfflineService();
    registerFallbackValue(PantryLocation.fridge);
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    ensureOfflineService();
    vm = _MockPantryViewModel();
    when(() => vm.isLoading).thenReturn(false);
    when(() => vm.error).thenReturn(null);
    when(() => vm.hasError).thenReturn(false);
    when(() => vm.loadPantry()).thenAnswer((_) async {});
    when(() => vm.items).thenReturn([milk]);
    when(() => vm.expiringItems).thenReturn(const []);
    when(() => vm.itemsByLocation(any())).thenAnswer((call) {
      final location = call.positionalArguments.first as PantryLocation;
      return location == PantryLocation.fridge ? [milk] : <PantryItem>[];
    });
    TestServiceLocator.registerFactory<PantryViewModel>(() => vm);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  testWidgets('waiting own rows put the merge row on the pantry tab', (
    tester,
  ) async {
    when(() => vm.ownItemsToMerge).thenReturn(2);
    when(() => vm.ownBoxesToMerge).thenReturn(0);
    await tester.pumpWidget(createLocalizedTestApp(child: const PantryView()));
    await tester.pumpAndSettle();

    expect(find.byType(HouseholdPantryMergeRow), findsOneWidget);
    expect(
      find.text(
        'Du har 2 egna varor som inte är ihoplagda med hushållets skafferi.',
      ),
      findsOneWidget,
    );
    expect(find.text('Mjölk'), findsOneWidget);
  });

  testWidgets('with none waiting the tab shows no offer', (tester) async {
    when(() => vm.ownItemsToMerge).thenReturn(0);
    when(() => vm.ownBoxesToMerge).thenReturn(0);
    await tester.pumpWidget(createLocalizedTestApp(child: const PantryView()));
    await tester.pumpAndSettle();

    expect(find.textContaining('egna varor'), findsNothing);
    expect(find.text('Lägg ihop'), findsNothing);
    expect(find.text('Mjölk'), findsOneWidget);
  });

  testWidgets('an empty household pantry still offers the merge', (
    tester,
  ) async {
    // Right after joining, the household pantry can be empty while the
    // person's own rows wait: the offer must not hide behind the empty state.
    when(() => vm.items).thenReturn(const []);
    when(() => vm.itemsByLocation(any())).thenReturn(const []);
    when(() => vm.ownItemsToMerge).thenReturn(3);
    when(() => vm.ownBoxesToMerge).thenReturn(0);
    await tester.pumpWidget(createLocalizedTestApp(child: const PantryView()));
    await tester.pumpAndSettle();

    expect(find.byType(HouseholdPantryMergeRow), findsOneWidget);
    expect(
      find.text(
        'Du har 3 egna varor som inte är ihoplagda med hushållets skafferi.',
      ),
      findsOneWidget,
    );
    expect(find.text('Lägg ihop'), findsOneWidget);
  });
}
