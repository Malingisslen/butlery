import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/state_widget.dart';

/// One tab of "Mina ärenden" (Mina rapporter, Beslut): loading, error and
/// empty states, otherwise one section of rows.
class DecisionListBody extends StatelessWidget {
  const DecisionListBody({
    required this.isLoading,
    required this.hasLoaded,
    required this.hasError,
    required this.rows,
    required this.loadingMessage,
    required this.errorMessage,
    required this.retryLabel,
    required this.emptyTitle,
    required this.onRefresh,
    this.intro,
    super.key,
  });

  final bool isLoading;

  /// False until the first read has answered: the tab draws the loading
  /// state rather than the empty one, which the first frame would otherwise
  /// show before the read starts.
  final bool hasLoaded;
  final bool hasError;
  final List<Widget> rows;
  final String loadingMessage;
  final String errorMessage;
  final String retryLabel;
  final String emptyTitle;
  final Future<void> Function() onRefresh;

  /// One line of secondary text above the rows.
  final String? intro;

  @override
  Widget build(BuildContext context) {
    if (!hasError && rows.isEmpty && (isLoading || !hasLoaded)) {
      return StateWidget.loading(message: loadingMessage);
    }
    if (hasError) {
      return StateWidget.error(
        message: errorMessage,
        actionLabel: retryLabel,
        onAction: onRefresh,
      );
    }
    if (rows.isEmpty) {
      return StateWidget.empty(title: emptyTitle, icon: ButleryIcons.flag);
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: EdgeInsets.symmetric(
          horizontal: ButleryTopBar.sideMargin(context),
          vertical: AppDimensions.space8,
        ),
        children: [
          if (intro != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppDimensions.space8),
              child: Text(
                intro!,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ButleryListSection(rows: rows),
        ],
      ),
    );
  }
}
