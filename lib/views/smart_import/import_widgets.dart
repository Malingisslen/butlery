// The parts of the import box (smart_import_view.dart). Presentational only.

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/contextual_time_formatter.dart';
import 'package:butlery/services/import/waiting_links_store.dart';
import 'package:butlery/services/import/youtube/youtube_link.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/import/background_import.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';
import 'package:butlery/views/smart_import/import_flows.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/widgets/import/import_progress_widget.dart';
import 'package:butlery/widgets/import/read_with_ai_button.dart';

/// The one field: a link or a whole recipe text.
class ImportInputSection extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  const ImportInputSection({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.onChanged,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return StyledInput(
      controller: controller,
      focusNode: focusNode,
      onChanged: onChanged,
      enabled: enabled,
      minLines: 3,
      maxLines: 10,
      // A limit without the counter line under the field.
      inputFormatters: [LengthLimitingTextInputFormatter(10000)],
      hint: context.l10n.importBoxHint,
      keyboardType: TextInputType.multiline,
      suffixIcon: controller.text.isNotEmpty && enabled
          ? AppIconButton(
              icon: ButleryIcons.x,
              semanticLabel: context.l10n.commonClear,
              onPressed: onClear,
            )
          : null,
    );
  }
}

/// Foto and Tala in, side by side under an empty field.
class ImportQuickButtons extends StatelessWidget {
  final VoidCallback onPhoto;
  final VoidCallback onVoice;

  const ImportQuickButtons({
    super.key,
    required this.onPhoto,
    required this.onVoice,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: ActionButtons.outlinedButton(
            context,
            key: const ValueKey('test-import-box-photo'),
            onPressed: onPhoto,
            icon: ButleryIcons.camera,
            label: context.l10n.importBoxPhoto,
            isExpanded: true,
          ),
        ),
        const SizedBox(width: AppDimensions.space8),
        Expanded(
          child: ActionButtons.outlinedButton(
            context,
            key: const ValueKey('test-import-box-voice'),
            onPressed: onVoice,
            icon: ButleryIcons.mic,
            label: context.l10n.importBoxVoice,
            isExpanded: true,
          ),
        ),
      ],
    );
  }
}

/// "Väntar": the links saved on the device until they can be fetched.
class ImportWaitingSection extends StatelessWidget {
  final List<WaitingLink> links;
  final bool online;
  final ValueChanged<String> onOpen;
  final ValueChanged<String> onRemove;

  const ImportWaitingSection({
    super.key,
    required this.links,
    required this.online,
    required this.onOpen,
    required this.onRemove,
  });

  /// The site's name, or the whole link when there is none to read.
  static String siteOf(String link) {
    final host = (Uri.tryParse(link)?.host).orEmpty();
    if (host.isEmpty) return link;
    return host.startsWith('www.') ? host.substring(4) : host;
  }

  static String _savedOn(BuildContext context, DateTime savedAt) {
    return DateUtils.isSameDay(savedAt, clock.now())
        ? context.l10n.importWaitingSavedToday
        : context.l10n.importWaitingSavedOn(
            ContextualTimeFormatter.shortDate(
              savedAt,
              localeName: context.l10n.localeName,
            ),
          );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ButleryListSection(
      title: l10n.importWaitingTitle,
      rows: [
        for (final WaitingLink(:url, :savedAt, :held) in links)
          ButleryListRow(
            key: ValueKey('import-waiting:$url'),
            label: siteOf(url),
            subtitle: held
                ? _savedOn(context, savedAt)
                : online
                ? l10n.importWaitingReady
                : l10n.importWaitingOffline,
            leading: held || online ? ButleryIcons.link : ButleryIcons.wifiOff,
            trailing: AppIconButton(
              icon: ButleryIcons.x,
              semanticLabel: l10n.importWaitingRemove(siteOf(url)),
              onPressed: () => onRemove(url),
            ),
            onTap: () => onOpen(url),
          ),
      ],
    );
  }
}

/// "Fler sätt": the routes that are not the field, a photo or speech.
class ImportMoreWaysSection extends StatelessWidget {
  final VoidCallback onArchive;
  final VoidCallback onFile;

  /// Null where web pages cannot be shown in the app.
  final VoidCallback? onWebSearch;

  const ImportMoreWaysSection({
    super.key,
    this.onWebSearch,
    required this.onArchive,
    required this.onFile,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ButleryListSection(
      title: l10n.addSheetMoreWays,
      rows: [
        if (onWebSearch case final search?)
          ButleryListRow(
            identifier: 'btn-web-search-import',
            label: l10n.webSearchTitle,
            leading: ButleryIcons.search,
            onTap: search,
          ),
        ButleryListRow(
          identifier: 'btn-archive-import',
          label: l10n.addSheetButlerysRecipes,
          leading: ButleryIcons.archive,
          onTap: onArchive,
        ),
        ButleryListRow(
          identifier: 'btn-file-import',
          label: l10n.recipeFromFile,
          leading: ButleryIcons.file,
          onTap: onFile,
        ),
      ],
    );
  }
}

/// What went wrong with the link or the text in the field, if anything did.
class ImportErrors extends StatelessWidget {
  const ImportErrors({
    super.key,
    required this.job,
    required this.textError,
    required this.onPaste,
  });

  final BackgroundImport job;
  final String? textError;
  final VoidCallback onPaste;

  @override
  Widget build(BuildContext context) {
    final viewModel = job.viewModel;
    final linkError = viewModel.phase == ImportPhase.error
        ? viewModel.error
        : null;
    final text = textError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (linkError != null) ...[
          const SizedBox(height: AppDimensions.space16),
          ImportErrorMessage(
            message: linkError,
            preserved: viewModel.failurePreserved,
            routes: viewModel.failureRoutes,
            onRoute: (route) =>
                LinkImportFlow.openRoute(context, route, onPaste: onPaste),
          ),
        ],
        if (text != null) ...[
          const SizedBox(height: AppDimensions.space16),
          InlineError(
            what: text,
            preserved: context.l10n.importFailurePreservedText,
          ),
        ],
        // No recipe came of the page. A dialog that helps the user on lies
        // over the box first, and this is here when it is closed.
        if (viewModel.aiCouldRead &&
            (viewModel.phase == ImportPhase.error ||
                viewModel.phase == ImportPhase.needsHelp)) ...[
          const SizedBox(height: AppDimensions.space8),
          ReadWithAiButton(job: job, link: viewModel.input.trim()),
        ],
      ],
    );
  }
}

/// P5-U06: a failed import, in three parts (content-style-guide.md:87-97).
///
/// The error line says what happened and what was kept ([InlineError], the
/// drawn error boundary).
///
/// Colours, both modes, from the theme: the heading is
/// colorScheme.onSurfaceVariant = text.secondary, #5B6959 light and #A9B2A0
/// dark (tokens.json:62-65). The drawing's dark heading is #C9D3C4
/// (text.bodyMuted). The first route takes the app's
/// filled button theme. The outlined routes are drawn with --text-kontroll-a
/// and a 1.5 px --ram-kontroll-a outline:
/// #24382C text and outline in light (colorScheme.onSurface, equal to ink there); in dark a paper
/// outline at 40 % (overlay.paperWash, tokens.json:263) and text in
/// colorScheme.onSurface (#F5F4ED, text.primary). The drawn dark text is
/// #C9D3C4 (text.bodyMuted); the app theme's own
/// outlined foreground (primary) would sit at 1.3:1 on the dark surface.
class ImportErrorMessage extends StatelessWidget {
  final String message;
  final String? preserved;
  final List<ImportRoute> routes;
  final void Function(ImportRoute route) onRoute;

  const ImportErrorMessage({
    super.key,
    required this.message,
    required this.routes,
    required this.onRoute,
    this.preserved,
  });

  /// A route's button. The key is for tests, not identity.
  static Key routeKey(ImportRoute route) =>
      ValueKey<String>('importError.route.${route.name}');

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InlineError(what: message, preserved: preserved),
        if (routes.isNotEmpty) ...[
          const SizedBox(height: AppDimensions.space16),
          SectionHeading(l10n.importFailureOtherRoutes),
          const SizedBox(height: AppDimensions.space8),
          for (final (i, route) in routes.indexed) ...[
            if (i > 0) const SizedBox(height: AppDimensions.space8),
            _RouteButton(
              key: routeKey(route),
              filled: i == 0,
              icon: switch (route) {
                ImportRoute.photo => ButleryIcons.camera,
                ImportRoute.pasteText => ButleryIcons.clipboard,
                ImportRoute.manual => ButleryIcons.pencil,
              },
              label: switch (route) {
                ImportRoute.photo => l10n.importRoutePhoto,
                ImportRoute.pasteText => l10n.importRoutePasteText,
                ImportRoute.manual => l10n.importAddManually,
              },
              onPressed: () => onRoute(route),
            ),
          ],
        ],
      ],
    );
  }
}

class _RouteButton extends StatelessWidget {
  const _RouteButton({
    required this.filled,
    required this.icon,
    required this.label,
    required this.onPressed,
    super.key,
  });

  final bool filled;
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return filled
        ? ActionButtons.primaryButton(
            context,
            onPressed: onPressed,
            icon: icon,
            label: label,
            isExpanded: true,
          )
        : ActionButtons.outlinedButton(
            context,
            onPressed: onPressed,
            icon: icon,
            label: label,
            isExpanded: true,
          );
  }
}

/// The box's one main button: paste while the field is empty, import after.
class ImportFooter extends StatelessWidget {
  final bool empty;
  final bool busy;
  final bool canImport;
  final VoidCallback onPaste;
  final VoidCallback onImport;

  const ImportFooter({
    super.key,
    required this.empty,
    required this.busy,
    required this.canImport,
    required this.onPaste,
    required this.onImport,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (empty) {
      return ActionButtons.primaryButton(
        context,
        key: const ValueKey('test-import-box-paste'),
        onPressed: onPaste,
        icon: ButleryIcons.clipboard,
        label: l10n.importBoxPaste,
        isExpanded: true,
      );
    }
    // BUT-403: `btn-import-url` identifier for browser a11y tree.
    return Semantics(
      identifier: 'btn-import-url',
      button: true,
      enabled: canImport && !busy,
      label: l10n.importImport,
      child: ActionButtons.primaryButton(
        context,
        key: const ValueKey('test-smart-import-url'),
        onPressed: canImport && !busy ? onImport : null,
        icon: ButleryIcons.download,
        label: l10n.importImport,
        isLoading: busy,
        loadingText: l10n.importFetchingRecipe,
        isExpanded: true,
      ),
    );
  }
}

/// The progress of a link import, and the way to leave it running.
class ImportRunningSection extends StatelessWidget {
  final SmartImportViewModel viewModel;
  final VoidCallback onCancel;

  /// Null where the import would not outlive the box.
  final VoidCallback? onContinue;

  const ImportRunningSection({
    super.key,
    required this.viewModel,
    required this.onCancel,
    required this.onContinue,
  });

  @override
  Widget build(BuildContext context) {
    final running = viewModel.isImporting;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ImportProgressWidget(
          currentStep: viewModel.currentStep,
          message: viewModel.progressMessage,
          analyzingLabel: YouTubeLink.isYouTube(viewModel.input)
              ? context.l10n.importStepReadingVideoText
              : null,
          isLoading: running,
          isVisible: true,
          elapsed: running ? viewModel.elapsed : null,
          onCancel: running ? onCancel : null,
        ),
        if (running && onContinue != null)
          ActionButtons.outlinedButton(
            context,
            onPressed: onContinue,
            label: context.l10n.importContinueInApp,
            isExpanded: true,
          ),
      ],
    );
  }
}
