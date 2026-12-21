import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/widgets/recipe/recipe_add_photo_row.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required VoidCallback onPressed,
    double textScale = 1.0,
  }) => tester.pumpWidget(
    createLocalizedTestApp(
      child: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: SizedBox(
            width: 360,
            child: RecipeAddPhotoRow(onPressed: onPressed),
          ),
        ),
      ),
    ),
  );

  testWidgets('a full-width, 48 dp button that says Lägg till foto', (
    tester,
  ) async {
    var taps = 0;
    final handle = tester.ensureSemantics();
    try {
      await pump(tester, onPressed: () => taps++);

      final size = tester.getSize(find.byKey(RecipeAddPhotoRow.rowKey));
      expect(size.width, 360);
      expect(size.height, greaterThanOrEqualTo(48));
      expect(find.text(AppLocalizationsSv().recipeAddPhoto), findsOneWidget);
      expect(
        find.bySemanticsLabel(AppLocalizationsSv().recipeAddPhoto),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(find.byKey(RecipeAddPhotoRow.rowKey)),
        matchesSemantics(
          label: AppLocalizationsSv().recipeAddPhoto,
          isButton: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );

      await tester.tap(find.byKey(RecipeAddPhotoRow.rowKey));
      expect(taps, 1);
    } finally {
      handle.dispose();
    }
  });

  testWidgets('a large text scale wraps the words without overflow', (
    tester,
  ) async {
    await pump(tester, onPressed: () {}, textScale: 2.0);
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byKey(RecipeAddPhotoRow.rowKey)).width,
      360,
    );
  });
}
