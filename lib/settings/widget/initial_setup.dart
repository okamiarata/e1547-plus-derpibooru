import 'package:e1547/shared/data/l10n.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:flutter/material.dart';

/// Task 9: the one initial configuration, shared verbatim by
/// the first-launch onboarding step and by Settings, so the
/// choices made at first launch stay changeable later without
/// a second copy of the controls:
///
/// - Interface language ([Settings.interfaceLanguage], task
///   14): honest es/en selector — no app-wide string catalog
///   exists yet, so it drives the localized system
///   widgets/dates plus the language, Dev Tools and these
///   initial-setup strings, and says so.
/// - NSFW on/off and AI sources/tags on/off: the existing
///   [GlobalContentSwitches] (same Settings values the Sources
///   sheet and drawer write; custom hosts stay in Sources and
///   are not repeated here). AI off hides the AI sources
///   (blep.art/Tantabus) and applies the AI tag blacklist in
///   DeviantArt, Bluesky and the other sources.
class InitialSetupSettings extends StatelessWidget {
  const InitialSetupSettings({super.key, required this.settings});

  final Settings settings;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ValueListenableBuilder<String>(
          valueListenable: settings.interfaceLanguage,
          builder: (context, value, child) {
            final bool es = settings.normalizedInterfaceLanguage == 'es';
            return ListTile(
              title: Text(es ? 'Idioma' : 'Language'),
              subtitle: Text(
                es
                    ? 'Español — widgets del sistema, fechas, '
                          'Dev Tools y esta configuración; el '
                          'resto de la app aún no está traducido'
                    : 'English — system widgets, dates, Dev '
                          'Tools and this setup; the rest of '
                          'the app is not translated yet',
              ),
              leading: const Icon(Icons.language),
              onTap: () => showDialog(
                context: context,
                builder: (context) => SimpleDialog(
                  title: Text(es ? 'Idioma' : 'Language'),
                  children: [
                    ListTile(
                      title: Text(context.tr('English')),
                      trailing: es ? null : const Icon(Icons.check),
                      onTap: () {
                        settings.interfaceLanguage.value = 'en';
                        Navigator.of(context).maybePop();
                      },
                    ),
                    ListTile(
                      title: const Text('Español'),
                      trailing: es ? const Icon(Icons.check) : null,
                      onTap: () {
                        settings.interfaceLanguage.value = 'es';
                        Navigator.of(context).maybePop();
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        const GlobalContentSwitches(showCustomHosts: false),
      ],
    );
  }
}
