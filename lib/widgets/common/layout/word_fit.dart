// lib/widgets/common/layout/word_fit.dart
//
// Two questions a row asks before it commits to a side-by-side layout under
// large text: does the widest word fit its share, and is the text large.
// A word that gets less width than it needs is broken between letters
// ("LUNC" / "H"), so a row that cannot fit its words stacks or scrolls
// instead.
library;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

final _whitespace = RegExp(r'\s+');

/// The width of the widest word in [texts], drawn in [style] at the text
/// scale in force.
double widestWord(
  BuildContext context,
  Iterable<String> texts,
  TextStyle style, {
  TextScaler? scaler,
}) {
  scaler ??= MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  // A Text merges its style over the ambient one, so the measure must too.
  final drawn = DefaultTextStyle.of(context).style.merge(style);
  var widest = 0.0;
  for (final text in texts) {
    for (final word in text.split(_whitespace)) {
      if (word.isEmpty) continue;
      final painter = TextPainter(
        text: TextSpan(text: word, style: drawn),
        textScaler: scaler,
        textDirection: direction,
        maxLines: 1,
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
  }
  return widest;
}

/// The width of [text] on one line, drawn in [style] at the text scale in
/// force.
double singleLineWidth(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textScaler: MediaQuery.textScalerOf(context),
    textDirection: Directionality.of(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// The width of the first line [text] is broken into when a [Text] is given
/// [maxWidth]. [style] is the style with the ambient one already under it.
double firstLineWidth(
  BuildContext context,
  String text,
  TextStyle style, {
  required double maxWidth,
  TextScaler? scaler,
  int? maxLines,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: MediaQuery.boldTextOf(context)
          ? style.merge(const TextStyle(fontWeight: FontWeight.bold))
          : style,
    ),
    textScaler: scaler ?? MediaQuery.textScalerOf(context),
    textDirection: Directionality.of(context),
    locale: Localizations.maybeLocaleOf(context),
    maxLines: maxLines,
    ellipsis: maxLines == null ? null : '\u2026',
  )..layout(maxWidth: maxWidth);
  final lines = painter.computeLineMetrics();
  final width = lines.isEmpty ? 0.0 : lines.first.width;
  painter.dispose();
  return width;
}

/// The text scale at which the widest word of [text] fits [available], or
/// null when it already fits at the scale in force. The result can be below
/// 1, when even the unscaled word is too wide.
double? wordFitScale(
  BuildContext context,
  String text,
  TextStyle style,
  double available,
) {
  final widest = widestWord(context, [text], style);
  if (widest <= available || available <= _fitSlack) return null;
  final scale = MediaQuery.textScalerOf(context).scale(1);
  final first = scale * (available - _fitSlack) / widest;
  // Glyphs do not scale exactly linearly, so the word measured at the new
  // scale can still come out wider than it was asked to be.
  final again = widestWord(
    context,
    [text],
    style,
    scaler: TextScaler.linear(first),
  );
  return again <= available ? first : first * (available - _fitSlack) / again;
}

/// The text size from which a layout stacks (Malin, 2026-12-21).
const double largeTextFrom = 1.3;

/// Whether the text is large enough that a row of words and actions that
/// shares one line at 1.0 stacks.
///
/// Android reports the scale as a float, so its 1.3 can arrive as
/// 1.2999999523.
bool isLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(1) >= largeTextFrom - 0.001;

/// Whether a row in a dialog is too tight for a thumbnail beside its words.
bool dropsRowThumbnail(BuildContext context) =>
    isLargeText(context) || MediaQuery.sizeOf(context).width < 360;

/// The text engine lays glyphs out on whole pixels, so a word scaled to the
/// exact width can still come out a pixel wider and break.
const double _fitSlack = 1;

/// Text that wraps between words and never inside one.
///
/// When the widest word does not fit the width it is given, the text is
/// scaled until it does.
class WholeWordText extends StatelessWidget {
  const WholeWordText(
    String this.text, {
    required this.style,
    this.maxLines,
    this.width,
    this.textAlign,
    this.semanticsLabel,
    super.key,
  }) : span = null;

  /// Text with spans of its own (a bold label before the sentence). The
  /// widest word is measured in [style], the base the spans are laid over.
  const WholeWordText.rich(
    InlineSpan this.span, {
    required this.style,
    this.maxLines,
    this.width,
    this.textAlign,
    super.key,
  }) : text = null,
       semanticsLabel = null;

  final String? text;
  final InlineSpan? span;
  final TextStyle style;
  final TextAlign? textAlign;
  final String? semanticsLabel;

  /// Null lets the text take as many lines as it needs.
  final int? maxLines;

  /// The width the text will be given, for a parent that cannot host a
  /// [LayoutBuilder] (an `IntrinsicHeight` asks its children for intrinsic
  /// sizes, which a builder cannot give). Null reads it from the layout.
  final double? width;

  @override
  Widget build(BuildContext context) {
    final known = width;
    if (known != null) return _text(context, known);
    return LayoutBuilder(
      builder: (context, constraints) => _text(context, constraints.maxWidth),
    );
  }

  Widget _text(BuildContext context, double available) {
    final overflow = maxLines == null ? null : TextOverflow.ellipsis;
    final plain = text ?? span!.toPlainText(includePlaceholders: false);
    final fitted = wordFitScale(context, plain, style, available);
    final scaler = fitted == null ? null : TextScaler.linear(fitted);
    if (span != null) {
      return Text.rich(
        span!,
        style: style,
        textAlign: textAlign,
        textScaler: scaler,
        maxLines: maxLines,
        overflow: overflow,
      );
    }
    return Text(
      text!,
      style: style,
      textAlign: textAlign,
      semanticsLabel: semanticsLabel,
      textScaler: scaler,
      maxLines: maxLines,
      overflow: overflow,
    );
  }
}

/// [WholeWordText] for a parent that may ask its children for intrinsic sizes
/// (a list tile inside a dialog), where a [LayoutBuilder] cannot stand: a
/// child whose longest word is wider than the room is laid out at that word's
/// width and drawn smaller.
class ShrinkToWholeWords extends SingleChildRenderObjectWidget {
  const ShrinkToWholeWords({required Widget super.child, super.key});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderWholeWords();
}

class _RenderWholeWords extends RenderProxyBox {
  double _scale = 1;

  /// The width the child is laid out at when given [available].
  double _childWidth(double available) {
    if (!available.isFinite || available <= 0) return available;
    final word = child!.getMinIntrinsicWidth(double.infinity);
    // The engine lays glyphs out on whole pixels.
    return word > available ? word + _fitSlack : available;
  }

  BoxConstraints _forChild(BoxConstraints constraints, double width) =>
      width == constraints.maxWidth
      ? constraints
      : BoxConstraints(minWidth: width, maxWidth: width);

  @override
  void performLayout() {
    final width = _childWidth(constraints.maxWidth);
    final forChild = _forChild(constraints, width);
    child!.layout(forChild, parentUsesSize: true);
    _scale = forChild == constraints ? 1 : constraints.maxWidth / width;
    size = constraints.constrain(child!.size * _scale);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final width = _childWidth(constraints.maxWidth);
    final forChild = _forChild(constraints, width);
    final scale = forChild == constraints ? 1.0 : constraints.maxWidth / width;
    return constraints.constrain(child!.getDryLayout(forChild) * scale);
  }

  double _height(double width, double Function(double) of) {
    final childWidth = _childWidth(width);
    return childWidth == width
        ? of(width)
        : of(childWidth) * width / childWidth;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      _height(width, child!.getMinIntrinsicHeight);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _height(width, child!.getMaxIntrinsicHeight);

  @override
  double? computeDryBaseline(
    BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final width = _childWidth(constraints.maxWidth);
    final forChild = _forChild(constraints, width);
    final distance = child!.getDryBaseline(forChild, baseline);
    if (distance == null || forChild == constraints) return distance;
    return distance * constraints.maxWidth / width;
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final distance = child!.getDistanceToActualBaseline(baseline);
    return distance == null ? null : distance * _scale;
  }

  Matrix4 get _transform => Matrix4.diagonal3Values(_scale, _scale, 1);

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_scale == 1) {
      layer = null;
      context.paintChild(child!, offset);
      return;
    }
    layer = context.pushTransform(
      needsCompositing,
      offset,
      _transform,
      super.paint,
      oldLayer: layer as TransformLayer?,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.multiply(_transform);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    return result.addWithPaintTransform(
      transform: _transform,
      position: position,
      hitTest: (result, position) => child!.hitTest(result, position: position),
    );
  }
}
