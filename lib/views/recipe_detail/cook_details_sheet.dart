import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/cook_event.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/family/family_rating_entry_viewmodel.dart';
import 'package:butlery/views/recipe_detail/cook_snap_visibility.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/star_rating_row.dart';
import 'package:butlery/widgets/image/image_picker_dialogs.dart';
import 'package:butlery/widgets/recipe/after_cook_rows.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/list/card_row.dart';

/// What the user filled in after a cook. Every field is optional.
class CookDetails {
  const CookDetails({
    this.rating,
    this.starsByMember = const {},
    this.note,
    this.photoSource,
    this.visibility = CookSnapVisibility.sameAsRecipe,
  });

  /// The single rating of the holder, asked only when no diners were picked.
  final int? rating;

  /// Stars per person who ate; unrated people are left out.
  final Map<String, int> starsByMember;
  final String? note;

  /// Where the photo comes from. The photo is taken after the sheet closes.
  final ImageSource? photoSource;
  final CookSnapVisibility visibility;

  bool get isEmpty =>
      rating == null &&
      starsByMember.isEmpty &&
      (note == null || note!.isEmpty) &&
      photoSource == null;
}

/// "Hur blev det?" after a cook: the one sheet for ratings, note and photo.
///
/// [diners] holds one star row per person who ate; without it a single rating
/// row asks for the holder's own. With [photoOnlyMe] a photo is kept to the
/// cook without asking. Returns null when skipped or dismissed.
Future<CookDetails?> showCookDetailsSheet(
  BuildContext context, {
  required Recipe recipe,
  FamilyRatingEntryViewModel? diners,
  bool photoOnlyMe = false,
}) {
  return showButlerySheet<CookDetails>(
    context: context,
    builder: (_) => _CookDetailsSheet(
      recipe: recipe,
      diners: diners,
      photoOnlyMe: photoOnlyMe,
    ),
  );
}

class _CookDetailsSheet extends StatefulWidget {
  const _CookDetailsSheet({
    required this.recipe,
    required this.diners,
    required this.photoOnlyMe,
  });

  final Recipe recipe;
  final FamilyRatingEntryViewModel? diners;
  final bool photoOnlyMe;

  @override
  State<_CookDetailsSheet> createState() => _CookDetailsSheetState();
}

class _CookDetailsSheetState extends State<_CookDetailsSheet> {
  final _note = TextEditingController();
  int _rating = 0;
  ImageSource? _photoSource;
  CookSnapVisibility _visibility = CookSnapVisibility.sameAsRecipe;
  String? _visibilityText;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final source = await ImagePickerDialogs.showImageSourceDialog(context);
    if (source == null || !mounted) return;
    if (widget.photoOnlyMe) {
      setState(() {
        _photoSource = source;
        _visibility = CookSnapVisibility.onlyMe;
        _visibilityText = context.l10n.cookSnapVisibilityChoiceOnlyMe;
      });
      return;
    }
    final choice = await askCookSnapVisibility(context, widget.recipe);
    if (choice == null || !mounted) return;
    final message = cookSnapAudienceMessage(context, choice.audience);
    setState(() {
      _photoSource = source;
      _visibility = choice.visibility;
      // A private recipe has no audience sentence: the author alone sees it.
      _visibilityText = choice.visibility == CookSnapVisibility.onlyMe
          ? null
          : message;
      _visibilityText ??= context.l10n.cookSnapVisibilityChoiceOnlyMe;
    });
  }

  void _save() {
    final note = _note.text.trim();
    final diners = widget.diners;
    Navigator.of(context).pop(
      CookDetails(
        rating: diners == null && _rating > 0 ? _rating : null,
        starsByMember: {
          if (diners != null)
            for (final m in diners.present)
              if (diners.starsFor(m.memberId) > 0)
                m.memberId: diners.starsFor(m.memberId),
        },
        note: note.isEmpty ? null : note,
        photoSource: _photoSource,
        visibility: _visibility,
      ),
    );
  }

  List<Widget> _ratingRows(BuildContext context) {
    final diners = widget.diners;
    if (diners == null) {
      return [
        Align(
          alignment: Alignment.centerLeft,
          child: StarRatingRow(
            rating: _rating.toDouble(),
            size: AppDimensions.iconSizeL,
            slot: AppDimensions.minTouchTarget,
            solidEmpty: true,
            onRatingChanged: (v) => setState(() => _rating = v.toInt()),
            semanticsLabel: context.l10n.cookDetailsRateStars,
          ),
        ),
      ];
    }
    return [
      ButlerySheetCard(
        margin: false,
        rows: [
          for (final m in diners.present)
            DinerStarsRow(
              key: ValueKey('diner-${m.memberId}'),
              name: m.displayName,
              stars: diners.starsFor(m.memberId),
              isHolder: diners.isHolder(m.memberId),
              onChanged: (s) => diners.setStars(m.memberId, s),
            ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final diners = widget.diners;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppDimensions.space24,
        0,
        AppDimensions.space24,
        AppDimensions.space16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.cookDetailsTitle, style: AppTextStyles.bodyLargeBold),
            const SizedBox(height: AppDimensions.space4),
            Text(
              widget.recipe.title,
              style: AppTextStyles.bodySmall.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppDimensions.space16),
            if (diners == null)
              Text(l10n.cookDetailsRatingLabel, style: AppTextStyles.bodySmall),
            if (diners == null) const SizedBox(height: AppDimensions.space4),
            // The diner rows change as the stars are set.
            ListenableBuilder(
              listenable: diners ?? ValueNotifier<int>(0),
              builder: (context, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _ratingRows(context),
              ),
            ),
            const SizedBox(height: AppDimensions.space8),
            StyledInput(
              label: l10n.cookDetailsNoteLabel,
              hint: l10n.cookDetailsNoteHint,
              controller: _note,
              maxLines: 3,
              minLines: 1,
              maxLength: CookEvent.maxNoteLength,
              textInputAction: TextInputAction.done,
            ),
            const SizedBox(height: AppDimensions.space8),
            ButlerySheetCard(
              margin: false,
              rows: [
                ButleryFullBleed(
                  child: AddPhotoRow(
                    chosen: _photoSource != null,
                    visibilityText: _visibilityText,
                    onTap: _pickPhoto,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppDimensions.space16),
            ActionButtons.primaryButton(
              context,
              label: l10n.cookDetailsSave,
              onPressed: _save,
              isExpanded: true,
            ),
            const SizedBox(height: AppDimensions.space8),
            Center(
              child: ButleryTextButton(
                label: l10n.cookDetailsSkip,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
