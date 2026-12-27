/// BUT-2561 del 1c: a menu poll closed in a household's chat lands its winner
/// in the household's week, not the group's. Split from
/// `messaging_service_close_poll_test.dart`, whose setup it follows.
library;

import 'package:clock/clock.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/attribution_from_locator.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/group_weekly_menu_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/messaging/conversation.dart';
import 'package:butlery/models/messaging/message.dart';
import 'package:butlery/models/messaging/poll.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/messaging_repository.dart';
import 'package:butlery/services/menu/group_weekly_menu_plan_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/messaging/household_poll_resolution.dart';
import 'package:butlery/services/messaging/message_reactions_service.dart';
import 'package:butlery/services/messaging_service.dart';
import 'package:butlery/services/notifications/notification_service.dart';
import 'package:butlery/services/social/blocking/blocked_user_filter.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/repositories/interfaces/chat_group_repository.dart';

import '../../../test_support/party_fixtures.dart';

class _MockNotificationService extends Mock implements NotificationService {}

class _MockMessagingRepo extends Mock implements MessagingRepository {}

class _MockChatGroupRepo extends Mock implements ChatGroupRepository {}

class _MockAuthRepo extends Mock implements AuthRepository {}

class _MockReactionsService extends Mock implements MessageReactionsService {}

class _MockPlanService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _MockGroupPlanService extends Mock
    implements GroupWeeklyMenuPlanService {}

class _MockRecipeService extends Mock implements UnifiedRecipeService {}

class _MockBlockedUserFilter extends Mock implements BlockedUserFilter {}

class _FakeUser extends Fake implements User {
  @override
  final String uid;
  @override
  final String? displayName;
  _FakeUser(this.uid, {this.displayName});
}

const _creator = 'user-creator';
const _convId = 'conv-household-1';
const _messageId = 'msg-poll-1';
const _hid = 'hh1';

Recipe _recipe(String id) => Recipe(
  core: RecipeCore(
    id: id,
    title: 'Tacos',
    description: '',
    ingredients: const ['x'],
    instructions: const ['y'],
    mealType: 'Middag',
  ),
  type: RecipeType.personal,
);

Conversation _group(List<String> participants, {String? householdId = _hid}) =>
    Conversation(
      id: _convId,
      participantIds: participants,
      participantDisplayNames: {for (final p in participants) p: p},
      participantAvatarUrls: {for (final p in participants) p: null},
      isGroup: true,
      title: 'Hemma',
      householdId: householdId,
      createdAt: clock.now(),
      updatedAt: clock.now(),
      lastReadTimestamps: const {},
      metadata: const {},
    );

Message _pollMessage(Poll poll) => Message(
  id: _messageId,
  conversationId: _convId,
  senderId: poll.creatorId,
  senderDisplayName: 'Creator',
  content: poll.question,
  type: MessageType.poll,
  status: MessageStatus.sent,
  sentAt: clock.now(),
  metadata: {'poll': poll.toMap()},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockMessagingRepo messagingRepo;
  late _MockAuthRepo authRepo;
  late _MockPlanService planService;
  late _MockGroupPlanService groupPlanService;
  late _MockRecipeService recipeService;
  late _MockBlockedUserFilter blockFilter;
  HouseholdPollTarget? target;
  late List<String> householdIdAsked;
  late List<String> membersAsked;

  /// What the closer's week scope answers, and the household's members.
  String? scopeAnswer;
  late bool closerIsAdult;
  Set<String>? members;
  late WeeklyMenuPlanRead householdRead;

  setUpAll(() {
    registerFallbackValue(_recipe('fallback'));
    registerFallbackValue(
      WeeklyMenuPlan.emptyHousehold(householdId: _hid, date: clock.now()),
    );
    registerFallbackValue(
      GroupWeeklyMenuPlan.empty(
        groupId: _convId,
        creatorId: _creator,
        date: clock.now(),
      ),
    );
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
    registerFallbackValue(clock.now());
  });

  MessagingService buildService() => MessagingService(
    attribution: attributionSourceFromLocator(),
    messagingRepository: messagingRepo,
    chatGroupRepository: _MockChatGroupRepo(),
    authRepository: authRepo,
    reactionsService: _MockReactionsService(),
    getNotificationService: _MockNotificationService.new,
    blockFilter: () => blockFilter,
    weeklyPlanService: () => planService,
    groupPlanService: () => groupPlanService,
    recipeService: () => recipeService,
    householdTarget: () => target,
  );

  Poll poll({List<String> voters = const ['user-2', 'user-3']}) => Poll(
    id: 'poll-1',
    question: 'Vad ska vi äta?',
    creatorId: _creator,
    createdAt: clock.now(),
    options: [
      PollOption(
        id: 'opt-1',
        text: 'Tacos',
        voterIds: voters,
        recipeId: 'recipe-winner',
      ),
    ],
  );

  void stubConversation(Conversation conversation, {Poll? p}) {
    when(
      () => messagingRepo.getConversation(_convId),
    ).thenAnswer((_) async => conversation);
    when(
      () => messagingRepo.getMessage(_messageId),
    ).thenAnswer((_) async => _pollMessage(p ?? poll()));
  }

  void verifyPollStayedOpen() => verifyNever(
    () => messagingRepo.closePoll(
      messageId: any(named: 'messageId'),
      closerId: any(named: 'closerId'),
    ),
  );

  void verifyGroupWeekWritten() {
    verify(
      () => groupPlanService.save(
        plan: any(named: 'plan'),
        actorId: _creator,
      ),
    ).called(1);
    verifyNever(() => planService.save(any()));
  }

  setUp(() async {
    messagingRepo = _MockMessagingRepo();
    authRepo = _MockAuthRepo();
    planService = _MockPlanService();
    groupPlanService = _MockGroupPlanService();
    recipeService = _MockRecipeService();
    blockFilter = _MockBlockedUserFilter();
    householdIdAsked = [];
    membersAsked = [];
    scopeAnswer = _hid;
    closerIsAdult = true;
    members = {_creator, 'user-2', 'user-3', 'user-5'};
    householdRead = WeeklyMenuPlanRead(
      plan: WeeklyMenuPlan.emptyHousehold(
        householdId: _hid,
        date: clock.now(),
      ),
      readFailed: false,
    );
    target = HouseholdPollTarget(
      householdIdFor: (uid) async {
        householdIdAsked.add(uid);
        return scopeAnswer;
      },
      membersOf: (hid) async {
        membersAsked.add(hid);
        return members;
      },
      closerIsAdult: () => closerIsAdult,
    );

    final getIt = GetIt.instance;
    await getIt.reset();
    ServiceLocator.initialize(DIContainer());

    when(() => blockFilter.requireBlockedIds()).thenAnswer((_) async => {});
    when(() => blockFilter.requireBlockedByIds()).thenAnswer((_) async => {});
    when(() => authRepo.currentUserId).thenReturn(_creator);
    when(
      () => authRepo.currentUser,
    ).thenReturn(_FakeUser(_creator, displayName: 'Creator'));
    when(
      () => messagingRepo.closePoll(
        messageId: any(named: 'messageId'),
        closerId: any(named: 'closerId'),
      ),
    ).thenAnswer((_) async => true);
    when(() => recipeService.recipes).thenReturn([_recipe('recipe-winner')]);

    when(
      () => planService.readWeek(any()),
    ).thenAnswer((_) async => householdRead);
    // A real new entry, so the household path has something to stamp.
    when(
      () => planService.addEntry(
        plan: any(named: 'plan'),
        day: any(named: 'day'),
        slot: any(named: 'slot'),
        recipe: any(named: 'recipe'),
      ),
    ).thenAnswer((inv) {
      final plan = inv.namedArguments[#plan] as WeeklyMenuPlan;
      return plan.copyWith(
        entries: [
          ...plan.entries,
          WeeklyMenuPlanEntry.create(
            day: inv.namedArguments[#day] as DayOfWeek,
            slot: inv.namedArguments[#slot] as MealSlot,
            recipeId: 'recipe-winner',
            recipeTitle: 'Tacos',
          ),
        ],
      );
    });
    when(() => planService.save(any())).thenAnswer((_) async {});

    when(
      () => groupPlanService.readOrBuildWeek(
        groupId: any(named: 'groupId'),
        creatorId: any(named: 'creatorId'),
        date: any(named: 'date'),
        initialParticipants: any(named: 'initialParticipants'),
      ),
    ).thenAnswer(
      (inv) async => GroupWeeklyMenuPlanRead(
        plan: GroupWeeklyMenuPlan.empty(
          groupId: inv.namedArguments[#groupId] as String,
          creatorId: inv.namedArguments[#creatorId] as String,
          date: inv.namedArguments[#date] as DateTime,
        ),
        readFailed: false,
      ),
    );
    when(
      () => groupPlanService.addEntry(
        plan: any(named: 'plan'),
        actorId: any(named: 'actorId'),
        day: any(named: 'day'),
        slot: any(named: 'slot'),
        recipe: any(named: 'recipe'),
        proposedBy: any(named: 'proposedBy'),
        votedInBy: any(named: 'votedInBy'),
      ),
    ).thenAnswer((inv) => inv.namedArguments[#plan] as GroupWeeklyMenuPlan);
    when(
      () => groupPlanService.save(
        plan: any(named: 'plan'),
        actorId: any(named: 'actorId'),
      ),
    ).thenAnswer((_) async {});
  });

  tearDown(() async {
    ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  group('a household chat whose closer plans in the same household', () {
    test(
      'the winner goes to the household week, never the group week',
      () async {
        stubConversation(_group([_creator, 'user-2', 'user-3']));

        await buildService().closePoll(messageId: _messageId);

        verify(() => planService.readWeek(any())).called(1);
        final saved =
            verify(() => planService.save(captureAny())).captured.single
                as WeeklyMenuPlan;
        expect(saved.householdId, _hid);
        expect(saved.entries.single.recipeId, 'recipe-winner');
        expect(saved.entries.single.proposedBy, _creator);
        expect(saved.entries.single.votedInBy, ['user-2', 'user-3']);
        verify(
          () => messagingRepo.closePoll(
            messageId: _messageId,
            closerId: _creator,
          ),
        ).called(1);
        verifyNever(
          () => groupPlanService.readOrBuildWeek(
            groupId: any(named: 'groupId'),
            creatorId: any(named: 'creatorId'),
            date: any(named: 'date'),
            initialParticipants: any(named: 'initialParticipants'),
          ),
        );
        verifyNever(
          () => groupPlanService.save(
            plan: any(named: 'plan'),
            actorId: any(named: 'actorId'),
          ),
        );
        expect(householdIdAsked, [_creator]);
        expect(membersAsked, [_hid]);
      },
    );

    test(
      'a voter who is not a household member is not written as one',
      () async {
        // `outsider` voted but is no member; `user-5` is a member who is not in
        // the chat and voted, which stays.
        stubConversation(
          _group([_creator, 'user-2']),
          p: poll(voters: const ['user-2', 'outsider', 'user-5']),
        );

        await buildService().closePoll(messageId: _messageId);

        final saved =
            verify(() => planService.save(captureAny())).captured.single
                as WeeklyMenuPlan;
        expect(saved.entries.single.votedInBy, ['user-2', 'user-5']);
      },
    );

    test('a teen closer closes the poll, writes no week and is told an adult '
        'adds the winner (H-23)', () async {
      closerIsAdult = false;
      stubConversation(_group([_creator, 'user-2', 'user-3']));

      await expectLater(
        buildService().closePoll(messageId: _messageId),
        throwsA(isA<PollWinnerLeftForAdultException>()),
      );

      verify(
        () =>
            messagingRepo.closePoll(messageId: _messageId, closerId: _creator),
      ).called(1);
      verifyNever(() => planService.readWeek(any()));
      verifyNever(() => planService.save(any()));
      verifyNever(
        () => groupPlanService.save(
          plan: any(named: 'plan'),
          actorId: any(named: 'actorId'),
        ),
      );
    });
  });

  group('the group week takes the winner when the chat is not the closer\'s '
      'household week', () {
    test('with no household target wired at all', () async {
      target = null;
      stubConversation(_group([_creator, 'user-2']));

      await buildService().closePoll(messageId: _messageId);

      verifyGroupWeekWritten();
      verifyNever(() => planService.readWeek(any()));
    });

    test('with the feature flag off (the scope answers null)', () async {
      scopeAnswer = null;
      stubConversation(_group([_creator, 'user-2']));

      await buildService().closePoll(messageId: _messageId);

      verifyGroupWeekWritten();
      verifyNever(() => planService.readWeek(any()));
    });

    test('when the closer\'s scope names another household', () async {
      scopeAnswer = 'hh-other';
      stubConversation(_group([_creator, 'user-2']));

      await buildService().closePoll(messageId: _messageId);

      verifyGroupWeekWritten();
      verifyNever(() => planService.readWeek(any()));
      expect(membersAsked, isEmpty);
    });

    test('when a participant is not a member of the household', () async {
      members = {_creator, 'user-2'};
      stubConversation(_group([_creator, 'user-2', 'user-stranger']));

      await buildService().closePoll(messageId: _messageId);

      verifyGroupWeekWritten();
      verifyNever(() => planService.readWeek(any()));
      expect(membersAsked, [_hid]);
    });

    test('when a teen closes a chat with someone outside the household '
        '(H-23: the adult check only applies to a household week)', () async {
      closerIsAdult = false;
      members = {_creator, 'user-2'};
      stubConversation(_group([_creator, 'user-2', 'user-3']));

      await buildService().closePoll(messageId: _messageId);

      verifyGroupWeekWritten();
      verifyNever(() => planService.readWeek(any()));
    });

    test('when the household cannot be found', () async {
      members = null;
      stubConversation(_group([_creator, 'user-2']));

      await buildService().closePoll(messageId: _messageId);

      verifyGroupWeekWritten();
    });

    test('when the chat carries no household link, the scope is not even '
        'asked', () async {
      stubConversation(_group([_creator, 'user-2'], householdId: null));

      await buildService().closePoll(messageId: _messageId);

      verifyGroupWeekWritten();
      expect(householdIdAsked, isEmpty);
    });
  });

  // V-297. The winner in these tests has never been checked for nuts.
  group('a nut-free party in the household week', () {
    void parties(Set<DayOfWeek> days) => householdRead = WeeklyMenuPlanRead(
      plan: partyWeek(
        householdId: _hid,
        parties: {for (final d in days) d: nutFree},
      ),
      readFailed: false,
    );

    /// Thursday of the fixtures' week.
    Future<void> close(Matcher outcome) => withClock(
      Clock.fixed(DateTime(2099, 1, 8, 18)),
      () async {
        stubConversation(_group([_creator, 'user-2']));
        await expectLater(
          buildService().closePoll(messageId: _messageId),
          throwsA(outcome),
        );
        verify(
          () => messagingRepo.closePoll(
            messageId: _messageId,
            closerId: _creator,
          ),
        ).called(1);
        verify(() => planService.readWeek(any())).called(1);
      },
    );

    test('the winner goes to the evening after it, with its voters, and the '
        'closer is told which', () async {
      parties({DayOfWeek.thu});

      await close(
        isA<PollWinnerMovedException>().having(
          (e) => e.day,
          'day',
          DayOfWeek.fri,
        ),
      );

      final saved =
          verify(() => planService.save(captureAny())).captured.single
              as WeeklyMenuPlan;
      final winner = saved.entries.single;
      expect((winner.day, winner.slot), (DayOfWeek.fri, MealSlot.middag));
      expect(winner.proposedBy, _creator);
      expect(winner.votedInBy, ['user-2', 'user-3']);
      expect(saved.needsOn(DayOfWeek.thu), nutFree);
    });

    /// What reached the error log.
    List<String> errors() {
      final logged = <String>[];
      AppLogger.configureAnalytics((code, type, action, _) async {
        logged.add('$code $type $action');
      });
      addTearDown(
        () => AppLogger.configureAnalytics((_, _, _, _) async {}),
      );
      return logged;
    }

    const allLeft = {
      DayOfWeek.thu,
      DayOfWeek.fri,
      DayOfWeek.sat,
      DayOfWeek.sun,
    };

    test('with parties the rest of the week the poll closes, nothing is '
        'written, and it is no error', () async {
      parties(allLeft);
      final logged = errors();

      await close(isA<PollWinnerNoPlaceException>());

      verifyNever(() => planService.save(any()));
      await pumpEventQueue();
      expect(logged, isEmpty);
    });

    test('a save that fails is still an error', () async {
      parties({DayOfWeek.thu});
      when(() => planService.save(any())).thenThrow(StateError('refused'));
      final logged = errors();

      await close(isA<PollClosedWithoutPlanException>());

      await pumpEventQueue();
      expect(logged, isNotEmpty);
    });
  });

  group('the household path refuses before the one-way close', () {
    test(
      'an unread household week leaves the poll open and writes nothing',
      () async {
        householdRead = WeeklyMenuPlanRead(
          plan: householdRead.plan,
          readFailed: true,
        );
        stubConversation(_group([_creator, 'user-2']));

        await expectLater(
          buildService().closePoll(messageId: _messageId),
          throwsA(isA<StateError>()),
        );

        verifyPollStayedOpen();
        verifyNever(() => planService.save(any()));
        verifyNever(
          () => groupPlanService.save(
            plan: any(named: 'plan'),
            actorId: any(named: 'actorId'),
          ),
        );
      },
    );

    test(
      'a week read that is another household\'s leaves the poll open',
      () async {
        householdRead = WeeklyMenuPlanRead(
          plan: WeeklyMenuPlan.emptyHousehold(
            householdId: 'hh-other',
            date: clock.now(),
          ),
          readFailed: false,
        );
        stubConversation(_group([_creator, 'user-2']));

        await expectLater(
          buildService().closePoll(messageId: _messageId),
          throwsA(isA<StateError>()),
        );

        verifyPollStayedOpen();
        verifyNever(() => planService.save(any()));
      },
    );

    test('a personal week (no householdId) is refused the same way', () async {
      householdRead = WeeklyMenuPlanRead(
        plan: WeeklyMenuPlan.empty(userId: _creator, date: clock.now()),
        readFailed: false,
      );
      stubConversation(_group([_creator, 'user-2']));

      await expectLater(
        buildService().closePoll(messageId: _messageId),
        throwsA(isA<StateError>()),
      );

      verifyPollStayedOpen();
    });
  });
}
