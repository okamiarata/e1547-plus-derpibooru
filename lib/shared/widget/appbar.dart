import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/identity/widget/switcher.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

mixin AppBarBuilderWidget implements PreferredSizeWidget {
  abstract final PreferredSizeWidget child;

  @override
  Size get preferredSize => child.preferredSize;
}

class AppBarBuilder extends StatelessWidget with AppBarBuilderWidget {
  const AppBarBuilder({super.key, required this.child, required this.builder});

  @override
  final PreferredSizeWidget child;
  final Widget Function(BuildContext context, PreferredSizeWidget child)
  builder;

  @override
  Widget build(BuildContext context) {
    return builder(context, child);
  }
}

AppBarLeadingConfiguration getLeadingConfiguration({
  required BuildContext context,
  Widget? leading,
  bool automaticallyImplyLeading = true,
}) {
  Widget? effectiveLeading = leading;
  double? leadingWidth;
  if (leading == null && automaticallyImplyLeading) {
    // §371: in collapsed mode the rail already carries the
    // hamburger at its top, so the app bar must not duplicate
    // it. Root sections get no leading; pushed pages keep
    // only the back/close button.
    final bool secondaryPanel =
        (DrawerModeScope.maybeOf(context)?.isSecondaryPanel ?? false) &&
        // §740: a workspace tab carries the rail, whose
        // hamburger is the only one.
        !(DrawerModeScope.maybeOf(context)?.hasInlineMenu ?? false);
    // §799 (Okami: «El menu de la app desaparecio»): in
    // collapsed mode the rail hides while a fullscreen
    // hold is active; if that hold outlives fullscreen,
    // this normal page would have neither rail nor
    // hamburger. The ☰ always appears: while the hold
    // is active it comes back here and tapping it
    // clears the stale hold and unrolls the one menu.
    // A real fullscreen surface covers this page (or
    // fades its own frame app bar out), so no duplicate
    // hamburger ever shows beside the rail.
    final bool menuHiddenByFullscreen =
        drawerCollapsedSwitch.value &&
        !secondaryPanel &&
        fullscreenMenuHiddenCount.value > 0;
    bool hasDrawer =
        menuHiddenByFullscreen ||
        ((!drawerCollapsedSwitch.value || secondaryPanel) &&
            (Scaffold.maybeOf(context)?.hasDrawer ?? false));
    ModalRoute? parentRoute = ModalRoute.of(context);
    bool isFirst = parentRoute?.isFirst ?? false;
    bool canPop = parentRoute?.canPop ?? false;
    // Task 8: only the root route is menu-only. Every page
    // above it — a pushed section, the guide, or a mode Home
    // pushed by the drawer switcher — shows the back arrow
    // next to the menu, and back returns to where the user
    // was (the page beneath), not to Home.
    bool isSection = isFirst;

    Widget drawerButton() => IconButton(
      icon: const Icon(Icons.menu),
      onPressed: menuHiddenByFullscreen
          ? () {
              resetFullscreenMenuHidden();
              drawerExpandedSwitch.value = true;
            }
          : Scaffold.of(context).openDrawer,
      tooltip: MaterialLocalizations.of(context).openAppDrawerTooltip,
    );

    Widget backButton =
        parentRoute is PageRoute<dynamic> && parentRoute.fullscreenDialog
        ? const PageCloseButton()
        : const BackButton();

    if (hasDrawer && isSection) {
      effectiveLeading = drawerButton();
    } else if (canPop) {
      // The menu button always appears on pages that have a
      // drawer: on a pushed page it sits next to the back button
      // (the same dual-button row the app already used on wide
      // screens), so the menu is reachable from every section
      // instead of the back arrow replacing it.
      if (hasDrawer) {
        leadingWidth = 88;
        effectiveLeading = Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(width: 8),
            Expanded(child: drawerButton()),
            Expanded(child: backButton),
          ],
        );
      } else {
        effectiveLeading = backButton;
      }
    }
  }
  return AppBarLeadingConfiguration(
    leading: effectiveLeading,
    leadingWidth: leadingWidth,
  );
}

/// The close (X) button for a page: pops when there is a page
/// beneath, and goes Home when this page is the only route
/// (opened from the drawer as a root section, or from a deep
/// link), where a plain [CloseButton] is dead and Android back
/// leaves the app.
class PageCloseButton extends StatelessWidget {
  const PageCloseButton({super.key});

  @override
  Widget build(BuildContext context) => CloseButton(
    onPressed: () {
      final NavigatorState navigator = Navigator.of(context);
      if (navigator.canPop()) {
        navigator.pop();
      } else {
        resetNavigatorTo(navigator, '/');
      }
    },
  );
}

class DefaultAppBar extends StatelessWidget implements PreferredSizeWidget {
  /// A preconfigured appbar.
  ///
  /// Contains extra behaviour such as:
  /// - double tap to scroll to the top of the primary scroll controller
  /// - showing drawer and back button at the same time on wide screens
  /// - the source switcher as the last action (see
  ///   [showIdentitySwitcher])
  const DefaultAppBar({
    super.key,
    this.leading,
    this.actions,
    this.title,
    this.elevation,
    this.automaticallyImplyLeading = true,
    this.ignoreTitlePointer = true,
    this.showIdentitySwitcher = true,
  });

  /// Copied from [AppBar.title].
  final Widget? title;

  /// Copied from [AppBar.leading].
  final Widget? leading;

  /// Copied from [AppBar.actions].
  final List<Widget>? actions;

  /// Copied from [AppBar.elevation].
  final double? elevation;

  /// Copied from [AppBar.automaticallyImplyLeading].
  final bool automaticallyImplyLeading;

  /// Ignores tapping the title.
  final bool ignoreTitlePointer;

  /// Shows the source switcher ([IdentitySwitcherButton]) as the last
  /// action, so the active source can be changed from any page.
  /// Turn off where switching makes no sense: the add/edit account
  /// pages, the accounts list, and the selection-mode app bar.
  /// The switcher also only shows in viewer mode: in creator,
  /// characters and feeds mode the source is irrelevant to the
  /// page, so it is hidden even when this is left on (see
  /// PHILOMENA.md round 24). The call-site opt-out is still
  /// respected — the switcher appears only in viewer mode AND
  /// when this is true.
  final bool showIdentitySwitcher;

  @override
  Size get preferredSize => const Size.fromHeight(defaultAppBarHeight);

  @override
  Widget build(BuildContext context) {
    // The source switcher belongs to the viewer: the creator,
    // characters and feeds pages are local, so switching sources
    // there would do nothing. Resolved here (not at the call
    // sites) so every page gets the rule, including pages opened
    // by URL while another mode is active.
    final bool showSwitcher =
        showIdentitySwitcher &&
        (DrawerModeScope.maybeOf(context)?.mode ??
                context.watch<Settings>().drawerMode.value)
            .isGalleryVariant;
    // §371: rebuild when collapsed mode toggles so the app
    // bar hamburger appears/disappears with the rail.
    return ListenableBuilder(
      // §799: also rebuild when a fullscreen menu hold
      // starts/ends, so the safety hamburger appears and
      // the rail's own hamburger takes over again.
      listenable: Listenable.merge([
        drawerCollapsedSwitch,
        fullscreenMenuHiddenCount,
      ]),
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) {
          AppBarLeadingConfiguration leadingConfig = getLeadingConfiguration(
            context: context,
            automaticallyImplyLeading: automaticallyImplyLeading,
            leading: leading,
          );
          final bool skeleton = isSkeleton(context);
          List<Widget>? effectiveActions = actions;
          if (actions != null || showSwitcher) {
            effectiveActions = [
              if (actions != null)
                for (final Widget action in actions!)
                  Skeleton.keep(child: SkeletonIgnore(child: action)),
              if (showSwitcher)
                const Skeleton.keep(
                  child: SkeletonIgnore(child: IdentitySwitcherButton()),
                ),
              // §425: no dead strip after the source button;
              // its hit area reaches the screen edge.
              if (!showSwitcher) const SizedBox(width: 8),
            ];
          }

          return AppBar(
            leading: switch (leadingConfig.leading) {
              final Widget leading => Skeleton.keep(child: leading),
              null => null,
            },
            leadingWidth: leadingConfig.leadingWidth,
            actions: effectiveActions,
            title: IgnorePointer(
              ignoring: ignoreTitlePointer || skeleton,
              child: title,
            ),
            elevation: elevation,
            automaticallyImplyLeading: false,
            flexibleSpace: const ScrollToTop(),
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(4)),
            ),
          );
        },
      ),
    );
  }
}

class AppBarLeadingConfiguration {
  /// Holds the configuration for a leading widget in an AppBar.
  const AppBarLeadingConfiguration({this.leading, this.leadingWidth});

  /// The leading widget.
  final Widget? leading;

  /// The width of the leading widget.
  final double? leadingWidth;
}

class ScrollToTop extends StatelessWidget {
  const ScrollToTop({
    super.key,
    this.builder,
    this.child,
    this.controller,
    this.height,
    this.primary = true,
  });

  final Widget Function(BuildContext context, Widget child)? builder;
  final Widget? child;
  final ScrollController? controller;
  final double? height;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    Widget tapWrapper(Widget? child) {
      ScrollController? controller =
          this.controller ??
          (primary ? PrimaryScrollController.of(context) : null);
      return GestureDetector(
        onDoubleTap: controller != null
            ? () => controller.animateTo(
                0,
                duration: defaultAnimationDuration,
                curve: Curves.easeOut,
              )
            : null,
        child: Container(
          height: height,
          color: Colors.transparent,
          child: child != null
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Row(children: [Expanded(child: child)]),
                    ),
                  ],
                )
              : null,
        ),
      );
    }

    Widget Function(BuildContext context, Widget child) builder =
        this.builder ?? (context, child) => child;

    return builder(context, tapWrapper(child));
  }
}

class TransparentAppBar extends StatelessWidget with AppBarBuilderWidget {
  const TransparentAppBar({
    super.key,
    this.transparent = true,
    required this.child,
  });

  final bool transparent;

  @override
  final PreferredSizeWidget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedTheme(
      data: Theme.of(context).copyWith(
        appBarTheme: Theme.of(context).appBarTheme.copyWith(
          iconTheme: Theme.of(context).iconTheme.copyWith(
            shadows: [
              Shadow(color: Theme.of(context).canvasColor, blurRadius: 9),
            ],
          ),
          elevation: transparent ? 0 : null,
          backgroundColor: transparent ? Colors.transparent : null,
        ),
      ),
      child: child,
    );
  }
}

class DefaultSliverAppBar extends StatelessWidget {
  const DefaultSliverAppBar({
    super.key,
    this.leading,
    this.actions,
    this.title,
    this.elevation,
    this.flexibleSpace,
    this.expandedHeight,
    this.bottom,
    this.floating = false,
    this.pinned = false,
    this.snap = false,
    this.automaticallyImplyLeading = true,
    this.forceElevated = false,
    this.scrollController,
    this.showIdentitySwitcher = true,
  });

  final Widget? leading;
  final List<Widget>? actions;
  final Widget? title;
  final double? elevation;
  final bool forceElevated;
  final bool automaticallyImplyLeading;
  final double? expandedHeight;
  final PreferredSizeWidget? bottom;
  final Widget? flexibleSpace;
  final bool floating;
  final bool pinned;
  final bool snap;
  final ScrollController? scrollController;

  /// Shows the source switcher ([IdentitySwitcherButton]) as the last
  /// action — see [DefaultAppBar.showIdentitySwitcher]. Like there,
  /// it only shows in viewer mode, and the call-site opt-out is
  /// still respected.
  final bool showIdentitySwitcher;

  @override
  Widget build(BuildContext context) {
    // See DefaultAppBar: the switcher belongs to the viewer.
    final bool showSwitcher =
        showIdentitySwitcher &&
        (DrawerModeScope.maybeOf(context)?.mode ??
                context.watch<Settings>().drawerMode.value)
            .isGalleryVariant;
    List<Widget>? effectiveActions = actions;
    if (actions != null || showSwitcher) {
      effectiveActions = [
        if (actions != null)
          for (final Widget action in actions!)
            Skeleton.keep(child: SkeletonIgnore(child: action)),
        if (showSwitcher)
          const Skeleton.keep(
            child: SkeletonIgnore(child: IdentitySwitcherButton()),
          ),
        if (!showSwitcher) const SizedBox(width: 8),
      ];
    }

    // §371: same collapsed-rail hamburger rule as DefaultAppBar.
    return ListenableBuilder(
      listenable: Listenable.merge([
        drawerCollapsedSwitch,
        fullscreenMenuHiddenCount,
      ]),
      builder: (context, _) => SliverPadding(
        padding: EdgeInsets.zero,
        sliver: SliverLayoutBuilder(
          builder: (context, constraints) {
            AppBarLeadingConfiguration leadingConfig = getLeadingConfiguration(
              context: context,
              automaticallyImplyLeading: automaticallyImplyLeading,
              leading: leading,
            );
            return SliverAppBar(
              title: IgnorePointer(child: title),
              automaticallyImplyLeading: false,
              elevation: elevation,
              forceElevated: forceElevated,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(4)),
              ),
              expandedHeight: expandedHeight,
              leading: switch (leadingConfig.leading) {
                final Widget leading => Skeleton.keep(child: leading),
                null => null,
              },
              leadingWidth: leadingConfig.leadingWidth,
              floating: floating,
              pinned: pinned,
              snap: snap,
              actions: effectiveActions,
              bottom: switch (bottom) {
                final PreferredSizeWidget bottom => PreferredSize(
                  preferredSize: bottom.preferredSize,
                  child: Skeleton.keep(child: bottom),
                ),
                null => null,
              },
              flexibleSpace: ScrollToTop(
                controller: scrollController,
                child: Padding(
                  padding: EdgeInsets.only(
                    bottom: bottom?.preferredSize.height ?? 0,
                  ),
                  child: flexibleSpace,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
