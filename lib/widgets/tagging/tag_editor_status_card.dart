// lib/widgets/tagging/tag_editor_status_card.dart
//
// "Allergener och kost" in "Hantera taggar": one row per allergen and diet
// with what applies now, folding out the three choices (BUT-2483).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/services/tagging/tag_override_draft.dart';
import 'package:butlery/utils/allergen_label.dart';
import 'package:butlery/widgets/common/list/butlery_disclosure_row.dart';
import 'package:butlery/widgets/common/list/butlery_radio_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/tagging/tag_result_display/status_rows.dart'
    show statusWord;

class TagEditorStatusCard extends StatefulWidget {
  const TagEditorStatusCard({
    required this.draft,
    required this.onChanged,
    super.key,
  });

  final TagOverrideDraft draft;
  final VoidCallback onChanged;

  static ValueKey<String> rowKey(ChoiceKeyKind kind, String key) =>
      ValueKey('tag-editor-${kind.name}-$key');

  @override
  State<TagEditorStatusCard> createState() => _TagEditorStatusCardState();
}

class _TagEditorStatusCardState extends State<TagEditorStatusCard> {
  /// One at a time, so the row being changed and its choices fit on a phone.
  (ChoiceKeyKind, String)? _open;

  TagOverrideDraft get _draft => widget.draft;

  @override
  Widget build(BuildContext context) => ButlerySheetCard(
    margin: false,
    rows: [
      for (final key in _draft.allergens) _row(ChoiceKeyKind.allergen, key),
      for (final key in _draft.diets) _row(ChoiceKeyKind.diet, key),
    ],
  );

  Widget _row(ChoiceKeyKind kind, String key) {
    final l10n = context.l10n;
    final open = _open == (kind, key);
    return Column(
      key: TagEditorStatusCard.rowKey(kind, key),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ButleryDisclosureRow(
          title: _name(l10n, kind, key),
          summary: _note(l10n, kind, key),
          value: statusWord(l10n, kind, _draft.status(kind, key)),
          expanded: open,
          onTap: () => setState(() => _open = open ? null : (kind, key)),
        ),
        if (open)
          RadioGroup<StatusChoice>(
            groupValue: _draft.choice(kind, key),
            onChanged: (picked) {
              if (picked == null) return;
              _draft.choose(kind, key, picked);
              widget.onChanged();
            },
            // The card already insets this column; a second inset would set
            // the rings in from the row's title.
            child: ListTileTheme.merge(
              contentPadding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final choice in StatusChoice.values)
                    ButleryRadioRow<StatusChoice>(
                      title: _choiceText(l10n, kind, choice),
                      value: choice,
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  static String _name(AppLocalizations l10n, ChoiceKeyKind kind, String key) {
    final name = switch (kind) {
      ChoiceKeyKind.allergen => allergenLabel(l10n, key),
      ChoiceKeyKind.diet => DietaryConfig.getByKey(key)?.tagSv ?? key,
    };
    return name.isEmpty ? name : name[0].toUpperCase() + name.substring(1);
  }

  static String _choiceText(
    AppLocalizations l10n,
    ChoiceKeyKind kind,
    StatusChoice choice,
  ) => switch (choice.override) {
    null => l10n.tagAllergenChoiceAuto,
    final status => statusWord(l10n, kind, status),
  };

  String? _note(AppLocalizations l10n, ChoiceKeyKind kind, String key) {
    final app = statusWord(l10n, kind, _draft.app(kind, key)).toLowerCase();
    if (_draft.isOwn(kind, key)) return l10n.statusChangedByYou(app);
    if (kind == ChoiceKeyKind.diet) return null;
    final theirs = _draft.othersAnswer(key);
    if (theirs == null) return null;
    return l10n.statusChangedBySender(
      CorrectionTrust.viewerOwns(_draft.recipe)
          ? l10n.allergenCorrectionGiver
          : l10n.allergenCorrectionOwner,
      statusWord(l10n, kind, theirs).toLowerCase(),
      app,
    );
  }
}
