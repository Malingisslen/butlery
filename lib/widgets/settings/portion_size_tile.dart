// Portionsstorlek (Malin 2026-12-20): how large a standard serving the
// nutrition values assume where a recipe gives no weight. Only that guess
// follows it, so the row says it steers nothing but the nutrition values.
// Shared by Appinställningar and the nutrition table, which open the same
// sheet.

import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/list/card_row.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/list/butlery_list_sheet.dart';

/// Pasta's standard serving in the nutrition table (`port:` in
/// `Butlery_Ingredients_NUTRITION.csv`), for the example under each choice.
/// `portion_size_tile_test.dart` holds it to the bundled table.
const int pastaServingGrams = 75;

String portionSizeLabel(AppLocalizations l10n, PortionSize size) =>
    switch (size) {
      PortionSize.small => l10n.portionSizeSmall,
      PortionSize.normal => l10n.portionSizeNormal,
      PortionSize.large => l10n.portionSizeLarge,
    };

/// Opens the portion-size sheet and saves a changed pick. Returns the size
/// saved, or null when nothing changed or the save failed, which it says.
Future<PortionSize?> pickPortionSize(
  BuildContext context, {
  required PortionSize current,
  required OwnProfileEditor editor,
}) async {
  final l10n = context.l10n;
  final picked = await showButleryChoiceSheet<PortionSize>(
    context,
    title: l10n.settingsPortionSizeTitle,
    options: [
      for (final size in PortionSize.values)
        (size, portionSizeLabel(l10n, size)),
    ],
    subtitles: {
      for (final size in PortionSize.values)
        size: l10n.portionSizeExample(
          (pastaServingGrams * size.factor).round(),
        ),
    },
    selected: current,
  );
  if (picked == null || picked == current) return null;
  try {
    await editor.setPortionSize(picked);
    return picked;
  } catch (_) {
    if (context.mounted) {
      SnackBarUtils.showFailure(context, what: l10n.settingsSaveFailed);
    }
    return null;
  }
}

/// The settings row: the chosen size, opening the sheet. Follows a change
/// made in the nutrition table through the profile.
class PortionSizeTile extends StatefulWidget with ButleryFullBleedRow {
  const PortionSizeTile({super.key});

  @override
  State<PortionSizeTile> createState() => _PortionSizeTileState();
}

class _PortionSizeTileState extends State<PortionSizeTile> {
  late final OwnProfileReader _profile;
  late final OwnProfileEditor _editor;

  @override
  void initState() {
    super.initState();
    _profile = ServiceLocator.get<OwnProfileReader>();
    _editor = ServiceLocator.get<OwnProfileEditor>();
    _profile.addListener(_onProfileChanged);
  }

  @override
  void dispose() {
    _profile.removeListener(_onProfileChanged);
    super.dispose();
  }

  void _onProfileChanged() {
    if (mounted) setState(() {});
  }

  PortionSize get _current =>
      _profile.currentUserProfile?.portionSize ?? PortionSize.normal;

  Future<void> _pick() async {
    final saved = await pickPortionSize(
      context,
      current: _current,
      editor: _editor,
    );
    if (saved == null || !mounted) return;
    final l10n = context.l10n;
    SnackBarUtils.showSuccess(
      context,
      l10n.settingsPortionSizeChangedTo(portionSizeLabel(l10n, saved)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ButleryListRow(
      label: l10n.settingsPortionSizeTitle,
      subtitle: l10n.settingsPortionSizeSubtitle,
      value: portionSizeLabel(l10n, _current),
      onTap: _pick,
    );
  }
}
