/// The looks the choices inside an "Anpassa" card share: what to swap to, and
/// for whom (BUT-2488).
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';

/// The grey line over one group of choices.
class AdaptGroupLabel extends StatelessWidget {
  const AdaptGroupLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: AppTextStyles.bodySmall.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

/// The theme's row padding twice over would set the choices of one group
/// further apart than the groups.
class AdaptRadioDensity extends StatelessWidget {
  const AdaptRadioDensity({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => ListTileTheme.merge(
    contentPadding: const EdgeInsets.symmetric(
      horizontal: AppDimensions.space16,
    ),
    minVerticalPadding: AppDimensions.space8,
    child: child,
  );
}
