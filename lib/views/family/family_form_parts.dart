// lib/views/family/family_form_parts.dart
//
// The pieces of the family member form
// : sections that fold under a hairline, consent rows and pill
// choices.
library;

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/buttons/choice_option.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/contextual_time_formatter.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';
import 'package:butlery/widgets/common/list/butlery_disclosure_row.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/layout/tinted_note.dart';

/// The small capitals above a field: "NAMN", "FÄRG".
class FormFieldLabel extends StatelessWidget {
  const FormFieldLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimensions.space8),
      child: SectionHeading(text),
    );
  }
}

/// A text field under the same grey heading as the pickers. The shared
/// field's own label is the dark one, so it is given none.
class FormTextField extends StatelessWidget {
  const FormTextField({
    required this.label,
    required this.hint,
    required this.controller,
    super.key,
  });

  final String label;
  final String hint;
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The field takes the name itself, so it is read once.
        ExcludeSemantics(child: SectionHeading(label)),
        const SizedBox(
          height: AppDimensions.space8 - AppDimensions.fieldTapPad,
        ),
        StyledInput(
          semanticLabel: label,
          hint: hint,
          controller: controller,
        ),
      ],
    );
  }
}

/// When the stored guardian consent was given.
class FormConsentNote extends StatelessWidget {
  const FormConsentNote({required this.givenAt, super.key});

  final DateTime givenAt;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final color = Theme.of(context).colorScheme.onSurface;
    final date = ContextualTimeFormatter.shortDateWithYear(
      givenAt,
      localeName: l10n.localeName,
    );
    return TintedNote(
      child: Row(
        children: [
          ButleryIcon(
            ButleryIcons.shieldCheck,
            size: AppDimensions.iconSize18,
            color: color,
          ),
          const SizedBox(width: AppDimensions.space8),
          Expanded(
            child: Text(
              '${l10n.familyConsentGivenPrefix} $date',
              style: TintedNote.textStyle(context),
            ),
          ),
        ],
      ),
    );
  }
}

/// A section of the form that folds to one row with its summary; the text
/// inside is the same whether it is open or folded away.
class FormFoldSection extends StatelessWidget {
  const FormFoldSection({
    required this.title,
    required this.summary,
    required this.expanded,
    required this.onToggle,
    required this.children,
    super.key,
  });

  final String title;
  final String summary;
  final bool expanded;
  final VoidCallback onToggle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ButleryDivider(),
        ButleryDisclosureRow(
          title: title,
          summary: summary,
          expanded: expanded,
          onTap: onToggle,
        ),
        if (expanded) ...[
          const SizedBox(height: AppDimensions.space8),
          ...children,
        ],
        const SizedBox(height: AppDimensions.space16),
      ],
    );
  }
}

/// A consent: a checkbox with its sentence, the whole row ticking it.
class FormCheckRow extends StatelessWidget {
  const FormCheckRow({
    required this.label,
    required this.value,
    required this.onChanged,
    super.key,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      checked: value,
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          onTap: () => onChanged(!value),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppDimensions.minTouchTarget,
            ),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: ButleryCheckbox(value: value, onChanged: onChanged),
                ),
                const SizedBox(width: AppDimensions.space4),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppDimensions.space8,
                    ),
                    child: Text(
                      label,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A pill the user may pick any number of: the disliked ingredients.
class FormChoice extends StatelessWidget {
  const FormChoice({
    required this.label,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) {
    return PressFill(
      surface: selected ? PressSurface.ink : PressSurface.base,
      child: ChoiceOption(
        label: label,
        selected: selected,
        onSelected: () => onSelected(!selected),
      ),
    );
  }
}
