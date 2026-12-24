import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/router/shared_import_route.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/viewmodels/import/background_import.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';
import 'package:butlery/widgets/guest/guest_import_limit_listener.dart';

/// Gives the import box the app's running import, or one of its own where none
/// is registered.
class ImportJobHost extends StatefulWidget {
  const ImportJobHost({
    required this.initialText,
    required this.continuesImport,
    required this.builder,
    super.key,
  });

  final String? initialText;
  final bool continuesImport;
  final Widget Function(BackgroundImport job) builder;

  @override
  State<ImportJobHost> createState() => _ImportJobHostState();
}

class _ImportJobHostState extends State<ImportJobHost> {
  late final BackgroundImport? _shared =
      ServiceLocator.tryGet<BackgroundImport>();
  late final BackgroundImport _import;

  @override
  void initState() {
    super.initState();
    final shared = _shared;
    // Recipe text handed to the box while a link is fetched is read here, in
    // an import of the box's own, so it is not dropped.
    _import = shared == null || (shared.isOccupied && _isText())
        ? BackgroundImport(
            persists: false,
            createViewModel: () => SmartImportViewModel(
              importManager: ServiceLocator.get<ImportManager>(),
            ),
          )
        : shared;
  }

  bool _isText() {
    final text = widget.initialText;
    if (text == null || text.isEmpty) return false;
    // A photo's text is the recipe, whatever links it holds.
    return widget.continuesImport || importLinkIn(text) == null;
  }

  @override
  void dispose() {
    if (_import != _shared) _import.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<SmartImportViewModel>.value(
      value: _import.viewModel,
      child: GuestImportLimitListener(
        startsImport: !widget.continuesImport,
        child: widget.builder(_import),
      ),
    );
  }
}
