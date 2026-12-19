import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

/// BUT-948: contextual bulk-action bar for multi-select lists — a close button,
/// a "{n} selected" label, and a delete action. Used at the bottom of a screen
/// (Scaffold.bottomNavigationBar or a Stack) while selection mode is active.
class SelectionBulkBar extends StatelessWidget {
  const SelectionBulkBar({
    super.key,
    required this.count,
    required this.label,
    required this.onClose,
    required this.onDelete,
  });

  /// Number of selected items (the delete action is disabled when zero).
  final int count;

  /// Localized "{n} selected" label.
  final String label;

  final VoidCallback onClose;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.primaryContainer,
      elevation: AppDimensions.elevationHigh,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.space16,
            vertical: AppDimensions.space8,
          ),
          child: Row(
            children: [
              IconButton(
                icon: const ButleryIcon(ButleryIcons.x),
                tooltip: context.l10n.commonCancel,
                color: cs.onPrimaryContainer,
                onPressed: onClose,
              ),
              Expanded(
                child: Text(
                  label,
                  style: AppTextStyles.titleSmall.copyWith(
                    color: cs.onPrimaryContainer,
                  ),
                ),
              ),
              ButleryTextButton(
                onPressed: count == 0 ? null : onDelete,
                tone: ButleryTextButtonTone.onSelectionBanner,
                icon: ButleryIcons.trash2,
                label: context.l10n.commonDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
