import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/core/validators/form_validators.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/os_permission_helper.dart';
import 'package:butlery/models/media_permission_notice.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/image_picker_service.dart';
import 'package:butlery/services/tagging/tag_display_utils.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_suggestion_draft.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/chips/butlery_action_chip.dart';
import 'package:butlery/widgets/common/chips/butlery_removable_chip.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/permissions/media_permission_notice_card.dart';
import 'package:butlery/widgets/image/image_picker_dialogs.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;

/// "Du föreslår en ändring", at the top of the editor on a recipe the user is
/// invited to (BUT-2660).
class SuggestionBand extends StatelessWidget {
  const SuggestionBand({super.key, required this.ownerName});

  final String? ownerName;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final name = knownStoredName(ownerName).orEmpty();
    return Container(
      margin: const EdgeInsets.only(bottom: AppDimensions.formBlockGap),
      padding: const EdgeInsets.all(AppDimensions.space12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppDimensions.radiusCard),
      ),
      child: Row(
        children: [
          ButleryIcon(
            ButleryIcons.info,
            size: AppDimensions.iconSizeM,
            color: cs.onSurface,
          ),
          const SizedBox(width: AppDimensions.space12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.recipeSuggestionBannerTitle,
                  style: AppTextStyles.bodyBold.copyWith(color: cs.onSurface),
                ),
                Text(
                  name.isEmpty
                      ? l10n.recipeSuggestionOwnerDecidesUnnamed
                      : l10n.recipeSuggestionOwnerDecides(name),
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: cs.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Bild": nothing but the offer until a photo is picked. The recipe's own
/// photos are not shown, since they stay as they are.
class SuggestionPhotoField extends StatefulWidget {
  const SuggestionPhotoField({super.key, required this.suggestion});

  final RecipeSuggestionDraft suggestion;

  @override
  State<SuggestionPhotoField> createState() => _SuggestionPhotoFieldState();
}

class _SuggestionPhotoFieldState extends State<SuggestionPhotoField> {
  static const double _previewHeight = 160;

  MediaPermissionNotice? _notice;

  Future<void> _choose() async {
    final source = await ImagePickerDialogs.showImageSourceDialog(context);
    if (source != null && mounted) await _pick(source);
  }

  Future<void> _pick(ImageSource source, {bool askAgain = false}) async {
    final outcome = await ServiceLocator.get<ImagePickerService>()
        .pickImageWithOutcome(
          source,
          rationale: askAgain ? null : mediaRationalePrompt(context),
          enableCrop: true,
        );
    if (!mounted) return;
    setState(
      () => _notice = MediaPermissionNotice.after(source, outcome.permission),
    );
    final file = outcome.file;
    if (file == null) return;
    try {
      await widget.suggestion.pickPhoto(file);
    } catch (e) {
      AppLogger.warning('Suggested photo not read: ${e.runtimeType}');
      if (!mounted) return;
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.recipeSuggestionPhotoFailed,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final suggestion = widget.suggestion;
    if (!suggestion.canSuggestPhoto) return const SizedBox.shrink();
    final l10n = context.l10n;
    final photo = suggestion.photo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Label(l10n.commonImage),
        if (photo == null)
          ButleryTextButton(
            key: const ValueKey('suggestion-photo-pick'),
            label: l10n.recipeSuggestionPhotoAction,
            onPressed: _choose,
          )
        else ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(AppDimensions.radiusCard),
            child: Image.memory(
              photo,
              height: _previewHeight,
              width: double.infinity,
              fit: BoxFit.cover,
              semanticLabel: l10n.recipeSuggestionPhotoSemantics,
            ),
          ),
          ButleryTextButton(
            key: const ValueKey('suggestion-photo-remove'),
            label: l10n.commonRemove,
            onPressed: suggestion.removePhoto,
          ),
        ],
        if (_notice case final notice?) _permission(l10n, notice),
        const SizedBox(height: AppDimensions.formBlockGap),
      ],
    );
  }

  Widget _permission(AppLocalizations l10n, MediaPermissionNotice notice) {
    final camera = notice.source == ImageSource.camera;
    return Padding(
      padding: const EdgeInsets.only(top: AppDimensions.space8),
      child: MediaPermissionNoticeCard(
        source: notice.source,
        outcome: notice.outcome,
        deniedMessage: camera
            ? l10n.permCameraDeniedImage
            : l10n.permPhotosDeniedImage,
        onAskAgain: () => _pick(notice.source, askAgain: true),
        onOpenSettings: OsPermissionHelper.openSettings,
        fallbackLabel: camera ? l10n.permFallbackGallery : null,
        onFallback: camera ? () => _pick(ImageSource.gallery) : null,
        fallbackKey: const ValueKey('permission-fallback-gallery'),
      ),
    );
  }
}

/// The line that says why the suggestion holds no nutrition.
class SuggestionNutritionNote extends StatelessWidget {
  const SuggestionNutritionNote({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppDimensions.space8),
    child: Text(
      context.l10n.recipeSuggestionNutritionNote,
      style: AppTextStyles.bodySmall.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

/// "Källa" and "Taggar", which the owner's own editor keeps under "Fler
/// uppgifter".
class SuggestionSourceAndTags extends StatefulWidget {
  const SuggestionSourceAndTags({
    super.key,
    required this.viewModel,
    required this.suggestion,
    required this.sourceUrlController,
  });

  final RecipeFormViewModel viewModel;
  final RecipeSuggestionDraft suggestion;
  final TextEditingController? sourceUrlController;

  @override
  State<SuggestionSourceAndTags> createState() =>
      _SuggestionSourceAndTagsState();
}

class _SuggestionSourceAndTagsState extends State<SuggestionSourceAndTags> {
  final _tag = TextEditingController();
  bool _typing = false;
  String? _refusal;

  @override
  void dispose() {
    _tag.dispose();
    super.dispose();
  }

  String? _checkSource(String? value) {
    final url = value.orEmpty().trim();
    // A recipe can have a sentence as its source; left alone it is no change.
    if (url == widget.suggestion.original.sourceUrl.orEmpty().trim()) {
      return null;
    }
    return FormValidators.url()(url);
  }

  void _add() {
    final l10n = context.l10n;
    final refusal =
        widget.viewModel.state.recipeTextCheck(l10n.recipeTags)(_tag.text) ??
        _refusalText(l10n, widget.suggestion.addTag(_tag.text));
    setState(() {
      _refusal = refusal;
      if (refusal != null) return;
      _tag.clear();
      _typing = false;
    });
  }

  static String? _refusalText(
    AppLocalizations l10n,
    SuggestedTagRefusal? refusal,
  ) => switch (refusal) {
    null => null,
    SuggestedTagRefusal.tooShort => l10n.tagMinTwoChars,
    SuggestedTagRefusal.tooLong => l10n.recipeSuggestionTagTooLong,
    SuggestedTagRefusal.alreadyThere => l10n.tagAlreadyExists,
    SuggestedTagRefusal.tooMany => l10n.recipeSuggestionTagLimit,
    SuggestedTagRefusal.ownersOnly => l10n.recipeSuggestionTagRefused,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StyledInput(
          key: const ValueKey('suggestion-source'),
          controller: widget.sourceUrlController,
          label: l10n.recipeSuggestionSource,
          hint: l10n.recipeSuggestionNoSource,
          keyboardType: TextInputType.url,
          onChanged: widget.viewModel.setSourceUrl,
          validator: _checkSource,
        ),
        const SizedBox(height: AppDimensions.formBlockGap),
        _Label(l10n.recipeTags),
        Wrap(
          spacing: AppDimensions.space8,
          runSpacing: AppDimensions.space8,
          children: [
            for (final tag in widget.suggestion.tags)
              ButleryRemovableChip(
                key: ValueKey('suggestion-tag-$tag'),
                label: TagDisplayUtils.getDisplayName(tag),
                removeLabel: l10n.a11yRemoveIngredientChip(
                  TagDisplayUtils.getDisplayName(tag),
                ),
                onRemove: () => widget.suggestion.removeTag(tag),
              ),
            if (!_typing)
              ButleryActionChip(
                key: const ValueKey('suggestion-tag-new'),
                label: l10n.tagAddTag,
                onPressed: () => setState(() => _typing = true),
              ),
          ],
        ),
        if (_typing) ...[
          const SizedBox(height: AppDimensions.space8),
          StyledInput(
            key: const ValueKey('suggestion-tag-input'),
            controller: _tag,
            autofocus: true,
            hint: l10n.tagWriteTagHint,
            errorText: _refusal,
            textInputAction: TextInputAction.done,
            // A tag typed and not added would be left out without a word.
            validator: (typed) => typed.orEmpty().trim().isEmpty
                ? null
                : l10n.recipeSuggestionTagNotAdded,
            onSubmitted: (_) => _add(),
          ),
          ButleryTextButton(
            key: const ValueKey('suggestion-tag-add'),
            label: l10n.commonAdd,
            onPressed: _add,
          ),
        ],
        const SizedBox(height: AppDimensions.formBlockGap),
      ],
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppDimensions.space8),
    child: Text(
      text,
      style: AppTextStyles.bodySmall.copyWith(
        color: Theme.of(context).colorScheme.onSurface,
      ),
    ),
  );
}
