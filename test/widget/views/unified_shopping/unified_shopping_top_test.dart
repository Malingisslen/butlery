// "Listan är rubriken" in Inköp on a phone: the open list's name is the bar's
// title, under it "N av M klara" and a thin rule that fills with the bought
// share. Selecting rows, an empty list and the Skafferiet tab each take the
// list name, the selector and the rule away.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/interfaces/category_preferences_repository.dart';
import 'package:butlery/services/unified/modules/shopping_category_preferences_module.dart';
import 'package:butlery/services/unified/types/service_states.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/viewmodels/pantry/pantry_viewmodel.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/views/unified_shopping/widgets/list_picker_sheet.dart';
import 'package:butlery/views/unified_shopping_view.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/shopping_list_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../views/design_states/state_harness.dart';

class _MockCategoryPreferences extends Mock
    implements CategoryPreferencesRepository {}

class _MockPantryViewModel extends Mock implements PantryViewModel {}

final _sv = AppLocalizationsSv();

const _titleAction = ValueKey('butleryTopBar.titleAction');
const _progress = ValueKey('butleryTopBar.progress');

_MockPantryViewModel _registerPantry() {
  final vm = _MockPantryViewModel();
  when(() => vm.isLoading).thenReturn(false);
  when(() => vm.error).thenReturn(null);
  when(() => vm.hasError).thenReturn(false);
  when(() => vm.items).thenReturn(const []);
  when(() => vm.expiringItems).thenReturn(const []);
  when(() => vm.itemsByLocation(any())).thenReturn(const []);
  when(() => vm.searchResults).thenReturn(const []);
  when(vm.loadPantry).thenAnswer((_) async {});
  when(() => vm.ownItemsToMerge).thenReturn(0);
  when(() => vm.ownBoxesToMerge).thenReturn(0);
  TestServiceLocator.registerFactory<PantryViewModel>(() => vm);
  return vm;
}

void _mount(UnifiedShoppingList active, [List<UnifiedShoppingList>? lists]) {
  final all = lists ?? [active];
  final service = MockUnifiedShoppingService()
    ..setShoppingState(lists: all, activeListId: active.id);
  when(service.loadLists).thenAnswer((_) async {});
  when(service.initialize).thenAnswer((_) async {});
  when(() => service.setActiveList(any())).thenAnswer((invocation) async {
    final id = invocation.positionalArguments.first as String;
    service
      ..setShoppingState(lists: all, activeListId: id)
      ..emitState(ShoppingStateData(lists: all, activeListId: id));
    return true;
  });
  final repository = _MockCategoryPreferences();
  when(repository.getPreferences).thenAnswer((_) async => null);
  when(
    () => service.categoryPreferences,
  ).thenReturn(ShoppingCategoryPreferencesModule(repository: repository));
  TestServiceLocator.registerMock<UnifiedShoppingService>(service);
  TestServiceLocator.registerMock<UnifiedShoppingViewModel>(
    UnifiedShoppingViewModel(),
  );
}

Future<void> _pump(
  WidgetTester tester,
  UnifiedShoppingList list, [
  List<UnifiedShoppingList>? lists,
]) async {
  _mount(list, lists);
  setStateSurface(tester, size: const Size(390, 844));
  await tester.pumpWidget(
    stateApp(mode: Brightness.light, home: const UnifiedShoppingView()),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

String? _title(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('butleryTopBar.title'))).data;

double _filled(WidgetTester tester) => tester
    .widget<FractionallySizedBox>(
      find.descendant(
        of: find.byKey(_progress),
        matching: find.byType(FractionallySizedBox),
      ),
    )
    .widthFactor!;

void main() {
  late StateEnvironment environment;
  late _MockPantryViewModel pantry;

  setUpAll(() => registerFallbackValue(PantryLocation.fridge));

  setUp(() async {
    environment = await StateEnvironment.setUp(online: true);
    pantry = _registerPantry();
  });

  tearDown(() async {
    await environment.tearDown();
  });

  final half = ShoppingListFactory.build(
    id: 'vecka',
    name: 'Veckans inköp',
    ownerId: 'test-user-123',
    items: [
      ShoppingListFactory.buildItem(id: 'i1', name: 'Gul lök', bought: true),
      ShoppingListFactory.buildItem(id: 'i2', name: 'Mjölk'),
    ],
  );

  testWidgets('the list name is the title, with the count line and the rule '
      'filled by the bought share', (tester) async {
    await _pump(tester, half);

    expect(_title(tester), 'Veckans inköp');
    expect(find.text(_sv.shoppingRootLineShort(1, 2)), findsOneWidget);
    expect(_filled(tester), 0.5);
    final handle = tester.ensureSemantics();
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('butleryTopBar.titleAction')))
          .getSemanticsData()
          .hint,
      _sv.shoppingSelectList,
    );
    handle.dispose();
  });

  testWidgets('an empty list says so and draws no rule', (tester) async {
    final empty = ShoppingListFactory.build(
      id: 'tom',
      name: 'Fest på lördag',
      ownerId: 'test-user-123',
    );
    await _pump(tester, empty);

    expect(_title(tester), 'Fest på lördag');
    expect(find.text(_sv.shoppingRootLineEmptyShort), findsOneWidget);
    expect(find.byKey(_progress), findsNothing);
    expect(find.byKey(_titleAction), findsOneWidget);
  });

  testWidgets('selecting rows swaps the title for the count and drops the '
      'selector and the rule', (tester) async {
    await _pump(tester, half);

    await tester.tap(find.byKey(const ValueKey('shopping-select-enter')));
    await tester.pumpAndSettle();

    expect(find.text(_sv.bulkSelectedCount(0)), findsWidgets);
    expect(find.byKey(_titleAction), findsNothing);
    expect(find.byKey(_progress), findsNothing);
  });

  testWidgets('the Skafferiet tab is headed Skafferiet, with no selector or '
      'rule', (tester) async {
    await _pump(tester, half);

    await tester.tap(find.text(_sv.shoppingTabPantry));
    await tester.pumpAndSettle();

    expect(find.byKey(_titleAction), findsNothing);
    expect(find.byKey(_progress), findsNothing);
    expect(find.text(_sv.shoppingRootLineShort(1, 2)), findsNothing);
    expect(_title(tester), _sv.shoppingTabPantry);
  });

  testWidgets('under Skafferiet stands how many items it holds', (
    tester,
  ) async {
    when(() => pantry.items).thenReturn([
      for (final name in ['Ris', 'Pasta', 'Linser'])
        PantryItem(
          id: name,
          ingredientName: name,
          quantity: 1,
          unit: 'st',
          location: PantryLocation.pantry,
          addedAt: DateTime(2026, 1, 1),
        ),
    ]);
    await _pump(tester, half);

    await tester.tap(find.text(_sv.shoppingTabPantry));
    await tester.pumpAndSettle();

    expect(find.text(_sv.shoppingItemCount(3)), findsOneWidget);
  });

  testWidgets('the rule spans the bar, under the buttons too, and Välj is '
      'underlined', (tester) async {
    await _pump(tester, half);

    final select = find.byKey(const ValueKey('butlery-select-enter'));
    expect(
      tester.getTopRight(find.byKey(_progress)).dx,
      greaterThanOrEqualTo(tester.getTopRight(select).dx),
    );
    final word = find.descendant(
      of: select,
      matching: find.text(_sv.selectionEnter),
    );
    expect(
      tester.widget<Text>(word).style?.decoration,
      TextDecoration.underline,
    );
  });

  testWidgets('picking another list in the sheet makes it the open one', (
    tester,
  ) async {
    final other = ShoppingListFactory.build(
      id: 'helg',
      name: 'Helgmiddag',
      ownerId: 'test-user-123',
      items: [ShoppingListFactory.buildItem(id: 'i9', name: 'Grädde')],
    );
    await _pump(tester, half, [half, other]);

    await tester.tap(find.byKey(_titleAction));
    await tester.pumpAndSettle();
    expect(find.byType(ShoppingListPickerSheet), findsOneWidget);
    await tester.tap(find.text('Helgmiddag'));
    await tester.pumpAndSettle();

    expect(find.byType(ShoppingListPickerSheet), findsNothing);
    expect(_title(tester), 'Helgmiddag');
  });
}
