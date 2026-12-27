/// Who a swap on one portion is for, in words (BUT-2488 del 5).
library;

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';

/// "dig", "Elsa och en till", "en i hushållet": the signed-in person first and
/// those whose name may not be shown counted last. With nobody to name, [nth]
/// above 1 tells them from an earlier group: "en annan i hushållet".
String whoText(
  AppLocalizations l10n, {
  required bool self,
  required List<String> names,
  required int unnamed,
  int nth = 1,
}) {
  final parts = [if (self) l10n.weeklyMenuChoiceWhoYou, ...names];
  if (parts.isEmpty) {
    parts.add(switch (nth) {
      1 => l10n.weeklyMenuChoiceWhoUnnamed(unnamed),
      2 => l10n.portionWhoAnother(unnamed),
      _ => l10n.portionWhoNth(l10n.weeklyMenuChoiceWhoUnnamed(unnamed), nth),
    });
  } else if (unnamed > 0) {
    parts.add(l10n.weeklyMenuChoiceWhoMore(unnamed));
  }
  return parts.length == 1
      ? parts.single
      : l10n.weeklyMenuChoiceWhoAnd(
          parts.sublist(0, parts.length - 1).join(', '),
          parts.last,
        );
}

/// A null [share] is a household not read yet: one person, unnamed.
String shareWho(AppLocalizations l10n, PortionShare? share) => share == null
    ? whoText(l10n, self: false, names: const [], unnamed: 1)
    : whoText(
        l10n,
        self: share.self,
        names: share.names,
        unnamed: share.unnamed,
        nth: share.nth,
      );

/// Swedish adds no s after s, x or z: "Elsas", but "Jonas".
String genitive(AppLocalizations l10n, String name) {
  if (!l10n.localeName.startsWith('sv')) return "$name's";
  final last = name.isEmpty ? '' : name[name.length - 1].toLowerCase();
  return 's x z'.contains(last) ? name : '${name}s';
}

/// Whose portion a reminder is about. Only one person alone is named; with
/// anyone [unknown] or several it says neither.
({String kind, String owner}) apartOwner(
  AppLocalizations l10n, {
  required bool self,
  required Set<String> names,
  required bool unknown,
}) {
  if (!unknown && self && names.isEmpty) return (kind: 'self', owner: '');
  if (!unknown && !self && names.length == 1) {
    return (kind: 'named', owner: genitive(l10n, names.single));
  }
  return (kind: 'other', owner: '');
}

({String kind, String owner})? _ownerOf(
  AppLocalizations l10n,
  List<ShownSwap> swaps,
) {
  final shares = [
    for (final swap in swaps)
      if (swap.onPortion) swap.share,
  ];
  if (shares.isEmpty) return null;
  return apartOwner(
    l10n,
    self: shares.any((s) => s?.self ?? false),
    names: {for (final s in shares) ...?s?.names},
    unknown: shares.any((s) => s == null || s.unnamed > 0),
  );
}

/// "Laga Elsas portion separat, använd rena redskap"; null when no swap is on
/// one person's portion.
String? apartLine(AppLocalizations l10n, List<ShownSwap> swaps) =>
    switch (_ownerOf(l10n, swaps)) {
      final of? => l10n.portionApartLine(of.kind, of.owner),
      null => null,
    };

/// [apartLine] as two sentences, where it stands on its own.
String? apartNotice(AppLocalizations l10n, List<ShownSwap> swaps) =>
    switch (_ownerOf(l10n, swaps)) {
      final of? => l10n.portionApartNotice(of.kind, of.owner),
      null => null,
    };

/// "tre" for 3; digits above twelve.
String portionCount(AppLocalizations l10n, int count) =>
    l10n.portionCountWord('n$count', '$count');
