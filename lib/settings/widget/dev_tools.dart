import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// Task 14: Dev Tools in Settings — import your own sources
/// per mode, through the routes that already exist for each
/// mode (no new import machinery, no duplicated switches):
///
/// - Viewer: [IdentitiesPage], where accounts and custom
///   hosts are added. The "Enable custom hosts" switch stays
///   in Sources, where it already lives; it is not repeated
///   here.
/// - Feeds: the manage-feeds page, whose Add a feed dialog
///   already takes custom feed URLs.
/// - Characters: the Characters sources page (fanfic and
///   character-profile sources).
/// - Creator: [IdentitiesPage] again, because published
///   works resolve through the same accounts/sessions.
///
/// Strings follow [Settings.interfaceLanguage] (en/es); the
/// rest of the app is not translated yet and this section
/// does not claim otherwise.
class DevToolsSettings extends StatelessWidget {
  const DevToolsSettings({
    super.key,
    required this.settings,
    this.onImportViewerSource,
    this.onImportFeedsSource,
    this.onImportCharactersSource,
    this.onImportCreatorSource,
  });

  final Settings settings;

  /// Test seams: production passes nothing and the existing
  /// routes above are used.
  final VoidCallback? onImportViewerSource;
  final VoidCallback? onImportFeedsSource;
  final VoidCallback? onImportCharactersSource;
  final VoidCallback? onImportCreatorSource;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: settings.interfaceLanguage,
      builder: (context, language, child) {
        final bool es = settings.normalizedInterfaceLanguage == 'es';
        String t(String en, String esText) => es ? esText : en;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  t(
                    'Import your own sources for each mode. '
                        'Custom hosts are enabled with the '
                        '"Enable custom hosts" switch in Sources.',
                    'Importa tus propias fuentes para cada modo. '
                        'Los custom hosts se activan con el '
                        'interruptor "Enable custom hosts" en Sources.',
                  ),
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(
                t('Import source — Viewer', 'Importar fuente — Viewer'),
              ),
              subtitle: Text(
                t(
                  'Add an account or a custom host for Gallery',
                  'Añade una cuenta o un custom host para Gallery',
                ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap:
                  onImportViewerSource ??
                  () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => const IdentitiesPage(),
                    ),
                  ),
            ),
            ListTile(
              leading: const Icon(Icons.rss_feed),
              title: Text(
                t('Import source — Feeds', 'Importar fuente — Feeds'),
              ),
              subtitle: Text(
                t(
                  'Add a feed, including a custom feed URL',
                  'Añade una feed, incluida una URL de feed propia',
                ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap:
                  onImportFeedsSource ??
                  () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => const FeedsPage() /* manage */,
                    ),
                  ),
            ),
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(
                t('Import source — Characters', 'Importar fuente — Characters'),
              ),
              subtitle: Text(
                t(
                  'Fanfic and character-profile sources',
                  'Fuentes de fanfics y perfiles de personaje',
                ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap:
                  onImportCharactersSource ??
                  () => showCharactersSourcesSheet(context),
            ),
            ListTile(
              leading: const Icon(Icons.brush_outlined),
              title: Text(
                t('Import source — Creator', 'Importar fuente — Creator'),
              ),
              subtitle: Text(
                t(
                  'Published works use the same accounts and sessions',
                  'Las obras publicadas usan las mismas cuentas y sesiones',
                ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap:
                  onImportCreatorSource ??
                  () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => const IdentitiesPage(),
                    ),
                  ),
            ),
          ],
        );
      },
    );
  }
}
