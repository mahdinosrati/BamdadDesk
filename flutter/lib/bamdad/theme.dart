import 'dart:ui';
import 'package:flutter/material.dart';

const bamdadEnabled = bool.fromEnvironment('BAMDAD_BRANDING');

ThemeData bamdadTheme(ThemeData original) {
  if (!bamdadEnabled) return original;
  final dark = original.brightness == Brightness.dark;
  final surface = dark ? const Color(0xFF132238) : const Color(0xFFF3F7FC);
  final text = dark ? const Color(0xFFE3EEF9) : const Color(0xFF152942);
  return original.copyWith(
    scaffoldBackgroundColor:
        dark ? const Color(0xFF0B1423) : const Color(0xFFEDF3FA),
    cardColor: surface,
    dialogBackgroundColor: surface,
    textTheme: original.textTheme
        .apply(fontFamily: 'Vazirmatn', bodyColor: text, displayColor: text),
    primaryTextTheme: original.primaryTextTheme.apply(fontFamily: 'Vazirmatn'),
    colorScheme: original.colorScheme.copyWith(
      primary: const Color(0xFF367FF0),
      secondary: const Color(0xFF00B9C4),
      background: dark ? const Color(0xFF101E32) : const Color(0xFFE6EFFA),
      surface: surface,
    ),
    cardTheme: CardTheme(
      elevation: 0,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: text.withOpacity(0.08))),
    ),
    inputDecorationTheme: original.inputDecorationTheme.copyWith(
      fillColor: dark ? const Color(0xFF0C1728) : Colors.white.withOpacity(0.8),
      filled: true,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: text.withOpacity(0.14))),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: text.withOpacity(0.14))),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF367FF0))),
    ),
  );
}

class BamdadGlass extends StatelessWidget {
  const BamdadGlass({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (!bamdadEnabled) return child;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark
                ? const [Color(0xFF18314A), Color(0xFF0D192D)]
                : const [Color(0xFFE4F3FC), Color(0xFFF6F9FD)]),
        border: Border.all(
            color: (dark ? Colors.white : const Color(0xFF3171AE))
                .withOpacity(0.12)),
      ),
      child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10), child: child)),
    );
  }
}

class BamdadBrand extends StatelessWidget {
  const BamdadBrand({super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 10),
        child: Column(children: [
          Image.asset('assets/icon.png', width: 56, height: 56),
          const SizedBox(height: 8),
          const Text('BamdadDesk',
              textDirection: TextDirection.ltr,
              style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4)),
          const SizedBox(height: 4),
          Text('BamdadDesk.ir',
              textDirection: TextDirection.ltr,
              style: TextStyle(
                  fontSize: 10,
                  color: Theme.of(context).colorScheme.secondary)),
        ]),
      );
}
