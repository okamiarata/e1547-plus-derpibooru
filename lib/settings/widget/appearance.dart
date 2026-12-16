import 'dart:convert';
import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// §362 Themes / app name / app icon editor.
///
/// Android honest limit: the launcher icon/name can only
/// switch between the predefined activity-aliases shipped in
/// the APK (Default/Paw/Heart/Star/Moon). A custom name shows
/// inside the app, in notifications and in the desktop window
/// title; a custom image shows inside the app and as the
/// desktop window icon where the OS allows it. Neither can
/// become an arbitrary Android launcher icon/name without a
/// rebuild. Package and data never change.
class AppearanceSettingsPage extends StatefulWidget {
  const AppearanceSettingsPage({super.key});

  @override
  State<AppearanceSettingsPage> createState() => _AppearanceSettingsPageState();
}

class _AppearanceSettingsPageState extends State<AppearanceSettingsPage> {
  final TextEditingController _name = TextEditingController(text: 'My theme');
  final TextEditingController _appName = TextEditingController();
  Color _primary = const Color(0xFFD32F2F);
  Color _accent = const Color(0xFFFF7043);
  Color _background = const Color(0xFF120A0A);
  Color _surface = const Color(0xFF241414);
  Color _text = const Color(0xFFFFF3E0);
  bool _dark = true;
  AppIconChoice _icon = AppIconChoice.defaultIcon;
  String _customIconPath = '';
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final Settings settings = context.read<Settings>();
    _appName.text = settings.customAppName.value;
    _icon = AppIconChoice.fromName(settings.appIconChoice.value);
    _customIconPath = settings.customAppIconPath.value;
    final CustomThemeSpec? active = settings.activeCustomTheme;
    if (active != null) _load(active);
  }

  void _load(CustomThemeSpec spec) {
    _name.text = spec.name;
    _primary = spec.primary;
    _accent = spec.accent;
    _background = spec.background;
    _surface = spec.surface;
    _text = spec.text;
    _dark = spec.dark;
    if (spec.appName.isNotEmpty) _appName.text = spec.appName;
    _icon = AppIconChoice.fromName(spec.iconChoice);
  }

  CustomThemeSpec _spec({String customIconBase64 = ''}) => CustomThemeSpec(
    name: _name.text.trim().isEmpty ? 'My theme' : _name.text.trim(),
    primary: _primary,
    accent: _accent,
    background: _background,
    surface: _surface,
    text: _text,
    dark: _dark,
    appName: _appName.text.trim(),
    iconChoice: _icon.storageName,
    customIconBase64: customIconBase64,
  );

  Future<String> _customIconBase64() async {
    if (_icon != AppIconChoice.custom || _customIconPath.isEmpty) return '';
    try {
      final File file = File(_customIconPath);
      if (!await file.exists() || await file.length() > 2 * 1024 * 1024) {
        return '';
      }
      return base64.encode(await file.readAsBytes());
    } on Object {
      return '';
    }
  }

  Future<void> _applyIdentity(Settings settings) async {
    settings.customAppName.value = _appName.text.trim();
    settings.appIconChoice.value = _icon.storageName;
    settings.customAppIconPath.value = _customIconPath;
    final bool launcher = await applyLauncherIcon(_icon);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          launcher
              ? 'Applied. The launcher may take a moment to refresh.'
              : 'Applied inside the app. Android launcher icons are '
                    'limited to the predefined choices; a custom image '
                    'cannot become the launcher icon without a rebuild.',
        ),
      ),
    );
  }

  Future<void> _save() async {
    final Settings settings = context.read<Settings>();
    settings.saveCustomTheme(
      _spec(customIconBase64: await _customIconBase64()),
    );
    await _applyIdentity(settings);
  }

  Future<void> _export() async {
    final CustomThemeSpec spec = _spec(
      customIconBase64: await _customIconBase64(),
    );
    final String? output = await FilePicker.platform.saveFile(
      dialogTitle: 'Export theme',
      fileName:
          '${spec.name.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '-')}.fluffyhoofs-theme.json',
      bytes: Uint8List.fromList(utf8.encode(spec.encode())),
    );
    if (!mounted) return;
    if (output == null) {
      await Clipboard.setData(ClipboardData(text: spec.encode()));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('Theme JSON copied to clipboard.'))),
      );
    }
  }

  Future<void> _importText(String source) async {
    final CustomThemeSpec? spec = CustomThemeSpec.tryDecode(source);
    if (spec == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('That is not a valid theme file.'))),
      );
      return;
    }
    setState(() => _load(spec));
    if (spec.customIconBase64.isNotEmpty) {
      try {
        final Directory support = await getApplicationSupportDirectory();
        final File file = File(p.join(support.path, 'custom_app_icon.png'));
        await file.writeAsBytes(base64.decode(spec.customIconBase64));
        _customIconPath = file.path;
        _icon = AppIconChoice.custom;
      } on Object {
        // Theme colors still import without the image.
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _import() async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    final Uint8List? bytes = result?.files.single.bytes;
    if (bytes != null) {
      await _importText(utf8.decode(bytes));
      return;
    }
    final String? path = result?.files.single.path;
    if (path != null) await _importText(await File(path).readAsString());
  }

  Future<void> _pickCustomIcon() async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      type: FileType.image,
    );
    final String? picked = result?.files.single.path;
    if (picked == null) return;
    final Directory support = await getApplicationSupportDirectory();
    final String ext = p.extension(picked).isEmpty
        ? '.png'
        : p.extension(picked);
    final File copy = await File(
      picked,
    ).copy(p.join(support.path, 'custom_app_icon$ext'));
    setState(() {
      _customIconPath = copy.path;
      _icon = AppIconChoice.custom;
    });
  }

  Future<Color?> _editColor(String label, Color initial) {
    Color value = initial;
    final TextEditingController hex = TextEditingController(
      text: CustomThemeSpec.hex(initial),
    );
    return showDialog<Color>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) {
          Widget slider(String name, double channel, ValueChanged<double> on) =>
              Row(
                children: [
                  SizedBox(width: 24, child: Text(name)),
                  Expanded(
                    child: Slider(
                      value: channel,
                      min: 0,
                      max: 255,
                      onChanged: (v) {
                        on(v);
                        hex.text = CustomThemeSpec.hex(value);
                        setLocal(() {});
                      },
                    ),
                  ),
                  SizedBox(width: 36, child: Text('${channel.round()}')),
                ],
              );
          return AlertDialog(
            title: Text(label),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(height: 56, color: value),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final Color swatch in const [
                        Color(0xFFD32F2F),
                        Color(0xFFFF7043),
                        Color(0xFFFFCA28),
                        Color(0xFF43A047),
                        Color(0xFF1E88E5),
                        Color(0xFF7B4FBF),
                        Color(0xFFEC407A),
                        Color(0xFF8D6E63),
                        Color(0xFF121212),
                        Color(0xFF263238),
                        Color(0xFFFFFFFF),
                        Color(0xFFFFF3E0),
                      ])
                        InkWell(
                          onTap: () {
                            value = swatch;
                            hex.text = CustomThemeSpec.hex(value);
                            setLocal(() {});
                          },
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: swatch,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.grey),
                            ),
                          ),
                        ),
                    ],
                  ),
                  slider(
                    'R',
                    value.r * 255,
                    (v) => value = value.withValues(red: v / 255),
                  ),
                  slider(
                    'G',
                    value.g * 255,
                    (v) => value = value.withValues(green: v / 255),
                  ),
                  slider(
                    'B',
                    value.b * 255,
                    (v) => value = value.withValues(blue: v / 255),
                  ),
                  TextField(
                    controller: hex,
                    decoration: const InputDecoration(labelText: 'Hex'),
                    onSubmitted: (text) {
                      final Color? parsed = CustomThemeSpec.parseColor(text);
                      if (parsed != null) {
                        value = parsed;
                        setLocal(() {});
                      }
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(context.tr('CANCEL')),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(context, value),
                child: Text(context.tr('USE')),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _colorTile(String label, Color color, ValueChanged<Color> on) =>
      ListTile(
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Theme.of(context).dividerColor),
          ),
        ),
        title: Text(label),
        subtitle: Text(CustomThemeSpec.hex(color)),
        onTap: () async {
          final Color? picked = await _editColor(label, color);
          if (picked != null && mounted) setState(() => on(picked));
        },
      );

  @override
  Widget build(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    final CustomThemeSpec preview = _spec();
    return Scaffold(
      appBar: DefaultAppBar(title: Text(context.tr('Themes & app identity'))),
      drawer: routerDrawerFor(context),
      body: LimitedWidthLayout.builder(
        builder: (context) => ListView(
          padding: defaultActionListPadding.add(
            LimitedWidthLayout.of(context).padding,
          ),
          children: [
            Card(
              color: preview.background,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        AppIcon(radius: 22),
                        const SizedBox(width: 12),
                        Text(
                          effectiveAppName(_appName.text),
                          style: TextStyle(
                            color: preview.text,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: preview.surface,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'Preview card · ${preview.name}',
                        style: TextStyle(color: preview.text),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: preview.primary,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () {},
                          child: Text(context.tr('Primary')),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: preview.accent,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () {},
                          child: Text(context.tr('Accent')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Theme name'),
              onChanged: (_) => setState(() {}),
            ),
            _colorTile('Primary', _primary, (c) => _primary = c),
            _colorTile('Accent', _accent, (c) => _accent = c),
            _colorTile('Background', _background, (c) => _background = c),
            _colorTile('Surface / cards', _surface, (c) => _surface = c),
            _colorTile('Text', _text, (c) => _text = c),
            SwitchListTile(
              title: Text(context.tr('Dark theme')),
              value: _dark,
              onChanged: (value) => setState(() => _dark = value),
            ),
            Wrap(
              spacing: 8,
              children: [
                ElevatedButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.save),
                  label: Text(context.tr('Save & apply')),
                ),
                OutlinedButton.icon(
                  onPressed: _export,
                  icon: const Icon(Icons.upload_file),
                  label: Text(context.tr('Export')),
                ),
                OutlinedButton.icon(
                  onPressed: _import,
                  icon: const Icon(Icons.download),
                  label: Text(context.tr('Import')),
                ),
              ],
            ),
            const Divider(),
            SectionHeader(
              indent: SectionHeader.listTileIndent,
              title: context.tr('Saved custom themes'),
            ),
            ValueListenableBuilder<List<String>>(
              valueListenable: settings.customThemes,
              builder: (context, _, _) {
                final List<CustomThemeSpec> specs = settings.customThemeSpecs;
                if (specs.isEmpty) {
                  return ListTile(
                    title: Text(context.tr('No custom themes yet')),
                  );
                }
                return Column(
                  children: [
                    for (final CustomThemeSpec spec in specs)
                      ListTile(
                        leading: CircleAvatar(backgroundColor: spec.primary),
                        title: Text(spec.name),
                        subtitle: Text(
                          settings.selectedCustomTheme.value == spec.name
                              ? 'Active'
                              : 'Tap to apply',
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () =>
                              settings.deleteCustomTheme(spec.name),
                        ),
                        onTap: () async {
                          setState(() => _load(spec));
                          settings.selectedCustomTheme.value = spec.name;
                          await _applyIdentity(settings);
                        },
                      ),
                  ],
                );
              },
            ),
            const Divider(),
            SectionHeader(
              indent: SectionHeader.listTileIndent,
              title: context.tr('App name & icon'),
            ),
            TextField(
              controller: _appName,
              decoration: const InputDecoration(
                labelText: 'App name inside the app',
                hintText: 'FluffyHoofs',
                helperText:
                    'Shown in the app, notifications and desktop window. '
                    'Android launcher names are fixed by the predefined '
                    'icon choices below.',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final AppIconChoice choice in AppIconChoice.values)
                  InkWell(
                    onTap: choice == AppIconChoice.custom
                        ? _pickCustomIcon
                        : () => setState(() => _icon = choice),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _icon == choice
                                  ? Theme.of(context).colorScheme.primary
                                  : Colors.transparent,
                              width: 3,
                            ),
                          ),
                          child: ClipOval(
                            child: SizedBox(
                              width: 56,
                              height: 56,
                              child:
                                  choice == AppIconChoice.custom &&
                                      _customIconPath.isNotEmpty
                                  ? Image.file(
                                      File(_customIconPath),
                                      fit: BoxFit.cover,
                                    )
                                  : choice.asset.isEmpty
                                  ? const Icon(Icons.image, size: 40)
                                  : Image.asset(
                                      choice.asset,
                                      fit: BoxFit.cover,
                                    ),
                            ),
                          ),
                        ),
                        Text(choice.label),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              context.tr(
                'Android limit: the launcher can only use the predefined Default / Paw / Heart / Star / Moon aliases shipped in the APK. Your own image and name apply inside the app, in notifications and on desktop (window title/icon where the OS allows it), but cannot become an arbitrary Android launcher icon/name without a rebuild. Package and data never change.',
              ),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: () => _applyIdentity(settings),
              icon: const Icon(Icons.check),
              label: Text(context.tr('Apply name & icon')),
            ),
          ],
        ),
      ),
    );
  }
}
