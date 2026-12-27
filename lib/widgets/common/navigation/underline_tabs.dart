// lib/widgets/common/navigation/underline_tabs.dart
//
// A row of text tabs over a hairline, the chosen one in ink with a bar under
// it. For choosing how one
// list is shown; the page-level tabs are the TabBar the theme draws.
library;

import 'package:butlery/widgets/common/butlery_control_focus.dart';
import 'package:butlery/widgets/common/butlery_expanded_hit_area.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';

class UnderlineTabs<T> extends StatelessWidget {
  const UnderlineTabs({
    required this.values,
    required this.labelOf,
    required this.selected,
    required this.onChanged,
    this.activeBarColor,
    this.tight = false,
    this.textTabs = false,
    this.asChoice = false,
    this.enabledOf,
    this.fitAll = false,
    super.key,
  });

  final List<T> values;
  final String Function(T value) labelOf;
  final T selected;
  final ValueChanged<T> onChanged;

  /// The bar under the chosen tab.
  final Color? activeBarColor;

  /// True when the page is spaced by what is drawn: each tab keeps its drawn
  /// height instead of a 48 dp box and reports 48 dp to a screen reader. The
  /// caller puts the tabs in a [ButleryExpandedHitArea] inside a parent with
  /// room above and below, or accepts the shorter touch area.
  final bool tight;

  /// Tabs as wide as their words, left to right, the chosen one larger with a
  /// dark bar and no hairline (Hem's shelf, HM-24).
  final bool textTabs;

  /// True for a choice inside a form or sheet (U-22): a screen reader reads a
  /// radio group rather than tabs.
  final bool asChoice;

  /// False for a tab that cannot be picked right now; all can when null.
  final bool Function(T value)? enabledOf;

  /// True where every tab has to be in sight: tabs too wide for an equal
  /// share get widths by their words, and under large text the labels shrink
  /// until they fit side by side.
  final bool fitAll;

  static const double _bar = 2.5;
  static const double _tabPadding = AppDimensions.space24;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final labels = [for (final value in values) labelOf(value)];
        final share = constraints.maxWidth / values.length;
        // Under large text a two-word tab that wraps beside one-word tabs
        // reads as a mistake, so every label must fit its share on one line.
        final wordsFit = isLargeText(context)
            ? _widestLabel(context, labels) + _tabPadding <= share
            : widestWord(context, labels, AppTextStyles.labelLarge) +
                      _tabPadding <=
                  share;
        // Each label's room on one line, padding included.
        // A Text merges its style over the ambient one, so the measure does.
        final drawn = DefaultTextStyle.of(
          context,
        ).style.merge(AppTextStyles.labelLarge);
        final needs = !fitAll
            ? const <double>[]
            : [
                for (final label in labels)
                  singleLineWidth(context, label, drawn) + _tabPadding + 1,
              ];
        final crowded = needs.any((width) => width > share);
        final needed = needs.fold(0.0, (sum, width) => sum + width);
        final padding = values.length * (_tabPadding + 1);
        // The factor at the labels' own size: system text scaling need not be
        // linear.
        final size = AppTextStyles.labelLarge.fontSize!;
        final scale = MediaQuery.textScalerOf(context).scale(size) / size;
        final fitted = needs.isEmpty || needed <= constraints.maxWidth
            ? scale
            : scale * (constraints.maxWidth - padding) / (needed - padding);
        // The hairline sits under the chosen tab's bar rather than beside
        // it, so the two never read as a pair of stacked lines.
        Widget withHairline(Widget tabs) => Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SizedBox(
                height: 1,
                child: ColoredBox(color: cs.outlineVariant),
              ),
            ),
            tabs,
          ],
        );
        // A tab list, so a screen reader announces the tabs as a group
        // rather than as loose buttons.
        Widget tabBar(Widget child) => Semantics(
          role: asChoice ? SemanticsRole.radioGroup : SemanticsRole.tabBar,
          container: true,
          explicitChildNodes: true,
          child: child,
        );
        // Large text: tabs that cannot give each word its share keep their
        // words whole on one line and scroll sideways, rather than breaking
        // a word in two. The scroll view adds a semantics node of its own,
        // so the tab list sits inside it, directly over the tabs.
        if (textTabs) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: tabBar(
              Row(
                children: [
                  for (final value in values)
                    _ScrollIntoView(
                      active: value == selected,
                      child: _tab(context, cs, value, wrap: false),
                    ),
                ],
              ),
            ),
          );
        }
        // Never below the unscaled size.
        if (crowded && fitted >= 1) {
          return MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(fitted)),
            child: tabBar(
              withHairline(
                Row(
                  children: [
                    for (final (i, value) in values.indexed)
                      Expanded(
                        // The words shrink, the padding does not.
                        flex:
                            ((needs[i] - _tabPadding - 1) * fitted / scale +
                                    _tabPadding +
                                    1)
                                .round(),
                        child: _tab(context, cs, value, wrap: false),
                      ),
                  ],
                ),
              ),
            ),
          );
        }
        if (wordsFit) {
          return tabBar(
            withHairline(
              Row(
                children: [
                  for (final value in values)
                    Flexible(child: _tab(context, cs, value)),
                ],
              ),
            ),
          );
        }
        return withHairline(
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: tabBar(
              Row(
                children: [
                  for (final value in values)
                    _ScrollIntoView(
                      active: value == selected,
                      child: _tab(context, cs, value, wrap: false),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static double _widestLabel(BuildContext context, List<String> labels) =>
      labels
          .map(
            (label) =>
                singleLineWidth(context, label, AppTextStyles.labelLarge),
          )
          .fold(0.0, (widest, width) => width > widest ? width : widest);

  Widget _tab(
    BuildContext context,
    ColorScheme cs,
    T value, {
    bool wrap = true,
  }) {
    final isSelected = value == selected;
    final enabled = enabledOf?.call(value) ?? true;
    final tab = ButleryControlFocus(
      enforceMinSize: !tight,
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          onTap: enabled ? () => onChanged(value) : null,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: tight
                  ? AppDimensions.underlineTabHeight
                  : AppDimensions.minTouchTarget,
            ),
            child: Padding(
              padding: EdgeInsets.only(
                top: tight
                    ? 0
                    : AppDimensions.minTouchTarget -
                          AppDimensions.underlineTabHeight,
              ),
              child: Container(
                constraints: const BoxConstraints(
                  minHeight: AppDimensions.underlineTabHeight,
                ),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimensions.space12,
                ),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: isSelected
                          ? (activeBarColor ??
                                (textTabs
                                    ? cs.onSurface
                                    : AppModeColors.actionPrimary(
                                        cs.brightness,
                                      )))
                          : Colors.transparent,
                      width: _bar,
                    ),
                  ),
                ),
                child: ExcludeSemantics(
                  child: Text(
                    labelOf(value),
                    softWrap: wrap,
                    style:
                        (isSelected
                                ? (textTabs
                                      ? AppTextStyles.recipeCardTitle
                                      : AppTextStyles.labelLarge)
                                : (textTabs
                                      ? AppTextStyles.labelLarge
                                      : AppTextStyles.labelMedium))
                            .copyWith(
                              color: !enabled
                                  ? AppModeColors.textDisabled(cs.brightness)
                                  : isSelected
                                  ? cs.onSurface
                                  : cs.onSurfaceVariant,
                            ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (asChoice) {
      return Semantics(
        container: true,
        button: true,
        inMutuallyExclusiveGroup: true,
        checked: isSelected,
        enabled: enabled,
        label: labelOf(value),
        child: tab,
      );
    }
    if (tight) {
      return ButleryMinSizeSemantics(
        role: SemanticsRole.tab,
        label: labelOf(value),
        selected: isSelected,
        child: tab,
      );
    }
    return Semantics(
      container: true,
      role: SemanticsRole.tab,
      button: true,
      label: labelOf(value),
      selected: isSelected,
      child: tab,
    );
  }
}

/// Brings [child] into the visible part of the scroll view it sits in when it
/// becomes [active], so the chosen tab is never cut at the edge.
class _ScrollIntoView extends StatefulWidget {
  const _ScrollIntoView({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<_ScrollIntoView> createState() => _ScrollIntoViewState();
}

class _ScrollIntoViewState extends State<_ScrollIntoView> {
  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void didUpdateWidget(_ScrollIntoView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _reveal();
  }

  void _reveal() {
    if (!widget.active) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Only the tab strip scrolls; the page around it stays where it is.
      Scrollable.maybeOf(
        context,
      )?.position.ensureVisible(context.findRenderObject()!);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
