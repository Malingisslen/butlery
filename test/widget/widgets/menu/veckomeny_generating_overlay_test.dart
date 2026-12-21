/// The week while it is planned (V-134, P4-U09): the week's places pulse and a
/// dark row carries the status and "Avbryt planeringen". There is no "Fortsätt
/// i bakgrunden".
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/menu/veckomeny_generating_week.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

Widget _scrolled(VoidCallback onCancel) => SingleChildScrollView(
  child: VeckomenyGeneratingWeek(onCancel: onCancel),
);

void main() {
  testWidgets('shows seven days of places, the status and Avbryt, no pea pod '
      'and no background choice', (tester) async {
    var cancels = 0;
    late String title;
    late String subtitle;
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) {
            title = context.l10n.weekMenuPlanningTitle;
            subtitle = context.l10n.menuGeneratingSubtitle;
            return _scrolled(() => cancels++);
          },
        ),
      ),
    );
    await tester.pump();

    final places = find.byKey(VeckomenyGeneratingWeek.placesKey);
    expect(places, findsOneWidget);
    expect(
      find.descendant(of: places, matching: find.byType(Row)),
      findsNWidgets(7),
    );
    expect(title, 'Planerar veckan …');
    expect(find.text(title), findsOneWidget);
    expect(find.text(subtitle), findsOneWidget);
    expect(find.textContaining('bakgrund'), findsNothing);

    await tester.ensureVisible(find.byKey(VeckomenyGeneratingWeek.cancelKey));
    await tester.pump();
    await tester.tap(find.byKey(VeckomenyGeneratingWeek.cancelKey));
    expect(cancels, 1);
  });

  testWidgets('Avbryt keeps a touch target of the minimum height', (
    tester,
  ) async {
    await tester.pumpWidget(
      createLocalizedTestApp(child: _scrolled(() {})),
    );
    await tester.pump();

    expect(
      tester.getSize(find.byKey(VeckomenyGeneratingWeek.cancelKey)).height,
      greaterThanOrEqualTo(AppDimensions.minTouchTarget),
    );
  });

  testWidgets('the status is read once, as one live region', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      createLocalizedTestApp(child: _scrolled(() {})),
    );
    await tester.pump();

    expect(
      find.bySemanticsLabel(RegExp('^Planerar veckan …')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('the places pulse, and stand still with reduced motion', (
    tester,
  ) async {
    double firstOpacity() => tester
        .widget<FadeTransition>(
          find
              .descendant(
                of: find.byKey(VeckomenyGeneratingWeek.placesKey),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;

    await tester.pumpWidget(
      createLocalizedTestApp(child: _scrolled(() {})),
    );
    final before = firstOpacity();
    await tester.pump(const Duration(milliseconds: 350));
    expect(firstOpacity(), isNot(before));

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: createLocalizedTestApp(
          child: _scrolled(() {}),
        ),
      ),
    );
    await tester.pump();
    final still = firstOpacity();
    await tester.pump(const Duration(milliseconds: 350));
    expect(firstOpacity(), still);
  });

  testWidgets(
    'after 6 s the status says it takes longer, in the same panel '
    '(TR::FLOW::01::genererar::6-10-s)',
    (tester) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: _scrolled(() {}),
        ),
      );
      await tester.pump();
      const slow = 'Det tar längre tid än vanligt';
      expect(find.text(slow), findsNothing);

      await tester.pump(const Duration(milliseconds: 5900));
      expect(find.text(slow), findsNothing);

      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text(slow), findsOneWidget);
      expect(find.text('Planerar veckan …'), findsOneWidget);
      expect(find.textContaining('bakgrund'), findsNothing);

      final live = tester.widget<Semantics>(
        find
            .ancestor(of: find.text(slow), matching: find.byType(Semantics))
            .first,
      );
      expect(live.properties.liveRegion, isTrue);
    },
  );

  for (final dark in [false, true]) {
    testWidgets('the status row is the ink band (${dark ? 'dark' : 'light'})', (
      tester,
    ) async {
      final theme = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('sv'),
          home: Scaffold(
            body: _scrolled(() {}),
          ),
        ),
      );
      await tester.pump();
      final band = tester.widget<Container>(
        find
            .ancestor(
              of: find.byKey(VeckomenyGeneratingWeek.statusKey),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(band.color, theme.colorScheme.primary);
    });
  }
}
