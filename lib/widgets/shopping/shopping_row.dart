// lib/widgets/shopping/shopping_row.dart
//
// The one row of a shopping list: a box,
// the name with its amount in the muted tone beside it, whatever the list
// needs at the right, and a hairline under. The personal list and the shared
// list both draw it; neither sets its own box, type or rule.
library;

import 'package:butlery/theme/span_styles.dart';
import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/reduced_motion.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/shopping/shopping_row_extras.dart';

class ShoppingRow extends StatefulWidget {
  const ShoppingRow({
    required this.name,
    required this.checked,
    this.amount,
    this.note,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.selectionMode = false,
    this.selected = false,
    this.muted = false,
    this.semanticIdentifier,
    this.semanticLabel,
    this.tapKey,
    this.below,
    this.extras,
    this.onShowDetails,
    super.key,
  });

  /// Where the name starts, measured from the row's leading edge: past the
  /// tick box and its gap. Content set under the name lines up with it.
  static const double textInset =
      ButleryCheckbox.boxSize + AppDimensions.space12;

  final String name;

  /// "3 dl", set after the name in the secondary tone. Empty or null when
  /// the name says it all.
  final String? amount;

  final String? note;
  final bool checked;

  /// Whatever the list puts at the right: a claim, a name badge.
  final Widget? trailing;

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// A row that is being picked draws the pick mark in front of the box and
  /// a selected one the selected surface.
  final bool selectionMode;
  final bool selected;

  /// Somebody else's row on a shared list: the text in the secondary tone.
  final bool muted;

  final String? semanticIdentifier;

  /// Overrides the node name; by default the screen reader hears what a tap
  /// does ("Bocka av", "Ta bort bocken", "Markera").
  final String? semanticLabel;

  /// Key of the tappable area, for tests.
  final Key? tapKey;

  /// Keys of the two other targets of a row with a sheet, for tests.
  static const Key boxTapKey = ValueKey('shopping-row-box-tap');
  static const Key detailsTapKey = ValueKey('shopping-row-details-tap');

  /// Drawn under the row, outside its tap area and its semantics node, so a
  /// control in it is its own target (the allergy reminder, BUT-2494).
  final Widget? below;

  /// Row 2 (amount and dishes) and row 3 (the badge) under the name, for a
  /// row that knows what it is for (BUT-2485). The amount then moves from the
  /// name line to row 2, so [amount] is not drawn. Null draws the row as it
  /// always was.
  final ShoppingRowExtras? extras;

  /// Opens the sheet of the dishes. Row 2 and row 3 are one tap target that
  /// calls it, apart from the name and the box, which still tick off. Null,
  /// or a row in selection mode, leaves them as plain text.
  final VoidCallback? onShowDetails;

  @override
  State<ShoppingRow> createState() => _ShoppingRowState();
}

class _ShoppingRowState extends State<ShoppingRow>
    with SingleTickerProviderStateMixin {
  static const double _boxSize = ButleryCheckbox.boxSize;
  static const double _pulseScale = 1.2;

  // The name's top inset in a row with a sheet. The box is centred on the
  // name's first line, whatever the text scale.
  static const double _nameTop = AppDimensions.space12;

  static double _centreOffset(double firstLine) =>
      (firstLine - ButleryCheckbox.boxSize) / 2;

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: AppMotion.micro,
  );
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: _pulseScale,
      ).chain(CurveTween(curve: AppMotion.curve)),
      weight: 50,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: _pulseScale,
        end: 1.0,
      ).chain(CurveTween(curve: AppMotion.curve)),
      weight: 50,
    ),
  ]).animate(_pulse);

  @override
  void didUpdateWidget(ShoppingRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The fill still changes under reduced motion, just without the pulse.
    if (oldWidget.checked != widget.checked && !isReducedMotion(context)) {
      _pulse.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final selected = widget.selected;
    final quiet = widget.checked || widget.muted;
    final nameColor = quiet ? cs.onSurfaceVariant : cs.onSurface;
    final decoration = widget.checked
        ? TextDecoration.lineThrough
        : TextDecoration.none;
    final extras = widget.extras;
    final amount = extras == null ? widget.amount : null;
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1;
    final split =
        extras != null && widget.onShowDetails != null && !widget.selectionMode;

    final nameLine = WholeWordText.rich(
      TextSpan(
        children: [
          TextSpan(text: _startWithCapital(widget.name)),
          if (amount != null && amount.isNotEmpty)
            TextSpan(
              text: ' $amount',
              style: SpanStyles.colour(cs.onSurfaceVariant),
            ),
        ],
      ),
      style: AppTextStyles.contentTitle.copyWith(
        color: nameColor,
        decoration: decoration,
      ),
      // BUT-2193 (Malin, 2026-10-03): a row may cut a long name at the normal
      // text size.
      maxLines: largeText ? null : 2,
    );
    final noteLine = widget.note?.isNotEmpty == true
        ? Padding(
            padding: const EdgeInsets.only(top: AppDimensions.space4),
            child: Text(
              widget.note!,
              style: AppTextStyles.bodySmall.copyWith(
                color: cs.onSurfaceVariant,
                decoration: decoration,
              ),
              maxLines: largeText ? null : 1,
              overflow: largeText ? null : TextOverflow.ellipsis,
            ),
          )
        : null;

    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          // A chosen row is surface.selected with a 1.5 px text.primary edge
          // primaryContainer is
          // surface.selected in both schemes.
          color: selected ? cs.primaryContainer : null,
          border: selected
              ? Border.all(
                  color: cs.onSurface,
                  width: AppDimensions.borderWidthOutlinedEdge,
                )
              : Border(bottom: BorderSide(color: cs.outlineVariant)),
        ),
        child: _withBelow(
          split
              ? _splitRow(context, cs, nameLine, noteLine, extras)
              : _wholeRow(
                  context,
                  cs,
                  nameLine,
                  noteLine,
                  extras == null
                      ? null
                      : ShoppingRowDetailLines(
                          extras: extras,
                          decoration: decoration,
                        ),
                ),
        ),
      ),
    );
  }

  /// The row as one tap target: how every row was drawn before BUT-2485, and
  /// still how a row in selection mode or without a sheet is.
  Widget _wholeRow(
    BuildContext context,
    ColorScheme cs,
    Widget nameLine,
    Widget? noteLine,
    Widget? detailLines,
  ) {
    final selected = widget.selected;
    return Semantics(
      identifier: widget.semanticIdentifier,
      label: _tapLabel(context),
      button: true,
      checked: widget.selectionMode ? null : widget.checked,
      selected: widget.selectionMode ? selected : null,
      enabled: widget.onTap != null,
      child: Material(
        type: MaterialType.transparency,
        child: PressFill(
          surface: PressSurface.base,
          child: InkWell(
            key: widget.tapKey,
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppDimensions.minTouchTarget,
              ),
              child: Row(
                children: [
                  if (widget.selectionMode) ..._selectionMark(cs),
                  _box(context, cs),
                  const SizedBox(width: AppDimensions.space12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        nameLine,
                        ?noteLine,
                        if (detailLines != null)
                          Padding(
                            padding: const EdgeInsets.only(
                              top: AppDimensions.space4,
                            ),
                            child: detailLines,
                          ),
                      ],
                    ),
                  ),
                  if (widget.trailing != null) widget.trailing!,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The box and the name tick off; the lines under the name open the sheet.
  /// The box's target is as wide as the minimum target and as tall as the
  /// row, reaching [ShoppingRow.textInset] and past it under the name, which
  /// ticks off too.
  Widget _splitRow(
    BuildContext context,
    ColorScheme cs,
    Widget nameLine,
    Widget? noteLine,
    ShoppingRowExtras extras,
  ) {
    final checkLabel = _tapLabel(context);
    final nameStyle = AppTextStyles.contentTitle;
    final firstLine = MediaQuery.textScalerOf(
      context,
    ).scale(nameStyle.fontSize! * nameStyle.height!);
    return Row(
      children: [
        Expanded(
          child: Material(
            type: MaterialType.transparency,
            child: Stack(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      identifier: widget.semanticIdentifier,
                      label: checkLabel,
                      button: true,
                      checked: widget.checked,
                      enabled: widget.onTap != null,
                      child: PressFill(
                        surface: PressSurface.base,
                        child: InkWell(
                          key: widget.tapKey,
                          onTap: widget.onTap,
                          onLongPress: widget.onLongPress,
                          // The inset is inside the target: where only
                          // the semantics node takes a click (web, screen
                          // readers) it has to reach the ring (BUT-2728).
                          child: Padding(
                            padding: const EdgeInsetsDirectional.only(
                              start: ShoppingRow.textInset,
                              top: _nameTop,
                              bottom: AppDimensions.space4,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [nameLine, ?noteLine],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: ShoppingRow.textInset,
                      ),
                      child: Semantics(
                        container: true,
                        button: true,
                        label: context.l10n.shoppingShowOrigins,
                        child: PressFill(
                          surface: PressSurface.base,
                          child: InkWell(
                            key: ShoppingRow.detailsTapKey,
                            onTap: widget.onShowDetails,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                minHeight: AppDimensions.minTouchTarget,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.only(
                                  bottom: AppDimensions.space8,
                                ),
                                child: ShoppingRowDetailLines(
                                  extras: extras,
                                  decoration: widget.checked
                                      ? TextDecoration.lineThrough
                                      : TextDecoration.none,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                PositionedDirectional(
                  start: 0,
                  top: 0,
                  bottom: 0,
                  width: AppDimensions.minTouchTarget,
                  child: ExcludeSemantics(
                    child: PressFill(
                      surface: PressSurface.base,
                      child: InkWell(
                        key: ShoppingRow.boxTapKey,
                        onTap: widget.onTap,
                        onLongPress: widget.onLongPress,
                        child: Align(
                          alignment: AlignmentDirectional.topStart,
                          child: Padding(
                            padding: EdgeInsetsDirectional.only(
                              top: _nameTop + _centreOffset(firstLine),
                            ),
                            child: _box(context, cs),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (widget.trailing != null) widget.trailing!,
      ],
    );
  }

  String _tapLabel(BuildContext context) =>
      widget.semanticLabel ??
      (widget.selectionMode
          ? context.l10n.a11yShoppingSelectItem
          : (widget.checked
                ? context.l10n.a11yShoppingItemChecked
                : context.l10n.a11yShoppingItemUnchecked));

  List<Widget> _selectionMark(ColorScheme cs) => [
    ButleryIcon(
      widget.selected ? ButleryIcons.circleCheck : ButleryIcons.circle,
      color: widget.selected ? cs.onSurface : cs.onSurfaceVariant,
      size: AppDimensions.iconSizeM,
    ),
    const SizedBox(width: AppDimensions.space12),
  ];

  Widget _withBelow(Widget row) {
    final below = widget.below;
    if (below == null) return row;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [row, below],
    );
  }

  Widget _box(BuildContext context, ColorScheme cs) {
    final checked = widget.checked;
    return ScaleTransition(
      scale: _scale,
      child: ButleryAnimatedOutlinedBox(
        duration: AppMotion.micro.respectingMotion(context),
        curve: AppMotion.curve,
        width: _boxSize,
        height: _boxSize,
        radius: _boxSize / 2,
        // Ticked: control.checked.background, ink in both modes. Unticked:
        // the control edge, 1 wide (V-169).
        borderColor: checked ? cs.primary : cs.outline,
        borderWidth: AppDimensions.borderWidthStandard,
        color: checked ? cs.primary : null,
        child: AnimatedSwitcher(
          duration: AppMotion.micro.respectingMotion(context),
          switchInCurve: AppMotion.curve,
          switchOutCurve: AppMotion.curve,
          child: checked
              ? ButleryIcon(
                  ButleryIcons.check,
                  key: const ValueKey('check-icon'),
                  size: AppDimensions.iconSizeS,
                  color: cs.onPrimary,
                )
              : const SizedBox.shrink(key: ValueKey('empty-icon')),
        ),
      ),
    );
  }
}

// Rows show names alike whatever case they were stored in, without
// rewriting the stored data.
String _startWithCapital(String name) =>
    name.isEmpty ? name : '${name[0].toUpperCase()}${name.substring(1)}';
