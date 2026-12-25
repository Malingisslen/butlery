import 'dart:io';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/recipe/duplicate_merge_rows.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The test font is far wider than ButlerySans, so the measure loads the real
/// family (pubspec.yaml fonts).
Future<void> _loadButlerySans() async {
  final loader = FontLoader('ButlerySans');
  for (final face in ['Regular', 'Semibold', 'Bold']) {
    final bytes = File(
      'assets/fonts/ButlerySans-0.626-$face.ttf',
    ).readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

void main() {
  setUpAll(_loadButlerySans);

  for (final locale in AppLocalizations.supportedLocales) {
    for (final scale in [1.0, 1.3, 1.5, 2.0]) {
      testWidgets('no label breaks inside a word, $locale at $scale', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final l10n = await AppLocalizations.delegate.load(locale);
        final labels = [
          l10n.duplicateMergeFieldTitle,
          l10n.duplicateMergeFieldTime,
          l10n.duplicateMergeFieldPortions,
          l10n.duplicateMergeFieldIngredients,
          l10n.duplicateMergeFieldSteps,
          l10n.duplicateMergeFieldSource,
        ];
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(360, 800),
                textScaler: TextScaler.linear(scale),
              ),
              child: Material(
                child: Column(
                  children: [
                    for (final label in labels)
                      DuplicateMergeFieldRow(
                        label: label,
                        existingValue: '6',
                        newValue: '7',
                      ),
                  ],
                ),
              ),
            ),
          ),
        );

        for (final label in labels) {
          expect(
            tester.getSize(find.text(label)).height,
            lessThan(AppTextStyles.labelMedium.fontSize! * scale * 2),
            reason: label,
          );
        }
      });
    }
  }
}
