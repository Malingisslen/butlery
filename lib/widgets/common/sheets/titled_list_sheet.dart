import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/list/card_row.dart';

/// A sheet body with a title over a scrolling list of rows, or [emptyText]
/// when there are none.
class TitledListSheet extends StatelessWidget {
  const TitledListSheet({
    required this.title,
    required this.emptyText,
    required this.rows,
    this.above = const [],
    this.below = const [],
    super.key,
  });

  final String title;
  final String emptyText;
  final List<Widget> rows;

  /// Text and buttons around the card; only choices belong in it.
  final List<Widget> above;
  final List<Widget> below;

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
            if (rows.isEmpty && above.isEmpty && below.isEmpty)
              Padding(
                padding: const EdgeInsets.all(AppDimensions.space16),
                child: Text(emptyText),
              )
            else
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    AppDimensions.space16,
                    0,
                    AppDimensions.space16,
                    AppDimensions.space16,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ...above,
                      if (rows.isNotEmpty)
                        ButleryRowGroup(rows: rows, onCard: true),
                      ...below,
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
