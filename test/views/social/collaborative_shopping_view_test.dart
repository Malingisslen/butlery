/// Behaviour tests for [CollaborativeShoppingView] — the real-time shared
/// shopping-list surface.
///
/// The view's State owns its production [CollaborativeShoppingViewModel]
/// (created in initState, exposed via `ChangeNotifierProvider.value` —
/// BUT-1226), passing `shoppingService: ServiceLocator.get()`. We register a
/// [MockUnifiedShoppingService] through the prod↔test ServiceLocator bridge so
/// that real VM resolves OUR mock and seed the mock's `lists` per scenario.
///
/// Test strategy (mirrors the group_detail_view_test template — drive the real
/// VM / real sub-widgets, not topology):
///   • The LOADED body (item list, claim/check affordances) is exercised
///     through the real production sub-widget [CollaborativeShoppingItems]
///     driven by the REAL VM, inside a width-bounded Scaffold.
///   • The absent-list outcome is asserted at the VM level: a missing list
///     drives the VM into its error state (the view's LoadingStateBuilder shows
///     that error before it ever reaches the not-found empty branch).
///
/// The per-item behaviour tests still drive the real sub-widget directly (it's
/// the tighter, faster harness). But the SHELL is now testable: BUT-1184 made
/// the add-item Row width-robust by wrapping its FilledButton in `Flexible`.
/// Previously that bare non-flex `FilledButton.icon` was measured by RenderFlex
/// at an UNBOUNDED main-axis width (Flex._constraintsForNonFlexChild leaves the
/// main axis unconstrained for non-flex children), so its min-tap-target
/// asserted "BoxConstraints forces an infinite width" on EVERY pump of the full
/// shell. As a flex child it now gets bounded space, so the full
/// `CollaborativeShoppingView` lays out cleanly — see the `full shell renders
/// its loaded body` test below, the regression guard for that fix. (`_loadList`
/// still rethrows the not-found exception out of the fire-and-forget
/// `_initialize()`, so the absent-list case stays a VM-level assertion.)
///
/// Rebuilt for BUT-1180 — replaces a ~30-test ULTRATHINK smoke-suite of
/// `find.byType(ChangeNotifierProvider<...>) findsOneWidget` topology asserts
/// and Stopwatch "performance" checks (17 of which failed).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/views/unified_shopping/widgets/list_picker_sheet.dart';
import 'package:butlery/views/social/collaborative_shopping_view.dart';
import 'package:butlery/views/social/collaborative_shopping/collaborative_shopping_items.dart';
import 'package:butlery/viewmodels/collaborative_shopping_viewmodel.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/services/unified/types/service_states.dart';
import 'package:butlery/services/unified/modules/shopping_category_preferences_module.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/ingredient_line.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/models/profile_lookup.dart';
import 'package:butlery/repositories/interfaces/household_allergen_share_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/viewmodels/shopping/household_shopping_choices.dart';
import 'package:butlery/widgets/shopping/shopping_dietary_hint_box.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/widgets/shopping/shopping_add_item_sheet.dart';
import 'package:butlery/widgets/shopping/shopping_row.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/announce_channel.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../infrastructure/factories/shopping_list_factory.dart';
import '../helpers/view_test_helpers.dart';

// Swedish copy the view renders (app_sv.arb). Captured here so a behaviour
// regression — not a copy tweak — is what fails the assertion.
// executeAsync's catch routes the thrown exception through
// sanitizeErrorForUser, which collapses it to this generic Swedish message.
const _sanitizedError =
    'Det gick inte att slutföra. Försök igen.'; // l10n.errorGeneric
const _noItemsTitle = 'Inga varor ännu'; // l10n.collaborativeNoItemsYet

const _testListId = 'collaborative_list_123';

class _MockCategoryPreferences extends Mock
    implements ShoppingCategoryPreferencesModule {}

class _MockOwnProfile extends Mock implements OwnProfileReader {}

class _MockIngredientLookup extends Mock implements IngredientLookupService {}

class _MockFlags extends Mock implements FeatureFlagService {}

class _MockHouseholds extends Mock implements HouseholdRepository {}

class _MockShares extends Mock implements HouseholdAllergenShareRepository {}

class _MockProfiles extends Mock implements ProfileDirectory {}

void main() {
  late MockUnifiedShoppingService shoppingService;
  late MockOfflineService offlineService;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();

    // The view's top sliver is LayoutComponents.offlineIndicator(), whose
    // OfflineIndicator.initState resolves OfflineService and reads `isOnline`.
    // Register an online mock so it builds collapsed without exploding.
    offlineService = MockOfflineService();
    when(() => offlineService.isOnline).thenReturn(true);
    when(() => offlineService.addListener(any())).thenReturn(null);
    when(() => offlineService.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<OfflineService>(offlineService);

    // The production VM resolves UnifiedShoppingService from the locator.
    // Replace the default factory mock with one we control so we can seed
    // `lists` per test. MockUnifiedShoppingService.stateStream is a BROADCAST
    // controller that emits nothing by default — no re-entrant sync emit
    // during the VM's `stateStream.listen(...)` in its constructor.
    shoppingService = MockUnifiedShoppingService();
    when(() => shoppingService.loadLists()).thenAnswer((_) async {});
    final preferences = _MockCategoryPreferences();
    when(
      () => preferences.getEffectiveCategoryOrder(any()),
    ).thenReturn(ShoppingCategory.defaultStoreOrder);
    when(() => shoppingService.categoryPreferences).thenReturn(preferences);
    TestServiceLocator.registerMock<UnifiedShoppingService>(shoppingService);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  Widget localize(Widget home, {ThemeData? theme}) {
    return MaterialApp(
      locale: const Locale('sv', 'SE'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: theme ?? AppTheme.lightTheme,
      home: home,
    );
  }

  // A collaborative list with the given items, owned by the current test user
  // ('test-user-123' from MockFactory.createPermissionService) so canEdit is
  // true and items render their claim/check affordances.
  UnifiedShoppingList listWith(List<UnifiedShoppingItem> items) {
    return ShoppingListFactory.build(
      id: _testListId,
      name: 'Gemensam handlingslista',
      type: ListType.collaborative,
      items: items,
    );
  }

  // amount:0 → UnifiedShoppingItem.displayText == name, so we can assert on the
  // plain Swedish grocery name without an amount/unit prefix.
  UnifiedShoppingItem item(
    String name, {
    String? id,
    bool bought = false,
    String category = 'Mejeri',
  }) {
    return ShoppingListFactory.buildItem(
      id: id ?? 'item-$name',
      name: name,
      amount: 0,
      unit: '',
      category: category,
      bought: bought,
    );
  }

  // Build the REAL production VM against the seeded mock service, run its async
  // _loadList to completion, then return it ready to drive a sub-widget.
  Future<CollaborativeShoppingViewModel> loadedViewModel(
    WidgetTester tester,
  ) async {
    final vm = CollaborativeShoppingViewModel(
      listId: _testListId,
      shoppingService: shoppingService,
    );
    addTearDown(vm.dispose);
    // The constructor kicks off _initialize()/_loadList() asynchronously; pump
    // the microtask queue so currentList settles before we render.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    return vm;
  }

  // Render the real CollaborativeShoppingItems sub-widget inside a width-bounded
  // Scaffold (avoids the view shell's unbounded add-item Row).
  Future<void> pumpItems(
    WidgetTester tester,
    CollaborativeShoppingViewModel vm,
    void Function(String itemId) onToggle,
  ) async {
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      localize(
        Scaffold(
          body: SizedBox(
            width: 600,
            child: CollaborativeShoppingItems(
              viewModel: vm,
              onToggleItem: onToggle,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  // The one saffron action, pinned at the bottom.
  Finder addButton() => find.byType(HeroButton);

  Finder nameField() => find.descendant(
    of: find.byType(ShoppingAddItemSheet),
    matching: find.byType(TextField),
  );

  Future<void> openAddSheet(WidgetTester tester, [String name = '']) async {
    await tester.tap(addButton());
    await tester.pumpAndSettle();
    if (name.isNotEmpty) await tester.enterText(nameField().first, name);
    await tester.pump();
  }

  // Taps the sheet's "Lägg till" and drains service add → refresh → snackbar.
  Future<void> saveSheet(WidgetTester tester) async {
    final save = find.byKey(const ValueKey('shopping-add-item-save'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  group('CollaborativeShoppingView — absent list', () {
    test('a missing target list drives the VM into its error state with a '
        'Swedish error message', () async {
      // Construct with the list PRESENT so the ctor's fire-and-forget
      // _initialize() succeeds (no uncaught rejection). Then remove the list
      // and refresh(): _loadList can't find it → throws → executeAsync sets the
      // error and rethrows. refresh() routes through the SAME path the view
      // uses, so this pins the user-visible error the LoadingStateBuilder shows
      // before it could reach the not-found empty branch.
      shoppingService.setShoppingState(
        lists: [listWith(const [])],
        isInitialized: true,
      );

      final vm = CollaborativeShoppingViewModel(
        listId: _testListId,
        shoppingService: shoppingService,
      );
      addTearDown(vm.dispose);
      await Future<void>.delayed(Duration.zero); // drain ctor _initialize()
      expect(
        vm.currentList,
        isNotNull,
        reason: 'sanity: initial load found it',
      );

      // The list is now gone.
      shoppingService.setShoppingState(lists: const [], isInitialized: true);

      // executeAsync rethrows after setError; swallow the rethrow and assert
      // the resulting user-visible error state.
      try {
        await vm.refresh();
      } catch (_) {
        // expected — _loadList throws on a missing list
      }

      expect(vm.hasError, isTrue);
      expect(vm.error, _sanitizedError);
    });
  });

  group('CollaborativeShoppingItems — loaded body (real VM)', () {
    testWidgets('renders each seeded list item by its Swedish name', (
      tester,
    ) async {
      shoppingService.setShoppingState(
        lists: [
          listWith([item('Mjölk'), item('Bröd'), item('Ägg')]),
        ],
        isInitialized: true,
      );

      final vm = await loadedViewModel(tester);
      expect(
        vm.currentList,
        isNotNull,
        reason: 'VM should have resolved the seeded list',
      );
      expect(vm.totalItems, 3);

      await pumpItems(tester, vm, (_) {});

      expect(find.text('Mjölk'), findsOneWidget);
      expect(find.text('Bröd'), findsOneWidget);
      expect(find.text('Ägg'), findsOneWidget);

      // Not the empty-items state.
      expect(find.text(_noItemsTitle), findsNothing);
    });

    testWidgets('V-170: tapping a category heading folds its rows away, and '
        'tapping again brings them back', (tester) async {
      shoppingService.setShoppingState(
        lists: [
          listWith([item('Mjölk'), item('Gurka', category: 'Grönsaker')]),
        ],
        isInitialized: true,
      );
      final vm = await loadedViewModel(tester);
      await pumpItems(tester, vm, (_) {});

      final dairy = find.byKey(
        const ValueKey('collaborativeShopping.band.Mejeri'),
      );
      await tester.tap(dairy);
      await tester.pump();

      expect(find.text('Mjölk'), findsNothing);
      expect(find.text('Gurka'), findsOneWidget);

      await tester.tap(dairy);
      await tester.pump();

      expect(find.text('Mjölk'), findsOneWidget);
    });

    testWidgets('V-170: the list name opens the lists, with "Ny lista" last', (
      tester,
    ) async {
      shoppingService.setShoppingState(
        lists: [
          listWith([item('Mjölk')]),
          ShoppingListFactory.build(
            id: 'other',
            name: 'Stugan',
            type: ListType.collaborative,
            items: const [],
          ),
        ],
        isInitialized: true,
      );
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        localize(const CollaborativeShoppingView(listId: _testListId)),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('butleryTopBar.titleAction')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ShoppingListPickerSheet), findsOneWidget);
      expect(find.text('Stugan'), findsOneWidget);
      expect(find.text('Ny lista'), findsOneWidget);
    });

    testWidgets('V-170: picking a personal list makes it the open one and '
        'goes to Inköp; picking a shared one takes this page\'s place', (
      tester,
    ) async {
      shoppingService.setShoppingState(
        lists: [
          listWith([item('Mjölk')]),
          ShoppingListFactory.build(id: 'own', name: 'Hemma', items: const []),
          ShoppingListFactory.build(
            id: 'other',
            name: 'Stugan',
            type: ListType.collaborative,
            items: const [],
          ),
        ],
        isInitialized: true,
      );
      when(
        () => shoppingService.setActiveList(any()),
      ).thenAnswer((_) async => true);
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final pushed = <RouteSettings>[];
      Future<void> pick(String name) async {
        pushed.clear();
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            locale: const Locale('sv', 'SE'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: AppTheme.lightTheme,
            home: const CollaborativeShoppingView(listId: _testListId),
            onGenerateRoute: (settings) {
              pushed.add(settings);
              return MaterialPageRoute<void>(
                builder: (_) => const SizedBox(),
              );
            },
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('butleryTopBar.titleAction')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
      }

      await pick('Stugan');
      expect(pushed.single.name, Routes.collaborativeShopping);
      expect(pushed.single.arguments, 'other');
      verifyNever(() => shoppingService.setActiveList(any()));

      await pick('Hemma');
      expect(pushed.single.name, Routes.shoppingList);
      verify(() => shoppingService.setActiveList('own')).called(1);

      // "Ny lista": the created list is made the open one, then Inköp.
      when(() => shoppingService.initialize()).thenAnswer((_) async {});
      when(() => shoppingService.createPersonalList('Fest')).thenAnswer((
        _,
      ) async {
        shoppingService.setShoppingState(
          lists: [
            ...shoppingService.lists,
            ShoppingListFactory.build(id: 'new', name: 'Fest', items: const []),
          ],
          isInitialized: true,
        );
        return 'new';
      });
      TestServiceLocator.registerMock<UnifiedShoppingViewModel>(
        UnifiedShoppingViewModel(),
      );
      await pick('Ny lista');
      await tester.enterText(find.byType(TextField), 'Fest');
      await tester.tap(find.text('Skapa'));
      await tester.pumpAndSettle();
      expect(pushed.single.name, Routes.shoppingList);
      verify(() => shoppingService.setActiveList('new')).called(1);
    });

    testWidgets(
      'shows the Swedish empty-items state when the list has no items',
      (tester) async {
        shoppingService.setShoppingState(
          lists: [listWith(const [])],
          isInitialized: true,
        );

        final vm = await loadedViewModel(tester);
        expect(vm.currentList, isNotNull);
        expect(vm.totalItems, 0);

        await pumpItems(tester, vm, (_) {});

        expect(find.text(_noItemsTitle), findsOneWidget);
      },
    );

    testWidgets(
      'tapping an item row dispatches the toggle for that item id',
      (tester) async {
        shoppingService.setShoppingState(
          lists: [
            listWith([item('Mjölk', id: 'item-milk')]),
          ],
          isInitialized: true,
        );

        final vm = await loadedViewModel(tester);

        String? toggledId;
        await pumpItems(tester, vm, (id) => toggledId = id);

        final row = find.descendant(
          of: find.byKey(const ValueKey('collab-item-item-milk')),
          matching: find.byType(ShoppingRow),
        );
        expect(row, findsOneWidget);

        await tester.tap(row);
        await tester.pump();

        expect(
          toggledId,
          'item-milk',
          reason: 'Ticking an item must dispatch onToggleItem with its id',
        );
      },
    );

    testWidgets('a bought item renders its name with a strikethrough title', (
      tester,
    ) async {
      shoppingService.setShoppingState(
        lists: [
          listWith([item('Smör', id: 'item-butter', bought: true)]),
        ],
        isInitialized: true,
      );

      final vm = await loadedViewModel(tester);
      await pumpItems(tester, vm, (_) {});
      await tester.tap(find.text('KÖPT (1)'));
      await tester.pump();

      final titleFinder = find.text('Smör');
      expect(titleFinder, findsOneWidget);

      final titleText = tester.widget<Text>(titleFinder);
      expect(
        titleText.style?.decoration,
        TextDecoration.lineThrough,
        reason: 'Bought items must render with a strikethrough title',
      );
    });
  });

  group('CollaborativeShoppingView — full shell (BUT-1184)', () {
    // The full view's State creates its own VM in initState via
    // ServiceLocator.get() (BUT-1226), which lands on the mock registered in
    // setUp. We pump the WHOLE view (AppBar + responsive body + add-item Row +
    // items) — the thing the old suite couldn't do.
    Future<void> pumpFullView(WidgetTester tester) async {
      await tester.pumpWidget(
        localize(const CollaborativeShoppingView(listId: _testListId)),
      );
      // Let the VM's fire-and-forget _loadList settle and the view rebuild.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('the full shell renders its loaded body without a layout exception', (
      tester,
    ) async {
      // Before BUT-1184 the full view could NOT be pumped at all: the add-item
      // Row's bare non-flex FilledButton.icon was measured by RenderFlex at an
      // UNBOUNDED main-axis width (Flex._constraintsForNonFlexChild leaves the
      // main axis unconstrained), so its min-tap-target asserted "BoxConstraints
      // forces an infinite width" on every pump. Wrapping that button in
      // Flexible routes it through the flex-child layout path (bounded space),
      // so the whole shell — AppBar + responsive body + add-item Row + items —
      // now lays out cleanly. This is the regression guard for that fix.

      // Tall surface so the loaded ListView body has room and the assertions
      // below find the seeded items.
      tester.view.physicalSize = const Size(420, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // A benign vertical RenderFlex overflow can surface on a short surface;
      // swallow ONLY that so a genuine "infinite width" assertion (the thing
      // BUT-1184 fixed) would still surface via takeException().
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        if (details.exceptionAsString().contains('A RenderFlex overflowed')) {
          return;
        }
        originalOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = originalOnError);

      shoppingService.setShoppingState(
        lists: [
          listWith([item('Mjölk'), item('Bröd')]),
        ],
        isInitialized: true,
      );

      await pumpFullView(tester);

      // No "infinite width" (or any non-overflow) layout assertion escaped.
      expect(tester.takeException(), isNull);

      // The view's key content rendered: the add action by its Swedish label
      // and the seeded items.
      expect(addButton(), findsOneWidget);
      expect(tester.widget<HeroButton>(addButton()).label, 'Lägg till vara');
      expect(find.text('Mjölk'), findsOneWidget);
      expect(find.text('Bröd'), findsOneWidget);
    });

    testWidgets('typing a name and tapping Lägg till adds the item through the '
        'service (BUT-1212 regression)', (tester) async {
      // Drives the FULL shell add path: enterText → tap → State handler →
      // real VM.addItem → mock service.addItemTo. The handler reads
      // the State-owned `_vm` field directly (BUT-1226); a re-introduced
      // `context.read<CollaborativeShoppingViewModel>()` inside _addItem would
      // throw ProviderNotFoundException (the State's context sits ABOVE the
      // provider its build creates), surface via takeException, and never
      // reach the service — failing both assertions below.
      tester.view.physicalSize = const Size(420, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      shoppingService.setShoppingState(
        lists: [listWith(const [])],
        isInitialized: true,
      );
      when(
        () => shoppingService.addItemTo(
          any(),
          name: any(named: 'name'),
          amount: any(named: 'amount'),
          unit: any(named: 'unit'),
          category: any(named: 'category'),
        ),
      ).thenAnswer((_) async {
        // The post-add refresh re-reads the list — show the added item.
        shoppingService.setShoppingState(
          lists: [
            listWith([item('Havregryn', id: 'item-oats')]),
          ],
          isInitialized: true,
        );
        return 'item-oats';
      });

      await pumpFullView(tester);

      await openAddSheet(tester, 'Havregryn');
      await saveSheet(tester);

      expect(
        tester.takeException(),
        isNull,
        reason:
            'add must not throw (e.g. ProviderNotFoundException from a '
            'context.read against the above-provider State context)',
      );
      verify(
        () => shoppingService.addItemTo(
          _testListId,
          name: 'Havregryn',
          amount: any(named: 'amount'),
          unit: any(named: 'unit'),
          category: any(named: 'category'),
        ),
      ).called(1);
      // Success path closes the sheet.
      expect(find.byType(ShoppingAddItemSheet), findsNothing);
    });

    testWidgets(
      'while an add runs the button shows the plate line and Enter on it '
      'does not add again',
      (tester) async {
        tester.view.physicalSize = const Size(420, 3000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        shoppingService.setShoppingState(
          lists: [listWith(const [])],
          isInitialized: true,
        );
        final pending = Completer<String?>();
        when(
          () => shoppingService.addItemTo(
            any(),
            name: any(named: 'name'),
            amount: any(named: 'amount'),
            unit: any(named: 'unit'),
            category: any(named: 'category'),
          ),
        ).thenAnswer((_) => pending.future);

        await pumpFullView(tester);
        expect(tester.widget<HeroButton>(addButton()).busy, isFalse);

        await openAddSheet(tester, 'Havregryn');
        await saveSheet(tester);
        await tester.pump(const Duration(seconds: 1));

        final button = tester.widget<HeroButton>(addButton());
        expect(button.busy, isTrue);
        expect(button.label, 'Lägg till vara');
        expect(button.busyLabel, 'Lägger till …');

        for (var i = 0; i < 20; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          final focus = FocusManager.instance.primaryFocus?.context;
          if (focus?.findAncestorWidgetOfExactType<HeroButton>() != null) {
            break;
          }
        }
        expect(
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<HeroButton>(),
          isNotNull,
          reason: 'sanity: Enter lands on the add button',
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(ShoppingAddItemSheet), findsNothing);
        verify(
          () => shoppingService.addItemTo(
            any(),
            name: any(named: 'name'),
            amount: any(named: 'amount'),
            unit: any(named: 'unit'),
            category: any(named: 'category'),
          ),
        ).called(1);

        pending.complete(null);
        await tester.pump(const Duration(milliseconds: 50));
      },
    );

    testWidgets('an added item offers Ångra, which removes exactly that row '
        '(BUT-2145)', (tester) async {
      tester.view.physicalSize = const Size(420, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      shoppingService.setShoppingState(
        lists: [listWith(const [])],
        isInitialized: true,
      );
      when(
        () => shoppingService.addItemTo(
          any(),
          name: any(named: 'name'),
          amount: any(named: 'amount'),
          unit: any(named: 'unit'),
          category: any(named: 'category'),
        ),
      ).thenAnswer((_) async {
        shoppingService.setShoppingState(
          lists: [
            listWith([item('Havregryn', id: 'item-oats')]),
          ],
          isInitialized: true,
        );
        return 'item-oats';
      });
      when(
        () => shoppingService.removeItemsFrom(any(), any()),
      ).thenAnswer((_) async => true);

      await pumpFullView(tester);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(CollaborativeShoppingView)),
      );

      await openAddSheet(tester, 'Havregryn');
      await saveSheet(tester);

      expect(find.text(l10n.shoppingItemAdded('Havregryn')), findsOneWidget);
      verifyNever(() => shoppingService.removeItemsFrom(any(), any()));
      // Let the snackbar finish sliding in before tapping its action.
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text(l10n.commonUndo));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      verify(
        () => shoppingService.removeItemsFrom(_testListId, ['item-oats']),
      ).called(1);
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.text(l10n.shoppingItemRemoveError('Havregryn')),
        findsNothing,
      );
    });

    testWidgets('a slip in the name is put right, and Ångra gives that row '
        'what was typed', (tester) async {
      tester.view.physicalSize = const Size(420, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      shoppingService.setShoppingState(
        lists: [listWith(const [])],
        isInitialized: true,
      );
      when(
        () => shoppingService.addItemTo(
          any(),
          name: any(named: 'name'),
          amount: any(named: 'amount'),
          unit: any(named: 'unit'),
          category: any(named: 'category'),
        ),
      ).thenAnswer((_) async => 'item-paper');
      when(
        () => shoppingService.updateItemIn(
          any(),
          itemId: any(named: 'itemId'),
          name: any(named: 'name'),
          category: any(named: 'category'),
        ),
      ).thenAnswer((_) async => true);

      await pumpFullView(tester);
      // Household goods are known without the ingredient registry.
      await openAddSheet(tester, 'toalettpaper');
      await saveSheet(tester);

      verify(
        () => shoppingService.addItemTo(
          _testListId,
          name: 'Toalettpapper',
          amount: any(named: 'amount'),
          unit: any(named: 'unit'),
          category: any(named: 'category'),
        ),
      ).called(1);
      expect(find.text('”toalettpaper” blev Toalettpapper'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Ångra'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      verify(
        () => shoppingService.updateItemIn(
          _testListId,
          itemId: 'item-paper',
          name: 'toalettpaper',
          category: any(named: 'category'),
        ),
      ).called(1);
      verifyNever(() => shoppingService.removeItemsFrom(any(), any()));
    });

    testWidgets('an Ångra the list refuses says the row could not be removed '
        '(BUT-2145)', (tester) async {
      tester.view.physicalSize = const Size(420, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      shoppingService.setShoppingState(
        lists: [listWith(const [])],
        isInitialized: true,
      );
      when(
        () => shoppingService.addItemTo(
          any(),
          name: any(named: 'name'),
          amount: any(named: 'amount'),
          unit: any(named: 'unit'),
          category: any(named: 'category'),
        ),
      ).thenAnswer((_) async {
        shoppingService.setShoppingState(
          lists: [
            listWith([item('Havregryn', id: 'item-oats')]),
          ],
          isInitialized: true,
        );
        return 'item-oats';
      });
      when(
        () => shoppingService.removeItemsFrom(any(), any()),
      ).thenAnswer((_) async => false);

      await pumpFullView(tester);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(CollaborativeShoppingView)),
      );

      await openAddSheet(tester, 'Havregryn');
      await saveSheet(tester);

      expect(find.text(l10n.shoppingItemAdded('Havregryn')), findsOneWidget);
      verifyNever(() => shoppingService.removeItemsFrom(any(), any()));
      // Let the snackbar finish sliding in before tapping its action.
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text(l10n.commonUndo));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      verify(
        () => shoppingService.removeItemsFrom(_testListId, ['item-oats']),
      ).called(1);
      // The failure takes the snackbar's place once Ångra's has gone.
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.text(l10n.shoppingItemRemoveError('Havregryn')),
        findsOneWidget,
      );
    });
  });

  group('CollaborativeShoppingView — bought/unbought announce (BUT-1212)', () {
    // The announce lives in the VIEW's _toggleItem (BUT-1201), so these pump
    // the full shell: tap → real VM.toggleItemCompletion → mock service →
    // list refresh → SemanticsService.announce on the REAL a11y channel
    // (AnnounceChannel intercepts the channel, not the service).

    Future<void> pumpFullView(WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        localize(const CollaborativeShoppingView(listId: _testListId)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    Future<void> tapItemCheckbox(WidgetTester tester, String itemId) async {
      // The tick box is not a control of its own: a tap on the row ticks it.
      final row = find.descendant(
        of: find.byKey(ValueKey('collab-item-$itemId')),
        matching: find.byType(ShoppingRow),
      );
      expect(row, findsOneWidget);
      await tester.tap(row);
      // Drain _toggleItem's async chain (toggle → refresh → announce).
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    AppLocalizations l10nOf(WidgetTester tester) => AppLocalizations.of(
      tester.element(find.byType(CollaborativeShoppingView)),
    );

    testWidgets('checking an item announces the bought state', (tester) async {
      shoppingService.setShoppingState(
        lists: [
          listWith([item('Mjölk', id: 'item-milk')]),
        ],
        isInitialized: true,
      );
      // After the service-side toggle succeeds, the refreshed list shows the
      // item bought — what the view's nowBought re-read observes.
      when(
        () => shoppingService.toggleItemBoughtIn(_testListId, 'item-milk'),
      ).thenAnswer((
        _,
      ) async {
        shoppingService.setShoppingState(
          lists: [
            listWith([item('Mjölk', id: 'item-milk', bought: true)]),
          ],
          isInitialized: true,
        );
        return true;
      });

      final announces = AnnounceChannel.arm(tester);
      await pumpFullView(tester);
      await tapItemCheckbox(tester, 'item-milk');

      final l10n = l10nOf(tester);
      expect(announces.messages, contains(l10n.a11yItemBought));
      expect(announces.messages, isNot(contains(l10n.a11yItemUnbought)));
    });

    testWidgets('un-checking a bought item announces the un-bought state', (
      tester,
    ) async {
      shoppingService.setShoppingState(
        lists: [
          listWith([item('Smör', id: 'item-butter', bought: true)]),
        ],
        isInitialized: true,
      );
      when(
        () => shoppingService.toggleItemBoughtIn(_testListId, 'item-butter'),
      ).thenAnswer((
        _,
      ) async {
        shoppingService.setShoppingState(
          lists: [
            listWith([item('Smör', id: 'item-butter', bought: false)]),
          ],
          isInitialized: true,
        );
        return true;
      });

      final announces = AnnounceChannel.arm(tester);
      await pumpFullView(tester);
      await tester.tap(find.text('KÖPT (1)'));
      await tester.pump();
      await tapItemCheckbox(tester, 'item-butter');

      final l10n = l10nOf(tester);
      expect(announces.messages, contains(l10n.a11yItemUnbought));
      expect(announces.messages, isNot(contains(l10n.a11yItemBought)));
    });

    testWidgets('a failed toggle announces nothing', (tester) async {
      shoppingService.setShoppingState(
        lists: [
          listWith([item('Ägg', id: 'item-eggs')]),
        ],
        isInitialized: true,
      );
      when(
        () => shoppingService.toggleItemBoughtIn(_testListId, 'item-eggs'),
      ).thenAnswer((_) async => false);

      final announces = AnnounceChannel.arm(tester);
      await pumpFullView(tester);
      await tapItemCheckbox(tester, 'item-eggs');

      expect(
        announces.count,
        0,
        reason: 'a failed toggle must not announce a state change',
      );
    });
  });

  group('CollaborativeShoppingView — a refused edit says why (BUT-1722)', () {
    // The collaborative ShoppingItemOperationsManager captured the service's
    // specific refusal (`consumeMutationError`) into its own `error` field —
    // and nothing read it. The view checked the ViewModel's `error`, which only
    // ever carries a LOAD failure, so a member without edit rights tapped a
    // checkbox, watched it flick back, and was told nothing at all.

    Future<void> pumpFullView(WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        localize(const CollaborativeShoppingView(listId: _testListId)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    Future<void> tapItemCheckbox(WidgetTester tester, String itemId) async {
      // The tick box is not a control of its own: a tap on the row ticks it.
      final row = find.descendant(
        of: find.byKey(ValueKey('collab-item-$itemId')),
        matching: find.byType(ShoppingRow),
      );
      expect(row, findsOneWidget);
      await tester.tap(row);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    void seedRefusedToggle(String itemId, {String? reason}) {
      shoppingService.setShoppingState(
        lists: [
          listWith([item('Ägg', id: itemId)]),
        ],
        isInitialized: true,
      );
      when(
        () => shoppingService.toggleItemBoughtIn(_testListId, itemId),
      ).thenAnswer((_) async => false);
      if (reason != null) {
        when(() => shoppingService.consumeMutationError()).thenReturn(reason);
      }
    }

    testWidgets("the service's specific reason reaches the shopper", (
      tester,
    ) async {
      const denied = 'Du har inte behörighet att ändra i den här listan.';
      seedRefusedToggle('item-eggs', reason: denied);

      await pumpFullView(tester);
      await tapItemCheckbox(tester, 'item-eggs');

      expect(
        find.text(denied),
        findsOneWidget,
        reason: 'the permission-denied sentence must be shown, not swallowed',
      );
    });

    testWidgets('with no specific reason the generic Swedish sentence is '
        'shown', (tester) async {
      seedRefusedToggle('item-eggs');

      await pumpFullView(tester);
      await tapItemCheckbox(tester, 'item-eggs');

      final l10n = AppLocalizations.of(
        tester.element(find.byType(CollaborativeShoppingView)),
      );
      expect(find.text(l10n.errorCouldNotUpdateItem), findsOneWidget);
    });

    testWidgets('a refused edit does NOT replace the list with a full-screen '
        'error', (tester) async {
      // The reason must never travel through the ViewModel's `error`: that slot
      // drives the body's LoadingStateBuilder, and BUT-1696 established that a
      // failed mutation keeps the loaded list on screen.
      const denied = 'Du har inte behörighet att ändra i den här listan.';
      seedRefusedToggle('item-eggs', reason: denied);

      await pumpFullView(tester);
      await tapItemCheckbox(tester, 'item-eggs');

      expect(
        find.text('Ägg'),
        findsOneWidget,
        reason: 'the shopping list itself must still be on screen',
      );
      expect(find.text(_sanitizedError), findsNothing);
    });

    testWidgets('a VIEW-ONLY member who ticks the box is told they lack '
        'permission — the case the fix is named after', (tester) async {
      // The three tests above all run as the list OWNER and stage a SERVER
      // refusal, so they only cover the stale-rights path where the service
      // supplies the sentence. The scenario BUT-1722 was written for is local:
      // `collaborative_shopping_items.dart` gates the Checkbox and the row
      // `onTap` on `canView`, while the mutation is gated on `canEdit`, so a
      // member holding `view` CAN tap and never reaches the service at all.
      // Before the manager set a reason on its own `!canEdit` branch this tap
      // produced no snackbar whatsoever.
      final viewOnly = FakePermissionService();
      viewOnly.setPermissionState(
        currentUserId: 'test-user-123',
        userDisplayName: 'Test User',
        defaultHasPermission: false,
        permissions: {
          _testListId: {
            ResourcePermission.viewer: true,
            ResourcePermission.editor: false,
          },
        },
      );
      TestServiceLocator.registerMock<PermissionService>(viewOnly);

      shoppingService.setShoppingState(
        lists: [
          listWith([item('Ägg', id: 'item-eggs')]),
        ],
        isInitialized: true,
      );

      await pumpFullView(tester);
      await tapItemCheckbox(tester, 'item-eggs');

      final l10n = AppLocalizations.of(
        tester.element(find.byType(CollaborativeShoppingView)),
      );
      expect(
        find.text(l10n.shoppingNoEditPermissionShared),
        findsOneWidget,
        reason:
            'a view-only member must be told why the tick did not stay — this '
            'is the exact sentence the doc comments promise',
      );
      verifyNever(() => shoppingService.toggleItemBoughtIn(any(), any()));
    });

    testWidgets(
      'a failed ADD is told why, through the sibling call site to the '
      'checkbox fix above',
      (tester) async {
        // The five tests above all drive `_toggleItem` → `toggleItemCompletion`.
        // `_addItem` → `addItem` has its own separate `setError` call in
        // `ShoppingItemOperationsManager`, and nothing here proved
        // `_showFailureReason()` fires from THAT call site.
        //
        // Not a view-only scenario: `CollaborativeShoppingActions
        // .buildReadOnlySection` draws a read-only strip and the add button is
        // left out when `!canEdit` — there is nothing for a viewer to reach, so that permission case is enforced at the UI
        // layer and cannot drive `addItem`'s local `!canEdit` branch from a
        // widget test. This test instead covers the editor whose add is
        // refused by the SERVICE — the other branch through the same reader.
        shoppingService.setShoppingState(
          lists: [listWith(const [])],
          isInitialized: true,
        );
        when(
          () => shoppingService.addItemTo(
            any(),
            name: any(named: 'name'),
            amount: any(named: 'amount'),
            unit: any(named: 'unit'),
            category: any(named: 'category'),
          ),
        ).thenAnswer((_) async => null);

        await pumpFullView(tester);
        await openAddSheet(tester, 'Havregryn');
        await saveSheet(tester);

        final l10n = AppLocalizations.of(
          tester.element(find.byType(CollaborativeShoppingView)),
        );
        expect(
          find.text(l10n.errorCouldNotAddItem),
          findsOneWidget,
          reason:
              'a refused add must say why, the same as the checkbox case — '
              'this call site was untested before',
        );
      },
    );

    group('a failed add keeps what was typed', () {
      final notice = find.byKey(
        const ValueKey('collaborativeShopping.unaddedText'),
      );

      void stubAdd(String? Function(String name) answer) =>
          when(
            () => shoppingService.addItemTo(
              any(),
              name: any(named: 'name'),
              amount: any(named: 'amount'),
              unit: any(named: 'unit'),
              category: any(named: 'category'),
            ),
          ).thenAnswer(
            (call) async => answer(call.namedArguments[#name] as String),
          );

      testWidgets('the text stays, two failures keep both, and adding one '
          'again takes that one away', (tester) async {
        shoppingService.setShoppingState(
          lists: [listWith(const [])],
          isInitialized: true,
        );
        stubAdd((_) => null);
        await pumpFullView(tester);
        expect(notice, findsNothing);

        await openAddSheet(tester, 'Havregryn');
        await saveSheet(tester);
        await tester.pump(const Duration(seconds: 30));
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: notice, matching: find.text('Havregryn')),
          findsOneWidget,
        );

        await openAddSheet(tester, 'Jäst');
        await saveSheet(tester);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: notice, matching: find.text('Havregryn\nJäst')),
          findsOneWidget,
        );

        stubAdd((name) => 'id-$name');
        await openAddSheet(tester, 'Havregryn');
        await saveSheet(tester);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: notice, matching: find.text('Jäst')),
          findsOneWidget,
        );
      });

      testWidgets('a list scrolled down comes back up to show the text', (
        tester,
      ) async {
        shoppingService.setShoppingState(
          lists: [
            listWith([for (var i = 0; i < 40; i++) item('Vara $i')]),
          ],
          isInitialized: true,
        );
        stubAdd((_) => null);
        await pumpFullView(tester);
        tester.view.physicalSize = const Size(420, 900);
        await tester.pump();
        await tester.drag(find.byType(ListView), const Offset(0, -1200));
        await tester.pumpAndSettle();

        await openAddSheet(tester, 'Havregryn');
        await saveSheet(tester);

        expect(notice.hitTestable(), findsOneWidget);
      });
    });
  });

  // P6-U05: the role on the list drops to
  // read-only while it is open. The add field goes at once; a snackbar says
  // why, and an item typed but not added is shown and can be copied, so it is
  // not lost without a word. Nothing is written to the list.
  group('CollaborativeShoppingView — role lowered while open (P6-U05)', () {
    Future<FakePermissionService> openWithTyped(
      WidgetTester tester,
      String typed, {
      ThemeData? theme,
    }) async {
      tester.view.physicalSize = const Size(420, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final permissions =
          TestServiceLocator.get<PermissionService>() as FakePermissionService;
      final list = listWith([item('Mjölk')]);
      shoppingService.setShoppingState(lists: [list], isInitialized: true);
      await tester.pumpWidget(
        localize(
          const CollaborativeShoppingView(listId: _testListId),
          theme: theme,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      // The first live update: the user can edit.
      shoppingService.emitState(ShoppingStateData(lists: [list]));
      await tester.pump();
      if (typed.isNotEmpty) await openAddSheet(tester, typed);
      // The owner lowers the role; the next live update carries it.
      permissions.setPermissionState(
        currentUserId: 'test-user-123',
        defaultHasPermission: false,
      );
      shoppingService.emitState(ShoppingStateData(lists: [list]));
      await tester.pump();
      // The notice is posted after the frame; let the snackbar slide in.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      // Saving the sheet after the drop writes nothing.
      if (typed.isNotEmpty) await saveSheet(tester);
      return permissions;
    }

    testWidgets('typed but not added: the notice shows it and offers a copy', (
      tester,
    ) async {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      await openWithTyped(tester, 'Havregryn');
      final l10n = AppLocalizations.of(
        tester.element(find.byType(CollaborativeShoppingView)),
      );

      final notice = find.byKey(
        const ValueKey('collaborativeShopping.unaddedText'),
      );
      expect(addButton(), findsNothing);
      // The snackbar is short and says why; the typed text is in a notice in
      // the view, not in the snackbar, so it is never cut off.
      expect(find.text(l10n.roleLoweredShoppingList), findsOneWidget);
      expect(notice, findsOneWidget);
      expect(
        find.descendant(
          of: notice,
          matching: find.text(l10n.roleLoweredShoppingUnsaved),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: notice, matching: find.text('Havregryn')),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(
          of: notice,
          matching: find.text(l10n.roleLoweredCopyText),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(copied, ['Havregryn']);

      // No timeout takes it away: it stays until the user closes it.
      await tester.pump(const Duration(seconds: 30));
      expect(notice, findsOneWidget);
      await tester.tap(
        find.descendant(of: notice, matching: find.text(l10n.commonClose)),
      );
      await tester.pump();
      expect(notice, findsNothing);
      verifyNever(
        () => shoppingService.addItemTo(
          any(),
          name: any(named: 'name'),
          amount: any(named: 'amount'),
          unit: any(named: 'unit'),
          category: any(named: 'category'),
        ),
      );
    });

    testWidgets('a slip put right but not added is kept as it was typed', (
      tester,
    ) async {
      await openWithTyped(tester, 'toalettpaper');

      final notice = find.byKey(
        const ValueKey('collaborativeShopping.unaddedText'),
      );
      expect(
        find.descendant(of: notice, matching: find.text('toalettpaper')),
        findsOneWidget,
      );
    });

    // B83-2e: a notice box like the updated-by strip — surface.tint.warning
    // fill, no border, the control radius.
    for (final (name, theme, tint) in [
      ('light', AppTheme.lightTheme, const Color(0xFFF0EEE2)),
      ('dark', AppTheme.darkTheme, const Color(0xFF2F4437)),
    ]) {
      testWidgets(
        '$name: a surface.tint.warning fill with no border (B83-2e)',
        (
          tester,
        ) async {
          await openWithTyped(tester, 'Havregryn', theme: theme);

          final box = tester.widget<Material>(
            find
                .descendant(
                  of: find.byKey(
                    const ValueKey('collaborativeShopping.unaddedText'),
                  ),
                  matching: find.byType(Material),
                )
                .first,
          );
          expect(box.color, tint);
          final shape = box.shape! as RoundedRectangleBorder;
          expect(shape.side, BorderSide.none);
          expect(
            shape.borderRadius,
            BorderRadius.circular(AppDimensions.radiusControl),
          );
        },
      );
    }

    testWidgets('nothing typed: the notice says why, with Stäng', (
      tester,
    ) async {
      await openWithTyped(tester, '');
      final l10n = AppLocalizations.of(
        tester.element(find.byType(CollaborativeShoppingView)),
      );
      expect(find.text(l10n.roleLoweredShoppingList), findsOneWidget);
      expect(find.text(l10n.commonClose), findsOneWidget);
      expect(
        find.byKey(const ValueKey('collaborativeShopping.unaddedText')),
        findsNothing,
      );
    });
  });

  // BUT-2187: "Listan uppdaterades av namn" — read
  // from lastActivityAt/lastActivityByUserId/lastActivityByDisplayName
  // ([UnifiedShoppingList]), no new Firestore field.
  group('CollaborativeShoppingView — updated-by notice (BUT-2187)', () {
    final noticeKey = find.byKey(
      const ValueKey('collaborativeShopping.updatedByNotice'),
    );

    Future<void> pumpFullView(WidgetTester tester, {ThemeData? theme}) async {
      tester.view.physicalSize = const Size(420, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        localize(
          const CollaborativeShoppingView(listId: _testListId),
          theme: theme,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets("shows the updater's name for another user's update", (
      tester,
    ) async {
      final list = listWith([item('Mjölk')]);
      shoppingService.setShoppingState(lists: [list], isInitialized: true);
      await pumpFullView(tester);
      expect(noticeKey, findsNothing);

      shoppingService.emitState(
        ShoppingStateData(
          lists: [
            list.copyWith(
              lastActivityAt: DateTime.now(),
              lastActivityByUserId: 'u-other',
              lastActivityByDisplayName: 'Anna',
            ),
          ],
        ),
      );
      // The first pump delivers the stream event, the second draws it.
      await tester.pump();
      await tester.pump();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(CollaborativeShoppingView)),
      );
      expect(noticeKey, findsOneWidget);
      expect(
        find.text(l10n.shoppingListUpdatedByNotice('Anna')),
        findsOneWidget,
      );
    });

    // v10-2: the notice is a list row, not a box — a surface.tint.warning
    // plate, a 3 px warning-coloured left edge, a hairline under, no radius.
    for (final (name, theme, tint) in [
      ('light', AppTheme.lightTheme, const Color(0xFFF0EEE2)),
      ('dark', AppTheme.darkTheme, const Color(0xFF2F4437)),
    ]) {
      testWidgets(
        '$name: a warning plate with a 3 px warning edge and a hairline '
        'under, no radius (v10-2)',
        (tester) async {
          final list = listWith([item('Mjölk')]);
          shoppingService.setShoppingState(lists: [list], isInitialized: true);
          await pumpFullView(tester, theme: theme);

          shoppingService.emitState(
            ShoppingStateData(
              lists: [
                list.copyWith(
                  lastActivityAt: DateTime(2026, 10, 1),
                  lastActivityByUserId: 'u-other',
                  lastActivityByDisplayName: 'Anna',
                ),
              ],
            ),
          );
          // The first pump delivers the stream event, the second draws it.
          await tester.pump();
          await tester.pump();

          expect(noticeKey, findsOneWidget);
          final box = tester.widget<Container>(
            find
                .descendant(of: noticeKey, matching: find.byType(Container))
                .first,
          );
          final decoration = box.decoration! as BoxDecoration;
          expect(decoration.color, tint);
          expect(decoration.borderRadius, isNull);
          final border = decoration.border! as Border;
          expect(border.left.width, 3);
          expect(
            border.left.color,
            AppModeColors.textWarning(theme.brightness),
          );
          expect(border.bottom.color, theme.dividerColor);
          expect(border.top, BorderSide.none);
          expect(border.right, BorderSide.none);
        },
      );
    }

    testWidgets("shows nothing for the signed-in user's own update", (
      tester,
    ) async {
      // listWith's owner is 'test-user-123' — ViewTestHelpers' default
      // signed-in user (matches the BUT-1722 view-only test above).
      final list = listWith([item('Mjölk')]);
      shoppingService.setShoppingState(lists: [list], isInitialized: true);
      await pumpFullView(tester);

      shoppingService.emitState(
        ShoppingStateData(
          lists: [
            list.copyWith(
              lastActivityAt: DateTime.now(),
              lastActivityByUserId: 'test-user-123',
              lastActivityByDisplayName: 'Malin',
            ),
          ],
        ),
      );
      // The first pump delivers the stream event, the second draws it.
      await tester.pump();
      await tester.pump();

      expect(noticeKey, findsNothing);
    });

    testWidgets('can be dismissed', (tester) async {
      final list = listWith([item('Mjölk')]);
      shoppingService.setShoppingState(lists: [list], isInitialized: true);
      await pumpFullView(tester);

      shoppingService.emitState(
        ShoppingStateData(
          lists: [
            list.copyWith(
              lastActivityAt: DateTime.now(),
              lastActivityByUserId: 'u-other',
              lastActivityByDisplayName: 'Anna',
            ),
          ],
        ),
      );
      // The first pump delivers the stream event, the second draws it.
      await tester.pump();
      await tester.pump();
      expect(noticeKey, findsOneWidget);

      final l10n = AppLocalizations.of(
        tester.element(find.byType(CollaborativeShoppingView)),
      );
      await tester.tap(find.byTooltip(l10n.a11yShoppingListUpdatedByDismiss));
      await tester.pump();

      expect(noticeKey, findsNothing);
    });

    testWidgets('uses the neutral fallback when the display name is missing', (
      tester,
    ) async {
      final list = listWith([item('Mjölk')]);
      shoppingService.setShoppingState(lists: [list], isInitialized: true);
      await pumpFullView(tester);

      shoppingService.emitState(
        ShoppingStateData(
          lists: [
            list.copyWith(
              lastActivityAt: DateTime.now(),
              lastActivityByUserId: 'u-other',
              lastActivityByDisplayName: '',
            ),
          ],
        ),
      );
      // The first pump delivers the stream event, the second draws it.
      await tester.pump();
      await tester.pump();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(CollaborativeShoppingView)),
      );
      expect(find.text(l10n.shoppingListUpdatedByUnknown), findsOneWidget);
    });
  });

  // "Ta bort köpta varor" belongs to those who can edit the list.
  group('CollaborativeShoppingView — clearing bought items', () {
    Future<void> pumpFullView(WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        localize(const CollaborativeShoppingView(listId: _testListId)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('an editor sees it and is asked to confirm before anything '
        'is cleared', (tester) async {
      shoppingService.setShoppingState(
        lists: [
          listWith([item('Smör', bought: true)]),
        ],
        isInitialized: true,
      );
      when(
        () => shoppingService.clearBoughtItemsIn(_testListId),
      ).thenAnswer((_) async => true);
      await pumpFullView(tester);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(CollaborativeShoppingView)),
      );

      await tester.tap(find.text('KÖPT (1)'));
      await tester.pump();
      await tester.tap(find.text('Ta bort köpta varor'));
      await tester.pumpAndSettle();

      expect(
        find.text(l10n.collaborativeClearCompletedConfirm),
        findsOneWidget,
      );
      verifyNever(() => shoppingService.clearBoughtItemsIn(any()));

      await tester.tap(find.text(l10n.collaborativeClearAll));
      await tester.pumpAndSettle();

      verify(() => shoppingService.clearBoughtItemsIn(_testListId)).called(1);
    });

    testWidgets('a view-only member does not see it', (tester) async {
      final viewOnly = FakePermissionService();
      viewOnly.setPermissionState(
        currentUserId: 'test-user-123',
        userDisplayName: 'Test User',
        defaultHasPermission: false,
        permissions: {
          _testListId: {
            ResourcePermission.viewer: true,
            ResourcePermission.editor: false,
          },
        },
      );
      TestServiceLocator.registerMock<PermissionService>(viewOnly);
      shoppingService.setShoppingState(
        lists: [
          listWith([item('Smör', bought: true)]),
        ],
        isInitialized: true,
      );

      await pumpFullView(tester);
      await tester.tap(find.text('KÖPT (1)'));
      await tester.pump();

      // Positive control: the bought section is drawn.
      expect(find.text('Smör'), findsOneWidget);
      expect(find.text('KÖPT (1)'), findsOneWidget);
      expect(find.text('Ta bort köpta varor'), findsNothing);
    });
  });

  // A shared link only opens the app when it sits on the host the phone
  // verifies, so what "Kopiera länk" puts on the clipboard has to name it.
  group('CollaborativeShoppingView — copying the list link', () {
    testWidgets('puts the list link on app.butlery.se on the clipboard', (
      tester,
    ) async {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      tester.view.physicalSize = const Size(420, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      shoppingService.setShoppingState(
        lists: [
          listWith([item('Mjölk')]),
        ],
        isInitialized: true,
      );
      await tester.pumpWidget(
        localize(const CollaborativeShoppingView(listId: _testListId)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final l10n = AppLocalizations.of(
        tester.element(find.byType(CollaborativeShoppingView)),
      );

      await tester.tap(
        find.byType(ButleryMenu<String>),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.collaborativeShareList));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.collaborativeCopyLink));
      await tester.pumpAndSettle();

      expect(copied, ['https://app.butlery.se/shopping?id=$_testListId']);
    });
  });

  group('CollaborativeShoppingView — top of the list (V-170)', () {
    Future<void> pumpFullView(WidgetTester tester, List<dynamic> items) async {
      tester.view.physicalSize = const Size(420, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      shoppingService.setShoppingState(
        lists: [
          ShoppingListFactory.build(
            id: _testListId,
            ownerDisplayName: 'Malin',
            type: ListType.collaborative,
            memberPermissions: const {
              'test-user-123': SharedListPermission.admin,
              'u-alex': SharedListPermission.edit,
            },
            items: items.cast<UnifiedShoppingItem>(),
          ),
        ],
        isInitialized: true,
      );
      await tester.pumpWidget(
        localize(const CollaborativeShoppingView(listId: _testListId)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    UnifiedShoppingItem claimed(String name) => UnifiedShoppingItem(
      id: 'item-$name',
      name: name,
      amount: 0,
      unit: '',
      category: 'Mejeri',
      assignedToUserId: 'u-alex',
      assignedToDisplayName: 'Alex',
    );

    testWidgets('counts the done rows, names the others and drops the percent '
        'and the status', (tester) async {
      await pumpFullView(tester, [
        claimed('Mjölk'),
        item('Bröd', bought: true),
      ]);

      expect(find.text('1 av 2 klara · delas med Alex'), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
      expect(find.text('Pågående'), findsNothing);
      expect(
        tester
            .widget<ButleryProgressRule>(find.byType(ButleryProgressRule))
            .value,
        0.5,
      );
    });

    testWidgets('says how many it is shared with when no name is known', (
      tester,
    ) async {
      await pumpFullView(tester, [item('Mjölk')]);

      expect(
        find.text('0 av 1 klar · delas med 1 person'),
        findsOneWidget,
      );
    });

    testWidgets('the tabs are Alla and Min del only', (tester) async {
      await pumpFullView(tester, [claimed('Mjölk'), item('Bröd')]);

      expect(find.text('Alla'), findsOneWidget);
      expect(find.text('Efter zon'), findsNothing);
      await tester.tap(find.text('Min del'));
      await tester.pumpAndSettle();
      expect(find.text('ALEXS DEL'), findsOneWidget);
      expect(find.text('OTILLDELAT'), findsOneWidget);
    });
  });

  group('CollaborativeShoppingView — Välj (V-170)', () {
    Future<void> pumpFullView(WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      shoppingService.setShoppingState(
        lists: [
          listWith([item('Mjölk', id: 'm'), item('Bröd', id: 'b')]),
        ],
        isInitialized: true,
      );
      await tester.pumpWidget(
        localize(const CollaborativeShoppingView(listId: _testListId)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    Future<void> selectAndDelete(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('shopping-select-enter')));
      await tester.pump();
      await tester.tap(find.text('Mjölk'));
      // The add button leaves with the scaffold's exit animation.
      await tester.pumpAndSettle();
      expect(addButton(), findsNothing);
      expect(find.text('Tar jag'), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey('shopping-selection-delete')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('deletes the picked rows from this list and Ångra puts the '
        'same rows back', (tester) async {
      when(
        () => shoppingService.removeItemsFrom(any(), any()),
      ).thenAnswer((_) async => true);
      when(
        () => shoppingService.restoreItemsTo(any(), any()),
      ).thenAnswer((_) async => true);
      await pumpFullView(tester);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(CollaborativeShoppingView)),
      );

      await selectAndDelete(tester);

      verify(
        () => shoppingService.removeItemsFrom(_testListId, ['m']),
      ).called(1);
      // The list the user has open elsewhere stays the active one.
      verifyNever(() => shoppingService.setActiveList(any()));
      expect(
        find.text(l10n.shoppingItemsRemovedUndoMessage(1)),
        findsOneWidget,
      );
      expect(addButton(), findsOneWidget);

      await tester.tap(find.text(l10n.commonUndo));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final restored =
          verify(
                () => shoppingService.restoreItemsTo(_testListId, captureAny()),
              ).captured.single
              as List<UnifiedShoppingItem>;
      expect(restored.map((i) => i.id), ['m']);
    });

    testWidgets('an Ångra that fails says the rows were not put back', (
      tester,
    ) async {
      when(
        () => shoppingService.removeItemsFrom(any(), any()),
      ).thenAnswer((_) async => true);
      when(
        () => shoppingService.restoreItemsTo(any(), any()),
      ).thenAnswer((_) async => false);
      await pumpFullView(tester);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(CollaborativeShoppingView)),
      );

      await selectAndDelete(tester);
      await tester.tap(find.text(l10n.commonUndo));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      await tester.pump(const Duration(milliseconds: 750));

      expect(
        find.textContaining(l10n.pantryRestoreItemsFailed),
        findsOneWidget,
      );
    });

    testWidgets('Ångra puts the rows back on the list they left when the view '
        'has moved on to another list', (tester) async {
      when(
        () => shoppingService.removeItemsFrom(any(), any()),
      ).thenAnswer((_) async => true);
      when(
        () => shoppingService.restoreItemsTo(any(), any()),
      ).thenAnswer((_) async => true);
      await pumpFullView(tester);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(CollaborativeShoppingView)),
      );
      await selectAndDelete(tester);

      shoppingService.setShoppingState(
        lists: [
          listWith([item('Mjölk', id: 'm'), item('Bröd', id: 'b')]),
          ShoppingListFactory.build(
            id: 'other-list',
            name: 'En annan lista',
            type: ListType.collaborative,
            items: const [],
          ),
        ],
        isInitialized: true,
      );
      await tester.pumpWidget(
        localize(const CollaborativeShoppingView(listId: 'other-list')),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text(l10n.commonUndo));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      verify(
        () => shoppingService.restoreItemsTo(_testListId, any()),
      ).called(1);
      verifyNever(() => shoppingService.restoreItemsTo('other-list', any()));
    });

    testWidgets('a failed delete says so and keeps the selection', (
      tester,
    ) async {
      when(
        () => shoppingService.removeItemsFrom(any(), any()),
      ).thenAnswer((_) async => false);
      await pumpFullView(tester);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(CollaborativeShoppingView)),
      );

      await selectAndDelete(tester);

      expect(
        find.textContaining(l10n.shoppingBulkRemoveFailed),
        findsOneWidget,
      );
      expect(find.text(l10n.bulkSelectedCount(1)), findsOneWidget);
    });

    testWidgets('a view-only member has neither Välj nor the add button', (
      tester,
    ) async {
      final viewOnly = FakePermissionService();
      viewOnly.setPermissionState(
        currentUserId: 'test-user-123',
        defaultHasPermission: false,
      );
      TestServiceLocator.registerMock<PermissionService>(viewOnly);
      await pumpFullView(tester);

      expect(find.text('Mjölk'), findsOneWidget);
      expect(find.byKey(const ValueKey('shopping-select-enter')), findsNothing);
      expect(addButton(), findsNothing);
    });
  });

  // BUT-2494: the view wraps its rows in a ShoppingDietaryHintsScope. The
  // scope builds its controller from the locator, so these register a
  // lactose-free viewer and an ingredient lookup that knows butter, and follow
  // a seeded row to the reminder on screen.
  group('CollaborativeShoppingView — allergy reminders (BUT-2494)', () {
    final butter = IngredientData(
      id: 'butter',
      swedish: 'Smör',
      english: 'Butter',
      group: 'dairy',
      properties: const {'contains-lactose', 'dairy'},
    );

    setUp(() {
      HouseholdShoppingChoices.forget();
      final profile = _MockOwnProfile();
      when(() => profile.currentUserProfile).thenReturn(
        UserProfile(
          uid: 'test-user-123',
          displayName: 'Test User',
          email: 't@example.com',
          joinedAt: DateTime(2024, 1, 1),
          lastActiveAt: DateTime(2024, 1, 1),
          settingsMerged: true,
          allergenPreferences: const UserAllergenPreferences(
            trackedAllergens: {'laktos'},
            trackedDietary: {},
          ),
        ),
      );
      final lookup = _MockIngredientLookup();
      when(() => lookup.lookupFromRaw(any())).thenAnswer((call) async {
        final names = call.positionalArguments.first as List<String>;
        return IngredientLookupResult(
          matched: const [],
          unmatched: const [],
          coverage: 1,
          lines: [
            for (final name in names)
              IngredientLine(
                names: [name],
                ingredients: [butter],
                known: true,
              ),
          ],
        );
      });
      TestServiceLocator.registerMock<OwnProfileReader>(profile);
      TestServiceLocator.registerMock<IngredientLookupService>(lookup);
    });

    tearDown(HouseholdShoppingChoices.forget);

    testWidgets('an open row shows the reminder, a bought row does not', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      shoppingService.setShoppingState(
        lists: [
          listWith([
            item('Smör', id: 'open'),
            item('Gräddfil', id: 'done', bought: true),
          ]),
        ],
        isInitialized: true,
      );

      await tester.pumpWidget(
        localize(const CollaborativeShoppingView(listId: _testListId)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      await tester.tap(find.text('KÖPT (1)'));
      await tester.pumpAndSettle();

      // Positive control: both rows are drawn.
      expect(find.text('Smör'), findsOneWidget);
      expect(find.text('Gräddfil'), findsOneWidget);
      expect(find.text('Laktos i hushållet, välj laktosfri'), findsOneWidget);
      expect(find.byType(ShoppingDietaryHintBox), findsOneWidget);
    });

    // samtycke-namn: Anna shares lactose under v3 in household hh-anna. The
    // viewer tracks lactose themselves, so a reminder shows either way; only
    // membership of Anna's household decides whether it may name her.
    group('a v3 share on the shared list', () {
      Future<void> pumpAs(WidgetTester tester, {required bool member}) async {
        final flags = _MockFlags();
        when(() => flags.isEnabled(any())).thenReturn(false);
        when(
          () => flags.isEnabled(FeatureFlags.enableHouseholdAllergenSharing),
        ).thenReturn(true);
        final households = _MockHouseholds();
        when(() => households.getForUser(any())).thenAnswer((_) async => []);
        when(() => households.getActiveForUser('test-user-123')).thenAnswer(
          (_) async => member
              ? Household(
                  id: 'hh-anna',
                  name: Household.defaultName,
                  members: const [],
                  createdBy: 'anna',
                  createdAt: DateTime(2026),
                  updatedAt: DateTime(2026),
                )
              : null,
        );
        final shares = _MockShares();
        when(() => shares.getByHousehold('hh-anna')).thenAnswer(
          (_) async => [
            HouseholdAllergenShare(
              householdId: 'hh-anna',
              userId: 'anna',
              trackedAllergens: const {'laktos'},
              trackedDietary: const {},
              includeUnknownInMenu: true,
              consentGranted: true,
              consentVersion: 'v3',
              consentGrantedAt: DateTime(2026, 12, 1),
              updatedAt: DateTime(2026, 12, 1),
            ),
          ],
        );
        final profiles = _MockProfiles();
        when(() => profiles.getUserProfiles(any())).thenAnswer(
          (_) async => ProfileBatchLookup(
            profiles: [
              UserProfile(
                uid: 'anna',
                displayName: 'Anna',
                email: 'anna@example.com',
                joinedAt: DateTime(2024, 1, 1),
                lastActiveAt: DateTime(2024, 1, 1),
              ),
            ],
            missingIds: const {},
            unavailableIds: const {},
          ),
        );
        TestServiceLocator.registerMock<FeatureFlagService>(flags);
        TestServiceLocator.registerMock<HouseholdRepository>(households);
        TestServiceLocator.registerMock<HouseholdAllergenShareRepository>(
          shares,
        );
        TestServiceLocator.registerMock<ProfileDirectory>(profiles);

        tester.view.physicalSize = const Size(420, 3000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        shoppingService.setShoppingState(
          lists: [
            listWith([item('Smör', id: 'open')]),
          ],
          isInitialized: true,
        );
        await tester.pumpWidget(
          localize(const CollaborativeShoppingView(listId: _testListId)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();
      }

      testWidgets('a member of Anna\'s household sees her named', (
        tester,
      ) async {
        await pumpAs(tester, member: true);

        expect(
          find.text('Laktos för Anna och fler i hushållet, välj laktosfri'),
          findsOneWidget,
        );
      });

      testWidgets('a viewer outside the household sees no name', (
        tester,
      ) async {
        await pumpAs(tester, member: false);

        expect(find.text('Laktos i hushållet, välj laktosfri'), findsOneWidget);
        expect(find.textContaining('Anna'), findsNothing);
      });
    });
  });
}
