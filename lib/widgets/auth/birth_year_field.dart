import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/section_heading.dart';

/// The year-only birth year question (GDPR Art 8) of onboarding and the
/// guest start: four digits typed into one field. Year granularity is
/// sufficient per Swedish DPA guidance and minimises PII collection vs. a
/// full DOB.
class BirthYearField extends StatefulWidget {
  const BirthYearField({
    required this.selected,
    required this.onChanged,
    this.fieldKey,
    super.key,
  });

  /// The oldest year the field accepts, counted back from this year.
  static const int oldestYearsBack = 110;

  final int? selected;

  /// Gets the year once four digits make a plausible one, null otherwise.
  /// A year too recent for the 15 floor is still reported, so the polite
  /// "too young" screen can answer it; the threshold is enforced after the
  /// year is declared, not by the field.
  final ValueChanged<int?>? onChanged;
  final Key? fieldKey;

  @override
  State<BirthYearField> createState() => _BirthYearFieldState();
}

class _BirthYearFieldState extends State<BirthYearField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.selected == null ? '' : '${widget.selected}',
  );

  @override
  void didUpdateWidget(covariant BirthYearField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Keep the controller in sync when the parent resets or sets the year
    // programmatically (e.g. "Change year" after an under-15 typo), without
    // wiping a partially typed entry whose plausible year is already null.
    if (widget.selected != oldWidget.selected &&
        _plausibleYear(_controller.text) != widget.selected) {
      final next = widget.selected == null ? '' : '${widget.selected}';
      _controller.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  // No default is pre-selected: the age gate requires a deliberate age
  // declaration (ADR-0001 / Dataskyddslag 2 kap. 4 §).
  int? _plausibleYear(String text) {
    if (text.length != 4) return null;
    final year = int.tryParse(text);
    if (year == null) return null;
    final now = clock.now().year;
    if (year > now || year < now - BirthYearField.oldestYearsBack) return null;
    return year;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final label = l10n.onboardingAgeGateBirthYearLabel;
    final enabled = widget.onChanged != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(child: SectionHeading(label)),
        const SizedBox(height: AppDimensions.space8),
        StyledInput(
          key: widget.fieldKey,
          semanticLabel: label,
          hint: l10n.onboardingAgeGateBirthYearPlaceholder,
          controller: _controller,
          enabled: enabled,
          maxLength: 4,
          counterText: '',
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          baseTextStyle: AppTextStyles.titleLarge.copyWith(letterSpacing: 8),
          onChanged: (text) => widget.onChanged?.call(_plausibleYear(text)),
        ),
        const SizedBox(height: AppDimensions.space8),
        Text(
          l10n.onboardingAgeGateBirthYearHelper,
          style: AppTextStyles.bodySmall.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
