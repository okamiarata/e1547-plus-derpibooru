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
  static bool _externalDropWired = false;
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    if (!_externalDropWired) {
      _externalDropWired = true;
      ExternalDropHandler.handler = importExternalFiles;
    }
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
            drawerRailAvatar: (context) => const UserRailAvatar(),
          ),
        ],
        builder: (context, child) {
          final Settings settings = context.watch<Settings>();
          return ListenableBuilder(
            listenable: Listenable.merge([
              settings.customFeedCategories,
              settings.customCreatorCategories,
              settings.pinnedMultimediaSources,
              // §723: Streaming menu order follows the
              // active source's exact defined menu.
              settings.activeStreamingSource,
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
                    pinnedMultimediaSources:
                        settings.pinnedMultimediaSources.value,
                    activeStreamingSource: settings.activeStreamingSource.value,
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
                          builder: (context, navigatorKey) => _LastScreenRestore(
                            settings: appearanceSettings,
                            routes: context
                                .watch<RouterDrawerController>()
                                .routes
                                .keys
                                .toSet(),
                            builder: (initialRoute) => MaterialApp(
                              initialRoute: initialRoute,
                              // §684: a restored section keeps
                              // Home beneath it, so Android
                              // back returns instead of
                              // closing the app.
                              onGenerateInitialRoutes: (route) =>
                                  initialRoutesWithHome(
                                    route,
                                    context
                                        .read<RouterDrawerController>()
                                        .routes,
                                  ),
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
                                // §397: menu highlight follows the
                                // exact current route.
                                DrawerSelectionObserver(
                                  onDestinationRoute: (route) =>
                                      appearanceSettings.lastScreenRoute.value =
                                          route,
                                ),
                                // §441: menus above the player.
                                ModalMenuObserver(),
                              ],
                              routes: context
                                  .watch<RouterDrawerController>()
                                  .routes,
                              builder: (context, child) => HandednessDirectionality(
                                child: TileCustomizationScope(
                                  child: ThemedSkeletons(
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
                                                          navigatorKey:
                                                              navigatorKey,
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
                                                                      // §373: ONE menu beside
                                                                      // the content. Collapsed
                                                                      // rail unrolls inline to
                                                                      // full width, content and
                                                                      // MediaQuery adapt; never
                                                                      // a second overlay drawer.
                                                                      // §393: split view wraps
                                                                      // the primary panel (menu +
                                                                      // Navigator); the secondary
                                                                      // panel gets its own mode
                                                                      // scope and Navigator.
                                                                      // §653: no global bar — each
                                                                      // panel/tab/window owns its
                                                                      // playback session + bar
                                                                      // (SplitViewLayout panels,
                                                                      // WorkspaceTabsLayout tabs).
                                                                      child: ExternalDropHandler(
                                                                        child: WorkspaceTabsLayout(
                                                                          child: SplitViewLayout(
                                                                            primaryNavigatorKey:
                                                                                navigatorKey,
                                                                            child: RouterDrawerMenuLayout(
                                                                              navigatorKey: navigatorKey,
                                                                              child: child!,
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

/// §468: decides the initial route once (last screen after a
/// clean close, Home after an error close), marks the session
/// running, and marks it clean when it backgrounds/detaches
/// normally — unless an uncaught error already marked it.
class _LastScreenRestore extends StatefulWidget {
  const _LastScreenRestore({
    required this.settings,
    required this.routes,
    required this.builder,
  });

  final Settings settings;
  final Set<String> routes;
  final Widget Function(String initialRoute) builder;

  @override
  State<_LastScreenRestore> createState() => _LastScreenRestoreState();
}

class _LastScreenRestoreState extends State<_LastScreenRestore>
    with WidgetsBindingObserver {
  late final String _initialRoute = restoredInitialRoute(
    endedCleanly: widget.settings.sessionEndedCleanly.value,
    lastRoute: widget.settings.lastScreenRoute.value,
    routes: widget.routes,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // This session is running now: only a normal
    // background/detach marks it clean again.
    lastScreenErrorClose = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.settings.sessionEndedCleanly.value = false;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        if (!lastScreenErrorClose) {
          widget.settings.sessionEndedCleanly.value = true;
        }
      case AppLifecycleState.resumed:
        // Back in foreground: running again, so a crash from
        // here is an error close, not a clean one.
        if (!lastScreenErrorClose) {
          widget.settings.sessionEndedCleanly.value = false;
        }
      case AppLifecycleState.inactive:
        break;
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(_initialRoute);
}
