import 'package:flutter/material.dart';

/// The cooking-mode base. Light mode: surface.ink #24382C (cs.primary).
/// Dark mode: dark-bg (cs.surface), "så skärmen inte lyser i ett
/// släckt kök". Paper (cs.onPrimary) reads
/// on both.
Color cookingBase(ColorScheme cs) =>
    cs.brightness == Brightness.dark ? cs.surface : cs.primary;
