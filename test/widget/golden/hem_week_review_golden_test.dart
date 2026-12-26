// The PNGs are rendered on the pinned platform by the goldens workflow
// (see golden_helper.dart); they are skipped elsewhere.
import 'package:flutter/material.dart';

import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/hem/week_review_band.dart';
import 'package:butlery/views/hem/week_review_card.dart';

import 'golden_helper.dart';
import '../views/hem/week_review_test_data.dart';

Widget _on(bool dark, Widget child) {
  final theme = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  return Theme(
    data: theme,
    child: Material(color: theme.colorScheme.surface, child: child),
  );
}

void main() {
  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';
    butleryGolden(
      'week review card, $mode',
      file: 'goldens/hem_week_review_card_$mode.png',
      height: 200,
      build: () => _on(
        dark,
        WeekReviewCardView(
          card: weekReviewTestCard(),
          busy: false,
          failed: false,
          onConfirm: () {},
          onChange: () {},
          onHide: () {},
        ),
      ),
    );
    butleryGolden(
      'week review band, $mode',
      file: 'goldens/hem_week_review_band_$mode.png',
      height: 120,
      build: () => _on(
        dark,
        WeekReviewBandView(
          canUndo: true,
          groceriesTaken: true,
          retryLater: false,
          failed: false,
          busy: false,
          onUndo: () {},
          onClose: () {},
        ),
      ),
    );
  }
}
