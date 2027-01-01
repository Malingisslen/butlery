import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'package:butlery/services/ocr/device_text_recognizer.dart';
import 'package:butlery/services/ocr/text_layout.dart';

/// What is drawn over, or under, one line of a [DrawnPage].
enum Stroke { across, slanted, under, thick }

/// A recipe page drawn in the test, and the boxes a reader would measure on
/// it. The bundled font has no Swedish letters, so [texts] can say something
/// else than what is drawn.
class DrawnPage {
  DrawnPage(
    this.drawn, {
    List<String>? texts,
    Map<int, Stroke> strokes = const {},
    bool dark = false,
  }) : texts = texts ?? drawn {
    final paper = dark
        ? img.ColorRgb8(25, 25, 25)
        : img.ColorRgb8(245, 243, 238);
    final ink = dark ? img.ColorRgb8(235, 235, 235) : img.ColorRgb8(20, 20, 20);
    final page = img.Image(width: 1300, height: 120 + drawn.length * 90);
    img.fill(page, color: paper);
    for (var i = 0; i < drawn.length; i++) {
      img.drawString(
        page,
        drawn[i],
        font: img.arial48,
        x: 90,
        y: 60 + i * 90,
        color: ink,
      );
      boxes.add(_inkOf(page, 60 + i * 90, 90, paper));
    }
    strokes.forEach((i, stroke) {
      final box = boxes[i];
      final middle = (box.top + box.height * 0.5).round();
      final y = stroke == Stroke.under ? box.bottom.round() + 6 : middle;
      final slant = stroke == Stroke.slanted ? 2 : 0;
      img.drawLine(
        page,
        x1: box.left.round() - 8,
        y1: y - slant,
        x2: box.right.round() + 8,
        y2: y + slant,
        color: ink,
        thickness: stroke == Stroke.thick ? box.height * 0.8 : 4,
      );
    });
    bytes = img.encodePng(page);
  }

  final List<String> drawn;
  final List<String> texts;
  final List<LayoutBox> boxes = [];
  late final Uint8List bytes;

  String get text => texts.join('\n');

  PageLayout get layout => PageLayout(
    lines: [
      for (var i = 0; i < texts.length; i++)
        OcrLine(text: texts[i], box: boxes[i]),
    ],
  );

  static LayoutBox _inkOf(
    img.Image page,
    int top,
    int height,
    img.Color paper,
  ) {
    var x1 = page.width, y1 = page.height, x2 = 0, y2 = 0;
    for (var y = top; y < top + height; y++) {
      for (var x = 0; x < page.width; x++) {
        if ((page.getPixel(x, y).r - paper.r).abs() < 100) continue;
        if (x < x1) x1 = x;
        if (x > x2) x2 = x;
        if (y < y1) y1 = y;
        if (y > y2) y2 = y;
      }
    }
    return LayoutBox(
      left: x1.toDouble(),
      top: y1.toDouble(),
      width: (x2 - x1 + 1).toDouble(),
      height: (y2 - y1 + 1).toDouble(),
    );
  }
}

/// The phone's reader, answering with what [DrawnPage] says it drew.
class PageReader implements DeviceTextRecognizer {
  PageReader(this.layout, {String? providerText})
    : providerText = providerText ?? layout.text;

  final PageLayout layout;
  final String providerText;

  @override
  bool get isAvailable => true;

  @override
  Future<RecognitionResult?> recognize(Uint8List imageBytes) async =>
      RecognitionResult(providerText: providerText, layout: layout);

  @override
  Future<void> dispose() async {}
}
