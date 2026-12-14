import 'package:e1547/account/account.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/app/widget/initialize.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/onboarding/onboarding.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/task/task.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_sub/flutter_sub.dart';
import 'package:relative_time/relative_time.dart';

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return AppInit(
      child: MultiProvider(
        providers: [
          const WindowProvider(),
          AppInfoClientProvider(),
          ClientFactoryProvider(),
          SettingsProvider(),
          VideoServiceProvider(),
          AdaptiveScaffoldScope(),
          DefaultRouteObserver(),
          NavigationProvider(
            destinations: rootDestintations,
            drawerHeader: (context) => const UserDrawerHeader(),
          ),
        ],
        builder: (context, child) {
          final Settings settings = context.watch<Settings>();
          return ListenableBuilder(
            listenable: Listenable.merge([
              settings.customFeedCategories,
              settings.customCreatorCategories,
            ]),
            builder: (context, _) {
              final List<RouterDrawerDestination> destinations =
                  rootDestinationsWithCustomCategories(
                    feedCategories: decodeCustomCategories(
                      settings.customFeedCategories.value,
                    ),
                    creatorCategories: decodeCustomCategories(
                      settings.customCreatorCategories.value,
                    ),
                  );
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (context.mounted) {
                  context.read<RouterDrawerController>().updateDestinations(
                    destinations,
                  );
                }
              });
              return LogLevelScope(
                child: ListenableBuilder(
                  // Task 14: rebuild on theme or interface
                  // language; the language drives the real
                  // localization delegates below (system
                  // widgets, dates, relative time). App texts
                  // are not catalogued yet, so nothing here
                  // promises a full translation.
                  listenable: Listenable.merge([
                    context.watch<Settings>().theme,
                    context.watch<Settings>().customThemes,
                    context.watch<Settings>().selectedCustomTheme,
                    context.watch<Settings>().customAppName,
                    context.watch<Settings>().appIconChoice,
                    context.watch<Settings>().customAppIconPath,
                    context.watch<Settings>().interfaceLanguage,
                  ]),
                  builder: (context, child) {
                    final Settings appearanceSettings = context
                        .watch<Settings>();
                    final AppTheme value = appearanceSettings.theme.value;
                    final ThemeData themeData =
                        appearanceSettings.activeCustomTheme?.data ??
                        value.data;
                    return ExcludeSemantics(
                      child: AnnotatedRegion<SystemUiOverlayStyle>(
                        value:
                            themeData.appBarTheme.systemOverlayStyle ??
                            const SystemUiOverlayStyle(),
                        child: SubValue<GlobalKey<NavigatorState>>(
                          create: () => GlobalKey<NavigatorState>(),
                          builder: (context, navigatorKey) => MaterialApp(
                            title: displayAppName.value,
                            theme: themeData,
                            scrollBehavior: AndroidStretchScrollBehaviour(),
                            locale: Locale(
                              context
                                  .watch<Settings>()
                                  .normalizedInterfaceLanguage,
                            ),
                            supportedLocales: const [
                              Locale('en'),
                              Locale('es'),
                            ],
                            localizationsDelegates: const [
                              GlobalWidgetsLocalizations.delegate,
                              GlobalMaterialLocalizations.delegate,
                              GlobalCupertinoLocalizations.delegate,
                              RelativeTimeLocalizations.delegate,
                            ],
                            navigatorKey: navigatorKey,
                            navigatorObservers: [
                              context.watch<AnyRouteObserver>(),
                              RouteLoggerObserver(),
                            ],
                            routes: context
                                .watch<RouterDrawerController>()
                                .routes,
                            builder: (context, child) => ThemedSkeletons(
                              child: WindowFrame(
                                child: WindowShortcuts(
                                  navigatorKey: navigatorKey,
                                  child: SecureDisplay(
                                    child: LockScreen(
                                      child: LoadingShell(
                                        child: IdentityClientProvider(
                                          child: NotificationHandler(
                                            child: MultiProvider(
                                              providers: [
                                                TraitsClientProvider(),
                                                ClientProvider(),
                                                FileCacheProvider(),
                                                TasksControllerProvider(),
                                              ],
                                              child: LoadingCore(
                                                child: OnboardingGate(
                                                  child: AccountConnector(
                                                    navigatorKey: navigatorKey,
                                                    child: FollowConnector(
                                                      child: AppLinkHandler(
                                                        navigatorKey:
                                                            navigatorKey,
                                                        child: NotificationOpener(
                                                          navigatorKey:
                                                              navigatorKey,
                                                          child: FollowNotificationConnector(
                                                            child: AppBubbleOverlay(
                                                              navigatorKey:
                                                                  navigatorKey,
                                                              child: PhilomenaWebViewHost(
                                                                // §359/§360: collapsed
                                                                // menu = icon rail beside
                                                                // the content, never over
                                                                // it. The rail width is
                                                                // reserved in the Row and
                                                                // the content MediaQuery
                                                                // only sees the remaining
                                                                // width, so pages, grids
                                                                // and the FAB adapt to the
                                                                // space left beside it.
                                                                child: ValueListenableBuilder<bool>(
                                                                  valueListenable:
                                                                      drawerCollapsedSwitch,
                                                                  builder:
                                                                      (
                                                                        context,
                                                                        collapsed,
                                                                        _,
                                                                      ) {
                                                                        final MediaQueryData
                                                                        media = MediaQuery.of(
                                                                          context,
                                                                        );
                                                                        final double
                                                                        railWidth =
                                                                            collapsed
                                                                            ? RouterDrawerRail.widthForWidth(
                                                                                media.size.width,
                                                                              )
                                                                            : 0;
                                                                        return Row(
                                                                          children: [
                                                                            if (collapsed)
                                                                              RouterDrawerRail(
                                                                                navigatorKey: navigatorKey,
                                                                              ),
                                                                            Expanded(
                                                                              child: MediaQuery(
                                                                                data: media.copyWith(
                                                                                  size: Size(
                                                                                    media.size.width >
                                                                                            railWidth
                                                                                        ? media.size.width -
                                                                                              railWidth
                                                                                        : 0,
                                                                                    media.size.height,
                                                                                  ),
                                                                                ),
                                                                                child: Stack(
                                                                                  children: [
                                                                                    child!,
                                                                                    const Positioned(
                                                                                      left: 0,
                                                                                      right: 0,
                                                                                      bottom: 0,
                                                                                      child: PlaylistPlaybackBar(),
                                                                                    ),
                                                                                  ],
                                                                                ),
                                                                              ),
                                                                            ),
                                                                          ],
                                                                        );
                                                                      },
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}
