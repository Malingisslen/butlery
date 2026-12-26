import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/social/report_reason.dart';
import 'package:butlery/services/moderation/moderation_appeals_service.dart';
import 'package:butlery/services/moderation/report_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/admin/moderator_link_close_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/dialogs/dialog_cancel_button.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/input/field_error_line.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/list/butlery_radio_row.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';
import 'package:butlery/widgets/social/report_reason_labels.dart';

/// The ⋮ on the moderator page; nothing for someone who is not an admin.
class ModeratorPageMenu extends StatefulWidget {
  const ModeratorPageMenu({required this.reportService, super.key});

  final ReportService reportService;

  @override
  State<ModeratorPageMenu> createState() => _ModeratorPageMenuState();
}

class _ModeratorPageMenuState extends State<ModeratorPageMenu> {
  late final Stream<bool> _isAdmin = widget.reportService.watchIsAdmin();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return StreamBuilder<bool>(
      stream: _isAdmin,
      builder: (context, snapshot) {
        if (snapshot.data != true) return const SizedBox.shrink();
        return ButleryMenu<_PageAction>(
          semanticLabel: l10n.socialMoreOptions,
          choices: [
            ButleryMenuChoice<_PageAction>(
              value: _PageAction.closeLink,
              label: l10n.moderatorLinkCloseEntry,
              icon: ButleryIcons.link,
            ),
          ],
          onSelected: (_) => _openSheet(context),
        );
      },
    );
  }

  Future<void> _openSheet(BuildContext context) async {
    final closed = await showModeratorLinkCloseSheet(context);
    if (closed != true || !context.mounted) return;
    SnackBarUtils.showSuccess(context, context.l10n.moderatorLinkClosed);
  }
}

enum _PageAction { closeLink }

/// Resolves to true when the link was closed.
Future<bool?> showModeratorLinkCloseSheet(BuildContext context) =>
    showButlerySheet<bool>(
      context: context,
      builder: (_) => const ModeratorLinkCloseSheet(),
    );

class ModeratorLinkCloseSheet extends StatefulWidget {
  const ModeratorLinkCloseSheet({super.key});

  @override
  State<ModeratorLinkCloseSheet> createState() =>
      _ModeratorLinkCloseSheetState();
}

class _ModeratorLinkCloseSheetState extends State<ModeratorLinkCloseSheet> {
  final _vm = ModeratorLinkCloseViewModel(
    service: ServiceLocator.get<ModerationAppealsService>(),
  );
  final _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    _vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ButlerySheetFrame(
      title: l10n.moderatorLinkCloseEntry,
      child: ListenableBuilder(
        listenable: _vm,
        builder: (context, _) {
          final found = _vm.found;
          final failure = _vm.failure;
          // A link the server refuses marks the field; other failures stand
          // by the button that can be pressed again.
          final fieldError = failure == RecipeLinkFailure.other
              ? null
              : _errorText(l10n, failure);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StyledInput(
                key: const ValueKey('link-field'),
                label: l10n.moderatorLinkField,
                controller: _field,
                readOnly: _vm.isLoading,
                keyboardType: TextInputType.url,
                autocorrect: false,
                textInputAction: TextInputAction.search,
                errorText: fieldError,
                onChanged: _vm.setLink,
                onSubmitted: (_) => _vm.lookUp(),
              ),
              const SizedBox(height: AppDimensions.space16),
              if (found != null) ..._result(context, found),
              if (failure == RecipeLinkFailure.other) ...[
                FieldErrorLine(_errorText(l10n, failure)!),
                const SizedBox(height: AppDimensions.space8),
              ],
              if (found == null)
                ActionButtons.primaryButton(
                  context,
                  key: const ValueKey('link-look-up'),
                  label: l10n.moderatorLinkShowRecipe,
                  isLoading: _vm.isLoading,
                  isExpanded: true,
                  onPressed: _vm.canLookUp ? _vm.lookUp : null,
                )
              else if (!found.closed)
                ActionButtons.dangerButton(
                  context,
                  key: const ValueKey('link-close'),
                  label: l10n.moderatorLinkCloseButton,
                  isLoading: _vm.isLoading,
                  isExpanded: true,
                  onPressed: _vm.canClose ? _close : null,
                ),
              const DialogCancelButton(),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _result(BuildContext context, ReportedRecipeLink found) {
    final l10n = context.l10n;
    final muted = AppTextStyles.bodyMedium.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return [
      Text(
        found.title.isEmpty ? l10n.labelUntitledRecipe : found.title,
        style: AppTextStyles.titleMedium,
      ),
      const SizedBox(height: AppDimensions.space4),
      Text(
        found.closed
            ? l10n.moderatorLinkAlreadyClosed
            : found.open
            ? l10n.moderatorLinkOpen
            : l10n.moderatorLinkNotOpen,
        style: muted,
      ),
      const SizedBox(height: AppDimensions.space12),
      if (!found.closed) ...[
        RadioGroup<ReportReason>(
          groupValue: _vm.reason,
          onChanged: (value) {
            if (value != null && !_vm.isLoading) _vm.setReason(value);
          },
          child: ButlerySheetCard(
            margin: false,
            rows: [
              for (final reason in ReportReason.offered)
                ButleryRadioRow<ReportReason>(
                  key: ValueKey('link-reason-${reason.wireName}'),
                  value: reason,
                  title: reason.label(l10n)!,
                ),
            ],
          ),
        ),
        const SizedBox(height: AppDimensions.space12),
        Text(l10n.moderatorLinkOwnerTold, style: muted),
        const SizedBox(height: AppDimensions.space16),
      ],
    ];
  }

  String? _errorText(AppLocalizations l10n, RecipeLinkFailure? failure) =>
      switch (failure) {
        RecipeLinkFailure.invalidLink => l10n.moderatorLinkInvalid,
        RecipeLinkFailure.notFound => l10n.moderatorLinkNotFound,
        RecipeLinkFailure.other => l10n.errorGeneric,
        null => null,
      };

  Future<void> _close() async {
    if (!await _vm.close() || !mounted) return;
    Navigator.pop(context, true);
  }
}
