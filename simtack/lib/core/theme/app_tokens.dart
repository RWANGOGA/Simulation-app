import 'package:flutter/material.dart';

/// Small, shared design tokens — the spacing, radius and shadow scales.
///
/// Colour lives in two neighbours, split by what they resolve against:
/// [AppPalette] for slate surfaces and text, [AppAccent] for the clinical and
/// brand accents. The teal pair that used to be a class of its own in this file
/// moved into [AppAccent] as `info` and `infoSurface`: an accent scale carrying
/// only `info` is how every screen ended up hardcoding the other eleven.
class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

class AppRadius {
  static const double xxs = 2;
  static const double xs = 4;
  /// Chips, small badges, table cells.
  static const double chip = 6;
  static const double sm = 8;
  static const double tile = 10;
  static const double md = 12;
  static const double card = 14;
  static const double lg = 16;
  /// Sheets and large panels.
  static const double sheet = 20;
  static const double xl = 24;
  /// Fully rounded ends (pills, toggles).
  static const double pill = 999;
}

/// The font sizes the screens use inline today, by name. Each value is the exact
/// number it replaced, so naming them changed no pixel; new text should take its
/// size from the TextTheme ramp, and these exist for the places that cannot.
class AppFont {
  static const double micro = 10;
  static const double xs = 11;
  static const double sm = 12;
  static const double md = 13;
  static const double base = 14;
  static const double lead = 15;
  static const double lg = 16;
  static const double xl = 18;
  static const double h3 = 20;
  static const double h2 = 22;
  static const double h1 = 24;
  static const double display = 28;
}

class AppShadow {
  /// A soft, low shadow for cards/panels sitting just above the
  /// background — used in place of the many one-off
  /// `BoxShadow(color: Colors.black.withOpacity(0.0X), ...)` literals that
  /// had drifted to slightly different blur/opacity values screen to
  /// screen.
  ///
  /// Brightness-aware, because a shadow tuned for a white sheet is invisible
  /// under a dark one: on the dark surface the same black at 5% separates
  /// nothing, so the dark values are deliberately heavier. These two pairs are
  /// the only shadows the app is meant to use.
  static List<BoxShadow> soft(BuildContext context) => [
        BoxShadow(
          color: Colors.black.withOpacity(Theme.of(context).brightness == Brightness.dark ? 0.30 : 0.05),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
      ];

  /// A slightly stronger shadow for floating/overlaid elements (badges,
  /// FABs) that need to read as sitting above everything else.
  static List<BoxShadow> floating(BuildContext context) => [
        BoxShadow(
          color: Colors.black.withOpacity(Theme.of(context).brightness == Brightness.dark ? 0.45 : 0.10),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
      ];

  /// Hairline shadow for the sticky bottom action bars, so a scrolling list
  /// visibly passes *under* the bar instead of colliding with it.
  static List<BoxShadow> bar(BuildContext context) => [
        BoxShadow(
          color: Colors.black.withOpacity(Theme.of(context).brightness == Brightness.dark ? 0.40 : 0.06),
          blurRadius: 8,
          offset: const Offset(0, -2),
        ),
      ];
}
