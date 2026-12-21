// BUT-2232 R8-5 = B: the upload's destructive button keeps its red fill, now
// action.danger, and presses one opaque step darker to action.dangerPressed,
// with text.onActionDanger on top, in light and in dark.

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_colors.dart';
import 'package:butlery/theme/app_colors_dark.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/image/components/upload_progress_widgets.dart';

Widget _app(Brightness brightness, Widget child) => MaterialApp(
  theme: brightness == Brightness.dark
      ? AppTheme.darkTheme
      : AppTheme.lightTheme,
  locale: const Locale('sv'),
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

({Color rest, Color pressed, Color on}) _danger(Brightness brightness) =>
    brightness == Brightness.dark
    ? (
        rest: AppColorsDark.actionDanger,
        pressed: AppColorsDark.actionDangerPressed,
        on: AppColorsDark.onActionDanger,
      )
    : (
        rest: AppColors.actionDanger,
        pressed: AppColors.actionDangerPressed,
        on: AppColors.onActionDanger,
      );

/// The resting fill under [inkWell] and what it draws while pressed.
({Color? rest, Color? pressed}) _fills(WidgetTester tester, Finder inkWell) {
  final material = tester.widget<Material>(
    find.ancestor(of: inkWell, matching: find.byType(Material)).first,
  );
  final ink = tester.widget<InkWell>(inkWell);
  return (
    rest: material.color,
    pressed: ink.overlayColor?.resolve({WidgetState.pressed}),
  );
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      '${brightness.name}: the upload destructive button is action.danger',
      (
        tester,
      ) async {
        await tester.pumpWidget(
          _app(
            brightness,
            UploadProgressWidgets.buildUploadActionButton(
              icon: ButleryIcons.x,
              label: 'Ta bort',
              onTap: () {},
              isDestructive: true,
            ),
          ),
        );
        final fills = _fills(tester, find.byType(InkWell).first);
        final want = _danger(brightness);
        expect(fills.rest, want.rest);
        expect(fills.pressed, want.pressed);
        expect(tester.widget<Text>(find.text('Ta bort')).style?.color, want.on);
      },
    );

    // The paper button's press on a photo is not decided, so it shows none:
    // pressed is the same paper as at rest.
    testWidgets('${brightness.name}: the paper upload button shows no press', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          brightness,
          UploadProgressWidgets.buildUploadActionButton(
            icon: ButleryIcons.refreshCw,
            label: 'Försök igen',
            onTap: () {},
          ),
        ),
      );
      final fills = _fills(tester, find.byType(InkWell).first);
      expect(fills.rest, AppModeColors.surfacePaperOnPhoto());
      expect(fills.pressed, AppModeColors.surfacePaperOnPhoto());
    });
  }
}
