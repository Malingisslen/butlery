// BUT-2660: "Från Anna" on a recipe kept from someone else's.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_theme.dart';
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

  Future<List<RouteSettings>> tapLine(WidgetTester tester) async {
    final pushed = <RouteSettings>[];
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.lightTheme,
        onGenerateRoute: (settings) {
          if (settings.name != '/') pushed.add(settings);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(
              body: CopiedFromLine(userId: 'anna'),
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Från Anna'));
    await tester.pumpAndSettle();
    return pushed;
  }

  testWidgets('someone who is not a friend links to the public profile', (
    tester,
  ) async {
    when(() => users.getUserProfile('anna')).thenAnswer((_) async => _anna);
    final pushed = await tapLine(tester);

    expect(pushed.single.name, Routes.publicProfile);
    expect(pushed.single.arguments, 'anna');
  });

  testWidgets("a friend links to the friend's page", (tester) async {
    TestServiceLocator.registerMock<FriendsReader>(
      _Friends(known: {'anna': _anna}),
    );
    final pushed = await tapLine(tester);

    expect(pushed.single.name, Routes.friendProfile);
    expect(pushed.single.arguments, _anna);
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
