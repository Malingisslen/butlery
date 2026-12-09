// The household row under Hem's greeting and the sheet it opens.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/cooking/cooking_session.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/social/family_presence_bar.dart';
import 'package:butlery/widgets/social/household_now.dart';

UserProfile _profile(String uid) => UserProfile(
  uid: uid,
  displayName: uid.toUpperCase(),
  email: '$uid@butlery.test',
  joinedAt: DateTime(2026, 1, 1),
  lastActiveAt: DateTime(2026, 4, 20),
);

CookingSession _session(String name, String recipe, {String id = 'r1'}) =>
    CookingSession(
      recipeId: id,
      recipeTitle: recipe,
      startedAt: DateTime(2026, 4, 20, 18),
      userId: name.toLowerCase(),
      userName: name,
      currentStep: 2,
      totalSteps: 5,
    );

Widget _wrap(Widget child) => MaterialApp(
  theme: AppTheme.lightTheme,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('sv'),
  home: Scaffold(body: child),
);

void main() {
  group('HemHouseholdRow', () {
    testWidgets('is hidden with nobody online and nobody cooking', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(const HemHouseholdRow(online: [], sessions: [])),
      );
      expect(find.byType(InkWell), findsNothing);
      expect(find.text('Online just nu'), findsNothing);
    });

    testWidgets('online only reads "Online just nu"', (tester) async {
      await tester.pumpWidget(
        _wrap(HemHouseholdRow(online: [_profile('sam')], sessions: const [])),
      );
      expect(find.text('Online just nu'), findsOneWidget);
    });

    testWidgets('a cook reads "Sam lagar X just nu" without the step', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          HemHouseholdRow(
            online: [_profile('sam')],
            sessions: [_session('Sam', 'Köttbullar')],
          ),
        ),
      );
      expect(find.text('Sam lagar Köttbullar just nu'), findsOneWidget);
    });

    testWidgets('a cook alone shows the line with no faces', (tester) async {
      await tester.pumpWidget(
        _wrap(
          HemHouseholdRow(
            online: const [],
            sessions: [_session('Sam', 'Köttbullar')],
          ),
        ),
      );
      expect(find.text('Sam lagar Köttbullar just nu'), findsOneWidget);
    });

    testWidgets('tap opens the sheet with the step and the online list', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          HemHouseholdRow(
            online: [_profile('sam'), _profile('ida')],
            sessions: [_session('Sam', 'Köttbullar')],
          ),
        ),
      );
      await tester.tap(find.byType(InkWell).first);
      await tester.pumpAndSettle();
      expect(find.text('Hushållet just nu'), findsOneWidget);
      expect(
        find.text('Sam lagar Köttbullar · steg 2 av 5'),
        findsOneWidget,
      );
      expect(find.text('SAM'), findsOneWidget);
      expect(find.text('IDA'), findsOneWidget);
    });

    testWidgets('320dp at 200% text does not overflow', (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(
        _wrap(
          HemHouseholdRow(
            online: [_profile('sam'), _profile('ida'), _profile('kim')],
            sessions: [_session('Sam', 'Långa köttbullar med potatismos')],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Sam lagar'), findsOneWidget);
    });
  });

  group('FamilyPresenceBar builder seam', () {
    testWidgets('gets the online members, an empty list when nobody is', (
      tester,
    ) async {
      final received = <List<String>>[];
      final online = Stream<Set<String>>.fromIterable([
        <String>{},
        {'sam'},
      ]);
      await tester.pumpWidget(
        _wrap(
          FamilyPresenceBar(
            memberProfiles: [_profile('sam'), _profile('ida')],
            onlineUserIdsStream: online,
            builder: (context, members) {
              received.add(members.map((p) => p.uid).toList());
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(received.first, isEmpty);
      expect(received.last, ['sam']);
    });

    testWidgets('with no members it still calls the builder, empty', (
      tester,
    ) async {
      var calls = 0;
      List<UserProfile>? last;
      await tester.pumpWidget(
        _wrap(
          FamilyPresenceBar(
            memberProfiles: const [],
            builder: (context, members) {
              calls++;
              last = members;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(calls, greaterThan(0));
      expect(last, isEmpty);
    });
  });
}
