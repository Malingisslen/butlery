import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/content_time_labels.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/models/recipe_suggestion.dart';
import 'package:butlery/models/recipe_suggestion_changes.dart';
import 'package:butlery/models/social/content_type.dart';
import 'package:butlery/services/realtime/realtime_types.dart';
import 'package:butlery/services/recipe_suggester.dart';
import 'package:butlery/services/recipe_suggestion_content.dart';
import 'package:butlery/services/recipe_suggestion_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/friends_viewmodel.dart';
import 'package:butlery/widgets/common/bold_in_text.dart';
import 'package:butlery/widgets/common/buttons/app_icon_button.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/list/butlery_list_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/recipe/recipe_suggestion_rows.dart';
import 'package:butlery/widgets/social/block_user_action.dart';
import 'package:butlery/widgets/social/report_content_dialog.dart';

/// "Förslag till ändring" while recipe invitations are on (BUT-2660): what a
/// suggestion changes, beside the recipe as it is now. The owner uses or
/// declines it; its maker only looks.
class RecipeSuggestionSheet extends StatefulWidget {
  const RecipeSuggestionSheet({
    super.key,
    required this.suggestion,
    required this.asOwner,
    required this.page,
  });

  final RecipeSuggestion suggestion;
  final bool asOwner;

  /// The page under the sheet. A report and a block answer with a snackbar,
  /// which the sheet would cover, so they are asked from here.
  final BuildContext page;

  static const acceptKey = ValueKey('recipeSuggestion.accept');
  static const dismissKey = ValueKey('recipeSuggestion.dismiss');
  static const moreKey = ValueKey('recipeSuggestion.more');

  static Future<void> show(
    BuildContext context,
    RecipeSuggestion suggestion, {
    required bool asOwner,
  }) => showButlerySheet<void>(
    context: context,
    builder: (_) => RecipeSuggestionSheet(
      suggestion: suggestion,
      asOwner: asOwner,
      page: context,
    ),
  );

  @override
  State<RecipeSuggestionSheet> createState() => _RecipeSuggestionSheetState();
}

typedef _Failure = ({String what, String? preserved, bool retry});

class _RecipeSuggestionSheetState extends State<RecipeSuggestionSheet> {
  late Future<(ConflictDiff, RecipeSuggester)> _loaded = _load();

  /// The decision being carried out: true uses it, false declines it.
  bool? _deciding;
  bool _lastDecision = true;
  _Failure? _failure;

  RecipeSuggestion get _suggestion => widget.suggestion;

  Future<(ConflictDiff, RecipeSuggester)> _load() async {
    final diff = await ServiceLocator.get<RecipeSuggestionService>()
        .diffAgainstLive(_suggestion);
    final suggester = await findRecipeSuggester(
      _suggestion.suggesterId,
      friends: ServiceLocator.tryGet<FriendsReader>(),
      profiles: ServiceLocator.tryGet<ProfileDirectory>(),
    );
    return (diff, suggester);
  }

  String get _keptUntil => ContentTimeLabels.dateLabel(
    context.l10n,
    _suggestion.expiresAt,
    clock.now(),
  );

  Future<void> _decide(bool use) async {
    if (_deciding != null) return;
    setState(() {
      _deciding = _lastDecision = use;
      _failure = null;
    });
    final l10n = context.l10n;
    final kept = l10n.recipeSuggestionKeptUntil(_keptUntil);
    _Failure failure;
    try {
      final service = ServiceLocator.get<RecipeSuggestionService>();
      await (use ? service.accept(_suggestion) : service.dismiss(_suggestion));
      if (!mounted) return;
      SnackBarUtils.showSuccess(
        context,
        use ? l10n.recipeSuggestionAccepted : l10n.recipeSuggestionDismissed,
      );
      Navigator.of(context).pop();
      return;
    } on RecipeSuggestionTargetMissing {
      failure = (
        what: l10n.recipeSuggestionRecipeGone,
        preserved: null,
        retry: false,
      );
    } on RecipeSuggestionChanged {
      failure = (
        what: l10n.recipeSuggestionChangedSinceOpened,
        preserved: null,
        retry: false,
      );
    } on RecipeSuggestionPhotoFailed {
      failure = (
        what: l10n.recipeSuggestionPhotoNotCopied,
        preserved: kept,
        retry: true,
      );
    } catch (e) {
      AppLogger.error('Suggestion decision failed', e);
      failure = (
        what: use
            ? l10n.recipeSuggestionAcceptFailed
            : l10n.recipeSuggestionDismissFailed,
        preserved: kept,
        retry: true,
      );
    }
    if (!mounted) return;
    setState(() {
      _deciding = null;
      _failure = failure;
    });
  }

  void _openMenu(String name) {
    final l10n = context.l10n;
    showButleryListSheet<void>(
      context,
      title: name,
      rows: (menu) => [
        ButleryListRow(
          leading: ButleryIcons.flag,
          label: l10n.recipeInvitationReport,
          onTap: () {
            Navigator.of(menu).pop();
            _leave();
            ReportContentDialog.show(
              context: widget.page,
              contentType: ContentType.recipeSuggestion,
              contentId: _suggestion.id,
              contentOwnerId: _suggestion.suggesterId,
            );
          },
        ),
        ButleryListRow.danger(
          label: l10n.listInvitationBlockSender(name),
          onTap: () {
            Navigator.of(menu).pop();
            _leave();
            _block(widget.page, name);
          },
        ),
      ],
    );
  }

  void _leave() => Navigator.of(context).pop();

  Future<void> _block(BuildContext page, String name) async {
    final friends = ServiceLocator.get<FriendsViewModel>();
    try {
      await BlockUserAction.confirmAndBlock(
        page,
        userId: _suggestion.suggesterId,
        displayName: name,
        viewModel: friends,
      );
    } finally {
      friends.dispose();
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<(ConflictDiff, RecipeSuggester)>(
    future: _loaded,
    builder: (context, loaded) {
      final l10n = context.l10n;
      final suggester = loaded.data?.$2;
      final name = storedNameOr(suggester?.name, l10n.displayUnknownUser);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ButlerySheetHeader(
            title: l10n.recipeSuggestionTitle,
            trailing: widget.asOwner && suggester != null && !suggester.isFriend
                ? AppIconButton(
                    key: RecipeSuggestionSheet.moreKey,
                    icon: ButleryIcons.moreVertical,
                    semanticLabel: l10n.a11yRecipeSuggestionMoreActions,
                    onPressed: _deciding != null ? null : () => _openMenu(name),
                  )
                : null,
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppDimensions.layoutMargin,
                AppDimensions.space8,
                AppDimensions.layoutMargin,
                AppDimensions.space16,
              ),
              child: _body(context, loaded, name),
            ),
          ),
        ],
      );
    },
  );

  Widget _body(
    BuildContext context,
    AsyncSnapshot<(ConflictDiff, RecipeSuggester)> loaded,
    String name,
  ) {
    final l10n = context.l10n;
    if (loaded.connectionState != ConnectionState.done) {
      return StateWidget.loading(message: l10n.recipeSuggestionLoading);
    }
    if (loaded.error is RecipeSuggestionTargetMissing) {
      return InlineError(what: l10n.recipeSuggestionRecipeGone);
    }
    final data = loaded.data;
    if (data == null) {
      return InlineError(
        what: l10n.recipeSuggestionLoadFailed,
        actionLabel: l10n.commonRetry,
        onAction: () => setState(() {
          _loaded = _load();
        }),
      );
    }
    final fields = _inOrder(data.$1.changedFields);
    final secondary = AppTextStyles.bodyMedium.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _intro(fields, name),
        const SizedBox(height: AppDimensions.space16),
        // An accepted suggestion is the recipe by now, so an empty list says
        // nothing new.
        if (fields.isEmpty &&
            _suggestion.status != RecipeSuggestionStatus.accepted)
          Text(l10n.recipeSuggestionNoChanges, style: secondary),
        for (final field in fields) ...[
          SuggestionFieldRow(field: field),
          const SizedBox(height: AppDimensions.space12),
        ],
        if (_failure case final failure?) ...[
          InlineError(
            what: failure.what,
            preserved: failure.preserved,
            actionLabel: failure.retry ? l10n.commonRetry : null,
            onAction: failure.retry ? () => _decide(_lastDecision) : null,
          ),
          const SizedBox(height: AppDimensions.space12),
        ],
        if (widget.asOwner && _suggestion.isPending)
          ..._decisions(context)
        // The suggester's dismissed intro already names the date.
        else if (widget.asOwner ||
            _suggestion.status != RecipeSuggestionStatus.dismissed)
          Text(
            l10n.recipeSuggestionKeptNote(_keptUntil),
            textAlign: TextAlign.center,
            style: secondary,
          ),
      ],
    );
  }

  Widget _intro(List<ConflictFieldDiff> fields, String name) {
    final l10n = context.l10n;
    // The recipe's own title: a suggestion that renames it must not rename the
    // sentence about it.
    final title =
        fields
            .where((f) => f.fieldKey == 'title')
            .map((f) => f.remoteText)
            .firstOrNull ??
        RecipeSuggestionService.titleOf(_suggestion);
    final replaced = _suggestion.wasReplaced;
    if (!widget.asOwner) {
      return switch (_suggestion.status) {
        RecipeSuggestionStatus.pending => BoldInText(
          replaced
              ? l10n.recipeSuggestionIntroMineUpdated(title)
              : l10n.recipeSuggestionIntroMine(title),
          bold: [title],
        ),
        RecipeSuggestionStatus.accepted => Text(l10n.recipeWaitingMineAccepted),
        RecipeSuggestionStatus.dismissed => Text(
          l10n.recipeWaitingMineDismissed(_keptUntil),
        ),
      };
    }
    return BoldInText(
      replaced
          ? l10n.recipeSuggestionIntroOwnerUpdated(name, title)
          : l10n.recipeSuggestionIntroOwner(name, title),
      bold: [name, title],
    );
  }

  List<Widget> _decisions(BuildContext context) {
    final l10n = context.l10n;
    return [
      FormButton(
        key: RecipeSuggestionSheet.acceptKey,
        label: l10n.recipeSuggestionAccept,
        busy: _deciding == true,
        onPressed: _deciding != null
            ? PlateLineButton.ignore
            : () => _decide(true),
      ),
      const SizedBox(height: AppDimensions.space4),
      ButleryTextButton(
        key: RecipeSuggestionSheet.dismissKey,
        label: l10n.recipeSuggestionDismiss,
        expanded: true,
        busy: _deciding == false,
        onPressed: _deciding != null ? null : () => _decide(false),
      ),
    ];
  }

  static const _order = [
    ...RecipeSuggestionChanges.knownFields,
    RecipeSuggestionContent.tagsField,
  ];

  static List<ConflictFieldDiff> _inOrder(List<ConflictFieldDiff> fields) => [
    for (final key in _order) ...fields.where((f) => f.fieldKey == key),
    ...fields.where((f) => !_order.contains(f.fieldKey)),
  ];
}
