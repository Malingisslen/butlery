import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/social/content_report.dart';
import 'package:butlery/models/social/moderation_motivation.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/social/decision_labels.dart';
import 'package:butlery/widgets/common/dialogs/dialog_cancel_button.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/widgets/common/layout/tinted_note.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/list/butlery_radio_row.dart';

/// "Stäng och meddela": the moderator picks one ready-made motivation for
/// [decision]. Resolves to the chosen key, or null when dismissed.
Future<ModerationMotivation?> showModeratorCloseSheet(
  BuildContext context, {
  required ModeratorDecision decision,
}) => showButlerySheet<ModerationMotivation>(
  context: context,
  builder: (_) => ModeratorCloseSheet(decision: decision),
);

class ModeratorCloseSheet extends StatefulWidget {
  const ModeratorCloseSheet({required this.decision, super.key});

  final ModeratorDecision decision;

  @override
  State<ModeratorCloseSheet> createState() => _ModeratorCloseSheetState();
}

class _ModeratorCloseSheetState extends State<ModeratorCloseSheet> {
  late ModerationMotivation _selected = ModerationMotivation.defaultFor(
    widget.decision,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final headline = decisionHeadline(l10n, widget.decision);
    final choices = ModerationMotivation.choicesFor(widget.decision);
    return ButlerySheetFrame(
      title: l10n.moderatorCloseSheetTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.moderatorCloseSheetDecision(headline),
            style: AppTextStyles.captionBase.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppDimensions.space16),
          SectionHeading(l10n.moderatorCloseChoose),
          // The card brings 4 dp of its own, here and above the preview.
          const SizedBox(height: AppDimensions.space4),
          RadioGroup<ModerationMotivation>(
            groupValue: _selected,
            onChanged: (value) {
              if (value != null) setState(() => _selected = value);
            },
            child: Column(
              children: [
                ButlerySheetCard(
                  margin: false,
                  rows: [
                    for (final m in choices)
                      ButleryRadioRow<ModerationMotivation>(
                        key: ValueKey('motivation-${m.wireName}'),
                        value: m,
                        title: motivationText(l10n, m),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppDimensions.space4),
          TintedNote(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TintedNoteEntry(title: l10n.moderatorClosePreviewTitle),
                Text(
                  l10n.moderatorClosePreviewReporter(headline),
                  style: TintedNote.textStyle(context),
                ),
                Text(
                  widget.decision == ModeratorDecision.noAction
                      ? l10n.moderatorClosePreviewOwnerNone
                      : l10n.moderatorClosePreviewOwner(headline),
                  style: TintedNote.textStyle(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppDimensions.space16),
          ActionButtons.primaryButton(
            context,
            label: l10n.moderatorCloseSheetTitle,
            onPressed: () => Navigator.pop(context, _selected),
          ),
          const DialogCancelButton(),
        ],
      ),
    );
  }
}
