// The view's own default for the suggest button: with no onStartPoll given,
// the poll goes to the CONVERSATION id (groupId), not the chat-group id.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod_di;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/group_weekly_menu_plan.dart';
import 'package:butlery/models/messaging/chat_group.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart'
    show SharedListPermission;
import 'package:butlery/models/profile_lookup.dart';
import 'package:butlery/repositories/interfaces/chat_group_repository.dart';
import 'package:butlery/services/menu/group_weekly_menu_plan_service.dart';
import 'package:butlery/services/messaging_service.dart';
import 'package:butlery/services/unified/operations/realtime_group_menu/realtime_group_menu_module.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/group_weekly_menu_view.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/field_finder.dart';
import '../../infrastructure/mocks/service_mocks.dart'
    show MockChatGroupRepository;

class _MockMessaging extends Mock implements MessagingService {}

class _MockPlans extends Mock implements GroupWeeklyMenuPlanService {}

class _MockRealtime extends Mock implements RealtimeGroupMenuModule {}

class _MockDirectory extends Mock implements ProfileDirectory {}

const _me = 'user-1';
const _conversationId = 'conv-1';
const _chatGroupId = 'chat-group-1';

void main() {
  late _MockMessaging messaging;

  setUp(() {
    prod_di.ServiceLocator.initialize(DIContainer());
    messaging = _MockMessaging();
    final plans = _MockPlans();
    final realtime = _MockRealtime();
    final directory = _MockDirectory();
    final chatGroups = MockChatGroupRepository();

    final plan =
        GroupWeeklyMenuPlan.empty(
          groupId: _conversationId,
          creatorId: _me,
          date: DateTime.utc(2026, 9, 2),
          initialParticipants: [
            GroupMenuParticipant(
              userId: _me,
              permission: SharedListPermission.edit,
              addedAt: DateTime.utc(2026, 1, 1),
            ),
          ],
        ).copyWith(
          entries: [
            WeeklyMenuPlanEntry.create(
              day: DayOfWeek.mon,
              slot: MealSlot.middag,
              recipeId: 'r1',
              recipeTitle: 'Linsgryta',
            ),
          ],
        );
    when(
      () => plans.readWeek(
        groupId: any(named: 'groupId'),
        date: any(named: 'date'),
      ),
    ).thenAnswer(
      (_) async => GroupWeeklyMenuPlanRead(plan: plan, readFailed: false),
    );
    when(
      () => realtime.subscribe(
        groupId: any(named: 'groupId'),
        date: any(named: 'date'),
        onUpdate: any(named: 'onUpdate'),
        onError: any(named: 'onError'),
      ),
    ).thenAnswer(
      (_) => const Stream<GroupWeeklyMenuPlan?>.empty().listen(null),
    );
    when(() => directory.getUserProfiles(any())).thenAnswer(
      (_) async => ProfileBatchLookup(
        profiles: const [],
        missingIds: const {},
        unavailableIds: const {},
      ),
    );
    when(() => chatGroups.watchGroup(_chatGroupId)).thenAnswer(
      (_) => Stream.value(
        ChatGroup(
          id: _chatGroupId,
          name: 'Kvarteret',
          memberIds: const [_me],
          adminIds: const [_me],
          memberDisplayNames: const {_me: 'Malin'},
          memberAvatarUrls: const {},
          conversationId: _conversationId,
          createdBy: _me,
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 1),
        ),
      ),
    );
    when(
      () => messaging.sendPollMessage(
        conversationId: any(named: 'conversationId'),
        pollData: any(named: 'pollData'),
      ),
    ).thenAnswer((_) async {});

    TestServiceLocator.registerMock<GroupWeeklyMenuPlanService>(plans);
    TestServiceLocator.registerMock<RealtimeGroupMenuModule>(realtime);
    TestServiceLocator.registerMock<ProfileDirectory>(directory);
    TestServiceLocator.registerMock<ChatGroupRepository>(chatGroups);
    TestServiceLocator.registerMock<MessagingService>(messaging);
  });

  tearDown(() async {
    prod_di.ServiceLocator.reset();
    await TestServiceLocator.reset();
  });

  testWidgets('the suggest button, with no onStartPoll given, sends the poll '
      'to the conversation id and not the chat-group id', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        home: const GroupWeeklyMenuView(
          groupId: _conversationId,
          groupName: 'Kvarteret',
          currentUserId: _me,
          chatGroupId: _chatGroupId,
          participantIds: [_me],
        ),
      ),
    );
    await tester.pumpAndSettle();

    final button = find.byKey(const ValueKey('groupMenu.suggestInChat'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    await tester.enterText(
      fieldLabelled('Fråga', type: TextField),
      'Vad blir det?',
    );
    await tester.enterText(
      fieldLabelled('Alternativ 1', type: TextField),
      'Tacos',
    );
    await tester.enterText(
      fieldLabelled('Alternativ 2', type: TextField),
      'Soppa',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Skapa omröstning'));
    await tester.pumpAndSettle();

    verify(
      () => messaging.sendPollMessage(
        conversationId: _conversationId,
        pollData: any(named: 'pollData'),
      ),
    ).called(1);
    verifyNever(
      () => messaging.sendPollMessage(
        conversationId: _chatGroupId,
        pollData: any(named: 'pollData'),
      ),
    );
  });
}
