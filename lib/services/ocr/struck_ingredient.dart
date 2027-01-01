import 'package:image/image.dart' as img;

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/ocr/text_layout.dart';
import 'package:butlery/services/parsing/sanitizers/html_sanitizer.dart';

/// The lines of [text] that open on an amount and that the photo shows
/// crossed out, by index. Nothing is removed: the user decides (Malin
/// 2027-01-01, BUT-2602).
///
/// [page] is the very image the reader measured [layout] on. [text] may hold
/// rows the layout lacks, but the layout's lines must all be found in it, in
/// order; otherwise, and on any error, no line is called crossed out.
Set<int> struckLinesOf(String text, PageLayout? layout, img.Image? page) {
  if (layout == null || page == null) return const {};
  try {
    final rows = [for (final row in text.split('\n')) row.trim()];
    final struck = <int>{};
    var at = 0;
    for (final line in layout.lines) {
      final said = HtmlSanitizer.instance.sanitizeText(line.text).trim();
      if (said.isEmpty) continue;
      while (at < rows.length && rows[at] != said) {
        at++;
      }
      if (at == rows.length) return const {};
      if (line.wordCount >= 2 &&
          _amountFirst.hasMatch(said) &&
          _crossesText(page, line.box)) {
        struck.add(at);
      }
      at++;
    }
    return struck;
  } catch (e) {
    // The reading itself is good, so a fault here must not cost the user it.
    AppLogger.debug('struckLinesOf: skipped: $e');
    return const {};
  }
}

// A damaged unit can run into its number. A numbered step ("1." or "1)") is
// no amount.
final _amountFirst = RegExp(
  r'^(?:[-•*–]\s*)?(?:[½¼¾⅓⅔⅛]|\d+(?:[.,]\d+)?(?![\d.)]))',
);

bool _crossesText(img.Image page, LayoutBox box) {
  if (!box.left.isFinite ||
      !box.top.isFinite ||
      !box.width.isFinite ||
      !box.height.isFinite ||
      box.left < 0 ||
      box.top < 0 ||
      box.right > page.width ||
      box.bottom > page.height ||
      box.height < 10 ||
      box.width < 3 * box.height) {
    return false;
  }

  // The page is already greyscale. Sample across the text, allowing a
  // slight tilt. An underline falls outside the middle third. A dark
  // background or thick band lacks clear space around a thin stroke.
  const samples = 64;
  bool dark(int x, int y) => page.getPixel(x, y).rNormalized < 0.45;
  final gap = (box.height * 0.20).round();
  final start = (box.top + box.height * 0.35).ceil();
  final end = (box.top + box.height * 0.65).floor();
  final step = (box.height / 40).ceil();
  for (var mid = start; mid <= end; mid += step) {
    for (final tilt in const [0.0, -0.12, 0.12]) {
      var misses = 0, clear = 0, above = 0, below = 0;
      for (var i = 0; i < samples; i++) {
        final t = (i + 0.5) / samples;
        final x = (box.left + t * box.width).floor();
        final y = mid + ((t - 0.5) * tilt * box.height).round();
        if (!dark(x, y) && ++misses > 2) break;
        final upper = dark(x, y - gap);
        final lower = dark(x, y + gap);
        if (upper) above++;
        if (lower) below++;
        if (!upper && !lower) clear++;
      }
      // Require letter strokes on both sides as well as a nearly
      // continuous line through the spaces between words.
      if (misses <= 2 && clear >= 16 && above >= 3 && below >= 3) {
        return true;
      }
    }
  }
  return false;
}
