import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_colors.dart';
import 'package:butlery/theme/app_shadows.dart';

void main() {
  Future<List<BoxShadow>> cardIn(WidgetTester tester, Brightness b) async {
    late List<BoxShadow> shadows;
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: ThemeData(brightness: b),
        home: Builder(
          builder: (context) {
            shadows = AppShadows.card(context);
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return shadows;
  }

  testWidgets('the card shadow is ink green on light surfaces', (tester) async {
    final shadows = await cardIn(tester, Brightness.light);
    for (final s in shadows) {
      expect(s.color.withValues(alpha: 1), AppColors.forestGreen);
    }
  });

  testWidgets('the card shadow is black on dark surfaces, same shape', (
    tester,
  ) async {
    final light = await cardIn(tester, Brightness.light);
    final dark = await cardIn(tester, Brightness.dark);
    for (var i = 0; i < dark.length; i++) {
      expect(dark[i].color.withValues(alpha: 1), Colors.black);
      expect(dark[i].blurRadius, light[i].blurRadius);
      expect(dark[i].offset, light[i].offset);
      expect(dark[i].spreadRadius, light[i].spreadRadius);
    }
  });
}
