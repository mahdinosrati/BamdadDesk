import 'package:flutter/material.dart';

const bamdadEnabled = bool.fromEnvironment('BAMDAD_BRANDING');

ThemeData bamdadTheme(ThemeData original) {
  if (!bamdadEnabled) return original;
  return original.copyWith(
    textTheme: original.textTheme.apply(fontFamily: 'Vazirmatn'),
    primaryTextTheme: original.primaryTextTheme.apply(fontFamily: 'Vazirmatn'),
  );
}
