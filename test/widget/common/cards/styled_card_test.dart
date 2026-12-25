// The one card (BUT-2370): the white card on paper with a soft shadow and no
// edge (U-06, U-13, U-25); StyledCard adds only padding, margin, tap and the
// chosen state.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_shadows.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/cards/styled_card.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';

BoxDecoration _box(WidgetTester tester) =>
    tester
            .widget<Container>(
              find.descendant(
                of: find.byType(ButleryCardSurface),
                matching: find.byType(Container),
              ),
            )
            .decoration!
        as BoxDecoration;

Widget _app(Widget child, {ThemeData? theme}) => MaterialApp(
  theme: theme ?? AppTheme.lightTheme,
  home: Scaffold(body: Center(child: child)),
);

void main() {
  final cs = AppTheme.lightTheme.colorScheme;

  group('StyledCard', () {
    testWidgets('renders its child', (tester) async {
      await tester.pumpWidget(
        _app(const StyledCard(child: Text('Innehåll'))),
      );
      expect(find.text('Innehåll'), findsOneWidget);
    });

    testWidgets('is white with the card shadow and no edge', (tester) async {
      for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        await tester.pumpWidget(
          _app(const StyledCard(child: Text('Innehåll')), theme: theme),
        );
        await tester.pumpAndSettle();
        final context = tester.element(find.text('Innehåll'));
        final box = _box(tester);
        expect(box.color, context.modeColors.surfaceCard);
        expect(box.boxShadow, AppShadows.card(context));
        expect(box.border, isNull);
        expect(
          box.borderRadius,
          BorderRadius.circular(AppDimensions.radiusCard),
        );
      }
    });

    testWidgets('applies padding around the child', (tester) async {
      await tester.pumpWidget(
        _app(
          const StyledCard(
            padding: EdgeInsets.all(20),
            child: SizedBox(key: Key('inner'), width: 50, height: 30),
          ),
        ),
      );
      final size = tester.getSize(find.byType(ButleryCardSurface));
      expect(size.width, 90);
      expect(size.height, 70);
    });

    testWidgets('has no margin unless asked', (tester) async {
      await tester.pumpWidget(
        _app(const StyledCard(child: Text('Innehåll'))),
      );
      final bare = tester.getSize(find.byType(StyledCard));
      expect(bare, tester.getSize(find.byType(ButleryCardSurface)));

      await tester.pumpWidget(
        _app(
          const StyledCard(margin: EdgeInsets.all(8), child: Text('Innehåll')),
        ),
      );
      expect(
        tester.getSize(find.byType(StyledCard)),
        Size(bare.width + 16, bare.height + 16),
      );
    });

    testWidgets('without onTap it is not a button', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _app(const StyledCard(child: Text('Innehåll'))),
      );
      expect(find.byType(InkWell), findsNothing);
      expect(
        tester.getSemantics(find.text('Innehåll')),
        isNot(matchesSemantics(isButton: true)),
      );
      handle.dispose();
    });

    testWidgets('onTap makes a labelled button and fires on tap', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await tester.pumpWidget(
        _app(
          StyledCard(
            onTap: () => taps++,
            semanticLabel: 'Öppna kortet',
            child: const Text('Innehåll'),
          ),
        ),
      );
      expect(
        find.bySemanticsLabel(RegExp('Öppna kortet')),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel(RegExp('Öppna kortet'))),
        isSemantics(
          label: 'Öppna kortet',
          isButton: true,
        ),
      );
      await tester.tap(find.text('Innehåll'));
      expect(taps, 1);
      handle.dispose();
    });

    testWidgets('selected draws an onSurface border and says so', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _app(
          StyledCard(
            selected: true,
            onTap: () {},
            semanticLabel: 'Kort',
            child: const Text('Innehåll'),
          ),
        ),
      );
      final box = _box(tester);
      expect(
        box.border,
        Border.all(
          color: cs.onSurface,
          width: AppDimensions.borderWidthStandard,
        ),
      );
      expect(box.color, cs.surfaceContainerHighest);
      expect(
        tester.getSemantics(find.bySemanticsLabel(RegExp('Kort'))),
        isSemantics(
          label: 'Kort',
          isButton: true,
          isSelected: true,
          hasSelectedState: true,
        ),
      );
      handle.dispose();
    });
  });

  group('StyledCard decorations', () {
    Future<BuildContext> pumpContext(WidgetTester tester) async {
      late BuildContext captured;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              captured = context;
              return const SizedBox();
            },
          ),
        ),
      );
      return captured;
    }

    testWidgets('decorationOf is the white card at rest', (tester) async {
      final context = await pumpContext(tester);
      final deco = StyledCard.decorationOf(context);
      expect(deco.color, context.modeColors.surfaceCard);
      expect(deco.borderRadius, BorderRadius.circular(12));
      expect(deco.border, isNull);
      expect(deco.boxShadow, AppShadows.card(context));
    });

    testWidgets('hoverDecorationOf fills to surface.raised', (tester) async {
      final context = await pumpContext(tester);
      final deco = StyledCard.hoverDecorationOf(context);
      expect(deco.color, cs.surfaceContainerHighest);
      expect(deco.boxShadow, AppShadows.card(context));
      expect(deco.border, isNull);
    });
  });

  group('StyledCard press overlay', () {
    Color? overlay(WidgetTester tester, Set<WidgetState> states) => tester
        .widget<InkWell>(find.byType(InkWell))
        .overlayColor!
        .resolve(states);

    testWidgets(
      'a press on the card fills to surface.raised, a hover adds none',
      (
        tester,
      ) async {
        await tester.pumpWidget(
          _app(StyledCard(onTap: () {}, child: const Text('Kort'))),
        );
        expect(
          overlay(tester, {WidgetState.pressed}),
          cs.surfaceContainerHighest,
        );
        expect(overlay(tester, {WidgetState.hovered}), Colors.transparent);
        expect(overlay(tester, {}), isNull);
      },
    );

    testWidgets('a press on a chosen card fills to pressed.onRaised', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          StyledCard(onTap: () {}, selected: true, child: const Text('Kort')),
        ),
      );
      final context = tester.element(find.text('Kort'));
      final onRaised = context.modeColors.pressedOnRaised;
      expect(onRaised, isNot(cs.surfaceContainerHighest));
      expect(overlay(tester, {WidgetState.pressed}), onRaised);
      expect(overlay(tester, {WidgetState.hovered}), Colors.transparent);
    });
  });
}
