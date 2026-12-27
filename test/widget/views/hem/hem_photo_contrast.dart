// Reads the tonight card's meta line against its fade laid over a white photo,
// the worst a photo can be.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/views/hem/hem_tonight_card.dart';

/// The contrast of the meta line against what lies under its top edge, where
/// the fade behind it is at its thinnest.
double metaContrastOverWhite(WidgetTester tester) {
  final meta = find.descendant(
    of: find.byKey(HemTonightCard.cardKey),
    matching: find.textContaining(' · '),
  );
  final block = tester.getRect(find.byKey(HemTonightCard.fadeKey));
  final gradient = HemPhotoFade.gradient(block.height);
  final at =
      (tester.getRect(meta.first).top - block.top + HemPhotoFade.lead) /
      (block.height + HemPhotoFade.lead);
  final upper = gradient.stops!.indexWhere((stop) => stop >= at);
  final black = Color.lerp(
    gradient.colors[upper - 1],
    gradient.colors[upper],
    (at - gradient.stops![upper - 1]) /
        (gradient.stops![upper] - gradient.stops![upper - 1]),
  )!;
  final under = Color.alphaBlend(black, const Color(0xFFFFFFFF));
  final ink = tester.element(meta.first).modeColors.accentOnInk;
  return (ink.computeLuminance() + 0.05) / (under.computeLuminance() + 0.05);
}
