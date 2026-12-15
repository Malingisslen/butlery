import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';

/// A sheet body with a title over a scrolling list of rows, or [emptyText]
/// when there are none.
class TitledListSheet extends StatelessWidget {
  const TitledListSheet({
    required this.title,
    required this.emptyText,
    required this.rows,
    super.key,
  });

  final String title;
  final String emptyText;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(AppDimensions.space16),
              child: Text(title, style: AppTextStyles.titleLarge),
            ),
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.all(AppDimensions.space16),
                child: Text(emptyText),
              )
            else
              Flexible(child: ListView(shrinkWrap: true, children: rows)),
          ],
        ),
      ),
    );
  }
}
