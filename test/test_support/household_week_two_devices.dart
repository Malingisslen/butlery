/// Two phones of one household over ONE in-memory Firestore, each running the
/// week menu's real stack: FirebaseHouseholdWeekPlanRepository, the router,
/// WeeklyMenuPlanService, HouseholdWeekLiveService and WeeklyMenuPlanViewModel
/// with its WeekConflictManager. Nothing above Firestore is faked.
///
/// fake_cloud_firestore cannot run `firestore.rules` (its rules engine has no
/// `resource`, `request.resource` or `get()`), so a save was never refused and
/// the second of two concurrent saves would silently overwrite the first.
/// [HouseholdWeekEdge] stands where the rules stand, at the Firestore
/// boundary, and applies the one rule the conflict path depends on (the
/// `households/{hid}/weeks/{weekKey}` update rule: new `revId`, `baseRevId`
/// equal to the stored `revId`, `createdAt` unchanged, contributors only
/// grow). A refusal is the `permission-denied` FirebaseException the real
/// server sends. It also counts what Firestore would bill.
library;

// ignore_for_file: subtype_of_sealed_class

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/firebase/firebase_auth_repository.dart';
import 'package:butlery/repositories/firebase/firebase_household_week_plan_repository.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/week_plan_router.dart';
import 'package:butlery/services/menu/household_week_live_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../helpers/fake_menu_wish_profile.dart';
import '../infrastructure/di/test_service_locator.dart';
import '../infrastructure/factories/mock_factory.dart';
import '../infrastructure/factories/user_profile_factory.dart';
import '../views/flows/veckomeny_flow_harness.dart' show MemoryPlanRepository;
import '../widget/menu/household_week_harness.dart'
    show MockRecipes, MockShopping;

const hhHouseholdId = 'hh1';

/// The signed-in check every service read makes (`BaseService`), answered
/// from the test locator.
Future<void> registerSignedInLocator() async {
  SharedPreferences.setMockInitialValues({});
  await TestServiceLocator.initialize();
  prod.ServiceLocator.initialize(DIContainer());
  TestServiceLocator.registerMock<AuthRepository>(
    MockFactory.createAuthRepository(isAuthenticated: true, userId: 'phone'),
  );
}

Future<void> resetSignedInLocator() async {
  await TestServiceLocator.reset();
  prod.ServiceLocator.reset();
}

/// A Wednesday of ISO week 50, 2026.
final hhWednesday = DateTime(2026, 12, 9, 12);
final hhWeekStart = IsoWeekUtils.weekStartOf(hhWednesday);

class _NoTrace extends Fake implements Trace {
  @override
  Future<void> stop() async {}
}

/// What one phone sent to, and was sent by, Firestore.
class EdgeCounts {
  /// `get`s of a household week that went to the server.
  int weekGets = 0;

  /// Documents the week listener was sent: one billed read each.
  int listenerDocs = 0;

  /// `get`s of the household document, asked for the cache first.
  int householdCacheGets = 0;

  /// `get`s of the household document that went to the server.
  int householdServerGets = 0;

  /// Week saves that reached the rules, refused ones included.
  int writes = 0;

  /// Of those, the ones the rules refused.
  int refused = 0;

  /// Reads that reach the server in a way Firestore bills.
  int get billed => weekGets + listenerDocs + householdServerGets;
}

/// The Firestore one phone sees, with the household week rule in front of
/// the shared [server].
class HouseholdWeekEdge implements FirebaseFirestore {
  HouseholdWeekEdge(this.server);

  final FakeFirebaseFirestore server;
  final EdgeCounts counts = EdgeCounts();

  Completer<void>? _gate;
  Completer<void>? _held;
  bool _atGate = false;

  /// Holds this phone's next week write before the rules judge it, as a slow
  /// network does, so the other phone's save can land first.
  void holdNextWrite() => _gate = Completer<void>();

  /// A write is waiting at the gate.
  bool get writeIsHeld => _atGate;

  void releaseHeldWrite() => _held?.complete();

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) {
    final inner = server.collection(path);
    return path == FirestoreCollections.households
        ? _Households(this, inner)
        : inner;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not on the edge');
}

class _Households implements CollectionReference<Map<String, dynamic>> {
  _Households(this.edge, this.inner);
  final HouseholdWeekEdge edge;
  final CollectionReference<Map<String, dynamic>> inner;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      _Household(edge, inner.doc(path));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not on the edge');
}

class _Household implements DocumentReference<Map<String, dynamic>> {
  _Household(this.edge, this.inner);
  final HouseholdWeekEdge edge;
  final DocumentReference<Map<String, dynamic>> inner;

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? options]) {
    if (options?.source == Source.cache) {
      edge.counts.householdCacheGets++;
    } else {
      edge.counts.householdServerGets++;
    }
    return inner.get(options);
  }

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      path == FirestoreCollections.householdWeeks
      ? _Weeks(edge, inner.collection(path))
      : inner.collection(path);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not on the edge');
}

class _Weeks implements CollectionReference<Map<String, dynamic>> {
  _Weeks(this.edge, this.inner);
  final HouseholdWeekEdge edge;
  final CollectionReference<Map<String, dynamic>> inner;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      _Week(edge, inner.doc(path));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not on the edge');
}

class _Week implements DocumentReference<Map<String, dynamic>> {
  _Week(this.edge, this.inner);
  final HouseholdWeekEdge edge;
  final DocumentReference<Map<String, dynamic>> inner;

  @override
  String get id => inner.id;

  @override
  String get path => inner.path;

  @override
  CollectionReference<Map<String, dynamic>> get parent => inner.parent;

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? options]) {
    edge.counts.weekGets++;
    return inner.get(options);
  }

  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => inner
      .snapshots(
        includeMetadataChanges: includeMetadataChanges,
        source: source,
      )
      .map((s) {
        edge.counts.listenerDocs++;
        return s;
      });

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    final gate = edge._gate;
    if (gate != null) {
      edge._gate = null;
      edge._held = gate;
      edge._atGate = true;
      await gate.future;
      edge._atGate = false;
    }
    edge.counts.writes++;
    final stored = await inner.get();
    if (stored.exists && !_updateAllowed(stored.data()!, data)) {
      edge.counts.refused++;
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Missing or insufficient permissions.',
      );
    }
    return inner.set(data, options);
  }

  static bool _updateAllowed(
    Map<String, dynamic> stored,
    Map<String, dynamic> data,
  ) {
    final storedContributors = (stored['contributorUserIds'] as List?) ?? [];
    final contributors = (data['contributorUserIds'] as List?) ?? [];
    return data['revId'] != stored['revId'] &&
        data['baseRevId'] == stored['revId'] &&
        data['createdAt'] == stored['createdAt'] &&
        storedContributors.every(contributors.contains);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not on the edge');
}

/// A household of [uids] with its household document in [server].
Future<FakeFirebaseFirestore> householdServer(List<String> uids) async {
  final server = FakeFirebaseFirestore();
  await server
      .collection(FirestoreCollections.households)
      .doc(hhHouseholdId)
      .set({
        'memberUserIds': uids,
      });
  return server;
}

/// Stores [entries] as week 50 of the household at revision `r0`.
Future<WeeklyMenuPlan> seedHouseholdWeek(
  FakeFirebaseFirestore server,
  List<WeeklyMenuPlanEntry> entries, {
  List<String> contributors = const [],
}) async {
  final plan = WeeklyMenuPlan(
    id: HouseholdWeekId.of(hhHouseholdId, hhWeekStart),
    userId: hhHouseholdId,
    weekStartDate: hhWeekStart,
    entries: entries,
    createdAt: DateTime(2026, 12, 1),
    updatedAt: DateTime(2026, 12, 1),
    householdId: hhHouseholdId,
    revId: 'r0',
    contributorUserIds: contributors,
  );
  await server
      .collection(FirestoreCollections.households)
      .doc(hhHouseholdId)
      .collection(FirestoreCollections.householdWeeks)
      .doc(IsoWeekUtils.weekKeyOf(hhWeekStart))
      .set(plan.toFirestore()..remove('variants'));
  return plan;
}

/// The week as it stands in [server].
Future<WeeklyMenuPlan> storedHouseholdWeek(FakeFirebaseFirestore server) async {
  final doc = await server
      .collection(FirestoreCollections.households)
      .doc(hhHouseholdId)
      .collection(FirestoreCollections.householdWeeks)
      .doc(IsoWeekUtils.weekKeyOf(hhWeekStart))
      .get();
  return WeeklyMenuPlan.fromMap(
    HouseholdWeekId.of(hhHouseholdId, hhWeekStart),
    doc.data()!,
  );
}

/// One phone, signed in as [uid].
class HouseholdWeekDevice {
  HouseholdWeekDevice._({
    required this.uid,
    required this.edge,
    required this.repository,
    required this.personal,
    required this.service,
    required this.live,
    required this.vm,
  });

  /// [householdWeek] false leaves the household week flag off, so the same
  /// stack reads and writes the person's own week (in [personal]).
  factory HouseholdWeekDevice.on(
    FakeFirebaseFirestore server, {
    required String uid,
    bool householdWeek = true,
  }) {
    final edge = HouseholdWeekEdge(server);
    final repository = FirebaseHouseholdWeekPlanRepository(
      homeHouseholdFor: (_) => null,
      firestore: edge,
      authRepository: FirebaseAuthRepository(
        firebaseAuth: MockFirebaseAuth(
          mockUser: MockUser(uid: uid),
          signedIn: true,
        ),
      ),
    );
    final personal = MemoryPlanRepository();
    final router = WeekPlanRouter(
      personal: personal,
      household: repository,
      scope: HouseholdWeekScope(
        enabled: () => householdWeek,
        resolve: (_) async => hhHouseholdId,
      ),
      householdWatcher: repository.live,
    );
    final profile = FakeMenuWishProfile(
      base: UserProfileFactory.build(uid: uid),
    );
    final service = WeeklyMenuPlanService(
      repository: router,
      userService: profile,
    );
    final live = HouseholdWeekLiveService(
      watcher: router,
      currentUserId: () => uid,
      startTrace: (_) async => _NoTrace(),
      logEvent: (_, _) {},
      observeLifecycle: false,
    );
    final recipes = MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenReturn(null);
    final vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: MockShopping(),
      householdLive: live,
      readDislikes: () async => {},
    );
    return HouseholdWeekDevice._(
      uid: uid,
      edge: edge,
      repository: repository,
      personal: personal,
      service: service,
      live: live,
      vm: vm,
    );
  }

  final String uid;
  final HouseholdWeekEdge edge;
  final FirebaseHouseholdWeekPlanRepository repository;

  /// The person's own weeks, read when the household week is off.
  final MemoryPlanRepository personal;
  final WeeklyMenuPlanService service;
  final HouseholdWeekLiveService live;
  final WeeklyMenuPlanViewModel vm;

  EdgeCounts get counts => edge.counts;

  void dispose() => vm.dispose();
}

/// Pumps until [future] completes: fake_cloud_firestore and the week
/// listener's timers run on the test clock.
Future<T> driveFuture<T>(WidgetTester tester, Future<T> future) async {
  var done = false;
  Object? error;
  StackTrace? stack;
  T? value;
  future.then<void>(
    (v) {
      value = v;
      done = true;
    },
    onError: (Object e, StackTrace s) {
      error = e;
      stack = s;
      done = true;
    },
  );
  await pumpUntil(tester, () => done);
  if (error != null) Error.throwWithStackTrace(error!, stack!);
  return value as T;
}

Future<void> pumpUntil(WidgetTester tester, bool Function() condition) async {
  for (var i = 0; !condition(); i++) {
    expect(i, lessThan(400), reason: 'it never happened');
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> pumpIdle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// [first] is made on [held]'s phone and kept on its way to the server while
/// [second], made on the other phone, lands first: two saves built on one
/// revision, as the rules see them. Then [held]'s save is let through, is
/// refused, and the conflict path runs.
Future<void> concurrentEdits(
  WidgetTester tester, {
  required HouseholdWeekDevice held,
  required Future<bool> Function() first,
  required Future<bool> Function() second,
}) async {
  held.edge.holdNextWrite();
  final heldSave = first();
  await pumpUntil(tester, () => held.edge.writeIsHeld);
  await driveFuture(tester, second());
  await pumpIdle(tester);
  held.edge.releaseHeldWrite();
  await driveFuture(tester, heldSave);
  await pumpIdle(tester);
}
