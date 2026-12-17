import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class WelcomeStep extends StatelessWidget {
  const WelcomeStep({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppIcon(radius: 64),
          const SizedBox(height: 32),
          Text(
            context.tr('Welcome to FluffyHoofs'),
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              context.tr(
                'A sophisticated booru browser, artist manager, '
                'writing helper, multimedia gallery and more.',
              ),
              style: Theme.of(context).textTheme.bodyLarge,
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              context.tr('Specially for furries and bronies OwO'),
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

class ThemeStep extends StatelessWidget {
  const ThemeStep({super.key});

  @override
  Widget build(BuildContext context) {
    Settings settings = context.watch<Settings>();
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              context.tr('Pick a look'),
              style: Theme.of(context).textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Text(
              context.tr('Try one on. You can always change your mind later.'),
              style: Theme.of(context).textTheme.bodyLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 32),
            ValueListenableBuilder(
              valueListenable: settings.theme,
              builder: (context, current, child) => Wrap(
                spacing: 16,
                runSpacing: 16,
                alignment: WrapAlignment.center,
                children: AppTheme.values
                    .map(
                      (theme) => _ThemeSwatch(
                        theme: theme,
                        selected: theme == current,
                        onTap: () => settings.theme.value = theme,
                      ),
                    )
                    .toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemeSwatch extends StatelessWidget {
  const _ThemeSwatch({
    required this.theme,
    required this.selected,
    required this.onTap,
  });

  final AppTheme theme;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    Color border = selected
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).dividerColor;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 56,
              width: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: theme.data.cardColor,
                border: Border.all(color: border, width: selected ? 3 : 1),
              ),
              child: selected
                  ? Icon(
                      Icons.check,
                      color: Theme.of(context).colorScheme.primary,
                    )
                  : null,
            ),
            const SizedBox(height: 8),
            Text(theme.label),
          ],
        ),
      ),
    );
  }
}

class LoginStep extends StatelessWidget {
  const LoginStep({
    super.key,
    required this.initialHost,
    required this.onComplete,
  });

  final String initialHost;
  final VoidCallback onComplete;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              context.tr('Connect an account'),
              style: Theme.of(context).textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            AccountForm(
              initialHost: initialHost,
              onSubmitted: (_) => onComplete(),
            ),
          ],
        ),
      ),
    );
  }
}

/// Task 9: the one initial configuration, right after the
/// welcome — interface language, NSFW on/off and AI
/// sources/tags on/off. The controls are the shared
/// [InitialSetupSettings] Settings shows later, writing the
/// same values live, so Skip (which leaves no source
/// selected, never a default e926) still keeps the choices
/// made here and they stay changeable in Settings.
class InitialSetupStep extends StatelessWidget {
  const InitialSetupStep({super.key});

  @override
  Widget build(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    return ValueListenableBuilder<String>(
      valueListenable: settings.interfaceLanguage,
      builder: (context, language, child) {
        final bool es = settings.normalizedInterfaceLanguage == 'es';
        String t(String en, String esText) => es ? esText : en;
        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  t('Initial setup', 'Configuración inicial'),
                  style: Theme.of(context).textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Text(
                  t(
                    'Choose your language and what content '
                        'shows. You can change all of this '
                        'later in Settings.',
                    'Elige tu idioma y qué contenido se '
                        'muestra. Todo esto se puede cambiar '
                        'después en Settings.',
                  ),
                  style: Theme.of(context).textTheme.bodyLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                InitialSetupSettings(settings: settings),
                const SizedBox(height: 16),
                Text(
                  t(
                    'Skip leaves no source selected until '
                        'you add one.',
                    'Skip deja ninguna fuente seleccionada '
                        'hasta que añadas una.',
                  ),
                  style: Theme.of(context).textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
