import 'package:flutter/material.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/recipe/duplicate_merge_sheet.dart';

/// The choices under [showDuplicateMergeSheet].
class DuplicateMergeActions extends StatelessWidget {
  final void Function(DuplicateMergeChoice) onChoice;

  /// False leaves only the choices that keep the stored recipe as it is.
  final bool canUpdate;
  const DuplicateMergeActions({
    super.key,
    required this.onChoice,
    this.canUpdate = true,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SafeArea(
      child: Padding(
        padding: AppDimensions.paddingSymmetric16x8,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (canUpdate) ...[
                  Expanded(
                    child: ActionButtons.primaryButton(
                      context,
                      label: l10n.duplicateMergeBestFields,
                      icon: ButleryIcons.merge,
                      isExpanded: true,
                      onPressed: () =>
                          onChoice(DuplicateMergeChoice.mergeBestFields),
                    ),
                  ),
                  const SizedBox(width: AppDimensions.space8),
                ],
                Expanded(
                  child: ActionButtons.outlinedButton(
                    context,
                    label: l10n.duplicateMergeSaveAsNew,
                    icon: ButleryIcons.plus,
                    isExpanded: true,
                    onPressed: () => onChoice(DuplicateMergeChoice.saveAsNew),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppDimensions.space8),
            Row(
              children: [
                Expanded(
                  child: ButleryTextButton(
                    label: l10n.duplicateMergeKeepExisting,
                    onPressed: () =>
                        onChoice(DuplicateMergeChoice.keepExisting),
                  ),
                ),
                if (canUpdate) ...[
                  const SizedBox(width: AppDimensions.space8),
                  Expanded(
                    child: ButleryTextButton(
                      label: l10n.duplicateMergeReplaceWithNew,
                      onPressed: () =>
                          onChoice(DuplicateMergeChoice.replaceWithNew),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
