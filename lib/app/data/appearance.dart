import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// §362: user-made appearance. A custom theme is data only
/// (name + five colors + brightness); it never changes the
/// package, database, deep links or stored accounts.
class CustomThemeSpec {
  const CustomThemeSpec({
    required this.name,
    required this.primary,
    required this.accent,
    required this.background,
    required this.surface,
    required this.text,
    required this.dark,
    this.appName = '',
    this.iconChoice = 'default',
    this.customIconBase64 = '',
  });

  final String name;
  final Color primary;
  final Color accent;
  final Color background;
  final Color surface;
  final Color text;
  final bool dark;
  final String appName;
  final String iconChoice;
  final String customIconBase64;

  static String hex(Color color) =>
      '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';

  static Color? parseColor(Object? value) {
    if (value is int) return Color(value | 0xFF000000);
    String text = '$value'.trim().replaceFirst('#', '');
    if (text.length == 6) text = 'FF$text';
    if (text.length != 8) return null;
    final int? parsed = int.tryParse(text, radix: 16);
    return parsed == null ? null : Color(parsed);
  }

  Map<String, Object?> toJson() => {
    'type': 'fluffyhoofs-theme',
    'version': 1,
    'name': name,
    'primary': hex(primary),
    'accent': hex(accent),
    'background': hex(background),
    'surface': hex(surface),
    'text': hex(text),
    'dark': dark,
    if (appName.isNotEmpty) 'appName': appName,
    'iconChoice': iconChoice,
    if (customIconBase64.isNotEmpty) 'customIconBase64': customIconBase64,
  };

  String encode() => json.encode(toJson());

  static CustomThemeSpec? tryDecode(String source) {
    try {
      final Object? decoded = json.decode(source);
      if (decoded is! Map) return null;
      final Map map = decoded;
      final String name = '${map['name'] ?? ''}'.trim();
      final Color? primary = parseColor(map['primary']);
      final Color? accent = parseColor(map['accent']);
      final Color? background = parseColor(map['background']);
      final Color? surface = parseColor(map['surface']);
      final Color? text = parseColor(map['text']);
      if (name.isEmpty ||
          primary == null ||
          accent == null ||
          background == null ||
          surface == null ||
          text == null) {
        return null;
      }
      return CustomThemeSpec(
        name: name,
        primary: primary,
        accent: accent,
        background: background,
        surface: surface,
        text: text,
        dark: map['dark'] != false,
        appName: '${map['appName'] ?? ''}'.trim(),
        iconChoice: AppIconChoice.fromName(
          '${map['iconChoice'] ?? ''}',
        ).storageName,
        customIconBase64: '${map['customIconBase64'] ?? ''}',
      );
    } on Object {
      return null;
    }
  }

  CustomThemeSpec copyWith({
    String? name,
    Color? primary,
    Color? accent,
    Color? background,
    Color? surface,
    Color? text,
    bool? dark,
    String? appName,
    String? iconChoice,
    String? customIconBase64,
  }) => CustomThemeSpec(
    name: name ?? this.name,
    primary: primary ?? this.primary,
    accent: accent ?? this.accent,
    background: background ?? this.background,
    surface: surface ?? this.surface,
    text: text ?? this.text,
    dark: dark ?? this.dark,
    appName: appName ?? this.appName,
    iconChoice: iconChoice ?? this.iconChoice,
    customIconBase64: customIconBase64 ?? this.customIconBase64,
  );

  ThemeData get data {
    final Brightness brightness = dark ? Brightness.dark : Brightness.light;
    Color on(Color color) =>
        color.computeLuminance() > 0.45 ? Colors.black : Colors.white;
    final ColorScheme scheme = ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: on(primary),
      secondary: accent,
      onSecondary: on(accent),
      error: const Color(0xFFD32F2F),
      onError: Colors.white,
      surface: surface,
      onSurface: text,
    );
    final ThemeData base = ThemeData(
      colorScheme: scheme,
      brightness: brightness,
      primaryColor: primary,
      scaffoldBackgroundColor: background,
      canvasColor: background,
      cardColor: surface,
      dividerColor: text.withValues(alpha: 0.16),
      dialogTheme: DialogThemeData(backgroundColor: surface),
      appBarTheme: AppBarTheme(backgroundColor: surface, foregroundColor: text),
      iconTheme: IconThemeData(color: text),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: accent,
        foregroundColor: on(accent),
      ),
      textTheme: (dark ? ThemeData.dark() : ThemeData.light()).textTheme.apply(
        bodyColor: text,
        displayColor: text,
      ),
    );
    return base;
  }
}

/// §362 predefined launcher icons. Android can only switch
/// between activity-aliases shipped in the APK; an arbitrary
/// user image cannot become the Android launcher icon without
/// a rebuild. The custom image is used inside the app and as
/// the desktop window icon where the OS allows it.
enum AppIconChoice {
  defaultIcon(
    'default',
    'FluffyHoofs',
    'assets/icon/app/inapp.png',
    'ic_launcher',
  ),
  paw('paw', 'Paw', 'assets/icon/app/paw.png', 'ic_launcher_paw'),
  heart('heart', 'Heart', 'assets/icon/app/heart.png', 'ic_launcher_heart'),
  star('star', 'Star', 'assets/icon/app/star.png', 'ic_launcher_star'),
  moon('moon', 'Moon', 'assets/icon/app/moon.png', 'ic_launcher_moon'),
  custom('custom', 'My image', '', 'ic_launcher');

  const AppIconChoice(
    this.storageName,
    this.label,
    this.asset,
    this.androidResource,
  );

  final String storageName;
  final String label;
  final String asset;
  final String androidResource;

  static AppIconChoice fromName(String value) => values.firstWhere(
    (choice) => choice.storageName == value,
    orElse: () => AppIconChoice.defaultIcon,
  );
}

/// Mirrors for code without Settings access (notifications,
/// window title). Settings keeps them in sync.
final ValueNotifier<String> displayAppName = ValueNotifier<String>(
  'FluffyHoofs',
);
final ValueNotifier<AppIconChoice> displayAppIcon =
    ValueNotifier<AppIconChoice>(AppIconChoice.defaultIcon);
final ValueNotifier<String> displayAppIconPath = ValueNotifier<String>('');

String effectiveAppName(String custom) {
  final String name = custom.trim();
  return name.isEmpty ? 'FluffyHoofs' : name;
}

const MethodChannel appearanceChannel = MethodChannel('fluffyhoof/appearance');

/// §362: switch the Android launcher alias. Returns false on
/// other platforms / when the launcher refuses; the in-app
/// name and icon still apply.
Future<bool> applyLauncherIcon(AppIconChoice choice) async {
  if (defaultTargetPlatform != TargetPlatform.android) return false;
  try {
    return await appearanceChannel.invokeMethod<bool>(
          'setLauncherIcon',
          choice.storageName,
        ) ??
        false;
  } on Object {
    return false;
  }
}
