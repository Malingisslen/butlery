/// BUT-2561: where a menu poll in a household's chat lands is decided by the
/// `HouseholdPollTarget` `MessagingModule` builds from the container, and by
/// the module handing it to the `MessagingService` it registers. The poll
/// suites inject a hand-built target, so only these tests reach that wiring.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/di/modules/messaging_module.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/household.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/messaging/conversation.dart';
import 'package:butlery/models/messaging/message.dart';
import 'package:butlery/models/messaging/poll.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/chat_group_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/repositories/interfaces/messaging_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/messaging/message_reactions_service.dart';
import 'package:butlery/services/messaging_service.dart';
import 'package:butlery/services/social/blocking/blocked_user_filter.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';

class _MockHouseholds extends Mock implements HouseholdRepository {}

class _MockMessagingRepo extends Mock implements MessagingRepository {}

class _MockChatGroupRepo extends Mock implements ChatGroupRepository {}

class _MockAuth extends Mock implements AuthRepository {}

class _MockReactions extends Mock implements MessageReactionsService {}

class _MockPlanService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _MockRecipeService extends Mock implements UnifiedRecipeService {}

class _MockBlockFilter extends Mock implements BlockedUserFilter {}

class _MockUsers extends Mock implements UserService {}

UserProfile _closerProfile({required int age}) => UserProfile(
  uid: _creator,
  displayName: 'Creator',
  email: 'c@example.com',
  joinedAt: DateTime.utc(2026),
  lastActiveAt: DateTime.utc(2026),
  birthYear: clock.now().year - age,
);

const _creator = 'user-creator';
const _convId = 'conv-household-1';
const _messageId = 'msg-poll-1';

Household _household(String id, List<String> memberIds) => Household(
  id: id,
  name: 'Hemma',
  members: [
    for (final uid in memberIds)
      HouseholdMember(
        userId: uid,
        permission: SharedListPermission.edit,
        addedAt: DateTime.utc(2026),
      ),
  ],
  createdBy: memberIds.first,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

void main() {
  late GetIt appScope;
  late _MockHouseholds households;
  late List<String> scopeAsked;

  HouseholdWeekScope scopeAnswering(String? answer) => HouseholdWeekScope(
    enabled: () => true,
    resolve: (uid) async {
      scopeAsked.add(uid);
      return answer;
    },
  );

  setUp(() async {
    appScope = GetIt.instance;
    await appScope.reset();
    prod.ServiceLocator.initialize(DIContainer());
    households = _MockHouseholds();
    scopeAsked = [];
  });

  tearDown(() async {
    prod.ServiceLocator.reset();
    await appScope.reset();
  });

  group('MessagingModule.householdPollTarget', () {
    test('is null while the week scope is not registered', () {
      appScope.registerSingleton<HouseholdRepository>(households);

      expect(MessagingModule.householdPollTarget(), isNull);
    });

    test('is null while the household store is not registered', () {
      appScope.registerSingleton<HouseholdWeekScope>(scopeAnswering('hh1'));

      expect(MessagingModule.householdPollTarget(), isNull);
    });

    test(
      'asks the registered scope which household a person plans in',
      () async {
        appScope
          ..registerSingleton<HouseholdWeekScope>(scopeAnswering('hh-scope'))
          ..registerSingleton<HouseholdRepository>(households);

        final target = MessagingModule.householdPollTarget()!;

        expect(await target.householdIdFor('u1'), 'hh-scope');
        expect(scopeAsked, ['u1']);
      },
    );

    test('answers a household\'s members from the registered store, and null '
        'for one that is not there', () async {
      when(
        () => households.read('hh1'),
      ).thenAnswer((_) async => _household('hh1', ['a', 'b']));
      when(() => households.read('gone')).thenAnswer((_) async => null);
      appScope
        ..registerSingleton<HouseholdWeekScope>(scopeAnswering('hh1'))
        ..registerSingleton<HouseholdRepository>(households);

      final target = MessagingModule.householdPollTarget()!;

      expect(await target.membersOf('hh1'), {'a', 'b'});
      expect(await target.membersOf('gone'), isNull);
    });
  });

  group('the MessagingService MessagingModule registers', () {
    late _MockMessagingRepo messagingRepo;
    late _MockPlanService planService;

    Message pollMessage() {
      final poll = Poll(
        id: 'poll-1',
        question: 'Vad ska vi äta?',
        creatorId: _creator,
        createdAt: clock.now(),
        options: [
          PollOption(
            id: 'opt-1',
            text: 'Tacos',
            voterIds: const ['user-2'],
            recipeId: 'recipe-winner',
          ),
        ],
      );
      return Message(
        id: _messageId,
        conversationId: _convId,
        senderId: _creator,
        senderDisplayName: 'Creator',
        content: poll.question,
        type: MessageType.poll,
        status: MessageStatus.sent,
        sentAt: clock.now(),
        metadata: {'poll': poll.toMap()},
      );
    }

    Future<MessagingService> registeredService({
      required bool withHouseholdStore,
      UserProfile? closer,
      bool withUserService = true,
    }) async {
      messagingRepo = _MockMessagingRepo();
      planService = _MockPlanService();
      final auth = _MockAuth();
      final blockFilter = _MockBlockFilter();
      final recipes = _MockRecipeService();
      final recipe = Recipe(
        core: RecipeCore(
          id: 'recipe-winner',
          title: 'Tacos',
          description: '',
          ingredients: const ['x'],
          instructions: const ['y'],
          mealType: 'Middag',
        ),
        type: RecipeType.personal,
      );

      when(() => auth.currentUserId).thenReturn(_creator);
      when(() => blockFilter.requireBlockedIds()).thenAnswer((_) async => {});
      when(
        () => blockFilter.requireBlockedByIds(),
      ).thenAnswer((_) async => {});
      when(() => recipes.recipes).thenReturn([recipe]);
      when(
        () => messagingRepo.getMessage(_messageId),
      ).thenAnswer((_) async => pollMessage());
      when(() => messagingRepo.getConversation(_convId)).thenAnswer(
        (_) async => Conversation(
          id: _convId,
          participantIds: const [_creator, 'user-2'],
          participantDisplayNames: const {},
          participantAvatarUrls: const {},
          lastReadTimestamps: const {},
          createdAt: clock.now(),
          updatedAt: clock.now(),
          isGroup: true,
          groupId: 'chat-group-1',
          householdId: 'hh1',
        ),
      );
      when(
        () => messagingRepo.closePoll(
          messageId: any(named: 'messageId'),
          closerId: any(named: 'closerId'),
        ),
      ).thenAnswer((_) async => true);
      when(() => planService.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(
          plan: WeeklyMenuPlan.emptyHousehold(
            householdId: 'hh1',
            date: clock.now(),
          ),
          readFailed: false,
        ),
      );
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
        () => households.read('hh1'),
      ).thenAnswer((_) async => _household('hh1', [_creator, 'user-2']));

      appScope
        ..registerSingleton<MessagingRepository>(messagingRepo)
        ..registerSingleton<ChatGroupRepository>(_MockChatGroupRepo())
        ..registerSingleton<AuthRepository>(auth)
        ..registerSingleton<MessageReactionsService>(_MockReactions())
        ..registerSingleton<BlockedUserFilter>(blockFilter)
        ..registerSingleton<WeeklyMenuPlanService>(planService)
        ..registerSingleton<UnifiedRecipeService>(recipes)
        ..registerSingleton<HouseholdWeekScope>(scopeAnswering('hh1'));
      if (withHouseholdStore) {
        appScope.registerSingleton<HouseholdRepository>(households);
      }
      if (withUserService) {
        final users = _MockUsers();
        when(() => users.currentUserProfile).thenReturn(closer);
        appScope.registerSingleton<UserService>(users);
      }

      final userScope = GetIt.asNewInstance();
      addTearDown(userScope.reset);
      await MessagingModule().configureUserScope(userScope);
      return userScope<MessagingService>();
    }

    setUpAll(() {
      registerFallbackValue(
        WeeklyMenuPlan.emptyHousehold(householdId: 'hh1', date: clock.now()),
      );
      registerFallbackValue(DayOfWeek.mon);
      registerFallbackValue(MealSlot.middag);
      registerFallbackValue(clock.now());
      registerFallbackValue(
        Recipe(
          core: RecipeCore(
            id: 'fallback',
            title: 't',
            description: '',
            ingredients: const ['x'],
            instructions: const ['y'],
            mealType: 'Middag',
          ),
          type: RecipeType.personal,
        ),
      );
    });

    test('plans a household chat\'s poll winner in the household\'s week '
        'through the target the module builds', () async {
      final service = await registeredService(
        withHouseholdStore: true,
        closer: _closerProfile(age: 30),
      );

      await service.closePoll(messageId: _messageId);

      final saved =
          verify(() => planService.save(captureAny())).captured.single
              as WeeklyMenuPlan;
      expect(saved.householdId, 'hh1');
      expect(saved.entries.single.proposedBy, _creator);
      expect(scopeAsked, [_creator]);
    });

    for (final (who, profile, withUserService) in [
      ('a teen', _closerProfile(age: 16), true),
      ('a closer whose profile is not loaded', null, true),
      ('a closer with no UserService registered', null, false),
    ]) {
      test('$who closes the poll but writes nothing to the household\'s '
          'week', () async {
        final service = await registeredService(
          withHouseholdStore: true,
          closer: profile,
          withUserService: withUserService,
        );

        await expectLater(
          service.closePoll(messageId: _messageId),
          throwsA(isA<PollWinnerLeftForAdultException>()),
        );

        verify(
          () => messagingRepo.closePoll(
            messageId: _messageId,
            closerId: _creator,
          ),
        ).called(1);
        verifyNever(() => planService.save(any()));
      });
    }

    test('with no household store registered the same close is not planned '
        'in the household\'s week (the target is absent)', () async {
      final service = await registeredService(withHouseholdStore: false);

      // The group branch has no group plan service in this container, so it
      // writes nothing; what matters is that the household week is untouched.
      await service.closePoll(messageId: _messageId);

      verifyNever(() => planService.save(any()));
      expect(scopeAsked, isEmpty);
    });
  });
}
