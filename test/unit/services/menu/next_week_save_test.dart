/// "Ta med nästa vecka" without a household (BUT-2541): the save that puts a
/// marked dish in a week takes its mark off in the same batch, nothing else
/// does, and Ångra right after gives it back. The real week service over the
/// real week repositories on a fake Firestore.
library;

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/firebase/firebase_household_week_plan_repository.dart';
import 'package:butlery/repositories/firebase/firebase_weekly_menu_plan_repository.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/next_week_mark_store.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/repositories/week_plan_router.dart';
import 'package:butlery/services/menu/next_week_takes.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _MockUserService extends Mock implements UserService {}

class _FakeWeek extends Fake implements WeeklyMenuPlan {}

class _RefusingStore extends Mock
    implements WeeklyMenuPlanRepository, NextWeekMarkStore {}

/// The marks as the recipe list in memory holds them.
class _Marks implements NextWeekMarks {
  final Map<String, DateTime> at = {};

  @override
  DateTime? markedAt(String recipeId) => at[recipeId];

  @override
  void show(String recipeId, DateTime? value) =>
      value == null ? at.remove(recipeId) : at[recipeId] = value;
}

const _me = 'alice';
const _hid = 'hh1';
final _now = DateTime(2026, 12, 23, 18);
final _marked = DateTime(2026, 12, 23, 17);
final _nextMonday = DateTime(2026, 12, 28);

FakeAuthRepository _auth() => FakeAuthRepository()
  ..setAuthState(
    user: FakeUser(uid: _me),
    userId: _me,
    isAuthenticated: true,
  );

WeeklyMenuPlanEntry _dish(
  String recipeId, {
  String? id,
  DayOfWeek day = DayOfWeek.mon,
  String? owner,
}) => WeeklyMenuPlanEntry(
  id: id ?? 'e-$recipeId',
  day: day,
  slot: MealSlot.middag,
  recipeId: recipeId,
  recipeTitle: recipeId,
  recipeOwnerId: owner,
);

void main() {
  late FakeFirebaseFirestore firestore;
  late _Marks marks;
  late WeeklyMenuPlanService service;
  String? household;

  DocumentReference<Map<String, dynamic>> recipe(String id) =>
      firestore.collection('users').doc(_me).collection('recipes').doc(id);

  Future<Object?> storedMark(String id) async =>
      ((await recipe(id).get()).data()?['core'] as Map?)?['nextWeekAt'];

  Future<void> mark(String id) async {
    marks.at[id] = _marked;
    await recipe(id).set({
      'core': {
        'title': id,
        'nextWeekAt': Timestamp.fromDate(_marked),
        'updatedAt': Timestamp.fromDate(_marked),
      },
    });
  }

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(_FakeWeek());
    registerFallbackValue(<MealBoxTake>[]);
    registerFallbackValue(<String, DateTime?>{});
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  WeeklyMenuPlanService serviceOver(WeeklyMenuPlanRepository weeks) {
    final users = _MockUserService();
    when(() => users.currentUserProfile).thenReturn(
      UserProfile(
        uid: _me,
        displayName: 'Test',
        email: 't@example.com',
        joinedAt: DateTime(2026),
        lastActiveAt: DateTime(2026),
      ),
    );
    return WeeklyMenuPlanService(
      repository: weeks,
      userService: users,
      nextWeekMarks: marks,
    );
  }

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    marks = _Marks();
    household = null;
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: _me);
    await firestore.collection('households').doc(_hid).set({
      'memberUserIds': [_me, 'bob'],
    });
    service = serviceOver(
      WeekPlanRouter(
        personal: FirebaseWeeklyMenuPlanRepository(
          firestore: firestore,
          authRepository: _auth(),
        ),
        household: FirebaseHouseholdWeekPlanRepository(
          homeHouseholdFor: (_) => null,
          firestore: firestore,
          authRepository: _auth(),
        ),
        scope: HouseholdWeekScope(
          enabled: () => true,
          resolve: (_) async => household,
        ),
      ),
    );
  });

  Future<void> at(Future<void> Function() body) =>
      withClock(Clock.fixed(_now), body);

  /// The week read, then saved with [entries]. Returns what was saved.
  Future<WeeklyMenuPlan> place(
    DateTime week,
    List<WeeklyMenuPlanEntry> entries,
  ) async {
    final read = (await service.readWeek(week)).plan;
    final next = read.copyWith(entries: entries).nextRevision();
    await service.saveRevision(next, previous: read);
    return next;
  }

  test(
    'the week that takes the dish takes the mark with it',
    () => at(() async {
      await mark('soup');
      await mark('waits');
      final saved = await place(_nextMonday, [_dish('soup')]);

      expect(await storedMark('soup'), isNull);
      expect(marks.at.keys, ['waits']);
      expect(await storedMark('waits'), isNotNull);
      expect((await service.readWeek(_nextMonday)).plan.revId, saved.revId);
    }),
  );

  test(
    'a dish that stood in the week when it was marked keeps its mark, '
    'whatever else is saved',
    () => at(() async {
      await place(_now, [_dish('tonight', day: DayOfWeek.wed)]);
      await mark('tonight');

      await place(_now, [
        _dish('tonight', day: DayOfWeek.wed),
        _dish('other', day: DayOfWeek.fri),
      ]);
      // Moved, struck and put back: the entry keeps its id.
      await place(_now, [_dish('tonight', day: DayOfWeek.sat)]);
      await place(_now, const []);
      await place(_now, [_dish('tonight', day: DayOfWeek.wed)]);
      expect(await storedMark('tonight'), isNotNull);

      // Put in the next week, it has come along.
      await place(_nextMonday, [_dish('tonight', id: 'new')]);
      expect(await storedMark('tonight'), isNull);
    }),
  );

  test(
    'a save on a week this phone never read takes no mark',
    () => at(() async {
      await mark('soup');
      final unread = WeeklyMenuPlan.empty(
        userId: _me,
        date: _nextMonday,
      ).copyWith(entries: [_dish('soup')]);
      await service.saveRevision(unread.nextRevision().nextRevision());
      expect(await storedMark('soup'), isNotNull);
    }),
  );

  test(
    'Ångra right after gives the mark back with its date; a later removal '
    'does not',
    () => at(() async {
      await mark('soup');
      var week = await place(_nextMonday, [_dish('soup')]);
      week = week.copyWith(entries: const []).nextRevision();
      await service.saveRevision(week);
      expect(
        (await storedMark('soup') as Timestamp?)?.toDate(),
        _marked,
      );
      expect(marks.at['soup'], _marked);

      await place(_nextMonday, [_dish('soup', id: 'again')]);
      expect(await storedMark('soup'), isNull);
      await place(_nextMonday, [
        _dish('soup', id: 'again'),
        _dish('other', day: DayOfWeek.tue),
      ]);
      await place(_nextMonday, [_dish('other', day: DayOfWeek.tue)]);
      expect(await storedMark('soup'), isNull);
    }),
  );

  test(
    'a queued save takes the mark too',
    () => at(() async {
      await mark('soup');
      final read = (await service.readWeek(_nextMonday)).plan;
      await service.save(read.copyWith(entries: [_dish('soup')]));
      expect(await storedMark('soup'), isNull);
    }),
  );

  test(
    'a dish noted in a week that has ended keeps its mark',
    () => at(() async {
      await mark('soup');
      await place(DateTime(2026, 12, 14), [_dish('soup')]);
      expect(await storedMark('soup'), isNotNull);
    }),
  );

  test(
    'the household week takes my own mark, not one for another member\'s '
    'recipe',
    () => at(() async {
      household = _hid;
      await mark('mine');
      await mark('same-id');
      await place(_nextMonday, [
        _dish('mine', owner: _me),
        _dish('same-id', day: DayOfWeek.tue, owner: 'bob'),
      ]);
      expect(await storedMark('mine'), isNull);
      expect(await storedMark('same-id'), isNotNull);
    }),
  );

  test(
    'the household save tells which dishes it added',
    () => at(() async {
      household = _hid;
      await place(_nextMonday, [_dish('first', owner: 'bob')]);
      final heard = <SavedHouseholdWeek>[];
      final sub = service.savedHouseholdWeeks.listen(heard.add);
      await place(_nextMonday, [
        _dish('first', owner: 'bob'),
        _dish('second', day: DayOfWeek.tue, owner: 'bob'),
      ]);
      await pumpEventQueue();
      expect(heard.single.added.map((e) => e.recipeId), ['second']);
      await sub.cancel();
    }),
  );

  test(
    'a recipe that is gone does not hold the week back',
    () => at(() async {
      marks.at['gone'] = _marked;
      final saved = await place(_nextMonday, [_dish('gone')]);
      expect((await service.readWeek(_nextMonday)).plan.revId, saved.revId);
    }),
  );

  test(
    'a refused save leaves the mark, and the save made again takes '
    'it',
    () => at(() async {
      final store = _RefusingStore();
      final empty = WeeklyMenuPlan.empty(userId: _me, date: _nextMonday);
      final read = empty.nextRevision();
      final onServer = empty.nextRevision();
      when(
        () => store.fetchForWeek(
          userId: any(named: 'userId'),
          weekStart: any(named: 'weekStart'),
        ),
      ).thenAnswer((_) async => read);
      when(
        () => store.saveWithNextWeekMarks(any(), any(), any()),
      ).thenAnswer((_) async => throw WeekPlanConflictException(onServer));
      marks.at['soup'] = _marked;
      service = serviceOver(store);

      await expectLater(
        place(_nextMonday, [_dish('soup')]),
        throwsA(isA<WeekPlanConflictException>()),
      );
      expect(marks.at['soup'], _marked);

      when(
        () => store.saveWithNextWeekMarks(any(), any(), any()),
      ).thenAnswer((_) async {});
      // "Behåll min": built on the week the server answered with.
      await service.saveRevision(
        onServer.copyWith(entries: [_dish('soup')]).nextRevision(),
      );
      expect(marks.at, isEmpty);
    }),
  );

  test(
    'with no mark to take, the week is saved as before',
    () => at(() async {
      final store = _RefusingStore();
      when(
        () => store.fetchForWeek(
          userId: any(named: 'userId'),
          weekStart: any(named: 'weekStart'),
        ),
      ).thenAnswer((_) async => null);
      when(() => store.save(any())).thenAnswer((_) async {});
      service = serviceOver(store);
      await place(_nextMonday, [_dish('soup')]);
      verify(() => store.save(any())).called(1);
      verifyNever(() => store.saveWithNextWeekMarks(any(), any(), any()));
    }),
  );
}
