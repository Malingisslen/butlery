import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/admin/allergy_question_tally.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/admin/admin_table.dart';
import 'package:butlery/widgets/common/layout/tinted_note.dart';
import 'package:butlery/widgets/common/section_heading.dart';

/// The answers to the allergy question over the last 30 days. [tally] is null
/// when the count could not be read, which is said rather than shown as zero.
class AllergyQuestionTable extends StatelessWidget {
  const AllergyQuestionTable({required this.tally, super.key});

  final AllergyQuestionTally? tally;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tally = this.tally;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(l10n.adminAllergyQuestionsTitle),
        const SizedBox(height: AppDimensions.space8),
        AdminTable(
          columns: [
            AdminTableColumn(label: l10n.adminAllergyQuestionsColWhat, flex: 4),
            AdminTableColumn(
              label: l10n.adminAllergyQuestionsColCount,
              flex: 3,
              alignEnd: true,
            ),
          ],
          rows: [
            if (tally != null) ...[
              AdminTableRow(
                cells: [l10n.adminAllergyQuestionsAsked, tally.askedLabel],
              ),
              AdminTableRow(
                cells: [l10n.adminAllergyQuestionsYes, tally.yesLabel],
              ),
              AdminTableRow(
                cells: [l10n.adminAllergyQuestionsNo, tally.noLabel],
              ),
            ],
          ],
          footer: TintedNote.band(
            child: Text(
              tally == null
                  ? l10n.adminAllergyQuestionsLoadFailed
                  : l10n.adminAllergyQuestionsNote,
              style: TintedNote.textStyle(context),
            ),
          ),
        ),
      ],
    );
  }
}
