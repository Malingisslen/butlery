/// User-assisted import dialog for manual recipe extraction.
///
/// A 3-step wizard that guides users through:
/// 1. Selecting ingredient lines from extracted text
/// 2. Selecting instruction lines from remaining text
/// 3. Reviewing and editing the final recipe
///
/// Uses extracted components for reusability:
/// - [ImportDialogHeader] - Header with title and close button
/// - [StepProgressIndicator] - Progress dots
/// - [ImportDialogFooter] - Validation and navigation buttons
/// - [EditableListBuilder] - Editable list component
library;

import 'package:flutter/material.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/import/youtube/youtube_link.dart';
import 'package:butlery/widgets/import/youtube_logo_link.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog_frame.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:provider/provider.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/assisted_import_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/import/text_line_selector.dart';
import 'package:butlery/widgets/import/components/import_dialog_header.dart';
import 'package:butlery/widgets/import/components/step_progress_indicator.dart';
import 'package:butlery/widgets/import/components/import_dialog_footer.dart';
import 'package:butlery/widgets/import/components/editable_list_builder.dart';
import 'package:butlery/core/dialogs/dialog_factory.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/image/simple_image_widget.dart';
import 'package:butlery/widgets/image/image_config.dart';

/// Show the assisted import dialog.
///
/// Returns the created [Recipe] or null if cancelled.
Future<Recipe?> showAssistedImportDialog({
  required BuildContext context,
  required String extractedText,
  String? suggestedTitle,
  String? thumbnailUrl,
  String? sourceUrl,
  ImportSource source = ImportSource.url,
  List<int>? preDetectedIngredientLines,
}) {
  return showButleryDialog<Recipe>(
    context: context,
    barrierDismissible: true,
    builder: (context) => AssistedImportDialog(
      extractedText: extractedText,
      suggestedTitle: suggestedTitle,
      thumbnailUrl: thumbnailUrl,
      sourceUrl: sourceUrl,
      source: source,
      preDetectedIngredientLines: preDetectedIngredientLines,
    ),
  );
}

/// Main dialog widget for user-assisted import.
class AssistedImportDialog extends StatelessWidget {
  final String extractedText;
  final String? suggestedTitle;
  final String? thumbnailUrl;
  final String? sourceUrl;
  final ImportSource source;
  final List<int>? preDetectedIngredientLines;

  const AssistedImportDialog({
    super.key,
    required this.extractedText,
    this.suggestedTitle,
    this.thumbnailUrl,
    this.sourceUrl,
    this.source = ImportSource.url,
    this.preDetectedIngredientLines,
  });

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => AssistedImportViewModel(
        extractedText: extractedText,
        suggestedTitle: suggestedTitle,
        thumbnailUrl: thumbnailUrl,
        sourceUrl: sourceUrl,
        source: source,
        preDetectedIngredientLines: preDetectedIngredientLines,
      ),
      child: const _AssistedImportDialogContent(),
    );
  }
}

class _AssistedImportDialogContent extends StatelessWidget {
  const _AssistedImportDialogContent();

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<AssistedImportViewModel>();
    final mediaQuery = MediaQuery.of(context);

    // Responsive sizing
    final isSmallScreen = mediaQuery.size.width < 600;
    final dialogWidth = isSmallScreen
        ? mediaQuery.size.width * 0.95
        : mediaQuery.size.width * 0.8;
    final dialogHeight = isSmallScreen
        ? mediaQuery.size.height * 0.9
        : mediaQuery.size.height * 0.85;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleCancel(context, viewModel);
      },
      child: ButleryDialogFrame(
        maxWidth: dialogWidth.clamp(300, 700).toDouble(),
        maxHeight: dialogHeight.clamp(400, 800).toDouble(),
        child: Column(
          children: [
            ImportDialogHeader(
              currentStep: viewModel.currentStep,
              onClose: () => _handleCancel(context, viewModel),
            ),
            StepProgressIndicator(
              currentStep: viewModel.stepNumber,
              totalSteps: viewModel.totalSteps,
            ),
            if (viewModel.sourceUrl case final source?
                when YouTubeLink.isYouTube(source))
              YouTubeLogoLink(videoUrl: source)
            else if (viewModel.thumbnailUrl != null)
              _ThumbnailBanner(url: viewModel.thumbnailUrl!),
            Expanded(
              child: _buildContent(context, viewModel),
            ),
            ImportDialogFooter(
              validationError: viewModel.validateCurrentStep(),
              canGoBack: viewModel.canGoBack,
              canProceed: viewModel.canProceed,
              currentStep: viewModel.currentStep,
              onBack: viewModel.previousStep,
              onCancel: () => _handleCancel(context, viewModel),
              onNext: viewModel.nextStep,
              onSave: () => _saveRecipe(context, viewModel),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    AssistedImportViewModel viewModel,
  ) {
    switch (viewModel.currentStep) {
      case AssistedImportStep.selectIngredients:
        return _IngredientSelectionStep(viewModel: viewModel);
      case AssistedImportStep.selectInstructions:
        return _InstructionSelectionStep(viewModel: viewModel);
      case AssistedImportStep.reviewEdit:
        return _ReviewEditStep(viewModel: viewModel);
    }
  }

  void _handleCancel(BuildContext context, AssistedImportViewModel viewModel) {
    if (viewModel.hasSelections) {
      _showCancelConfirmation(context);
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _showCancelConfirmation(BuildContext context) async {
    final confirmed = await DialogFactory.showConfirmation(
      context,
      title: context.l10n.importCancelTitle,
      message: context.l10n.importCancelMessage,
      confirmText: context.l10n.importCancelConfirm,
      cancelText: context.l10n.commonContinue,
    );
    if (confirmed == true && context.mounted) {
      Navigator.of(context).pop();
    }
  }

  void _saveRecipe(BuildContext context, AssistedImportViewModel viewModel) {
    final recipe = viewModel.buildRecipe();
    Navigator.of(context).pop(recipe);
  }
}

class _IngredientSelectionStep extends StatelessWidget {
  final AssistedImportViewModel viewModel;

  const _IngredientSelectionStep({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    return TextLineSelector(
      lines: viewModel.lines,
      selectedIndices: viewModel.selectedIngredientIndices,
      highlightedIndices: viewModel.likelyIngredientIndices,
      aiSuggestedIndices: viewModel.likelyIngredientIndices,
      excludedIndices: const {},
      mode: SelectionMode.ingredients,
      headerText: context.l10n.importSelectIngredients,
      onSelectionChanged: viewModel.setIngredientSelection,
    );
  }
}

class _InstructionSelectionStep extends StatelessWidget {
  final AssistedImportViewModel viewModel;

  const _InstructionSelectionStep({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final likelyInstructions = viewModel.likelyInstructionIndices.difference(
      viewModel.selectedIngredientIndices,
    );

    return TextLineSelector(
      lines: viewModel.lines,
      selectedIndices: viewModel.selectedInstructionIndices,
      highlightedIndices: likelyInstructions,
      aiSuggestedIndices: likelyInstructions,
      excludedIndices: viewModel.selectedIngredientIndices,
      mode: SelectionMode.instructions,
      headerText: context.l10n.importSelectInstructions,
      onSelectionChanged: viewModel.setInstructionSelection,
    );
  }
}

class _ReviewEditStep extends StatefulWidget {
  final AssistedImportViewModel viewModel;

  const _ReviewEditStep({required this.viewModel});

  @override
  State<_ReviewEditStep> createState() => _ReviewEditStepState();
}

class _ReviewEditStepState extends State<_ReviewEditStep> {
  late final TextEditingController _title;
  late final TextEditingController _description;
  late final TextEditingController _portions;
  late final TextEditingController _time;

  AssistedImportViewModel get viewModel => widget.viewModel;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: viewModel.title);
    _description = TextEditingController(text: viewModel.description);
    _portions = TextEditingController(
      text: (viewModel.portions?.toString()).orEmpty(),
    );
    _time = TextEditingController(text: viewModel.timeMinutes.toString());
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _portions.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppDimensions.space16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StyledInput(
            label: l10n.importRecipeNameRequired,
            hint: l10n.importRecipeNameHint,
            controller: _title,
            onChanged: viewModel.setTitle,
            textCapitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: AppDimensions.space16),
          StyledInput(
            label: l10n.recipeDescription,
            hint: l10n.importDescriptionHint,
            controller: _description,
            onChanged: viewModel.setDescription,
            minLines: 2,
            maxLines: 2,
            textCapitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: AppDimensions.space16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: StyledInput(
                  label: l10n.recipePortions,
                  controller: _portions,
                  suffixText: 'st',
                  keyboardType: TextInputType.number,
                  onChanged: (value) {
                    viewModel.setPortions(int.tryParse(value));
                  },
                ),
              ),
              const SizedBox(width: AppDimensions.space16),
              Expanded(
                child: StyledInput(
                  label: l10n.recipeCookingTime,
                  controller: _time,
                  suffixText: 'min',
                  keyboardType: TextInputType.number,
                  onChanged: (value) {
                    final parsed = int.tryParse(value);
                    if (parsed != null) viewModel.setTimeMinutes(parsed);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: AppDimensions.space16),
          ButleryDropdown<String>(
            label: l10n.importMealType,
            semanticLabel: l10n.importMealType,
            value: viewModel.mealType,
            options: [
              ButleryDropdownOption(
                value: 'Frukost',
                label: l10n.importMealBreakfast,
              ),
              ButleryDropdownOption(
                value: 'Lunch',
                label: l10n.importMealLunch,
              ),
              ButleryDropdownOption(
                value: 'Middag',
                label: l10n.importMealDinner,
              ),
              ButleryDropdownOption(
                value: 'Mellanmål',
                label: l10n.importMealSnack,
              ),
              ButleryDropdownOption(
                value: 'Dessert',
                label: l10n.importMealDessert,
              ),
            ],
            onChanged: viewModel.setMealType,
          ),
          const SizedBox(height: AppDimensions.space24),

          // Ingredients section
          EditableListHeader(
            title: context.l10n.recipeIngredients,
            icon: ButleryIcons.utensils,
            count: viewModel.editedIngredients.length,
          ),
          const SizedBox(height: AppDimensions.space8),
          EditableListBuilder(
            items: viewModel.editedIngredients,
            onUpdate: viewModel.updateIngredient,
            onRemove: viewModel.removeIngredient,
            onAdd: viewModel.addIngredient,
            hintText: context.l10n.importAddIngredient,
          ),
          const SizedBox(height: AppDimensions.space24),

          // Instructions section
          EditableListHeader(
            title: context.l10n.recipeInstructions,
            icon: ButleryIcons.list,
            count: viewModel.editedInstructions.length,
          ),
          const SizedBox(height: AppDimensions.space8),
          EditableListBuilder(
            items: viewModel.editedInstructions,
            onUpdate: viewModel.updateInstruction,
            onRemove: viewModel.removeInstruction,
            onAdd: viewModel.addInstruction,
            hintText: context.l10n.importAddStep,
            showNumbers: true,
          ),
        ],
      ),
    );
  }
}

class _ThumbnailBanner extends StatelessWidget {
  final String url;
  const _ThumbnailBanner({required this.url});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16,
        vertical: AppDimensions.space8,
      ),
      child: SizedBox(
        height: AppDimensions.imageHeightMedium,
        width: double.infinity,
        child: SimpleImageWidget(
          imageUrl: url,
          fit: BoxFit.cover,
          config: ImageConfig.thumbnail(),
        ),
      ),
    );
  }
}
