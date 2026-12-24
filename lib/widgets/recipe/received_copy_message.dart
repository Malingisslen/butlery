import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';

/// What the sender wrote with a copy of a recipe, on the copy's page
/// (BUT-2660).
class ReceivedCopyMessage extends StatelessWidget {
  const ReceivedCopyMessage({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: AppDimensions.responsiveContentPadding(
      context,
    ).copyWith(bottom: 0),
    child: Text(
      '”$message”',
      style: AppTextStyles.bodyMedium.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontStyle: FontStyle.italic,
      ),
    ),
  );
}
