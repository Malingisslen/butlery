/// The week menu's prompt: one field, with the question above it, or, on a
/// week that is already planned, the field alone with the question as its
/// placeholder. The main button is in the bottom row (VeckomenyFooterRow); an
/// empty field is a wish too. Generating stays switched off offline with the
/// reason in words under the field.
library;

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/menu/veckomeny_selection_widgets.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';

class VeckomenyPromptRow extends StatelessWidget {
  const VeckomenyPromptRow({
    super.key,
    required this.controller,
    required this.isGenerating,
    required this.compact,
    required this.onClear,
    required this.onChanged,
    this.focusNode,
    this.voiceButton,
    this.showQuestion = true,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool isGenerating;

  /// Field only, the question as its placeholder, until there is text.
  final bool compact;
  final VoidCallback onClear;
  final VoidCallback onChanged;
  final Widget? voiceButton;

  /// False where the question already stands above the field, as in the
  /// opened wish box.
  final bool showQuestion;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final hasText = controller.text.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!compact && showQuestion) ...[
          Text(
            l10n.menuPromptQuestion,
            style: AppTextStyles.labelLarge.copyWith(color: cs.onSurface),
          ),
          const SizedBox(height: AppDimensions.space8),
        ],
        StyledInput(
          key: const ValueKey('veckomeny-prompt-field'),
          controller: controller,
          focusNode: focusNode,
          enabled: !isGenerating,
          hint: compact ? l10n.menuPromptQuestion : l10n.menuPromptHint,
          semanticLabel: l10n.menuPromptQuestion,
          prefixIcon: compact ? const ButleryIcon(ButleryIcons.utensils) : null,
          suffixIcon: (hasText || voiceButton != null)
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hasText)
                      AppIconButton(
                        icon: ButleryIcons.x,
                        color: cs.onSurfaceVariant,
                        iconSize: AppDimensions.iconSizeM,
                        semanticLabel: l10n.commonClear,
                        onPressed: onClear,
                      ),
                    // Voice prompt (kb-whisper plan): push-to-talk mic — the
                    // transcript lands editable in this same field.
                    ?voiceButton,
                  ],
                )
              : null,
          keyboardType: TextInputType.text,
          minLines: 1,
          maxLines: 3,
          textInputAction: TextInputAction.done,
          onChanged: (_) => onChanged(),
        ),
        VeckomenyConnectivity(
          builder: (context, isOnline) => isOnline
              ? const SizedBox.shrink()
              : const Padding(
                  padding: EdgeInsets.only(top: AppDimensions.space8),
                  child: VeckomenyOfflineReason(),
                ),
        ),
      ],
    );
  }
}
