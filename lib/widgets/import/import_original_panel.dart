import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';

/// The Original tab of an imported recipe: the text the import was read from,
/// with the lines it was unsure about marked.
class ImportOriginalPanel extends StatelessWidget {
  final String? sourceText;
  final List<String> uncertainLines;

  const ImportOriginalPanel({
    super.key,
    required this.sourceText,
    required this.uncertainLines,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final body = AppTextStyles.bodyMedium.copyWith(
      color: colorScheme.onSurface,
    );
    final text = sourceText;

    if (text == null || text.trim().isEmpty) {
      return Padding(
        key: const ValueKey('importOriginalEmpty'),
        padding: const EdgeInsets.symmetric(vertical: AppDimensions.space16),
        child: Text(
          l10n.importOriginalEmpty,
          style: body.copyWith(color: colorScheme.onSurfaceVariant),
        ),
      );
    }

    final marked = [
      for (final line in uncertainLines)
        if (line.trim().isNotEmpty) line.trim(),
    ];
    final mark = context.modeColors.warning.withValues(alpha: 0.4);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: AppDimensions.space12),
          child: Text(
            l10n.importOriginalCaption,
            style: body.copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ),
        Container(
          key: const ValueKey('importOriginalText'),
          padding: const EdgeInsets.all(AppDimensions.space12),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLowest,
            border: Border.all(color: colorScheme.outlineVariant),
          ),
          child: SelectableText.rich(
            TextSpan(
              style: body,
              children: [
                for (final (i, line)
                    in text.trimRight().split('\n').indexed) ...[
                  if (i > 0) const TextSpan(text: '\n'),
                  TextSpan(
                    text: line,
                    style: _isMarked(line, marked)
                        ? body.copyWith(backgroundColor: mark)
                        : null,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  static bool _isMarked(String line, List<String> marked) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return false;
    return marked.any((m) => trimmed == m || trimmed.contains(m));
  }
}
