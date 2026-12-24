// BUT-2660: "Från Anna" on a recipe kept from someone else's.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/recipe/copied_from_line.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

final _anna = UserProfile(
  uid: 'anna',
  displayName: 'Anna',
  email: 'anna@example.com',
  joinedAt: DateTime(2026),
  lastActiveAt: DateTime(2026),
);

class _Friends extends Fake implements FriendsReader {
  _Friends({this.known = const {}, this.blocked = const {}});

  final Map<String, UserProfile> known;
  final Set<String> blocked;

  @override
  Set<String> get blockedUsers => blocked;

  @override
  UserProfile? friendByUid(String uid) => known[uid];
}

void main() {
  late MockUserService users;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());
    users = MockUserService();
    TestServiceLocator.registerMock<ProfileDirectory>(users);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(child: const CopiedFromLine(userId: 'anna')),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('names someone who is not a friend, without a link', (
    tester,
  ) async {
    when(() => users.getUserProfile('anna')).thenAnswer((_) async => _anna);
    await pump(tester);

    expect(find.text('Från Anna'), findsOneWidget);
    expect(find.byType(ButleryTextButton), findsNothing);
  });

  testWidgets('a friend is named from the friend list, with a link', (
    tester,
  ) async {
    TestServiceLocator.registerMock<FriendsReader>(
      _Friends(known: {'anna': _anna}),
    );
    await pump(tester);

    expect(
      find.widgetWithText(ButleryTextButton, 'Från Anna'),
      findsOneWidget,
    );
    verifyNever(() => users.getUserProfile(any()));
  });

  testWidgets('a blocked person is never named', (tester) async {
    TestServiceLocator.registerMock<FriendsReader>(
      _Friends(blocked: {'anna'}),
    );
    when(() => users.getUserProfile('anna')).thenAnswer((_) async => _anna);
    await pump(tester);

    expect(find.textContaining('Anna'), findsNothing);
    verifyNever(() => users.getUserProfile(any()));
  });

  testWidgets('a person a moderator has hidden is never named, friend or '
      'not', (tester) async {
    final hidden = _anna.copyWith(isHidden: true);
    when(() => users.getUserProfile('anna')).thenAnswer((_) async => hidden);
    await pump(tester);
    verify(() => users.getUserProfile('anna')).called(1);
    expect(find.textContaining('Anna'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    TestServiceLocator.registerMock<FriendsReader>(
      _Friends(known: {'anna': hidden}),
    );
    await pump(tester);
    expect(find.textContaining('Anna'), findsNothing);
  });

  testWidgets('no profile, no line', (tester) async {
    when(() => users.getUserProfile('anna')).thenAnswer((_) async => null);
    await pump(tester);

    expect(find.textContaining('Från'), findsNothing);
  });
}
