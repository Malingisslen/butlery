/// The week menu's wish field, shut and opened (Malin 2026-12-06/07).
///
/// Shut, it sits half over the bottom edge of the dark top, so it reads as
/// opening inside the green. Opened, the dark top grows into a box holding
/// the field and the ready-made wishes, a scrim lies over the week below and
/// the main button stands over the keyboard. Nothing here asks a model: the
/// field is text, the chips fill it and the button is the one the footer has.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:butlery/widgets/menu/veckomeny_prompt_row.dart';
import 'package:butlery/widgets/menu/veckomeny_selection_widgets.dart';

class VeckomenyWishTop extends StatelessWidget {
  const VeckomenyWishTop({
    super.key,
    required this.open,
    required this.controller,
    required this.focusNode,
    required this.isGenerating,
    required this.onClear,
    required this.onChanged,
    this.voiceButton,
    this.chips,
  });

  final bool open;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isGenerating;
  final VoidCallback onClear;
  final VoidCallback onChanged;
  final Widget? voiceButton;

  /// The ready-made wishes, shown inside the opened box only.
  final Widget? chips;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final margin = ButleryTopBar.sideMargin(context);
    return Stack(
      children: [
        // Shut: the dark ends at the field's middle line, since the field has
        // the same air above and below it. Opened: all of it is dark.
        Positioned.fill(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: ColoredBox(color: cs.primary)),
              if (!open) const Expanded(child: SizedBox.shrink()),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            margin,
            AppDimensions.space12,
            margin,
            open ? AppDimensions.space16 : AppDimensions.space12,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              VeckomenyPromptRow(
                key: const ValueKey('veckomeny-wish-row'),
                controller: controller,
                focusNode: focusNode,
                isGenerating: isGenerating,
                compact: !open,
                showQuestion: false,
                onClear: onClear,
                onChanged: onChanged,
                voiceButton: voiceButton,
              ),
              if (open && chips != null) ...[
                const SizedBox(height: AppDimensions.space16),
                // The chips and their heading take the dark theme's colours:
                // on the ink plate the light theme's would not show.
                Theme(data: AppTheme.darkTheme, child: chips!),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The week under the opened box, dimmed. A tap closes the box.
class VeckomenyWishScrim extends StatelessWidget {
  const VeckomenyWishScrim({super.key, required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: context.l10n.a11yMenuWishBoxClose,
      onTap: onClose,
      child: GestureDetector(
        key: const ValueKey('veckomeny-wish-scrim'),
        excludeFromSemantics: true,
        behavior: HitTestBehavior.opaque,
        onTap: onClose,
        child: ColoredBox(
          color: Theme.of(context).colorScheme.scrim,
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

/// The main button of the opened box, over the keyboard. [label] and
/// [onPressed] are the footer's, so one wish starts one run whichever button
/// was tapped. It stands in the page's floating slot, as wide as the field.
class VeckomenyWishButton extends StatelessWidget {
  const VeckomenyWishButton({
    super.key,
    required this.label,
    required this.onPressed,
    required this.busy,
  });

  final String label;
  final VoidCallback onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final margin = ButleryTopBar.sideMargin(context);
    return LayoutBuilder(
      builder: (context, constraints) => SizedBox(
        width: constraints.maxWidth - 2 * margin,
        child: KeyedSubtree(
          key: const ValueKey('test-veckomeny-wish-generate'),
          child: VeckomenyGenerateButton(
            label: label,
            busy: busy,
            busyLabel: label,
            onGenerate: onPressed,
            expand: true,
            reasonBelow: false,
          ),
        ),
      ),
    );
  }
}
