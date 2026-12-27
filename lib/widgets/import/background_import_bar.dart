/// The row above the tabs that says where a running import is (BUT-2484).
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/router/shared_import_route.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/import/background_import.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';

/// Also what starts the import's catch-up when the tabs are first shown.
class BackgroundImportBar extends StatefulWidget {
  const BackgroundImportBar({super.key});

  @override
  State<BackgroundImportBar> createState() => _BackgroundImportBarState();
}

class _BackgroundImportBarState extends State<BackgroundImportBar> {
  late final BackgroundImport? _import =
      ServiceLocator.tryGet<BackgroundImport>();

  @override
  void initState() {
    super.initState();
    final import = _import;
    if (import == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(import.resume());
    });
  }

  @override
  Widget build(BuildContext context) {
    final import = _import;
    if (import == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: import,
      builder: (context, _) => _row(context, import),
    );
  }

  Widget _row(BuildContext context, BackgroundImport import) {
    final l10n = context.l10n;
    if (import.isRunning) {
      return _Card(
        title: l10n.backgroundImportFetching,
        subtitle: _host(import.link),
        actionLabel: l10n.commonCancel,
        onAction: import.cancel,
        progress: true,
      );
    }
    switch (import.outcome) {
      // A link saved for later is in "Väntar" and needs no answer.
      case null || ImportSavedForLater():
        return const SizedBox.shrink();
      case ImportSucceeded(:final recipe):
        return _Card(
          icon: ButleryIcons.circleCheck,
          title: l10n.backgroundImportReady,
          subtitle: recipe.title,
          actionLabel: l10n.backgroundImportReview,
          onAction: _openBox,
        );
      case ImportFailed():
      case ImportRateLimited():
        return _problem(context, import, l10n.backgroundImportFailed);
      case ImportSucceededMultiple():
      case ImportRecipeLink():
      case ImportNeedsUserHelp():
      case ImportAiNotRead():
        return _problem(context, import, l10n.backgroundImportNeedsYou);
    }
  }

  Widget _problem(
    BuildContext context,
    BackgroundImport import,
    String title,
  ) => _Card(
    icon: ButleryIcons.triangleAlert,
    title: title,
    subtitle: _host(import.link),
    actionLabel: context.l10n.backgroundImportOpen,
    onAction: _openBox,
  );

  /// The box takes the outcome and does what it always does with it.
  void _openBox() => unawaited(
    Navigator.of(context).pushNamed(
      Routes.smartImport,
      // The guest's import count already holds this import.
      arguments: const SmartImportRouteArgs('', continuesImport: true),
    ),
  );

  static String _host(String link) {
    final host = (Uri.tryParse(link)?.host).orEmpty();
    return host.startsWith('www.') ? host.substring(4) : host;
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onAction,
    this.icon,
    this.progress = false,
  });

  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onAction;
  final IconData? icon;
  final bool progress;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.space12,
        0,
        AppDimensions.space12,
        AppDimensions.space12,
      ),
      child: Material(
        color: context.modeColors.surfaceCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppDimensions.radiusCard),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppDimensions.space12,
                AppDimensions.space4,
                AppDimensions.space4,
                AppDimensions.space4,
              ),
              child: Row(
                children: [
                  if (icon != null) ...[
                    ButleryIcon(icon!, color: colorScheme.onSurface),
                    const SizedBox(width: AppDimensions.space12),
                  ],
                  Expanded(
                    // Read out by itself when the state changes.
                    child: Semantics(
                      liveRegion: true,
                      container: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: AppTextStyles.badgeLarge),
                          if (subtitle.isNotEmpty)
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.bodySmall.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  ButleryTextButton(label: actionLabel, onPressed: onAction),
                ],
              ),
            ),
            if (progress) const PlateLine(),
          ],
        ),
      ),
    );
  }
}
