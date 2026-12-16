import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const MaterialColor primarySwatch = MaterialColor(0xFFFCB328, <int, Color>{
  50: Color(0xFFFFF6E5),
  100: Color(0xFFFEE8BF),
  200: Color(0xFFFED994),
  300: Color(0xFFFDCA69),
  400: Color(0xFFFCBE48),
  500: Color(0xFFFCB328),
  600: Color(0xFFFCAC24),
  700: Color(0xFFFBA31E),
  800: Color(0xFFFB9A18),
  900: Color(0xFFFA8B0F),
});

/// Builds a full [MaterialColor] swatch from a single color, so a
/// palette only needs to name its primary color. Shades 50-400 mix
/// toward white, 600-900 toward black; 500 is the color itself.
MaterialColor _swatchFrom(Color color) {
  final int r = (color.r * 255.0).round().clamp(0, 255);
  final int g = (color.g * 255.0).round().clamp(0, 255);
  final int b = (color.b * 255.0).round().clamp(0, 255);
  final Map<int, Color> shades = {};
  for (final double strength in <double>[
    .05,
    .1,
    .2,
    .3,
    .4,
    .5,
    .6,
    .7,
    .8,
    .9,
  ]) {
    final double ds = .5 - strength;
    shades[(strength * 1000).round()] = Color.fromRGBO(
      r + ((ds < 0 ? r : (255 - r)) * ds).round(),
      g + ((ds < 0 ? g : (255 - g)) * ds).round(),
      b + ((ds < 0 ? b : (255 - b)) * ds).round(),
      1,
    );
  }
  return MaterialColor(color.toARGB32(), shades);
}

/// The colors that define one [AppTheme] palette.
typedef AppPalette = ({
  MaterialColor primary,
  Color card,
  Color background,
  Brightness brightness,
});

/// A selectable app theme: one named palette.
///
/// Every palette is a full theme: a primary (accent) swatch, the
/// card and background colors and a brightness. The four built-in
/// themes (dark, amoled, light, blue) keep the app's gold primary
/// and their original card and background colors, so they look
/// exactly as before; every other palette builds its swatch from
/// its primary color with [_swatchFrom].
///
/// To add a palette, add one enum value and one line in each of
/// [label], [category] and [palette] below. Values are stored by
/// their `Enum.name`, so adding values never moves an existing
/// user's saved theme. Keep values of one category together in
/// declaration order — [grouped] builds the picker sections from
/// that order.
///
/// Community characters (specific members' original characters)
/// are deliberately NOT included: add them here when Okami names
/// them, following the same three lines.
enum AppTheme {
  // Built-in themes (unchanged since the original app).
  dark,
  amoled,
  light,
  blue,

  // Sites.
  e621,
  derpibooru,
  deviantart,
  furaffinity,

  // Mane 6 (My Little Pony).
  twilightSparkle,
  rainbowDash,
  pinkiePie,
  applejack,
  rarity,
  fluttershy,

  // Eeveelutions (Pokémon).
  eevee,
  vaporeon,
  jolteon,
  flareon,
  espeon,
  umbreon,
  leafeon,
  glaceon,
  sylveon,

  // Cult of the Lamb.
  lamb,
  narinder,

  // Beastars.
  legoshi,
  haru,
  louis,
  juno,
  jack,

  // Zootopia.
  judyHopps,
  nickWilde,

  // Helluva Boss.
  loona,

  // The Amazing Digital Circus.
  jax,

  // Undertale.
  toriel,

  // More ponies.
  derpyHooves,
  sunsetShimmer,
  starlightGlimmer,
  discord;

  /// The name shown in the theme picker.
  String get label {
    switch (this) {
      case AppTheme.dark:
        return 'dark';
      case AppTheme.amoled:
        return 'amoled';
      case AppTheme.light:
        return 'light';
      case AppTheme.blue:
        return 'blue';
      case AppTheme.e621:
        return 'e621';
      case AppTheme.derpibooru:
        return 'Derpibooru';
      case AppTheme.deviantart:
        return 'DeviantArt';
      case AppTheme.furaffinity:
        return 'FurAffinity';
      case AppTheme.twilightSparkle:
        return 'Twilight Sparkle';
      case AppTheme.rainbowDash:
        return 'Rainbow Dash';
      case AppTheme.pinkiePie:
        return 'Pinkie Pie';
      case AppTheme.applejack:
        return 'Applejack';
      case AppTheme.rarity:
        return 'Rarity';
      case AppTheme.fluttershy:
        return 'Fluttershy';
      case AppTheme.eevee:
        return 'Eevee';
      case AppTheme.vaporeon:
        return 'Vaporeon';
      case AppTheme.jolteon:
        return 'Jolteon';
      case AppTheme.flareon:
        return 'Flareon';
      case AppTheme.espeon:
        return 'Espeon';
      case AppTheme.umbreon:
        return 'Umbreon';
      case AppTheme.leafeon:
        return 'Leafeon';
      case AppTheme.glaceon:
        return 'Glaceon';
      case AppTheme.sylveon:
        return 'Sylveon';
      case AppTheme.lamb:
        return 'The Lamb';
      case AppTheme.narinder:
        return 'Narinder';
      case AppTheme.legoshi:
        return 'Legoshi';
      case AppTheme.haru:
        return 'Haru';
      case AppTheme.louis:
        return 'Louis';
      case AppTheme.juno:
        return 'Juno';
      case AppTheme.jack:
        return 'Jack';
      case AppTheme.judyHopps:
        return 'Judy Hopps';
      case AppTheme.nickWilde:
        return 'Nick Wilde';
      case AppTheme.loona:
        return 'Loona';
      case AppTheme.jax:
        return 'Jax';
      case AppTheme.toriel:
        return 'Toriel';
      case AppTheme.derpyHooves:
        return 'Derpy Hooves';
      case AppTheme.sunsetShimmer:
        return 'Sunset Shimmer';
      case AppTheme.starlightGlimmer:
        return 'Starlight Glimmer';
      case AppTheme.discord:
        return 'Discord';
    }
  }

  /// The picker section this palette belongs to.
  String get category {
    switch (this) {
      case AppTheme.dark:
      case AppTheme.amoled:
      case AppTheme.light:
      case AppTheme.blue:
        return 'Default';
      case AppTheme.e621:
      case AppTheme.derpibooru:
      case AppTheme.deviantart:
      case AppTheme.furaffinity:
        return 'Sites';
      case AppTheme.twilightSparkle:
      case AppTheme.rainbowDash:
      case AppTheme.pinkiePie:
      case AppTheme.applejack:
      case AppTheme.rarity:
      case AppTheme.fluttershy:
        return 'Mane 6';
      case AppTheme.eevee:
      case AppTheme.vaporeon:
      case AppTheme.jolteon:
      case AppTheme.flareon:
      case AppTheme.espeon:
      case AppTheme.umbreon:
      case AppTheme.leafeon:
      case AppTheme.glaceon:
      case AppTheme.sylveon:
        return 'Eeveelutions';
      case AppTheme.lamb:
      case AppTheme.narinder:
        return 'Cult of the Lamb';
      case AppTheme.legoshi:
      case AppTheme.haru:
      case AppTheme.louis:
      case AppTheme.juno:
      case AppTheme.jack:
        return 'Beastars';
      case AppTheme.judyHopps:
      case AppTheme.nickWilde:
        return 'Zootopia';
      case AppTheme.loona:
        return 'Helluva Boss';
      case AppTheme.jax:
        return 'The Amazing Digital Circus';
      case AppTheme.toriel:
        return 'Undertale';
      case AppTheme.derpyHooves:
      case AppTheme.sunsetShimmer:
      case AppTheme.starlightGlimmer:
      case AppTheme.discord:
        return 'More ponies';
    }
  }

  /// Themes grouped by [category], in declaration order, for
  /// pickers that show section headers.
  static List<(String, List<AppTheme>)> get grouped {
    final List<(String, List<AppTheme>)> groups = [];
    for (final AppTheme theme in values) {
      if (groups.isEmpty || groups.last.$1 != theme.category) {
        groups.add((theme.category, <AppTheme>[theme]));
      } else {
        groups.last.$2.add(theme);
      }
    }
    return groups;
  }

  /// This palette's colors. The four built-in themes use the
  /// original gold [primarySwatch] and their original card and
  /// background colors, so they look exactly as before.
  AppPalette get palette {
    switch (this) {
      case AppTheme.dark:
        return (
          primary: primarySwatch,
          card: Colors.grey[900]!,
          background: const Color.fromARGB(255, 20, 20, 20),
          brightness: Brightness.dark,
        );
      case AppTheme.amoled:
        return (
          primary: primarySwatch,
          card: const Color.fromARGB(255, 20, 20, 20),
          background: Colors.black,
          brightness: Brightness.dark,
        );
      case AppTheme.light:
        return (
          primary: primarySwatch,
          card: Colors.white,
          background: Colors.grey[50]!,
          brightness: Brightness.light,
        );
      case AppTheme.blue:
        return (
          primary: primarySwatch,
          card: const Color.fromARGB(255, 31, 60, 103),
          background: const Color.fromARGB(255, 15, 33, 60),
          brightness: Brightness.dark,
        );
      case AppTheme.e621:
        return (
          primary: _swatchFrom(const Color(0xFFFDBA2D)),
          card: const Color(0xFF1F2A37),
          background: const Color(0xFF12181F),
          brightness: Brightness.dark,
        );
      case AppTheme.derpibooru:
        return (
          primary: _swatchFrom(const Color(0xFF7B61FF)),
          card: const Color(0xFF232030),
          background: const Color(0xFF17141F),
          brightness: Brightness.dark,
        );
      case AppTheme.deviantart:
        return (
          primary: _swatchFrom(const Color(0xFF05CC47)),
          card: const Color(0xFF232528),
          background: const Color(0xFF141516),
          brightness: Brightness.dark,
        );
      case AppTheme.furaffinity:
        return (
          primary: _swatchFrom(const Color(0xFF3B7DD8)),
          card: const Color(0xFF1E2A3A),
          background: const Color(0xFF121A26),
          brightness: Brightness.dark,
        );
      case AppTheme.twilightSparkle:
        return (
          primary: _swatchFrom(const Color(0xFF7B4FBF)),
          card: const Color(0xFF241D33),
          background: const Color(0xFF171222),
          brightness: Brightness.dark,
        );
      case AppTheme.rainbowDash:
        return (
          primary: _swatchFrom(const Color(0xFF29ABE2)),
          card: const Color(0xFF16242E),
          background: const Color(0xFF0E1A21),
          brightness: Brightness.dark,
        );
      case AppTheme.pinkiePie:
        return (
          primary: _swatchFrom(const Color(0xFFEC407A)),
          card: const Color(0xFF2A1A20),
          background: const Color(0xFF1D1216),
          brightness: Brightness.dark,
        );
      case AppTheme.applejack:
        return (
          primary: _swatchFrom(const Color(0xFFFB8C00)),
          card: const Color(0xFF2A2016),
          background: const Color(0xFF1D160E),
          brightness: Brightness.dark,
        );
      case AppTheme.rarity:
        return (
          primary: _swatchFrom(const Color(0xFF7E57C2)),
          card: Colors.white,
          background: const Color(0xFFF3EEF8),
          brightness: Brightness.light,
        );
      case AppTheme.fluttershy:
        return (
          primary: _swatchFrom(const Color(0xFFF06292)),
          card: Colors.white,
          background: const Color(0xFFFDF6E3),
          brightness: Brightness.light,
        );
      case AppTheme.eevee:
        return (
          primary: _swatchFrom(const Color(0xFF8D6E63)),
          card: const Color(0xFF241B16),
          background: const Color(0xFF171009),
          brightness: Brightness.dark,
        );
      case AppTheme.vaporeon:
        return (
          primary: _swatchFrom(const Color(0xFF1E88E5)),
          card: const Color(0xFF16222E),
          background: const Color(0xFF0D1820),
          brightness: Brightness.dark,
        );
      case AppTheme.jolteon:
        return (
          primary: _swatchFrom(const Color(0xFFFFCA28)),
          card: const Color(0xFF26200F),
          background: const Color(0xFF1A160A),
          brightness: Brightness.dark,
        );
      case AppTheme.flareon:
        return (
          primary: _swatchFrom(const Color(0xFFF4511E)),
          card: const Color(0xFF2A1A12),
          background: const Color(0xFF1D110A),
          brightness: Brightness.dark,
        );
      case AppTheme.espeon:
        return (
          primary: _swatchFrom(const Color(0xFFBA68C8)),
          card: const Color(0xFF241A26),
          background: const Color(0xFF181019),
          brightness: Brightness.dark,
        );
      case AppTheme.umbreon:
        return (
          primary: _swatchFrom(const Color(0xFFFFD54F)),
          card: const Color(0xFF1A1A1A),
          background: Colors.black,
          brightness: Brightness.dark,
        );
      case AppTheme.leafeon:
        return (
          primary: _swatchFrom(const Color(0xFF43A047)),
          card: const Color(0xFF16241A),
          background: const Color(0xFF0F1A12),
          brightness: Brightness.dark,
        );
      case AppTheme.glaceon:
        return (
          primary: _swatchFrom(const Color(0xFF26C6DA)),
          card: const Color(0xFF14242A),
          background: const Color(0xFF0C1A1E),
          brightness: Brightness.dark,
        );
      case AppTheme.sylveon:
        return (
          primary: _swatchFrom(const Color(0xFFF48FB1)),
          card: const Color(0xFF2A1C22),
          background: const Color(0xFF1D1218),
          brightness: Brightness.dark,
        );
      case AppTheme.lamb:
        return (
          primary: _swatchFrom(const Color(0xFFC62828)),
          card: Colors.white,
          background: const Color(0xFFF5F0EB),
          brightness: Brightness.light,
        );
      case AppTheme.narinder:
        return (
          primary: _swatchFrom(const Color(0xFFD32F2F)),
          card: const Color(0xFF1A0F0F),
          background: const Color(0xFF0D0606),
          brightness: Brightness.dark,
        );
      case AppTheme.legoshi:
        return (
          primary: _swatchFrom(const Color(0xFF78909C)),
          card: const Color(0xFF1E2226),
          background: const Color(0xFF121518),
          brightness: Brightness.dark,
        );
      case AppTheme.haru:
        return (
          primary: _swatchFrom(const Color(0xFFEC407A)),
          card: Colors.white,
          background: const Color(0xFFFBF1F3),
          brightness: Brightness.light,
        );
      case AppTheme.louis:
        return (
          primary: _swatchFrom(const Color(0xFFA93226)),
          card: const Color(0xFF241A16),
          background: const Color(0xFF181009),
          brightness: Brightness.dark,
        );
      case AppTheme.juno:
        return (
          primary: _swatchFrom(const Color(0xFFA79B8E)),
          card: const Color(0xFF221E1C),
          background: const Color(0xFF171310),
          brightness: Brightness.dark,
        );
      case AppTheme.jack:
        return (
          primary: _swatchFrom(const Color(0xFFD9A86C)),
          card: const Color(0xFF241D24),
          background: const Color(0xFF17121A),
          brightness: Brightness.dark,
        );
      case AppTheme.judyHopps:
        return (
          primary: _swatchFrom(const Color(0xFF5C6BC0)),
          card: const Color(0xFF1C2029),
          background: const Color(0xFF12151C),
          brightness: Brightness.dark,
        );
      case AppTheme.nickWilde:
        return (
          primary: _swatchFrom(const Color(0xFF66BB6A)),
          card: const Color(0xFF1E2416),
          background: const Color(0xFF121A10),
          brightness: Brightness.dark,
        );
      case AppTheme.loona:
        return (
          primary: _swatchFrom(const Color(0xFFAB47BC)),
          card: const Color(0xFF211D24),
          background: const Color(0xFF16111A),
          brightness: Brightness.dark,
        );
      case AppTheme.jax:
        return (
          primary: _swatchFrom(const Color(0xFFE91E63)),
          card: const Color(0xFF26161F),
          background: const Color(0xFF190E14),
          brightness: Brightness.dark,
        );
      case AppTheme.toriel:
        return (
          primary: _swatchFrom(const Color(0xFF7E57C2)),
          card: Colors.white,
          background: const Color(0xFFF1EBF7),
          brightness: Brightness.light,
        );
      case AppTheme.derpyHooves:
        return (
          primary: _swatchFrom(const Color(0xFFFDD835)),
          card: const Color(0xFF232326),
          background: const Color(0xFF161617),
          brightness: Brightness.dark,
        );
      case AppTheme.sunsetShimmer:
        return (
          primary: _swatchFrom(const Color(0xFFFF7043)),
          card: const Color(0xFF2A1A14),
          background: const Color(0xFF1D100B),
          brightness: Brightness.dark,
        );
      case AppTheme.starlightGlimmer:
        return (
          primary: _swatchFrom(const Color(0xFFBA68C8)),
          card: const Color(0xFF241B28),
          background: const Color(0xFF17101B),
          brightness: Brightness.dark,
        );
      case AppTheme.discord:
        return (
          primary: _swatchFrom(const Color(0xFFD84315)),
          card: const Color(0xFF241A15),
          background: const Color(0xFF180F0A),
          brightness: Brightness.dark,
        );
    }
  }

  ThemeData get data {
    final AppPalette p = palette;
    final ThemeData theme = M2ThemeData.from(
      colorScheme: ColorScheme.fromSwatch(
        primarySwatch: p.primary,
        accentColor: p.primary.shade400,
        cardColor: p.card,
        backgroundColor: p.background,
        brightness: p.brightness,
      ),
    );
    // Light palettes keep the white floating-action-button icon the
    // original light theme had.
    if (p.brightness == Brightness.light) {
      return theme.copyWith(
        floatingActionButtonTheme: const FloatingActionButtonThemeData(
          foregroundColor: Colors.white,
        ),
      );
    }
    return theme;
  }
}

extension M2ThemeData on ThemeData {
  static ThemeData from({required ColorScheme colorScheme}) {
    final bool isDark = colorScheme.brightness == Brightness.dark;

    final Color primarySurfaceColor = isDark
        ? colorScheme.surface
        : colorScheme.primary;
    final Color onPrimarySurfaceColor = isDark
        ? colorScheme.onSurface
        : colorScheme.onPrimary;

    return prepareTheme(
      ThemeData(
        colorScheme: colorScheme,
        brightness: colorScheme.brightness,
        primaryColor: primarySurfaceColor,
        // ignore: deprecated_member_use
        canvasColor: colorScheme.background,
        // ignore: deprecated_member_use
        scaffoldBackgroundColor: colorScheme.background,
        cardColor: colorScheme.surface,
        dividerColor: colorScheme.onSurface.withAlpha(31),
        // ignore: deprecated_member_use
        dialogBackgroundColor: colorScheme.background,
        tabBarTheme: TabBarThemeData(indicatorColor: onPrimarySurfaceColor),
        applyElevationOverlayColor: isDark,
        useMaterial3: false,
      ),
    );
  }

  static ThemeData prepareTheme(ThemeData theme) => theme.copyWith(
    extensions: [AppStyle.from(theme)],
    // §150/§154: secondary chip rows (tags and the like) keep
    // their chips, with the selected one in the theme accent
    // color and its label/checkmark in a contrasting color,
    // like the primary segmented button above them. The base
    // secondaryLabelStyle is null, so seed it instead of
    // copyWith-ing null (which left the label light on yellow),
    // and derive the foreground from the accent's luminance:
    // onPrimary is white even for light accents.
    chipTheme: theme.chipTheme.copyWith(
      // §449: symmetric chip padding everywhere; the
      // stock labelPadding made top-row buttons look
      // off-center with irregular insets.
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      labelPadding: EdgeInsets.zero,
      selectedColor: theme.colorScheme.primary,
      checkmarkColor: _onAccent(theme.colorScheme.primary),
      secondaryLabelStyle:
          (theme.chipTheme.secondaryLabelStyle ?? const TextStyle()).copyWith(
            color: _onAccent(theme.colorScheme.primary),
          ),
    ),
    applyElevationOverlayColor: false,
    appBarTheme: theme.appBarTheme.copyWith(
      surfaceTintColor:
          theme.appBarTheme.backgroundColor ?? theme.colorScheme.surface,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarBrightness: theme.brightness,
        statusBarIconBrightness: theme.brightness == Brightness.light
            ? Brightness.dark
            : Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
        systemNavigationBarIconBrightness: theme.brightness == Brightness.light
            ? Brightness.dark
            : Brightness.light,
      ),
      backgroundColor: theme.canvasColor,
      foregroundColor: theme.iconTheme.color,
    ),
    dialogTheme: theme.dialogTheme.copyWith(
      backgroundColor: theme.canvasColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    ),
    cardTheme: theme.cardTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      color: theme.cardTheme.color,
    ),
    bannerTheme: theme.bannerTheme.copyWith(backgroundColor: theme.canvasColor),
    tooltipTheme: theme.tooltipTheme.copyWith(
      waitDuration: const Duration(milliseconds: 400),
    ),
    snackBarTheme: theme.snackBarTheme.copyWith(
      behavior: SnackBarBehavior.floating,
      width: 600,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    ),
  );

  /// Foreground that stays readable on [accent]: dark text on
  /// light accents (the default yellow), light text on dark
  /// ones (Narinder red).
  static Color _onAccent(Color accent) =>
      ThemeData.estimateBrightnessForColor(accent) == Brightness.light
      ? Colors.black
      : Colors.white;
}

class AndroidStretchScrollBehaviour extends ScrollBehavior {
  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    if (getPlatform(context) == TargetPlatform.android) {
      return StretchingOverscrollIndicator(
        axisDirection: details.direction,
        child: child,
      );
    }
    return super.buildOverscrollIndicator(context, child, details);
  }
}
