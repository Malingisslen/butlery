// lib/widgets/recipe/recipe_fold_section.dart
//
// A section of the recipe page that starts folded: a disclosure row with a
// short summary, and the section's own content under it once opened.
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/list/butlery_disclosure_row.dart';
import 'package:butlery/widgets/recipe/recipe_row_card.dart';

class RecipeFoldSection extends StatefulWidget {
  const RecipeFoldSection({
    required this.title,
    required this.child,
    this.summary,
    this.initiallyExpanded = false,
    this.rowPadding = EdgeInsets.zero,
    this.onToggle,
    this.identifier,
    super.key,
  });

  final String title;
  final String? summary;
  final Widget child;
  final bool initiallyExpanded;

  /// Inset of the row's card alone; the content under it keeps its own layout.
  final EdgeInsetsGeometry rowPadding;
  final ValueChanged<bool>? onToggle;
  final String? identifier;

  @override
  State<RecipeFoldSection> createState() => _RecipeFoldSectionState();
}

class _RecipeFoldSectionState extends State<RecipeFoldSection> {
  late bool _expanded = widget.initiallyExpanded;

  void _toggle() {
    setState(() => _expanded = !_expanded);
    widget.onToggle?.call(_expanded);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RecipeRowCard(
          margin: widget.rowPadding,
          child: ButleryDisclosureRow(
            title: widget.title,
            summary: widget.summary,
            expanded: _expanded,
            onTap: _toggle,
            identifier: widget.identifier,
          ),
        ),
        if (_expanded) ...[
          const SizedBox(height: AppDimensions.space8),
          widget.child,
        ],
      ],
    );
  }
}
