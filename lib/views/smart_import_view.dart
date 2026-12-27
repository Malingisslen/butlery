/// The import box: one field for a link or a recipe text, with photo, speech
/// and the other ways in beside it (BUT-2484).
///
/// A link goes through [SmartImportViewModel]; recipe text through
/// [TextImportViewModel].
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:butlery/core/bootstrap/handlers/recipe_link_handler.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/router/shared_import_route.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/viewmodels/import/background_import.dart';
import 'package:butlery/viewmodels/import/waiting_list.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';
import 'package:butlery/viewmodels/text_import_viewmodel.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/source_url_display.dart';
import 'package:butlery/widgets/import/confidence_indicator.dart';
import 'package:butlery/widgets/import/import_job_host.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/views/recipe_web_search_view.dart';
import 'package:butlery/views/smart_import/import_widgets.dart';
import 'package:butlery/views/smart_import/import_flows.dart';

/// Main view for unified recipe imports.
class SmartImportView extends StatelessWidget {
  /// A link or a recipe text to start with. It wins over the saved draft and
  /// the clipboard.
  final String? initialText;

  final bool autoStart;

  /// The link a shared recipe text carried, kept as the recipe's source.
  final String? sourceUrl;

  /// How sure the photo's text reading was, when [initialText] came from it.
  final double? ocrConfidence;

  /// True when the photo import hands its text over.
  final bool continuesImport;

  const SmartImportView({
    super.key,
    this.initialText,
    this.autoStart = false,
    this.sourceUrl,
    this.ocrConfidence,
    this.continuesImport = false,
  });

  /// A plain String only prefills the field.
  factory SmartImportView.fromRouteArguments(Object? arguments) =>
      switch (arguments) {
        final SmartImportRouteArgs args => SmartImportView(
          initialText: args.text,
          autoStart: args.autoStart,
          sourceUrl: args.sourceUrl,
          ocrConfidence: args.ocrConfidence,
          continuesImport: args.continuesImport,
        ),
        final String text => SmartImportView(initialText: text),
        _ => const SmartImportView(),
      };

  @override
  Widget build(BuildContext context) => ImportJobHost(
    initialText: initialText,
    continuesImport: continuesImport,
    builder: (job) => _SmartImportViewContent(this, job),
  );
}

class _SmartImportViewContent extends StatefulWidget {
  final SmartImportView args;
  final BackgroundImport job;

  const _SmartImportViewContent(this.args, this.job);

  @override
  State<_SmartImportViewContent> createState() =>
      _SmartImportViewContentState();
}

class _SmartImportViewContentState extends State<_SmartImportViewContent> {
  final _inputController = TextEditingController();
  final _focusNode = FocusNode();
  final _waiting = WaitingList();

  final _draft = PastedTextImport.draft();

  /// Made when recipe text is first imported.
  TextImportViewModel? _textViewModel;

  // What came with a handed-over text. It goes when that text is replaced.
  late String? _sharedSource = (widget.args.initialText?.isNotEmpty ?? false)
      ? widget.args.sourceUrl
      : null;
  late double? _ocrConfidence = widget.args.ocrConfidence;
  late bool _fromPhoto =
      widget.args.continuesImport &&
      (widget.args.initialText?.isNotEmpty ?? false);

  SmartImportViewModel? _linkViewModel;

  /// An answer from the import is being shown.
  bool _showing = false;

  /// The box has set itself up, so an answer is not wiped by that.
  bool _opened = false;

  BackgroundImport get _job => widget.job;

  TextImportViewModel get _text =>
      _textViewModel ??= ServiceLocator.get<TextImportViewModel>()
        ..addListener(_rebuild);

  void _dropHandover() {
    _sharedSource = null;
    _ocrConfidence = null;
    _fromPhoto = false;
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _waiting.addListener(_rebuild);
    _linkViewModel = context.read<SmartImportViewModel>();
    _job.addListener(_onJob);
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    if (!mounted) return;
    final viewModel = _linkViewModel!;
    await _waiting.reload();
    if (!mounted) return;

    final given = widget.args.initialText;
    if (_job.isOccupied) {
      // One import at a time: a new link waits its turn.
      if (given != null && given.isNotEmpty) {
        final link = importLinkIn(given);
        if (link != null && link != _job.link) {
          await LinkImportFlow.queueLink(context, link);
          if (!mounted) return;
        }
      }
      _inputController.text = _job.link;
      _rebuild();
      _opened = true;
      await _showOutcome();
      return;
    }
    // The view model outlives the box, so an earlier answer must not stay.
    viewModel.clearInput();
    _opened = true;

    if (given != null && given.isNotEmpty) {
      _setInput(given);
      if (widget.args.autoStart || widget.args.continuesImport) {
        await _import(context, fromOutside: true);
      }
      return;
    }

    final draft = await _draft.load();
    if (!mounted) return;
    if (draft != null && draft.isNotEmpty) {
      _setInput(draft);
      return;
    }

    _job.fieldInUse = false;
    await _job.fetchWaiting();
    if (!mounted || _inputController.text.isNotEmpty) return;
    await LinkImportFlow.offerClipboard(context, viewModel, _replaceInput);
  }

  void _onJob() {
    if (!mounted) return;
    // A link the app fetched by itself shows in the field while it runs.
    if (_job.isRunning && _inputController.text != _job.link) {
      _inputController.text = _job.link;
    }
    _rebuild();
    unawaited(_showOutcome());
  }

  /// Takes the import's answer when the box is in front.
  Future<void> _showOutcome() async {
    if (!_opened ||
        _showing ||
        !mounted ||
        !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return;
    }
    final result = _job.take();
    if (result == null) return;
    _showing = true;
    try {
      await LinkImportFlow.handleResult(
        context,
        _job,
        result,
        onRead: _draft.clear,
        forgetInput: _forgetInput,
      );
    } finally {
      _showing = false;
    }
    // An answer that arrived while the last one was shown.
    unawaited(_showOutcome());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Runs again when a screen or dialog over the box closes.
    if (ModalRoute.of(context)?.isCurrent ?? true) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showOutcome());
    }
  }

  @override
  void dispose() {
    _job.removeListener(_onJob);
    _job.fieldInUse = false;
    // A link that waited its turn starts once the box is out of the way.
    if (_job.persists) unawaited(_job.fetchWaiting());
    _textViewModel?.removeListener(_rebuild);
    _textViewModel?.dispose();
    _waiting.dispose();
    _draft.dispose();
    _inputController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _setInput(String text) {
    _inputController.text = text;
    _job.fieldInUse = text.isNotEmpty;
    _linkViewModel!.updateInput(text);
    _rebuild();
  }

  void _replaceInput(String text) {
    _dropHandover();
    _setInput(text);
  }

  void _onChanged(String text) {
    _job.fieldInUse = text.isNotEmpty;
    _linkViewModel!.updateInput(text);
    _textViewModel?.clearError();
    if (text.isEmpty) _dropHandover();
    _draft.save(text);
    _rebuild();
  }

  /// The link is in "Väntar" now, so the field and its draft let go of it.
  void _forgetInput() {
    _job.fieldInUse = false;
    _inputController.clear();
    _dropHandover();
    unawaited(_draft.clear());
    _rebuild();
  }

  void _clear() {
    _textViewModel?.clearError();
    _linkViewModel!.clearInput();
    _forgetInput();
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<SmartImportViewModel>();
    final parsing = _textViewModel?.isParsing ?? false;
    final busy = viewModel.isImporting || parsing;

    // A link goes on without the box; recipe text does not.
    final held = parsing || (viewModel.isImporting && !_job.persists);
    return PopScope(
      canPop: !held,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && held) {
          SnackBarUtils.showWarning(
            context,
            context.l10n.importWaitForCompletion,
          );
        }
      },
      child: ButleryPage.undersida(
        title: context.l10n.importRecipeTitle,
        body:
            LinkImportFlow.outcomePage(
              context,
              viewModel,
              onRetry: () => unawaited(_import(context)),
              onPasteText: (url) => unawaited(_pasteTextOf(url)),
              onSaved: _clearSaved,
            ) ??
            GestureDetector(
              onTap: () => FocusScope.of(context).unfocus(),
              behavior: HitTestBehavior.translucent,
              // Tapping outside a field closes the keyboard; it is not a control,
              // so a screen reader must not announce the whole page as one.
              excludeFromSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _fields(context, viewModel, busy)),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppDimensions.space16,
                      AppDimensions.space8,
                      AppDimensions.space16,
                      AppDimensions.space16,
                    ),
                    child: ImportFooter(
                      empty: _inputController.text.trim().isEmpty,
                      busy: busy,
                      canImport: _inputController.text.trim().isNotEmpty,
                      onPaste: () => unawaited(_handlePaste(viewModel)),
                      onImport: () => unawaited(_import(context)),
                    ),
                  ),
                ],
              ),
            ),
      ),
    );
  }

  Widget _fields(
    BuildContext context,
    SmartImportViewModel viewModel,
    bool busy,
  ) {
    const gap = SizedBox(height: AppDimensions.space16);
    final empty = _inputController.text.isEmpty;
    return ListView(
      padding: const EdgeInsets.all(AppDimensions.space16),
      children: [
        if (_sharedSource != null) ...[
          SourceUrlDisplay(sourceUrl: _sharedSource!),
          const SizedBox(height: AppDimensions.space8),
        ],
        if (_ocrConfidence != null) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: ConfidenceIndicator(confidence: _ocrConfidence!),
          ),
          const SizedBox(height: AppDimensions.space8),
        ],
        ImportInputSection(
          controller: _inputController,
          focusNode: _focusNode,
          enabled: !busy,
          onChanged: _onChanged,
          onClear: _clear,
        ),
        if (viewModel.isImporting ||
            viewModel.phase == ImportPhase.complete) ...[
          gap,
          ImportRunningSection(
            viewModel: viewModel,
            onCancel: _job.cancel,
            // Only a shared import goes on after the box is closed.
            onContinue: _job.persists ? _leave : null,
          ),
        ],
        ImportErrors(
          viewModel: viewModel,
          textError: _textViewModel?.error,
          onPaste: () => unawaited(_handlePaste(viewModel)),
        ),
        if (empty && !busy) ...[
          gap,
          ImportQuickButtons(
            onPhoto: () => _push(Routes.photoImport),
            onVoice: () => _push(Routes.voiceImport),
          ),
          if (_waiting.links.isNotEmpty)
            ImportWaitingSection(
              links: _waiting.links,
              online: viewModel.isOnline,
              onOpen: (link) => unawaited(_import(context, waiting: link)),
              onRemove: (link) => unawaited(_waiting.remove(link)),
            ),
          ImportMoreWaysSection(
            onWebSearch: RecipeWebSearchView.isAvailable ? _searchTheWeb : null,
            onArchive: () => _push(Routes.importFromArchive),
            onFile: () => _push(Routes.fileImport),
          ),
        ],
      ],
    );
  }

  /// Back to the box with what is copied, keeping the post as its source.
  Future<void> _pasteTextOf(String url) async {
    _clear();
    _focusNode.requestFocus();
    await _handlePaste(_linkViewModel!);
    if (!mounted) return;
    if (importLinkIn(_inputController.text) == _inputController.text) _clear();
    _sharedSource = url;
    _rebuild();
  }

  /// The link is in "Väntar", so the box starts empty again.
  void _clearSaved() {
    _clear();
    unawaited(_waiting.reload());
  }

  void _leave() {
    // The link is the import's now, so the next visit starts clean.
    unawaited(_draft.clear());
    unawaited(Navigator.of(context).maybePop());
  }

  void _searchTheWeb() => unawaited(
    RecipeWebSearchView.importInto(
      context,
      _job,
      onChosen: _replaceInput,
      onQueued: _waiting.reload,
      fieldIsEmpty: () => _inputController.text.isEmpty,
    ),
  );

  void _push(String route) => unawaited(Navigator.of(context).pushNamed(route));

  /// Sends what is in the field, or the [waiting] link, the right way: a link
  /// to the link import, recipe text to the text import.
  Future<void> _import(
    BuildContext context, {
    String? waiting,
    bool fromOutside = false,
  }) async {
    FocusScope.of(context).unfocus();
    final viewModel = _linkViewModel!;
    if (waiting != null) _replaceInput(waiting);
    final input = _inputController.text.trim();
    if (input.isEmpty) return;

    // A photo's text is the recipe, whatever links it happens to hold.
    final link = _fromPhoto ? null : importLinkIn(input);
    if (openPastedRecipeLink(context, link)) return _forgetInput();
    if (link != null && link != input) _setInput(link);
    // A recipe that opens with its link parses as an address too.
    final addressOnly =
        !_fromPhoto &&
        viewModel.detection?.isUrl == true &&
        !input.contains(RegExp(r'\s'));
    if (link != null || addressOnly) {
      await _job.start();
      return;
    }

    final source = _sharedSource ?? sourceLinkIn(input);
    _text.textIsFromPhoto = _fromPhoto;
    _text.updateTextAndSource(input, sourceUrl: source);
    // The view model outlives a text, so an earlier source must not stay.
    if (source == null) _text.setSourceUrl(null);
    await PastedTextImport.run(
      context,
      _text,
      confirmNonRecipe: !fromOutside,
      onParsed: _draft.clear,
    );
  }

  Future<void> _handlePaste(SmartImportViewModel viewModel) async {
    final clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
    final text = clipboardData?.text;
    if (!mounted || text == null) return;
    // Text pasted into an empty box keeps the post it was copied from.
    final post = _inputController.text.isEmpty && importLinkIn(text) == null
        ? _sharedSource
        : null;
    _dropHandover();
    _sharedSource = post;
    _setInput(text);
    _draft.save(text);
  }
}
