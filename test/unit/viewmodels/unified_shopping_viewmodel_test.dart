// test/unit/viewmodels/unified_shopping_viewmodel_test.dart

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/viewmodels/collaborative_shopping/shopping_item_operations_manager.dart'
    show ClaimOutcome;
import 'package:mocktail/mocktail.dart';
import 'package:get_it/get_it.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/services/unified/operations/collaborative_shopping_operations.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/shopping/shopping_checkoff_pantry_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/unified/types/service_states.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/repositories/interfaces/analytics_repository.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/analytics/trackers/shopping_events_tracker.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/category_preferences.dart';
import 'package:butlery/models/category_preferences_change.dart';
import 'package:butlery/models/list_category_order.dart';
import 'package:butlery/repositories/interfaces/category_preferences_repository.dart';
import 'package:butlery/services/unified/modules/shopping_category_preferences_module.dart';
import 'package:butlery/services/shopping/store_order_learner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../infrastructure/factories/shopping_list_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/pantry_receipts.dart';

// Local plain mocks for the BUT-1306 checkoff -> pantry seam. Kept as bare
// `extends Mock` (no concrete bodies) so `when()`/`verify()` work cleanly,
// per the Mock-vs-Fake rule.
class _MockCheckoffPantryService extends Mock
    implements ShoppingCheckoffPantryService {}

class _MockUserServiceForSeam extends Mock implements UserService {}

class _MockAnalyticsService extends Mock implements AnalyticsService {}

class _MockCollaborativeOps extends Mock
    implements CollaborativeShoppingOperations {}

class _MockAnalyticsRepository extends Mock implements AnalyticsRepository {}

class _MockConsentServiceForAnalytics extends Mock implements ConsentService {}

class _MockCategoryPreferencesRepository extends Mock
    implements CategoryPreferencesRepository {}

/// Fake connectivity source with real ChangeNotifier semantics so the VM's
/// `addListener` subscription actually fires when connectivity flips. Overrides
/// `isConnectedToInternet` with a settable flag; never starts the real
/// timer/stream monitoring, so the injected mock repo is only a constructor stub.
class _FakeConnectivity extends ConnectivityMonitoringService {
  _FakeConnectivity(super.repository, {bool online = true}) : _online = online;

  bool _online;

  @override
  bool get isConnectedToInternet => _online;

  void setOnline(bool value) {
    _online = value;
    notifyListeners();
  }
}

UserProfile _seamProfile({
  required bool autoAdd,
  required bool prompted,
}) => UserProfile(
  uid: 'test-user-123',
  displayName: 'Test User',
  email: 't@example.com',
  joinedAt: DateTime(2024, 1, 1),
  lastActiveAt: DateTime(2024, 1, 1),
  autoAddBoughtToPantry: autoAdd,
  pantryAutoAddPrompted: prompted,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late UnifiedShoppingViewModel viewModel;
  late MockUnifiedShoppingService mockShoppingService;
  late _MockCollaborativeOps mockCollaborativeOps;
  late FakePermissionService mockPermissionService;

  const testUserId = 'test-user-123';
  const testListId = 'list-1';

  final testItem = ShoppingListFactory.buildItem(
    id: 'item-1',
    name: 'Mjolk',
    amount: 2.0,
    unit: 'liter',
    category: 'Mejeri',
  );

  final testList = ShoppingListFactory.build(
    id: testListId,
    name: 'Veckans inkop',
    ownerId: testUserId,
    items: [testItem],
  );

  setUpAll(() {
    final container = DIContainer();
    ServiceLocator.initialize(container);
    registerFallbackValue(ShoppingListFactory.build());
    registerFallbackValue(ShoppingListFactory.buildItem());
    registerFallbackValue(<UnifiedShoppingItem>[]);
    registerFallbackValue(ConsentPurpose.analytics);
    registerFallbackValue(const CategoryPreferencesChange());
    registerFallbackValue(
      ListCategoryOrder(listId: 'l', categoryOrder: const []),
    );
  });

  setUp(() {
    final getIt = GetIt.instance;

    mockShoppingService = MockUnifiedShoppingService();
    mockPermissionService = FakePermissionService();
    // A tick reads the picked store, so the service always has preferences.
    when(() => mockShoppingService.categoryPreferences).thenReturn(
      ShoppingCategoryPreferencesModule(
        repository: _MockCategoryPreferencesRepository(),
      ),
    );

    // Configure state
    mockShoppingService.setShoppingState(
      lists: [testList],
      personalLists: [testList],
      collaborativeLists: [],
      activeListId: testListId,
      isInitialized: true,
      isLoading: false,
      currentUserId: testUserId,
      currentUserDisplayName: 'Test User',
    );

    mockPermissionService.setPermissionState(
      currentUserId: testUserId,
      userDisplayName: 'Test User',
      isAuthenticated: true,
      defaultHasPermission: true,
    );

    // stateStream is already overridden in MockUnifiedShoppingService
    when(() => mockShoppingService.hasLists).thenReturn(true);
    when(() => mockShoppingService.clearError()).thenReturn(null);

    // Stub service methods
    when(() => mockShoppingService.initialize()).thenAnswer((_) async {});
    when(() => mockShoppingService.loadLists()).thenAnswer((_) async {});
    when(
      () => mockShoppingService.createPersonalList(any()),
    ).thenAnswer((_) async => 'new-list-id');
    mockCollaborativeOps = _MockCollaborativeOps();
    when(() => mockShoppingService.collaborative).thenReturn(
      mockCollaborativeOps,
    );
    when(
      () => mockCollaborativeOps.createListAndInvite(
        name: any(named: 'name'),
        description: any(named: 'description'),
        memberIds: any(named: 'memberIds'),
        items: any(named: 'items'),
        categoryIds: any(named: 'categoryIds'),
        allowGuestEditing: any(named: 'allowGuestEditing'),
        autoRemoveCompleted: any(named: 'autoRemoveCompleted'),
      ),
    ).thenAnswer(
      (_) async => (listId: 'collab-list-id', notInvited: const <String>[]),
    );
    when(
      () => mockShoppingService.setActiveList(any()),
    ).thenAnswer((_) async => true);
    when(
      () => mockShoppingService.renameList(any(), any()),
    ).thenAnswer((_) async => true);
    when(
      () => mockShoppingService.deleteList(any()),
    ).thenAnswer((_) async => true);
    when(
      () => mockShoppingService.addItemTo(
        any(),
        name: any(named: 'name'),
        amount: any(named: 'amount'),
        unit: any(named: 'unit'),
        category: any(named: 'category'),
        note: any(named: 'note'),
        estimatedPrice: any(named: 'estimatedPrice'),
        priority: any(named: 'priority'),
      ),
    ).thenAnswer((_) async => 'new-row-1');
    when(
      () => mockShoppingService.toggleItemBoughtIn(any(), any()),
    ).thenAnswer((_) async => true);
    when(
      () => mockShoppingService.removeItemsFrom(any(), any()),
    ).thenAnswer((_) async => true);
    when(
      () => mockShoppingService.restoreItemsTo(any(), any()),
    ).thenAnswer((_) async => true);
    when(
      () => mockShoppingService.updateItemIn(
        any(),
        itemId: any(named: 'itemId'),
        name: any(named: 'name'),
        quantity: any(named: 'quantity'),
        unit: any(named: 'unit'),
        category: any(named: 'category'),
        notes: any(named: 'notes'),
        estimatedPrice: any(named: 'estimatedPrice'),
        priority: any(named: 'priority'),
      ),
    ).thenAnswer((_) async => true);
    when(
      () => mockShoppingService.clearBoughtItemsIn(any()),
    ).thenAnswer((_) async => true);
    when(
      () => mockShoppingService.uncheckAllItemsIn(any()),
    ).thenAnswer((_) async => true);
    when(
      () => mockShoppingService.addItemsBatchTo(
        any(),
        any(),
        source: any(named: 'source'),
      ),
    ).thenAnswer((_) async => true);
    when(
      () => mockShoppingService.exportListAsText(any()),
    ).thenReturn('Mjolk - 2 liter');

    // Register mocks
    if (getIt.isRegistered<UnifiedShoppingService>()) {
      getIt.unregister<UnifiedShoppingService>();
    }
    getIt.registerSingleton<UnifiedShoppingService>(mockShoppingService);

    if (getIt.isRegistered<PermissionService>()) {
      getIt.unregister<PermissionService>();
    }
    getIt.registerSingleton<PermissionService>(mockPermissionService);

    viewModel = UnifiedShoppingViewModel();
  });

  tearDown(() {
    viewModel.dispose();
    final getIt = GetIt.instance;
    if (getIt.isRegistered<UnifiedShoppingService>()) {
      getIt.unregister<UnifiedShoppingService>();
    }
    if (getIt.isRegistered<PermissionService>()) {
      getIt.unregister<PermissionService>();
    }
  });

  group('Read State', () {
    test('lists returns service lists', () {
      expect(viewModel.lists, hasLength(1));
    });

    test('personalLists returns only personal', () {
      expect(viewModel.personalLists, hasLength(1));
    });

    test('collaborativeLists returns empty when none', () {
      expect(viewModel.collaborativeLists, isEmpty);
    });

    test('activeList returns the active list', () {
      expect(viewModel.activeList, isNotNull);
      expect(viewModel.activeList!.id, testListId);
    });

    test('items returns active list items', () {
      expect(viewModel.items, hasLength(1));
      expect(viewModel.items.first.name, 'Mjolk');
    });

    test('isLoading reflects service state', () {
      expect(viewModel.isLoading, isFalse);
    });

    test('isInitialized reflects service state', () {
      expect(viewModel.isInitialized, isTrue);
    });

    test('hasLists reflects service state', () {
      expect(viewModel.hasLists, isTrue);
    });

    test('hasItems reflects item list', () {
      expect(viewModel.hasItems, isTrue);
    });

    test('currentUserId comes from permission service', () {
      expect(viewModel.currentUserId, testUserId);
    });
  });

  group('List Management', () {
    test('initialize delegates to service', () async {
      await viewModel.initialize();
      verify(() => mockShoppingService.initialize()).called(1);
    });

    test('createPersonalList delegates to service', () async {
      final result = await viewModel.createPersonalList('Min lista');
      expect(result, isTrue);
      verify(
        () => mockShoppingService.createPersonalList('Min lista'),
      ).called(1);
    });

    test('createPersonalList rejects empty name', () async {
      final result = await viewModel.createPersonalList('');
      expect(result, isFalse);
    });

    test('createPersonalList rejects whitespace name', () async {
      final result = await viewModel.createPersonalList('   ');
      expect(result, isFalse);
    });

    test('createList is alias for createPersonalList', () async {
      final result = await viewModel.createList('Ny lista');
      expect(result, isTrue);
      verify(
        () => mockShoppingService.createPersonalList('Ny lista'),
      ).called(1);
    });

    test('setActiveList delegates to service', () async {
      final result = await viewModel.setActiveList(testListId);
      expect(result, isTrue);
    });

    test('renameActiveList delegates to service', () async {
      final result = await viewModel.renameActiveList('Nytt namn');
      expect(result, isTrue);
      verify(
        () => mockShoppingService.renameList(testListId, 'Nytt namn'),
      ).called(1);
    });

    test('renameActiveList rejects empty name', () async {
      final result = await viewModel.renameActiveList('');
      expect(result, isFalse);
    });

    test('deleteActiveList delegates to service', () async {
      final result = await viewModel.deleteActiveList();
      expect(result, isTrue);
      verify(() => mockShoppingService.deleteList(testListId)).called(1);
    });

    test('renameList delegates to service', () async {
      final result = await viewModel.renameList(testListId, 'New Name');
      expect(result, isTrue);
    });

    test('deleteList delegates to service', () async {
      final result = await viewModel.deleteList(testListId);
      expect(result, isTrue);
    });

    test('loadLists delegates to service', () async {
      await viewModel.loadLists();
      verify(() => mockShoppingService.loadLists()).called(1);
    });
  });

  group('Item Operations', () {
    test('addItem delegates to service', () async {
      final result = await viewModel.addItem(
        name: 'Brod',
        amount: 1,
        unit: 'st',
      );
      expect(result, isTrue);
    });

    test('addItem rejects empty name', () async {
      final result = await viewModel.addItem(name: '', amount: 1);
      expect(result, isFalse);
    });

    // P4-U11: the new row's id reaches the view, so its "Ångra" can remove
    // exactly that row.
    test('addItemWithId returns the id the service gave the row', () async {
      final id = await viewModel.addItemWithId(name: 'Mjölk', amount: 1);
      expect(id, 'new-row-1');
    });

    test('addItemWithId adds nothing for an empty name', () async {
      final id = await viewModel.addItemWithId(name: '  ', amount: 1);
      expect(id, isNull);
    });

    test('addItemToActiveList is alias for addItem', () async {
      final result = await viewModel.addItemToActiveList(
        name: 'Agg',
        amount: 6,
        unit: 'st',
      );
      expect(result, isTrue);
    });

    test('toggleItemBought delegates to service', () async {
      final result = await viewModel.toggleItemBought('item-1');
      expect(result, isTrue);
      verify(
        () => mockShoppingService.toggleItemBoughtIn(testListId, 'item-1'),
      ).called(1);
    });

    test('removeItem delegates to service', () async {
      final result = await viewModel.removeItem('item-1');
      expect(result, isTrue);
    });

    test('removeItemFromActiveList is alias for removeItem', () async {
      final result = await viewModel.removeItemFromActiveList('item-1');
      expect(result, isTrue);
    });

    test('updateItem delegates to service', () async {
      final result = await viewModel.updateItem(
        itemId: 'item-1',
        name: 'Havremjolk',
      );
      expect(result, isTrue);
    });

    test('clearBoughtItems delegates to service', () async {
      final result = await viewModel.clearBoughtItems();
      expect(result, isTrue);
    });

    test('uncheckAllItems delegates to service', () async {
      final result = await viewModel.uncheckAllItems();
      expect(result, isTrue);
    });
  });

  group('Item Grouping and Search', () {
    test('itemsByCategory groups items', () {
      final grouped = viewModel.itemsByCategory;
      expect(grouped, isA<Map<String, List<UnifiedShoppingItem>>>());
      expect(grouped.isNotEmpty, isTrue);
    });

    test('usedCategories returns category list', () {
      final categories = viewModel.usedCategories;
      expect(categories, contains('Mejeri'));
    });

    test('searchItems finds by name', () {
      final results = viewModel.searchItems('Mjolk');
      expect(results, hasLength(1));
    });

    test('searchItems returns empty for no match', () {
      final results = viewModel.searchItems('xyz');
      expect(results, isEmpty);
    });
  });

  group('Add-source attribution', () {
    // BUT-1681: `addItemsToList` is the weekly-menu "add to an existing list"
    // path. Before it took a required source it fell through to
    // `addItemsBatchTo`'s `manual` default, so every menu add was logged as a
    // manual one — a wrong tag carrying an item count, which is worse than the
    // silence it replaced.
    test(
      'addItemsToList forwards the caller\'s source tag unchanged',
      () async {
        await viewModel.addItemsToList(testListId, [
          testItem,
        ], source: 'menu_generated');

        verify(
          () => mockShoppingService.addItemsBatchTo(
            testListId,
            any(),
            source: 'menu_generated',
          ),
        ).called(1);
        verifyNever(
          () => mockShoppingService.addItemsBatchTo(
            any(),
            any(),
            source: 'manual',
          ),
        );
      },
    );
  });

  group('Permissions', () {
    test('canEditActiveList checks permission service', () {
      final canEdit = viewModel.canEditActiveList;
      expect(canEdit, isTrue);
    });

    test('canEditActiveList false when no active list', () {
      mockShoppingService.setShoppingState(
        lists: [],
        activeListId: null,
        currentUserId: testUserId,
        isInitialized: true,
      );
      expect(viewModel.canEditActiveList, isFalse);
    });

    // BUT-1696's headline case lives HERE, not in the service: a view-only
    // member's tap is refused by `canEditActiveList` and never reaches
    // `UnifiedShoppingService`, so the service-level three-way mapping cannot
    // cover it. Without these, the one screen the ticket was filed about keeps
    // showing "Kunde inte uppdatera Mjölk" with no cause.
    test(
      'a refused tap on a SHARED list reports the shared permission sentence',
      () async {
        mockShoppingService.setShoppingState(
          lists: [
            ShoppingListFactory.build(
              id: testListId,
              name: 'Delad lista',
              ownerId: 'someone-else',
              items: [testItem],
              type: ListType.collaborative,
            ),
          ],
          activeListId: testListId,
          currentUserId: testUserId,
          isInitialized: true,
        );
        mockPermissionService.setPermissionState(
          currentUserId: testUserId,
          isAuthenticated: true,
          defaultHasPermission: false,
        );

        expect(await viewModel.toggleItemBought(testItem.id), isFalse);

        verify(
          () => mockShoppingService.reportMutationFailure(
            AppLocale.current.shoppingNoEditPermissionShared,
          ),
        ).called(1);
        verifyNever(
          () => mockShoppingService.reportMutationFailure(
            AppLocale.current.shoppingNoEditPermission,
          ),
        );
      },
    );

    test('a refused tap on a PERSONAL list does not call it shared', () async {
      mockPermissionService.setPermissionState(
        currentUserId: testUserId,
        isAuthenticated: true,
        defaultHasPermission: false,
      );

      expect(await viewModel.toggleItemBought(testItem.id), isFalse);

      verify(
        () => mockShoppingService.reportMutationFailure(
          AppLocale.current.shoppingNoEditPermission,
        ),
      ).called(1);
      verifyNever(
        () => mockShoppingService.reportMutationFailure(
          AppLocale.current.shoppingNoEditPermissionShared,
        ),
      );
    });

    // `canEditActiveList` is false for three different reasons. Reporting a
    // permission sentence when there simply is no active list would invent a
    // cause — the same defect class, one layer up.
    test('no active list reports "list not found", not a denial', () async {
      mockShoppingService.setShoppingState(
        lists: [],
        activeListId: null,
        currentUserId: testUserId,
        isInitialized: true,
      );

      expect(await viewModel.toggleItemBought(testItem.id), isFalse);

      verify(
        () => mockShoppingService.reportMutationFailure(
          AppLocale.current.shoppingListNotFound,
        ),
      ).called(1);
    });

    test('addItem respects permission check', () async {
      mockPermissionService.setPermissionState(
        currentUserId: null,
        isAuthenticated: false,
      );
      final result = await viewModel.addItem(name: 'Test', amount: 1);
      expect(result, isFalse);
    });
  });

  group('Collaborative List Creation', () {
    test('createCollaborativeList creates the list and hands the friends '
        'over to be invited', () async {
      final result = await viewModel.createCollaborativeList(
        name: 'Familjelista',
        memberIds: ['user-2'],
      );
      expect(result.listId, 'collab-list-id');
      expect(result.notInvited, isEmpty);
      verify(
        () => mockCollaborativeOps.createListAndInvite(
          name: 'Familjelista',
          description: null,
          memberIds: ['user-2'],
          items: null,
          categoryIds: null,
          allowGuestEditing: true,
          autoRemoveCompleted: false,
        ),
      ).called(1);
    });

    test('createCollaborativeList reports who was not invited', () async {
      when(
        () => mockCollaborativeOps.createListAndInvite(
          name: any(named: 'name'),
          description: any(named: 'description'),
          memberIds: any(named: 'memberIds'),
          items: any(named: 'items'),
          categoryIds: any(named: 'categoryIds'),
          allowGuestEditing: any(named: 'allowGuestEditing'),
          autoRemoveCompleted: any(named: 'autoRemoveCompleted'),
        ),
      ).thenAnswer(
        (_) async => (listId: 'collab-list-id', notInvited: ['user-2']),
      );

      final result = await viewModel.createCollaborativeList(
        name: 'Familjelista',
        memberIds: ['user-2'],
      );

      expect(result.listId, 'collab-list-id');
      expect(result.notInvited, ['user-2']);
    });

    test('createCollaborativeList rejects empty name', () async {
      final result = await viewModel.createCollaborativeList(
        name: '',
        memberIds: ['user-2'],
      );
      expect(result.listId, isNull);
      verifyNever(
        () => mockCollaborativeOps.createListAndInvite(
          name: any(named: 'name'),
          memberIds: any(named: 'memberIds'),
        ),
      );
    });
  });

  group('Export', () {
    test('exportList returns the service text for the list', () {
      expect(viewModel.exportList(), 'Mjolk - 2 liter');
    });
  });

  group('Service State Stream', () {
    test('notifies listeners when service emits state', () async {
      var notified = false;
      viewModel.addListener(() => notified = true);

      mockShoppingService.emitState(const ShoppingStateLoading());
      // Allow microtask to complete
      await Future.delayed(Duration.zero);

      expect(notified, isTrue);
    });
  });

  group('Computed Properties', () {
    test('totalItems reflects active list', () {
      expect(viewModel.totalItems, 1);
    });

    test(
      'isOnline reflects the live connectivity signal, not init/error state',
      () {
        // BUT-610: isOnline must follow real network connectivity. Inject a
        // connectivity source and flip it offline -> online, asserting the VM's
        // isOnline follows AND that crossing the boundary notifies the view (so
        // the offline banner can appear/disappear).
        final connectivity = _FakeConnectivity(MockConnectivityRepository());
        final vm = UnifiedShoppingViewModel(connectivity: connectivity);
        addTearDown(vm.dispose);

        var notifyCount = 0;
        vm.addListener(() => notifyCount++);

        expect(vm.isOnline, isTrue, reason: 'starts online');

        connectivity.setOnline(false);
        expect(vm.isOnline, isFalse, reason: 'follows source going offline');
        expect(
          notifyCount,
          greaterThan(0),
          reason: 'connectivity change rebuilds the view',
        );

        final afterOffline = notifyCount;
        connectivity.setOnline(true);
        expect(
          vm.isOnline,
          isTrue,
          reason: 'follows source coming back online',
        );
        expect(
          notifyCount,
          greaterThan(afterOffline),
          reason: 'coming back online also notifies',
        );
      },
    );

    test(
      'isOnline defaults to true when no connectivity source is available',
      () {
        // The default-injected VM (used in this suite) has no
        // ConnectivityMonitoringService registered, so it treats the app as
        // online — the offline banner stays hidden by default.
        expect(viewModel.isOnline, isTrue);
      },
    );

    test('listSummary is the active list summary', () {
      expect(viewModel.listSummary, testList.summary);
    });
  });

  group('No Active List', () {
    setUp(() {
      mockShoppingService.setShoppingState(
        lists: [testList],
        personalLists: [testList],
        activeListId: null,
        isInitialized: true,
        currentUserId: testUserId,
      );
    });

    test('items returns empty when no active list', () {
      expect(viewModel.items, isEmpty);
    });

    test('deleteActiveList returns false', () async {
      final result = await viewModel.deleteActiveList();
      expect(result, isFalse);
    });

    test('renameActiveList returns false', () async {
      final result = await viewModel.renameActiveList('New');
      expect(result, isFalse);
    });
  });

  group('Debug Info', () {
    test('debugInfo returns complete map', () {
      final info = viewModel.debugInfo;
      expect(info, contains('listsCount'));
      expect(info, contains('isInitialized'));
      expect(info, contains('currentUserId'));
    });
  });

  // BUT-1306: the VM owns the wiring of the checkoff -> pantry policy seam and
  // the auto-add opt-in preference. The service-level gating (false->true only,
  // preference on) is covered in pantry_from_shopping_test.dart; here we prove
  // the VM (a) captures the pre-toggle bought-state and feeds a faithful
  // wasBought to the service, and (b) surfaces/persists the preference.
  group('Auto-add-to-pantry seam (BUT-1306)', () {
    late _MockCheckoffPantryService mockCheckoff;
    late _MockUserServiceForSeam mockUserService;

    setUp(() {
      final getIt = GetIt.instance;
      mockCheckoff = _MockCheckoffPantryService();
      mockUserService = _MockUserServiceForSeam();

      when(
        () => mockCheckoff.onItemCheckedOff(
          any(),
          any(),
          wasBought: any(named: 'wasBought'),
        ),
      ).thenAnswer((_) async => null);
      when(
        () => mockUserService.setAutoAddToPantry(any()),
      ).thenAnswer((_) async {});

      if (getIt.isRegistered<ShoppingCheckoffPantryService>()) {
        getIt.unregister<ShoppingCheckoffPantryService>();
      }
      getIt.registerSingleton<ShoppingCheckoffPantryService>(mockCheckoff);
      if (getIt.isRegistered<UserService>()) {
        getIt.unregister<UserService>();
      }
      getIt.registerSingleton<UserService>(mockUserService);

      // Rebuild the VM so its lazy `tryGet` fields pick up the new registrations.
      viewModel.dispose();
      viewModel = UnifiedShoppingViewModel();
    });

    tearDown(() {
      final getIt = GetIt.instance;
      if (getIt.isRegistered<ShoppingCheckoffPantryService>()) {
        getIt.unregister<ShoppingCheckoffPantryService>();
      }
      if (getIt.isRegistered<UserService>()) {
        getIt.unregister<UserService>();
      }
    });

    test(
      'toggleItemBought feeds the pre-toggle bought-state as wasBought to the '
      'pantry seam',
      () async {
        // Active item starts NOT bought -> a fresh check-off, wasBought=false.
        final unbought = ShoppingListFactory.buildItem(
          id: 'item-1',
          name: 'Mjolk',
          bought: false,
        );
        mockShoppingService.setShoppingState(
          lists: [
            ShoppingListFactory.build(
              id: testListId,
              ownerId: testUserId,
              items: [unbought],
            ),
          ],
          activeListId: testListId,
          isInitialized: true,
          currentUserId: testUserId,
        );

        await viewModel.toggleItemBought('item-1');

        verify(
          () => mockCheckoff.onItemCheckedOff(
            testUserId,
            any(),
            wasBought: false,
          ),
        ).called(1);
      },
    );

    for (final counted in [false, true]) {
      test('ticking a row on the household list ${counted ? 'fills' : 'does '
                    'not fill'} the pantry when this phone\'s tick '
          '${counted ? 'was' : 'was not'} the one that counted', () async {
        when(
          () => mockShoppingService.householdTickCounted('item-1'),
        ).thenReturn(counted);
        mockShoppingService.setShoppingState(
          lists: [
            ShoppingListFactory.build(
              id: UnifiedShoppingList.householdListId,
              ownerId: testUserId,
              type: ListType.household,
              items: [
                ShoppingListFactory.buildItem(
                  id: 'item-1',
                  name: 'Mjolk',
                  bought: false,
                ),
              ],
            ),
          ],
          activeListId: UnifiedShoppingList.householdListId,
          isInitialized: true,
          currentUserId: testUserId,
        );

        await viewModel.toggleItemBought('item-1');
        await pumpEventQueue();

        Future<void> call() => mockCheckoff.onItemCheckedOff(
          any(),
          any(),
          wasBought: any(named: 'wasBought'),
        );

        if (counted) {
          verify(call).called(1);
        } else {
          verifyNever(call);
        }
      });
    }

    test('a failed pantry add after check-off is reported once, by item name, '
        'and the tick itself still goes through', () async {
      when(
        () => mockCheckoff.onItemCheckedOff(
          any(),
          any(),
          wasBought: any(named: 'wasBought'),
        ),
      ).thenAnswer((_) async => throw StateError('pantry write refused'));
      mockShoppingService.setShoppingState(
        lists: [
          ShoppingListFactory.build(
            id: testListId,
            ownerId: testUserId,
            items: [
              ShoppingListFactory.buildItem(
                id: 'item-1',
                name: 'Mjolk',
                bought: false,
              ),
            ],
          ),
        ],
        activeListId: testListId,
        isInitialized: true,
        currentUserId: testUserId,
      );
      var notifications = 0;
      viewModel.addListener(() => notifications++);

      await viewModel.toggleItemBought('item-1');
      final beforeFailure = notifications;
      await pumpEventQueue();

      expect(
        notifications,
        greaterThan(beforeFailure),
        reason: 'the failure notifies so the view can show it',
      );
      expect(viewModel.consumePantryAddError(), 'Mjolk');
      expect(viewModel.consumePantryAddError(), isNull);
    });

    test('a successful pantry add leaves nothing to report', () async {
      mockShoppingService.setShoppingState(
        lists: [
          ShoppingListFactory.build(
            id: testListId,
            ownerId: testUserId,
            items: [
              ShoppingListFactory.buildItem(
                id: 'item-1',
                name: 'Mjolk',
                bought: false,
              ),
            ],
          ),
        ],
        activeListId: testListId,
        isInitialized: true,
        currentUserId: testUserId,
      );

      await viewModel.toggleItemBought('item-1');
      await pumpEventQueue();

      verify(
        () => mockCheckoff.onItemCheckedOff(
          testUserId,
          any(),
          wasBought: false,
        ),
      ).called(1);
      expect(viewModel.consumePantryAddError(), isNull);
    });

    test(
      'toggleItemBought feeds wasBought=true when un-checking an already-bought '
      'item (lets the service no-op correctly)',
      () async {
        final bought = ShoppingListFactory.buildItem(
          id: 'item-1',
          name: 'Mjolk',
          bought: true,
        );
        mockShoppingService.setShoppingState(
          lists: [
            ShoppingListFactory.build(
              id: testListId,
              ownerId: testUserId,
              items: [bought],
            ),
          ],
          activeListId: testListId,
          isInitialized: true,
          currentUserId: testUserId,
        );

        await viewModel.toggleItemBought('item-1');

        verify(
          () => mockCheckoff.onItemCheckedOff(
            testUserId,
            any(),
            wasBought: true,
          ),
        ).called(1);
      },
    );

    test('autoAddBoughtToPantry is on until the person says no', () {
      when(
        () => mockUserService.currentUserProfile,
      ).thenReturn(_seamProfile(autoAdd: false, prompted: false));
      expect(viewModel.autoAddBoughtToPantry, isTrue);

      when(
        () => mockUserService.currentUserProfile,
      ).thenReturn(_seamProfile(autoAdd: false, prompted: true));
      expect(viewModel.autoAddBoughtToPantry, isFalse);
    });

    test('setAutoAddToPantry persists and notifies listeners', () async {
      var notified = 0;
      viewModel.addListener(() => notified++);

      await viewModel.setAutoAddToPantry(true);

      verify(() => mockUserService.setAutoAddToPantry(true)).called(1);
      expect(notified, greaterThanOrEqualTo(1));
    });

    group('what went into the pantry, and Ångra (H-39)', () {
      final receipt = createdReceipt();

      void seed({
        required bool bought,
        bool household = false,
        bool friends = false,
      }) {
        final id = household ? UnifiedShoppingList.householdListId : testListId;
        mockShoppingService.setShoppingState(
          lists: [
            ShoppingListFactory.build(
              id: id,
              ownerId: testUserId,
              type: friends
                  ? ListType.collaborative
                  : household
                  ? ListType.household
                  : ListType.personal,
              items: [
                ShoppingListFactory.buildItem(
                  id: 'item-1',
                  name: 'Mjolk',
                  bought: bought,
                ),
              ],
            ),
          ],
          activeListId: id,
          isInitialized: true,
          currentUserId: testUserId,
        );
      }

      setUp(() {
        registerFallbackValue(receipt);
        when(
          () => mockShoppingService.householdTickCounted(any()),
        ).thenReturn(true);
        when(
          () => mockCheckoff.takeBack(any(), any()),
        ).thenAnswer((_) async {});
      });

      test(
        'a check-off on a friends list never fills the home pantry',
        () async {
          seed(bought: false, friends: true);
          expect(await viewModel.toggleItemBought('item-1'), isTrue);
          await pumpEventQueue();
          verifyNever(
            () => mockCheckoff.onItemCheckedOff(
              any(),
              any(),
              wasBought: any(named: 'wasBought'),
            ),
          );
          expect(viewModel.consumePantryAdded(), isNull);
        },
      );

      for (final household in [false, true]) {
        test('a check-off on the ${household ? 'household' : 'own'} list '
            'that added something is handed over once', () async {
          seed(bought: false, household: household);
          final written = createdReceipt(household: household);
          when(
            () => mockCheckoff.onItemCheckedOff(
              any(),
              any(),
              wasBought: any(named: 'wasBought'),
            ),
          ).thenAnswer((_) async => written);
          var notifications = 0;
          viewModel.addListener(() => notifications++);

          await viewModel.toggleItemBought('item-1');
          final before = notifications;
          await pumpEventQueue();

          expect(notifications, greaterThan(before));
          final added = viewModel.consumePantryAdded();
          expect(added?.itemId, 'item-1');
          expect(
            added?.listId,
            household ? UnifiedShoppingList.householdListId : testListId,
          );
          expect(added?.household, household);
          expect(added?.receipt, same(written));
          expect(viewModel.consumePantryAdded(), isNull);
        });
      }

      // BUT-2491: the message follows the pantry that was written, which is
      // not always the list's.
      for (final wrote in [false, true]) {
        test(
          'a check-off on the ${wrote ? 'own' : 'household'} list that '
          'wrote the ${wrote ? "household's" : 'own'} pantry says so',
          () async {
            seed(bought: false, household: !wrote);
            when(
              () => mockCheckoff.onItemCheckedOff(
                any(),
                any(),
                wasBought: any(named: 'wasBought'),
              ),
            ).thenAnswer((_) async => createdReceipt(household: wrote));

            await viewModel.toggleItemBought('item-1');
            await pumpEventQueue();

            expect(viewModel.consumePantryAdded()?.household, wrote);
          },
        );
      }

      test('a check-off that added nothing hands nothing over', () async {
        seed(bought: false);

        await viewModel.toggleItemBought('item-1');
        await pumpEventQueue();

        expect(viewModel.consumePantryAdded(), isNull);
      });

      final PantryAdded added = (
        itemId: 'item-1',
        listId: testListId,
        household: false,
        receipt: receipt,
      );

      test('un-ticks the still ticked row only once the take-back is '
          'through', () async {
        seed(bought: true);
        final takenBack = Completer<void>();
        when(
          () => mockCheckoff.takeBack(any(), any()),
        ).thenAnswer((_) => takenBack.future);

        final undo = viewModel.undoPantryAdd(added);
        await pumpEventQueue();
        verify(() => mockCheckoff.takeBack(testUserId, receipt)).called(1);
        verifyNever(() => mockShoppingService.toggleItemBoughtIn(any(), any()));

        takenBack.complete();
        expect(await undo, PantryUndoOutcome.done);
        verify(
          () => mockShoppingService.toggleItemBoughtIn(testListId, 'item-1'),
        ).called(1);
      });

      test(
        'leaves a row already un-ticked alone and still takes back',
        () async {
          seed(bought: false);

          expect(await viewModel.undoPantryAdd(added), PantryUndoOutcome.done);

          verifyNever(
            () => mockShoppingService.toggleItemBoughtIn(any(), any()),
          );
          verify(() => mockCheckoff.takeBack(testUserId, receipt)).called(1);
        },
      );

      test('after a switch to another list it takes back the pantry and '
          'un-ticks nothing', () async {
        // The open list holds a ticked row with the same id, so only the
        // list id tells the two apart.
        seed(bought: true, household: true);

        expect(await viewModel.undoPantryAdd(added), PantryUndoOutcome.done);

        verify(() => mockCheckoff.takeBack(testUserId, receipt)).called(1);
        verifyNever(() => mockShoppingService.toggleItemBoughtIn(any(), any()));
      });

      for (final (what, error, outcome) in [
        (
          'someone else changed the pantry row',
          const PantryRowChangedByOtherException() as Object,
          PantryUndoOutcome.changedByOther,
        ),
        (
          'the take-back fails',
          StateError('offline') as Object,
          PantryUndoOutcome.failed,
        ),
      ]) {
        test('when $what the tick stays and the answer is '
            '${outcome.name}', () async {
          seed(bought: true);
          when(
            () => mockCheckoff.takeBack(any(), any()),
          ).thenAnswer((_) async => throw error);

          expect(await viewModel.undoPantryAdd(added), outcome);

          verifyNever(
            () => mockShoppingService.toggleItemBoughtIn(any(), any()),
          );
        });
      }
    });
  });

  // BUT-948: multi-select bulk delete + undo. Intent: bulkRemoveItems removes
  // exactly the selected ids and reports success; restoreItems puts them back.
  group('Bulk multi-select delete (BUT-948)', () {
    test('bulkRemoveItems removes the selected ids in one write', () async {
      final ok = await viewModel.bulkRemoveItems({'a', 'b', 'c'});

      expect(ok, isTrue);
      verify(
        () => mockShoppingService.removeItemsFrom(testListId, ['a', 'b', 'c']),
      ).called(1);
    });

    test(
      'bulkRemoveItems denies (no removal) when the user cannot edit',
      () async {
        mockPermissionService.setPermissionState(
          currentUserId: testUserId,
          userDisplayName: 'Test User',
          isAuthenticated: true,
          defaultHasPermission: false,
        );

        final ok = await viewModel.bulkRemoveItems({'a', 'b'});

        expect(
          ok,
          isFalse,
          reason: 'permission gate must block bulk delete entirely',
        );
        verifyNever(() => mockShoppingService.removeItemsFrom(any(), any()));
      },
    );

    test('bulkRemoveItems returns false when the removal fails', () async {
      when(
        () => mockShoppingService.removeItemsFrom(any(), any()),
      ).thenAnswer((_) async => false);

      final ok = await viewModel.bulkRemoveItems({'a', 'b'});

      expect(
        ok,
        isFalse,
        reason:
            'a failure must be reported so the caller can skip offering an '
            'undo for rows that are still there',
      );
    });

    test('restoreItems puts the rows themselves back on their list', () async {
      final a = ShoppingListFactory.buildItem(id: 'a', name: 'Salt');
      final b = ShoppingListFactory.buildItem(id: 'b', name: 'Peppar');

      final ok = await viewModel.restoreItems('other-list', [a, b]);

      expect(ok, isTrue);
      verify(
        () => mockShoppingService.restoreItemsTo('other-list', [a, b]),
      ).called(1);
    });
  });

  // BUT-520: guards the BaseViewModel migration. The VM overrides error/hasError
  // to delegate to the shopping service, so a failure surfaces the service's
  // SPECIFIC message rather than BaseViewModel.executeAsync's generic fallback.
  // If the overrides were ever dropped, this would regress to a generic string.
  group('Error surfacing (BaseViewModel migration, BUT-520)', () {
    test('error and hasError delegate to the service, not base state', () {
      mockShoppingService.setShoppingState(
        lists: [testList],
        activeListId: testListId,
        isInitialized: true,
        currentUserId: testUserId,
        error: 'Kunde inte ladda inkopslistan',
      );

      expect(viewModel.hasError, isTrue);
      expect(viewModel.error, 'Kunde inte ladda inkopslistan');
    });

    test('no service error means the VM reports no error', () {
      expect(viewModel.hasError, isFalse);
      expect(viewModel.error, isNull);
    });

    // BUT-1628: _shoppingService OUTLIVES this ViewModel, so a late clearError()
    // cannot throw — the discriminating assertion is that the shared service is
    // never touched, i.e. a dead ViewModel can't wipe an error another live
    // listener is still showing. `returnsNormally` alone would be vacuous.
    test('clearError after dispose never reaches the shared service', () {
      final disposable = UnifiedShoppingViewModel();
      disposable.dispose();
      clearInteractions(mockShoppingService);

      disposable.clearError();

      verifyNever(() => mockShoppingService.clearError());
    });

    test(
      'a failed initialize rethrows and still surfaces the SERVICE error, not '
      "BaseViewModel's generic fallback",
      () async {
        // The dangerous quadrant: base executeAsync writes errorUnexpected to
        // its OWN _error and rethrows. Because the service records its own
        // specific error on init failure (as production does), the VM's
        // error/hasError overrides must shadow the generic base value. If the
        // overrides were dropped, viewModel.error would leak
        // AppLocale.current.errorUnexpected onto the shopping screen.
        mockShoppingService.setShoppingState(
          lists: [testList],
          activeListId: testListId,
          isInitialized: false,
          currentUserId: testUserId,
          error: 'Kunde inte initiera inkopslistan',
        );
        when(
          () => mockShoppingService.initialize(),
        ).thenThrow(Exception('init boom'));

        await expectLater(viewModel.initialize(), throwsA(isA<Exception>()));

        expect(viewModel.hasError, isTrue);
        expect(viewModel.error, 'Kunde inte initiera inkopslistan');
        expect(viewModel.error, isNot(AppLocale.current.errorUnexpected));
      },
    );
  });

  // BUT-1681 / BUT-1670: the "how do people fill their list?" funnel. All
  // three behaviours below shipped untested, which is why AC2 could pass
  // review while being unreachable in the real app.
  group('Add-source analytics (BUT-1681)', () {
    late List<(String, Map<String, Object>?)> loggedEvents;

    setUp(() {
      loggedEvents = [];
      final repo = _MockAnalyticsRepository();
      when(
        () => repo.logEvent(
          name: any(named: 'name'),
          parameters: any(named: 'parameters'),
        ),
      ).thenAnswer((invocation) async {
        loggedEvents.add((
          invocation.namedArguments[#name] as String,
          invocation.namedArguments[#parameters] as Map<String, Object>?,
        ));
      });
      final consent = _MockConsentServiceForAnalytics();
      when(() => consent.hasConsent(any())).thenAnswer((_) async => true);
      final analytics = _MockAnalyticsService();
      when(() => analytics.shopping).thenReturn(
        ShoppingEventsTracker(repository: repo)..setConsentService(consent),
      );

      final getIt = GetIt.instance;
      if (getIt.isRegistered<AnalyticsService>()) {
        getIt.unregister<AnalyticsService>();
      }
      getIt.registerSingleton<AnalyticsService>(analytics);
      // Belt and braces: `_analytics` is a LAZY `late final`, so it resolves on
      // first read rather than at construction and the outer VM would pick the
      // mock up anyway. Rebuilding keeps the group independent of whether an
      // earlier test in it happened to read the field first.
      viewModel.dispose();
      viewModel = UnifiedShoppingViewModel();
    });

    tearDown(() {
      final getIt = GetIt.instance;
      if (getIt.isRegistered<AnalyticsService>()) {
        getIt.unregister<AnalyticsService>();
      }
    });

    Iterable<(String, Map<String, Object>?)> eventsNamed(String name) =>
        loggedEvents.where((e) => e.$1 == name);

    test('a plain add is tagged manual', () async {
      await viewModel.addItem(name: 'Salt', amount: 1);
      await Future<void>.delayed(Duration.zero);

      final added = eventsNamed('shopping_list_item_added');
      expect(added, hasLength(1));
      expect(added.single.$2!['source'], 'manual');
    });

    test('un-checking an item logs no check event', () async {
      final bought = ShoppingListFactory.buildItem(
        id: 'bought-1',
        name: 'Mjolk',
        bought: true,
      );
      mockShoppingService.setShoppingState(
        lists: [
          ShoppingListFactory.build(
            id: testListId,
            name: 'Veckans inkop',
            ownerId: testUserId,
            items: [bought],
          ),
        ],
        personalLists: [
          ShoppingListFactory.build(
            id: testListId,
            name: 'Veckans inkop',
            ownerId: testUserId,
            items: [bought],
          ),
        ],
        activeListId: testListId,
        isInitialized: true,
        currentUserId: testUserId,
      );

      await viewModel.toggleItemBought('bought-1');
      await Future<void>.delayed(Duration.zero);

      expect(
        eventsNamed('shopping_list_item_checked'),
        isEmpty,
        reason:
            'toggle fires on unchecking too; counting that as a check-off '
            'inflated the metric and made the funnel unreadable',
      );
    });
  });

  // BUT-2137: the add-item dialog suggests the category the user once moved
  // an item to. This runs the real preferences module, loaded the way the
  // service loads it, so a passthrough that reads the wrong thing reddens.
  group('savedCategoryFor (BUT-2137)', () {
    setUp(() async {
      final repository = _MockCategoryPreferencesRepository();
      when(repository.getPreferences).thenAnswer(
        (_) async => CategoryPreferences(
          itemCategoryOverrides: const {'mjölk': ShoppingCategory.drinks},
        ),
      );
      final preferences = ShoppingCategoryPreferencesModule(
        repository: repository,
      );
      await preferences.load();
      when(
        () => mockShoppingService.categoryPreferences,
      ).thenReturn(preferences);
    });

    test('returns the saved category, whatever the casing', () {
      expect(
        viewModel.savedCategoryFor(' Mjölk '),
        ShoppingCategory.drinks,
      );
    });

    test('returns null for an item with nothing saved', () {
      expect(viewModel.savedCategoryFor('Kaffe'), isNull);
    });
  });

  // BUT-2489: with a store picked the arranged order belongs to the store;
  // with none it belongs to the list, as before. Real module, mocked repo.
  group('store category order (BUT-2489)', () {
    late _MockCategoryPreferencesRepository repository;
    late ShoppingCategoryPreferencesModule preferences;

    setUp(() async {
      repository = _MockCategoryPreferencesRepository();
      when(repository.getPreferences).thenAnswer((_) async => null);
      when(() => repository.savePreferences(any())).thenAnswer((_) async {});
      when(
        () => repository.saveListCategoryOrder(any()),
      ).thenAnswer((_) async {});
      when(
        () => repository.deleteListCategoryOrder(any()),
      ).thenAnswer((_) async {});
      preferences = ShoppingCategoryPreferencesModule(repository: repository);
      await preferences.load();
      when(
        () => mockShoppingService.categoryPreferences,
      ).thenReturn(preferences);
    });

    test(
      'saving with a store picked changes the store, not the list',
      () async {
        await viewModel.addStoreAndSelect('ICA');
        await viewModel.saveCategoryOrder([ShoppingCategory.dairy]);

        expect(viewModel.activeStore!.categoryOrder, [ShoppingCategory.dairy]);
        expect(viewModel.categoryOrder, [ShoppingCategory.dairy]);
        verifyNever(() => repository.saveListCategoryOrder(any()));
      },
    );

    test('saving with no store changes the list, not any store', () async {
      await viewModel.addStoreAndSelect('ICA');
      await viewModel.selectStore(null);
      await viewModel.saveCategoryOrder([ShoppingCategory.dairy]);

      verify(() => repository.saveListCategoryOrder(any())).called(1);
      expect(viewModel.shoppingStores.single.categoryOrder, isEmpty);
    });

    test('reset with a store picked clears the store order only', () async {
      await viewModel.addStoreAndSelect('ICA');
      await viewModel.saveCategoryOrder([ShoppingCategory.dairy]);
      await viewModel.resetListCategoryOrder();

      expect(viewModel.activeStore!.categoryOrder, isEmpty);
      verifyNever(() => repository.deleteListCategoryOrder(any()));
    });

    test('reset with no store removes the list order', () async {
      await viewModel.resetListCategoryOrder();

      verify(() => repository.deleteListCategoryOrder(testListId)).called(1);
    });

    test('a refused store name leaves the picked store as it was', () async {
      await viewModel.addStoreAndSelect('ICA');
      final picked = viewModel.activeStore!.id;

      expect(await viewModel.addStoreAndSelect('   '), isFalse);
      expect(viewModel.activeStore!.id, picked);
      expect(await viewModel.addStoreAndSelect('Willys'), isTrue);
      expect(viewModel.activeStore!.name, 'Willys');
    });

    test('picking and removing a store notifies listeners', () async {
      var notified = 0;
      viewModel.addListener(() => notified++);
      await viewModel.addStoreAndSelect('ICA');
      final afterAdd = notified;
      await viewModel.deleteStore(viewModel.activeStore!.id);

      expect(notified, greaterThan(afterAdd));
      expect(viewModel.activeStore, isNull);
      expect(viewModel.shoppingStores, isEmpty);
    });
  });

  // BUT-2489 slice 3: ticks made here with a store picked teach the store's
  // order; the habit comes back as one suggestion.
  group('order suggestion after ticking (BUT-2489)', () {
    late _MockCategoryPreferencesRepository repository;
    late ShoppingCategoryPreferencesModule preferences;
    late StoreOrderLearner learner;
    final meatItem = ShoppingListFactory.buildItem(
      id: 'meat-1',
      name: 'Fil\u00e9',
      category: ShoppingCategory.meat,
    );
    final dairyItem = ShoppingListFactory.buildItem(
      id: 'dairy-1',
      name: 'Mj\u00f6lk',
      category: ShoppingCategory.dairy,
    );
    final list = ShoppingListFactory.build(
      id: testListId,
      name: 'Veckans inkop',
      ownerId: testUserId,
      items: [meatItem, dairyItem],
    );

    // One shop: meat first, then dairy.
    Future<void> shop() async {
      await viewModel.uncheckAllItems();
      await viewModel.toggleItemBought(meatItem.id);
      await viewModel.toggleItemBought(dairyItem.id);
      await Future<void>.delayed(Duration.zero);
    }

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      learner = StoreOrderLearner(await SharedPreferences.getInstance());
      repository = _MockCategoryPreferencesRepository();
      when(repository.getPreferences).thenAnswer((_) async => null);
      when(() => repository.savePreferences(any())).thenAnswer((_) async {});
      preferences = ShoppingCategoryPreferencesModule(repository: repository);
      await preferences.load();
      when(
        () => mockShoppingService.categoryPreferences,
      ).thenReturn(preferences);
      mockShoppingService.setShoppingState(
        lists: [list],
        personalLists: [list],
        activeListId: testListId,
        isInitialized: true,
        currentUserId: testUserId,
      );
      when(
        () => mockShoppingService.uncheckAllItemsIn(any()),
      ).thenAnswer((_) async => true);
      viewModel.dispose();
      viewModel = UnifiedShoppingViewModel(orderLearner: learner);
    });

    test('ticks with no store picked teach nothing', () async {
      for (var i = 0; i < StoreOrderLearner.minTicks; i++) {
        await shop();
      }
      await viewModel.addStoreAndSelect('ICA');

      expect(viewModel.orderSuggestion, isNull);
    });

    test(
      'a habit the order does not follow is suggested, and Ja moves it',
      () async {
        await viewModel.addStoreAndSelect('ICA');
        for (var i = 0; i < StoreOrderLearner.minTicks; i++) {
          await shop();
        }

        final suggestion = viewModel.orderSuggestion!;
        expect(suggestion.first, ShoppingCategory.meat);
        expect(suggestion.second, ShoppingCategory.dairy);

        await viewModel.acceptOrderSuggestion();
        final order = viewModel.activeStore!.categoryOrder;
        expect(
          order.indexOf(ShoppingCategory.meat),
          order.indexOf(ShoppingCategory.dairy) - 1,
        );
        expect(viewModel.orderSuggestion, isNull);
      },
    );

    test('Ja that could not be saved keeps the question', () async {
      await viewModel.addStoreAndSelect('ICA');
      for (var i = 0; i < StoreOrderLearner.minTicks; i++) {
        await shop();
      }
      when(() => repository.savePreferences(any())).thenThrow(Exception('no'));

      expect(await viewModel.acceptOrderSuggestion(), isFalse);
      expect(viewModel.orderSuggestion, isNotNull);
    });

    test('a store that could not be removed keeps its habit', () async {
      await viewModel.addStoreAndSelect('ICA');
      for (var i = 0; i < StoreOrderLearner.minTicks; i++) {
        await shop();
      }
      when(() => repository.savePreferences(any())).thenThrow(Exception('no'));

      expect(await viewModel.deleteStore(viewModel.activeStore!.id), isFalse);
      expect(viewModel.orderSuggestion, isNotNull);
    });

    test('Nej asks nothing more until fresh evidence', () async {
      await viewModel.addStoreAndSelect('ICA');
      for (var i = 0; i < StoreOrderLearner.minTicks; i++) {
        await shop();
      }
      await viewModel.dismissOrderSuggestion();

      expect(viewModel.orderSuggestion, isNull);
      expect(viewModel.activeStore!.categoryOrder, isEmpty);
    });

    test('a removed store takes its habit with it', () async {
      await viewModel.addStoreAndSelect('ICA');
      for (var i = 0; i < StoreOrderLearner.minTicks; i++) {
        await shop();
      }
      final id = viewModel.activeStore!.id;
      final order = viewModel.categoryOrder;
      expect(learner.suggestionFor(id, order), isNotNull);

      await viewModel.deleteStore(id);

      expect(learner.suggestionFor(id, order), isNull);
    });

    test(
      'Ja forgets the pair, so a later reorder is not asked again',
      () async {
        await viewModel.addStoreAndSelect('ICA');
        for (var i = 0; i < StoreOrderLearner.minTicks; i++) {
          await shop();
        }
        await viewModel.acceptOrderSuggestion();
        await viewModel.saveCategoryOrder([
          ShoppingCategory.dairy,
          ShoppingCategory.meat,
        ]);

        expect(viewModel.orderSuggestion, isNull);
      },
    );

    test('clearing the bought items starts a new visit', () async {
      when(
        () => mockShoppingService.clearBoughtItemsIn(any()),
      ).thenAnswer((_) async => true);
      await viewModel.addStoreAndSelect('ICA');
      await viewModel.toggleItemBought(meatItem.id);
      await viewModel.clearBoughtItems();
      await viewModel.toggleItemBought(dairyItem.id);
      await Future<void>.delayed(Duration.zero);

      final stored = jsonDecode(
        (await SharedPreferences.getInstance()).getString(
          StoreOrderLearner.storageKey,
        )!,
      );
      expect(stored['stores'], isEmpty);
    });
  });

  // BUT-2402: the shopping tab tells a member what someone else changed on
  // the open shared list, the same notice the full-screen list shows.
  group('updated-by notice (BUT-2402)', () {
    // The factory stamps item ids from the millisecond clock, so items built
    // together collide; the diff keys on id.
    final shared =
        ShoppingListFactory.buildSharedList(
          id: 'shared-1',
          ownerId: 'other-user',
        ).copyWith(
          items: [
            ShoppingListFactory.buildItem(id: 'i1', name: 'Mjölk'),
            ShoppingListFactory.buildItem(id: 'i2', name: 'Bröd'),
          ],
        );

    void openShared(UnifiedShoppingList list) {
      mockShoppingService.setShoppingState(
        lists: [list],
        collaborativeLists: [list],
        activeListId: list.id,
        currentUserId: testUserId,
      );
    }

    Future<void> emitUpdate(UnifiedShoppingList list) async {
      openShared(list);
      mockShoppingService.emitState(ShoppingStateData(lists: [list]));
      await Future<void>.delayed(Duration.zero);
    }

    setUp(() {
      viewModel.dispose();
      openShared(shared);
      viewModel = UnifiedShoppingViewModel();
    });

    test('names the updater when another member changes the list', () async {
      await emitUpdate(
        shared.copyWith(
          lastActivityAt: DateTime(2026, 10, 18, 12),
          lastActivityByUserId: 'other-user',
          lastActivityByDisplayName: 'Bertil',
        ),
      );

      expect(
        viewModel.updatedByNotice,
        AppLocale.current.shoppingListUpdatedByNotice('Bertil'),
      );
    });

    test('stays silent for the user\'s own change', () async {
      await emitUpdate(
        shared.copyWith(
          lastActivityAt: DateTime(2026, 10, 18, 12),
          lastActivityByUserId: testUserId,
          lastActivityByDisplayName: 'Test User',
        ),
      );

      expect(viewModel.updatedByNotice, isNull);
    });

    test('stays silent on a personal list', () async {
      mockShoppingService.setShoppingState(
        lists: [testList],
        personalLists: [testList],
        activeListId: testListId,
        currentUserId: testUserId,
      );
      // Settle the baseline on the personal list, so only the list type can
      // keep the notice away (not the switch from the shared list).
      mockShoppingService.emitState(ShoppingStateData(lists: [testList]));
      await Future<void>.delayed(Duration.zero);
      await emitUpdate(
        testList.copyWith(
          lastActivityAt: DateTime(2026, 10, 18, 12),
          lastActivityByUserId: 'other-user',
          lastActivityByDisplayName: 'Bertil',
        ),
      );

      expect(viewModel.updatedByNotice, isNull);
    });

    test(
      'is cleared by dismiss and not raised again by the same update',
      () async {
        final updated = shared.copyWith(
          lastActivityAt: DateTime(2026, 10, 18, 12),
          lastActivityByUserId: 'other-user',
          lastActivityByDisplayName: 'Bertil',
        );
        await emitUpdate(updated);
        expect(viewModel.updatedByNotice, isNotNull);

        viewModel.dismissUpdatedByNotice();
        expect(viewModel.updatedByNotice, isNull);

        await emitUpdate(updated);
        expect(viewModel.updatedByNotice, isNull);
      },
    );

    test('a notice raised on one list is gone after switching list', () async {
      await emitUpdate(
        shared.copyWith(
          lastActivityAt: DateTime(2026, 10, 18, 12),
          lastActivityByUserId: 'other-user',
          lastActivityByDisplayName: 'Bertil',
        ),
      );
      expect(viewModel.updatedByNotice, isNotNull);

      final other = ShoppingListFactory.buildSharedList(
        id: 'shared-2',
        ownerId: 'other-user',
      );
      mockShoppingService.setShoppingState(
        lists: [shared, other],
        collaborativeLists: [shared, other],
        activeListId: other.id,
        currentUserId: testUserId,
      );
      mockShoppingService.emitState(ShoppingStateData(lists: [shared, other]));
      await Future<void>.delayed(Duration.zero);

      expect(viewModel.updatedByNotice, isNull);
    });

    test(
      'a notice raised on a shared list is gone on a personal list',
      () async {
        await emitUpdate(
          shared.copyWith(
            lastActivityAt: DateTime(2026, 10, 18, 12),
            lastActivityByUserId: 'other-user',
            lastActivityByDisplayName: 'Bertil',
          ),
        );
        expect(viewModel.updatedByNotice, isNotNull);

        mockShoppingService.setShoppingState(
          lists: [testList],
          personalLists: [testList],
          activeListId: testListId,
          currentUserId: testUserId,
        );
        mockShoppingService.emitState(ShoppingStateData(lists: [testList]));
        await Future<void>.delayed(Duration.zero);

        expect(viewModel.updatedByNotice, isNull);
      },
    );

    test('switching to another list is not an update', () async {
      final other =
          ShoppingListFactory.buildSharedList(
            id: 'shared-2',
            ownerId: 'other-user',
          ).copyWith(
            lastActivityAt: DateTime(2026, 10, 18, 12),
            lastActivityByUserId: 'other-user',
            lastActivityByDisplayName: 'Bertil',
          );
      mockShoppingService.setShoppingState(
        lists: [shared, other],
        collaborativeLists: [shared, other],
        activeListId: other.id,
        currentUserId: testUserId,
      );
      mockShoppingService.emitState(ShoppingStateData(lists: [shared, other]));
      await Future<void>.delayed(Duration.zero);

      expect(viewModel.updatedByNotice, isNull);
    });
  });

  group('Tar jag from the Inköp tab', () {
    // The shared list is deliberately not the active one.
    void share(UnifiedShoppingItem row) {
      final list = ShoppingListFactory.build(
        id: 'shared-1',
        type: ListType.collaborative,
        items: [row],
      );
      mockShoppingService.setShoppingState(
        lists: [testList, list],
        personalLists: [testList],
        collaborativeLists: [list],
        activeListId: testListId,
        currentUserId: testUserId,
      );
      when(
        () => mockShoppingService.updateCollaborativeItem(any(), any()),
      ).thenAnswer((_) async => true);
    }

    UnifiedShoppingItem written() =>
        verify(
              () => mockShoppingService.updateCollaborativeItem(
                'shared-1',
                captureAny(),
              ),
            ).captured.single
            as UnifiedShoppingItem;

    void expectNoWrite() => verifyNever(
      () => mockShoppingService.updateCollaborativeItem(any(), any()),
    );

    test('claims a free row on the list it is on', () async {
      share(testItem);

      final result = await viewModel.claimItem('item-1', listId: 'shared-1');

      expect(result.outcome, ClaimOutcome.claimed);
      expect(written().assignedToUserId, testUserId);
    });

    test('a claim the server did not take is an error', () async {
      share(testItem);
      when(
        () => mockShoppingService.updateCollaborativeItem(any(), any()),
      ).thenAnswer((_) async => false);

      final result = await viewModel.claimItem('item-1', listId: 'shared-1');

      expect(result.outcome, ClaimOutcome.error);
    });

    test('someone who may not edit writes nothing', () async {
      share(testItem);
      mockPermissionService.setPermissionState(
        currentUserId: testUserId,
        userDisplayName: 'Test User',
        isAuthenticated: true,
        defaultHasPermission: false,
      );

      final result = await viewModel.claimItem('item-1', listId: 'shared-1');

      expect(result.outcome, ClaimOutcome.denied);
      expectNoWrite();
    });

    test('leaves a row someone else holds alone', () async {
      share(testItem.assign(userId: 'other-user', displayName: 'Alex'));

      final result = await viewModel.claimItem('item-1', listId: 'shared-1');

      expect(result.outcome, ClaimOutcome.conflict);
      expect(result.conflictingDisplayName, 'Alex');
      expectNoWrite();
    });

    test('gives the own row back', () async {
      share(testItem.assign(userId: testUserId, displayName: 'Test User'));

      final result = await viewModel.unclaimItem('item-1', listId: 'shared-1');

      expect(result.outcome, ClaimOutcome.unclaimed);
      expect(written().assignedToUserId, isNull);
    });

    test('does not give back someone else\'s row', () async {
      share(testItem.assign(userId: 'other-user', displayName: 'Alex'));

      final result = await viewModel.unclaimItem('item-1', listId: 'shared-1');

      expect(result.outcome, ClaimOutcome.denied);
      expectNoWrite();
    });
  });
}
