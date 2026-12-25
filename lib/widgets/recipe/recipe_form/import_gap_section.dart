/// The box in an import review where the import left something out (BUT-2484).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/import/gap_text_reader.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/recipe/dashed_outline.dart';
import 'package:butlery/widgets/recipe/recipe_form/import_gap_fill.dart';

/// Shows the box for [gap] while the recipe has nothing there, above or below
/// the field it is about.
///
/// The ingredient and step lists are left out until the user writes there or
/// the gap is filled; [heading] names the section meanwhile.
class ImportGapSection extends StatefulWidget {
  const ImportGapSection({
    required this.gap,
    required this.viewModel,
    required this.active,
    required this.child,
    this.heading,
    this.titleController,
    this.yieldController,
    this.titleFocusNode,
    super.key,
  });

  final ImportGap gap;
  final RecipeFormViewModel viewModel;

  /// Whether this form is an import review.
  final bool active;
  final Widget child;

  /// Set for a list, which the box stands in for.
  final String? heading;
  final TextEditingController? titleController;
  final TextEditingController? yieldController;
  final FocusNode? titleFocusNode;

  @override
  State<ImportGapSection> createState() => _ImportGapSectionState();
}

class _ImportGapSectionState extends State<ImportGapSection> {
  final _fields = FocusNode(skipTraversal: true, canRequestFocus: false);

  // Once the field has been shown it stays, so that emptying it again does not
  // take away the row being typed in.
  bool _shown = false;

  bool get _filled {
    final vm = widget.viewModel;
    return switch (widget.gap) {
      ImportGap.title => vm.title.trim().isNotEmpty,
      ImportGap.ingredients => vm.ingredients.any((i) => i.trim().isNotEmpty),
      ImportGap.steps => vm.instructions.any((i) => i.trim().isNotEmpty),
      ImportGap.portions =>
        (vm.portions ?? 0) > 0 || vm.yieldText.trim().isNotEmpty,
    };
  }

  @override
  void dispose() {
    _fields.dispose();
    super.dispose();
  }

  void _writeHere() {
    if (widget.gap == ImportGap.title) {
      widget.titleFocusNode?.requestFocus();
      return;
    }
    setState(() => _shown = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _fields.descendants
          .where(
            (node) =>
                node.context?.findAncestorStateOfType<EditableTextState>() !=
                null,
          )
          .firstOrNull
          ?.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final marked =
        widget.active && widget.viewModel.importGaps.contains(widget.gap);
    final filled = _filled;
    if (filled) _shown = true;
    final box = marked && !filled;
    final list = widget.heading != null;
    final flow = ImportGapFill(
      gap: widget.gap,
      viewModel: widget.viewModel,
      titleController: widget.titleController,
      yieldController: widget.yieldController,
      writeHere: _writeHere,
    );

    final card = Padding(
      padding: EdgeInsets.only(
        top: list ? 0 : AppDimensions.space8,
        bottom: list && _shown ? AppDimensions.space12 : 0,
      ),
      child: _GapCard(
        gap: widget.gap,
        body: _body(context),
        onPhoto: () => flow.photo(context),
        onPaste: () => flow.paste(context),
        onWrite: () => flow.write(context),
        onDontKnow: widget.gap == ImportGap.portions
            ? () => widget.viewModel.dismissImportGap(widget.gap)
            : null,
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (box && list) ...[
          if (!_shown) ...[
            Semantics(
              header: true,
              child: Text(widget.heading!, style: AppTextStyles.labelLarge),
            ),
            const SizedBox(height: AppDimensions.space8),
          ],
          card,
        ],
        if (!box || !list || _shown)
          Focus(
            key: const ValueKey('importGapField'),
            focusNode: _fields,
            child: widget.child,
          ),
        if (box && !list) card,
      ],
    );
  }

  String _body(BuildContext context) {
    final l10n = context.l10n;
    final vm = widget.viewModel;
    final hasIngredients = vm.ingredients.any((i) => i.trim().isNotEmpty);
    return switch (widget.gap) {
      ImportGap.title => l10n.importGapTitleBody,
      ImportGap.portions => l10n.importGapPortionsBody,
      ImportGap.ingredients =>
        vm.instructions.any((i) => i.trim().isNotEmpty)
            ? l10n.importGapIngredientsBodyWithSteps
            : l10n.importGapIngredientsBody,
      ImportGap.steps when !hasIngredients => l10n.importGapStepsBody,
      ImportGap.steps =>
        (vm.sourceUrl?.startsWith('http') ?? false)
            ? l10n.importGapStepsBodyPage
            : l10n.importGapStepsBodyText,
    };
  }
}

class _GapCard extends StatelessWidget {
  const _GapCard({
    required this.gap,
    required this.body,
    required this.onPhoto,
    required this.onPaste,
    required this.onWrite,
    this.onDontKnow,
  });

  final ImportGap gap;
  final String body;
  final VoidCallback onPhoto;
  final VoidCallback onPaste;
  final VoidCallback onWrite;

  /// Closes the box with nothing filled in.
  final VoidCallback? onDontKnow;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final heading = switch (gap) {
      ImportGap.title => l10n.importGapTitleHeading,
      ImportGap.ingredients => l10n.importGapIngredientsHeading,
      ImportGap.steps => l10n.importGapStepsHeading,
      ImportGap.portions => l10n.importGapPortionsHeading,
    };
    final part = importGapPart(l10n, gap);
    final ways = [
      _Way(
        key: ValueKey('importGap.${gap.name}.photo'),
        icon: ButleryIcons.camera,
        label: l10n.importGapPhoto,
        semanticLabel: l10n.a11yImportGapPhoto(part),
        onTap: onPhoto,
      ),
      _Way(
        key: ValueKey('importGap.${gap.name}.paste'),
        icon: ButleryIcons.clipboard,
        label: l10n.importBoxPaste,
        semanticLabel: l10n.a11yImportGapPaste(part),
        onTap: onPaste,
      ),
      _Way(
        key: ValueKey('importGap.${gap.name}.write'),
        icon: ButleryIcons.pencil,
        label: l10n.permFallbackWriteYourself,
        semanticLabel: l10n.a11yImportGapWrite(part),
        onTap: onWrite,
      ),
    ];

    return DashedOutline(
      key: ValueKey('importGap.${gap.name}'),
      color: AppModeColors.actionPrimary(cs.brightness),
      radius: AppDimensions.radiusCard,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.modeColors.surfaceTintAccent,
          borderRadius: BorderRadius.circular(AppDimensions.radiusCard),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppDimensions.space16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Row(
                  children: [
                    ButleryIcon(
                      ButleryIcons.triangleAlert,
                      size: AppDimensions.iconSizeM,
                      color: AppModeColors.textWarning(cs.brightness),
                    ),
                    const SizedBox(width: AppDimensions.space8),
                    Expanded(
                      child: Text(
                        heading,
                        style: AppTextStyles.bodyBold.copyWith(
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppDimensions.space8),
              Text(
                body,
                style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
              ),
              const SizedBox(height: AppDimensions.space12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final third =
                      (constraints.maxWidth - 2 * AppDimensions.space8) / 3;
                  // A label word that does not fit its third would break
                  // between letters, so the buttons stack instead.
                  final stacked =
                      widestWord(context, [
                        for (final way in ways) way.label,
                      ], AppTextStyles.labelLarge) >
                      third - 2 * AppDimensions.space4;
                  if (stacked) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, way) in ways.indexed) ...[
                          if (i > 0)
                            const SizedBox(height: AppDimensions.space8),
                          way,
                        ],
                      ],
                    );
                  }
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, way) in ways.indexed) ...[
                          if (i > 0)
                            const SizedBox(width: AppDimensions.space8),
                          Expanded(child: way),
                        ],
                      ],
                    ),
                  );
                },
              ),
              if (onDontKnow != null) ...[
                const SizedBox(height: AppDimensions.space8),
                ButleryTextButton(
                  key: ValueKey('importGap.${gap.name}.dontKnow'),
                  label: l10n.portionsDontKnow,
                  semanticLabel: l10n.a11yImportGapDontKnow,
                  onPressed: onDontKnow,
                  expanded: true,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// One way to fill a gap: the glyph over the word.
class _Way extends StatelessWidget {
  const _Way({
    required this.icon,
    required this.label,
    required this.semanticLabel,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppDimensions.radiusButton),
      side: BorderSide(color: cs.outline),
    );
    return Semantics(
      label: semanticLabel,
      button: true,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: context.modeColors.surfaceCard,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: PressFill(
          surface: PressSurface.raised,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppDimensions.minTouchTarget,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimensions.space4,
                  vertical: AppDimensions.space8,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ButleryIcon(
                      icon,
                      size: AppDimensions.iconSizeM,
                      color: cs.onSurface,
                    ),
                    const SizedBox(height: AppDimensions.space4),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      style: AppTextStyles.labelLarge.copyWith(
                        color: cs.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
