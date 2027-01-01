import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/animation_utils.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/feedback/inline_warning.dart';
import 'package:butlery/viewmodels/recipe_form/ingredient_section_state.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/widgets/common/input/butlery_row_field.dart';
import 'package:butlery/widgets/recipe/recipe_form/ingredient_slip_hint.dart';
import 'package:butlery/widgets/recipe/recipe_form/step_merge_link.dart';

/// The sectioned ingredient editor (PR #211), also used for steps with step
/// headings (BUT-2518). Renders an ordered list of
/// component headings ("Deg", "Fyllning") and ingredient lines as a single
/// reorderable list. Headings can be added, renamed, deleted, and dragged;
/// lines can be dragged or reassigned via a non-drag "Flytta till rubrik"
/// menu (WCAG 2.1.1 — drag-only would be inaccessible).
///
/// This widget is stateless over the form's [IngredientSectionState] +
/// FormFieldsManager: it maps each [LineRow] to the next line controller in
/// order, and each [HeadingRow] to its stable-id controller. All mutations go
/// back through the callbacks (which keep the sidecar + manager in lockstep).
class SectionedIngredientListBuilder extends StatelessWidget {
  final String label;
  final List<IngredientRow> rows;
  final List<TextEditingController> lineControllers;
  final TextEditingController Function(String headingId) headingControllerFor;

  final void Function(int lineIndex, String value) onLineChanged;
  final VoidCallback onAddLine;

  /// Called after a frame once the last line has text; must add a line only
  /// when the last line is still non-empty.
  final VoidCallback onLastLineFilled;
  final void Function(int lineIndex) onRemoveLine;
  final void Function(int fromRow, int toRow) onReorder;
  final VoidCallback onAddHeading;
  final void Function(String headingId) onRemoveHeading;
  final void Function(int fromRow, String? headingId) onMoveLineToSection;

  final bool canAddHeading;
  final int maxLength;

  /// The step editor's remove label and key prefix; null means the
  /// ingredient ones.
  final String? removeLineLabel;
  final String keyPrefix;

  /// The list's heading; null shows [label].
  final String? title;

  /// When set, a [StepMergeLink] sits under a line whose next line follows it
  /// directly (no heading between).
  final void Function(int lineIndex)? onMergeWithNext;

  /// What is said under a line's field; null says nothing under any.
  final Widget Function(int lineIndex)? noteUnderLine;

  /// Whether a line whose food looks misspelled gets an [IngredientSlipHint].
  final bool asksAboutSlips;

  /// A line under a heading, such as "från ditt recept · 1 sats" under a
  /// baked-in part (BUT-2519); null shows none.
  final String? Function(String headingId)? headingSubtitleFor;

  /// Replaces a heading's delete button, such as a baked-in part's menu.
  final Widget? Function(String headingId)? headingTrailingFor;

  /// A control under the add buttons ("Lägg till del från recept").
  final Widget? footer;

  /// A control at the end of the list's heading line, such as "Tala in".
  final Widget? headerTrailing;

  const SectionedIngredientListBuilder({
    super.key,
    required this.label,
    required this.rows,
    required this.lineControllers,
    required this.headingControllerFor,
    required this.onLineChanged,
    required this.onAddLine,
    required this.onLastLineFilled,
    required this.onRemoveLine,
    required this.onReorder,
    required this.onAddHeading,
    required this.onRemoveHeading,
    required this.onMoveLineToSection,
    required this.canAddHeading,
    this.maxLength = 500,
    this.removeLineLabel,
    this.title,
    this.keyPrefix = '',
    this.onMergeWithNext,
    this.noteUnderLine,
    this.asksAboutSlips = false,
    this.headingSubtitleFor,
    this.headingTrailingFor,
    this.footer,
    this.headerTrailing,
  });

  /// (id, label) of every heading currently in the list — feeds the
  /// "Flytta till rubrik" menu.
  List<({String id, String label})> get _headings => [
    for (final r in rows)
      if (r is HeadingRow)
        (id: r.id, label: headingControllerFor(r.id).text.trim()),
  ];

  @override
  Widget build(BuildContext context) {
    // Computed once per build (not per line row) and threaded down.
    final headings = _headings;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (headerTrailing == null)
          Text(title ?? label, style: AppTextStyles.labelLarge)
        else
          Row(
            children: [
              Expanded(
                child: Text(title ?? label, style: AppTextStyles.labelLarge),
              ),
              headerTrailing!,
            ],
          ),
        const SizedBox(height: AppDimensions.space8),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: rows.length,
          // ignore: deprecated_member_use
          onReorder: onReorder,
          proxyDecorator: _proxyDecorator,
          itemBuilder: (context, index) => _buildRow(context, index, headings),
        ),
        const SizedBox(height: AppDimensions.space4),
        Wrap(
          children: [
            ButleryTextButton(
              icon: ButleryIcons.plus,
              label: context.l10n.commonAddWithLabel(label.toLowerCase()),
              onPressed: onAddLine,
            ),
            ButleryTextButton(
              icon: ButleryIcons.plus,
              label: context.l10n.recipeAddIngredientHeading,
              onPressed: canAddHeading ? onAddHeading : null,
            ),
          ],
        ),
        ?footer,
      ],
    );
  }

  Widget _buildRow(
    BuildContext context,
    int index,
    List<({String id, String label})> headings,
  ) {
    // Determine this row's line index (for line rows) by counting line rows
    // before it — the same order lineControllers are supplied in.
    var lineIndex = 0;
    for (var i = 0; i < index; i++) {
      if (rows[i] is LineRow) lineIndex++;
    }
    final row = rows[index];
    if (row is HeadingRow) {
      return _buildHeadingRow(context, index, row.id);
    }
    return _buildLineRow(
      context,
      index,
      lineIndex,
      headings,
      unread: (row as LineRow).unread,
      struck: row.struck,
      mergesWithNext:
          index + 1 < rows.length &&
          rows[index + 1] is LineRow &&
          StepMergeLink.showsUnder(lineControllers, lineIndex),
    );
  }

  Widget _buildHeadingRow(BuildContext context, int rowIndex, String id) {
    final cs = Theme.of(context).colorScheme;
    final controller = headingControllerFor(id);
    final removeHeading = context.l10n.a11yRemoveIngredientHeading;
    final subtitle = headingSubtitleFor?.call(id);
    return Padding(
      key: ValueKey('${keyPrefix}hdr_$id'),
      padding: const EdgeInsets.only(bottom: AppDimensions.space4),
      // header:true flags the row as a heading. It carries NO label — a label
      // here would absorb the delete button's own Semantics.
      child: Semantics(
        header: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: cs.primaryContainer,
            border: BorderDirectional(
              start: BorderSide(
                color: cs.onSurface,
                width: AppDimensions.borderWidthMarker,
              ),
            ),
          ),
          child: _withSubtitle(
            context,
            subtitle,
            Row(
              children: [
                ReorderableDragStartListener(
                  index: rowIndex,
                  child: const Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: AppDimensions.space4,
                      end: AppDimensions.space4,
                    ),
                    child: ButleryIcon(
                      ButleryIcons.drag,
                      size: AppDimensions.iconSizeM,
                    ),
                  ),
                ),
                Expanded(
                  child: ButleryRowField(
                    controller: controller,
                    hintText: context.l10n.recipeIngredientHeadingHint,
                    style: AppTextStyles.titleSmall.copyWith(
                      color: cs.onPrimaryContainer,
                    ),
                    maxLines: 1,
                    keyboardType: TextInputType.text,
                    textInputAction: TextInputAction.done,
                    textCapitalization: TextCapitalization.sentences,
                    maxLength: IngredientSectionState.maxHeadingLength,
                  ),
                ),
                // ≥48dp tap target; the Semantics label (not a tooltip) gives
                // the button its accessible NAME — Flutter's Tooltip contributes
                // a tooltip property, not a label, so this is what a screen
                // reader speaks and what find.bySemanticsLabel matches.
                headingTrailingFor?.call(id) ??
                    Semantics(
                      label: removeHeading,
                      container: true,
                      button: true,
                      excludeSemantics: true,
                      onTap: () => onRemoveHeading(id),
                      child: AppIconButton(
                        icon: ButleryIcons.trash2,
                        semanticLabel: removeHeading,
                        onPressed: () => onRemoveHeading(id),
                      ),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _withSubtitle(BuildContext context, String? subtitle, Widget row) {
    if (subtitle == null) return row;
    final color = Theme.of(context).colorScheme.onPrimaryContainer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        row,
        Padding(
          padding: const EdgeInsetsDirectional.only(
            start: AppDimensions.space32,
            bottom: AppDimensions.space8,
          ),
          child: Row(
            children: [
              ButleryIcon(
                ButleryIcons.link,
                size: AppDimensions.iconSizeS,
                color: color,
              ),
              const SizedBox(width: AppDimensions.space4),
              Flexible(
                child: Text(
                  subtitle,
                  style: AppTextStyles.bodySmall.copyWith(color: color),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLineRow(
    BuildContext context,
    int rowIndex,
    int lineIndex,
    List<({String id, String label})> headings, {
    required bool unread,
    required bool struck,
    required bool mergesWithNext,
  }) {
    // Defensive: never index past the supplied controllers.
    if (lineIndex >= lineControllers.length) {
      return SizedBox.shrink(
        key: ValueKey('${keyPrefix}ing_line_missing_$rowIndex'),
      );
    }
    final removeLine =
        removeLineLabel ??
        context.l10n.commonRemoveLabel(context.l10n.recipeIngredient);
    final fieldRow = ButleryFieldRow(
      children: [
        ReorderableDragStartListener(
          index: rowIndex,
          child: const Padding(
            padding: EdgeInsetsDirectional.only(end: AppDimensions.space4),
            child: ButleryIcon(
              ButleryIcons.drag,
              size: AppDimensions.iconSizeM,
            ),
          ),
        ),
        Expanded(
          child: ButleryRowField(
            controller: lineControllers[lineIndex],
            hintText: unread && lineControllers[lineIndex].text.trim().isEmpty
                ? context.l10n.unreadIngredientEmpty
                : '$label ${lineIndex + 1}',
            maxLength: maxLength,
            onChanged: (value) => _handleLineChange(lineIndex, value),
          ),
        ),
        // Non-drag reassignment — only meaningful once a heading exists.
        if (headings.isNotEmpty)
          _buildMoveToSectionMenu(context, rowIndex, headings),
        if (lineControllers.length > 1)
          Semantics(
            label: removeLine,
            container: true,
            button: true,
            excludeSemantics: true,
            onTap: () => onRemoveLine(lineIndex),
            child: AppIconButton(
              icon: ButleryIcons.trash2,
              semanticLabel: removeLine,
              onPressed: () => onRemoveLine(lineIndex),
            ),
          ),
      ],
    );

    // One stable structure for marked and unmarked rows: the field keeps its
    // state (focus, cursor) when the mark clears on the first keystroke.
    final blank = lineControllers[lineIndex].text.trim().isEmpty;
    final unreadNote = blank
        ? context.l10n.unreadIngredientEmpty
        : context.l10n.unreadIngredientPartial;
    final onMerge = onMergeWithNext;
    return Column(
      key: ValueKey('${keyPrefix}ing_line_$lineIndex'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            border: unread || struck
                ? BorderDirectional(
                    start: BorderSide(
                      color: context.modeColors.warning,
                      width: AppDimensions.borderWidthMarker,
                    ),
                  )
                : null,
          ),
          child: asksAboutSlips
              ? IngredientSlipHint(
                  controller: lineControllers[lineIndex],
                  onChanged: (value) => onLineChanged(lineIndex, value),
                  child: fieldRow,
                )
              : fieldRow,
        ),
        // A blank field's own hint already says it could not be read.
        if (unread && !(struck && blank))
          _buildNote(context, 'ing_unread_note_$lineIndex', unreadNote),
        if (struck)
          _buildNote(
            context,
            'ing_struck_note_$lineIndex',
            context.l10n.struckIngredientNote,
          ),
        ?noteUnderLine?.call(lineIndex),
        if (onMerge != null && mergesWithNext)
          StepMergeLink(index: lineIndex, onMerge: onMerge),
      ],
    );
  }

  Widget _buildNote(BuildContext context, String key, String text) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: AppDimensions.space8,
        top: AppDimensions.space4,
        bottom: AppDimensions.space4,
      ),
      // Merged so a screen reader reads the note as one phrase.
      child: Semantics(
        container: true,
        child: InlineWarning(
          key: ValueKey(key),
          icon: ButleryIcons.triangleAlert,
          color: context.modeColors.warning,
          textColor: AppModeColors.textWarning(Theme.of(context).brightness),
          text: text,
        ),
      ),
    );
  }

  Widget _buildMoveToSectionMenu(
    BuildContext context,
    int rowIndex,
    List<({String id, String label})> headings,
  ) {
    // PopupMenuButton never reports a null value as a selection, so
    // "no section" travels as an empty id.
    return ButleryMenu<String>(
      icon: ButleryIcons.move,
      semanticLabel: context.l10n.recipeMoveToSection,
      onSelected: (headingId) =>
          onMoveLineToSection(rowIndex, headingId.isEmpty ? null : headingId),
      choices: [
        ButleryMenuChoice<String>(
          value: '',
          label: context.l10n.recipeMoveToSectionNone,
        ),
        for (final h in headings)
          ButleryMenuChoice<String>(
            value: h.id,
            label: h.label.isEmpty
                ? context.l10n.recipeIngredientHeadingHint
                : h.label,
          ),
      ],
    );
  }

  void _handleLineChange(int lineIndex, String value) {
    onLineChanged(lineIndex, value);
    // A paste, dictation or word suggestion lands several characters in one
    // change, so the trigger is "the last line has text", not its length.
    if (lineIndex == lineControllers.length - 1 && value.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onLastLineFilled());
    }
  }

  Widget _proxyDecorator(Widget child, int index, Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final elevation = AnimationUtils.shouldAnimate(context)
            ? animation.value * 4
            : 4.0;
        return Material(elevation: elevation, child: child);
      },
      child: child,
    );
  }
}
