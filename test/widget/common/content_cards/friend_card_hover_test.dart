/// BUT-1358: pin that FriendCard mounts a HoverableCard ancestor whose rest
/// decoration uses design-system tokens (the white card: a soft shadow, no
/// edge) and whose hover variant keeps that shadow.
///
/// Intent: BUT-1358 wrapped FriendCard in HoverableCard for a web/desktop hover
/// affordance. This render test guards against a refactor dropping the wrapper
/// or swapping the tokenised shadow/colour for ad-hoc values, and confirms a
/// non-tappable card defers the cursor (no implied clickability).
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/theme/app_colors.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/content_cards/friend_card.dart';
import 'package:butlery/widgets/common/hoverable_card.dart';

Widget _wrap(Widget child) => MaterialApp(
  locale: const Locale('sv'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  theme: AppTheme.lightTheme,
  home: Scaffold(body: child),
);

UserProfile _user() {
  final now = DateTime(2026, 5, 1, 12);
  return UserProfile(
    uid: 'u1',
    displayName: 'Anna Andersson',
    email: 'anna@example.com',
    joinedAt: now,
    lastActiveAt: now,
  );
}

/// Paints a rounded fill in [color], the card or its ink: any drawRRect whose paint is exactly
/// it. `paints..rrect` would stop at the first, transparent, rrect the
/// enclosing Material draws.
PaintPattern paintsFill(Color color) => paints
  ..something(
    (Symbol method, List<dynamic> arguments) =>
        method == #drawRRect &&
        (arguments[1] as Paint).color.toARGB32() == color.toARGB32(),
  );

void main() {
  group('FriendCard mounts HoverableCard (BUT-1358)', () {
    testWidgets('renders a HoverableCard ancestor', (tester) async {
      await tester.pumpWidget(
        _wrap(
          FriendCard(user: _user(), onTap: () {}),
        ),
      );

      expect(
        find.descendant(
          of: find.byType(FriendCard),
          matching: find.byType(HoverableCard),
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'rest decoration is the white card, with a shadow and no edge',
      (
        tester,
      ) async {
        await tester.pumpWidget(
          _wrap(
            FriendCard(user: _user(), onTap: () {}),
          ),
        );

        final hoverable = tester.widget<HoverableCard>(
          find.descendant(
            of: find.byType(FriendCard),
            matching: find.byType(HoverableCard),
          ),
        );

        final rest = hoverable.restDecoration as BoxDecoration;
        expect(rest.color, AppColors.surfaceCard);
        expect(rest.border, isNull);
        expect(
          find.byType(HoverableCard),
          paintsFill(AppColors.surfaceCard),
        );
        expect(
          rest.borderRadius,
          BorderRadius.circular(AppDimensions.radiusCard),
        );
      },
    );

    testWidgets(
      'hover variant fills to surface.raised, keeps corners '
      'and shadow (B83-1 = A, BUT-2183)',
      (tester) async {
        late ColorScheme cs;
        await tester.pumpWidget(
          _wrap(
            Builder(
              builder: (context) {
                cs = Theme.of(context).colorScheme;
                return FriendCard(user: _user(), onTap: () {});
              },
            ),
          ),
        );

        final hoverable = tester.widget<HoverableCard>(
          find.descendant(
            of: find.byType(FriendCard),
            matching: find.byType(HoverableCard),
          ),
        );

        final rest = hoverable.restDecoration as BoxDecoration;
        final hover = hoverable.hoverDecoration as BoxDecoration;

        expect(hover.border, equals(rest.border));
        expect(hover.borderRadius, equals(rest.borderRadius));
        expect(
          hover.color,
          cs.surfaceContainerHighest,
          reason:
              'Pressed/hover on rows, cards and icon buttons fills to '
              'surface.raised.',
        );
        expect(rest.color, AppColors.surfaceCard);
        expect(rest.boxShadow, isNotEmpty);
        expect(hover.boxShadow, rest.boxShadow);

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);
        await mouse.moveTo(tester.getCenter(find.byType(FriendCard)));
        await tester.pumpAndSettle();
        expect(
          find.byType(HoverableCard),
          paintsFill(cs.surfaceContainerHighest),
        );
      },
    );

    testWidgets('non-tappable card defers the cursor', (tester) async {
      MouseCursor cursorOf() {
        final mouseRegion = tester.widget<MouseRegion>(
          find
              .descendant(
                of: find.byType(HoverableCard),
                matching: find.byType(MouseRegion),
              )
              .first,
        );
        return mouseRegion.cursor;
      }

      await tester.pumpWidget(_wrap(FriendCard(user: _user(), onTap: () {})));
      expect(
        cursorOf(),
        SystemMouseCursors.click,
        reason: 'A card with an onTap must show the click cursor.',
      );

      await tester.pumpWidget(_wrap(FriendCard(user: _user())));
      expect(
        cursorOf(),
        MouseCursor.defer,
        reason: 'A card with no onTap should not imply clickability.',
      );
    });

    testWidgets(
      'pressing the card paints surface.raised as the ink highlight, '
      'not the default rust/grey tint (B83-1 = A, BUT-2183)',
      (tester) async {
        late ColorScheme cs;
        await tester.pumpWidget(
          _wrap(
            Builder(
              builder: (context) {
                cs = Theme.of(context).colorScheme;
                return FriendCard(user: _user(), onTap: () {});
              },
            ),
          ),
        );

        final ink = tester.renderObject(
          find
              .ancestor(
                of: find.descendant(
                  of: find.byType(FriendCard),
                  matching: find.byType(InkWell),
                ),
                matching: find.byType(Material),
              )
              .first,
        );
        expect(ink, isNot(paintsFill(cs.surfaceContainerHighest)));

        final gesture = await tester.startGesture(
          tester.getCenter(find.byType(InkWell).first),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          ink,
          paintsFill(cs.surfaceContainerHighest),
          reason: 'Pressed on a card fills to surface.raised.',
        );

        await gesture.up();
        await tester.pumpAndSettle();
      },
    );
  });
}
