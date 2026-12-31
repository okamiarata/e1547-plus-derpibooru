import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class IdentityPage extends StatelessWidget {
  const IdentityPage({
    super.key,
    this.identity,
    this.initialHost,
    this.activateOnCreate = true,
    this.signInOnly = false,
    this.initialKomga = false,
  });

  final Identity? identity;
  final String? initialHost;
  final bool activateOnCreate;

  /// §364 direct Sign in from Accounts: title and form
  /// start in Sign in mode, no Edit detour.
  final bool signInOnly;
  final bool initialKomga;

  /// After the form is submitted, go back — except when a new
  /// account with a username was just created for a source
  /// whose reading needs a website session (Philomena likes
  /// and votes, FurAffinity everything, F-List character
  /// search, ...): offer the website sign-in right away
  /// instead of only once the account is edited. The capture
  /// works on the created identity itself, so adding from
  /// Characters (activateOnCreate: false) never activates it
  /// in Gallery. The capture page can be closed without
  /// signing in; the session can be connected later from Edit
  /// account. The page replaces the Add page, so closing it
  /// lands back where the Add page came from. On desktop the
  /// sign-in opens in the inline WebView (§1074).
  void _onSubmitted(BuildContext context, Identity? created) {
    context.read<Settings>().noSourceSelected.value = false;
    if (identity == null) {
      // OAuth creations report no identity; they were
      // activated on create, so the active one is theirs.
      final Identity? target =
          created ??
          (activateOnCreate ? context.read<IdentityClient>().identity : null);
      if (target != null &&
          philomenaWebViewSupported &&
          (target.username != null || isRule34Host(target.host))) {
        if (isPhilomenaHost(target.host)) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (context) => philomenaDesktopWebView
                  ? PhilomenaDesktopSessionCapturePage(identity: target)
                  : philomenaWebSessionCapturePage(context, target),
            ),
          );
          return;
        }
        if (isPixivHost(target.host) && !hasPixivSession(target.headers)) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (context) => philomenaDesktopWebView
                  ? PixivDesktopSessionCapturePage(identity: target)
                  : pixivWebSessionCapturePage(context, target),
            ),
          );
          return;
        }
        if (isFurAffinityHost(target.host)) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (context) => philomenaDesktopWebView
                  ? FurAffinityDesktopSessionCapturePage(identity: target)
                  : furAffinityWebSessionCapturePage(context, target),
            ),
          );
          return;
        }
        if (isRedditHost(target.host)) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (context) => philomenaDesktopWebView
                  ? RedditDesktopSessionCapturePage(identity: target)
                  : redditWebSessionCapturePage(context, target),
            ),
          );
          return;
        }
        if (isTailspaceHost(target.host)) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (context) => philomenaDesktopWebView
                  ? TailspaceDesktopSessionCapturePage(identity: target)
                  : tailspaceWebSessionCapturePage(context, target),
            ),
          );
          return;
        }
        if (isItakuHost(target.host)) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (context) => hostSessionCapturePage(context, target),
            ),
          );
          return;
        }
        if (isWildDreamHost(target.host)) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (context) => philomenaDesktopWebView
                  ? WildDreamDesktopSessionCapturePage(identity: target)
                  : wildDreamWebSessionCapturePage(context, target),
            ),
          );
          return;
        }
        if (isRule34Host(target.host) &&
            !(target.headers?[rule34ApiKeyHeader]?.isNotEmpty ?? false)) {
          // §211/§254: no manual key pasted — offer the
          // Kurosearch Account sign-in right away.
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (context) => philomenaDesktopWebView
                  ? Rule34DesktopSessionCapturePage(identity: target)
                  : rule34WebSessionCapturePage(context, target),
            ),
          );
          return;
        }
        // §699: API-key sources whose password is never
        // typed in the app also offer the embedded
        // website session right after adding (Danbooru
        // family, Inkbunny, Weasyl, itch.io), and FANBOX
        // its own Pixiv-family link. Closing the capture
        // without signing in is fine; Edit account keeps
        // the same section.
        if (isFanboxHost(target.host)) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (context) => philomenaDesktopWebView
                  ? PixivDesktopSessionCapturePage(
                      identity: target,
                      service: 'fanbox',
                    )
                  : pixivWebSessionCapturePage(
                      context,
                      target,
                      service: 'fanbox',
                    ),
            ),
          );
          return;
        }
        if (isDanbooruUploadHost(target.host) ||
            isInkbunnyHost(target.host) ||
            isWeasylHost(target.host) ||
            isItchHost(target.host)) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (context) => philomenaDesktopWebView
                  ? CustomHostDesktopSessionCapturePage(identity: target)
                  : isInkbunnyHost(target.host)
                  ? inkbunnyWebSessionCapturePage(context, target)
                  : isWeasylHost(target.host)
                  ? weasylWebSessionCapturePage(context, target)
                  : isItchHost(target.host)
                  ? itchWebSessionCapturePage(context, target)
                  : customHostWebSessionCapturePage(context, target),
            ),
          );
          return;
        }
        if (sourceWebsiteSessionOnly(target.host) &&
            !isFurAffinityHost(target.host) &&
            !isPixivHost(target.host) &&
            !isBoothHost(target.host) &&
            !isFanboxHost(target.host) &&
            !isRedditHost(target.host)) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (context) => philomenaDesktopWebView
                  ? CustomHostDesktopSessionCapturePage(identity: target)
                  : isFListHost(target.host)
                  ? fListWebSessionCapturePage(context, target)
                  : customHostWebSessionCapturePage(context, target),
            ),
          );
          return;
        }
      }
    }
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    String defaultHost = context
        .read<ClientFactory>()
        .createDefaultIdentity()
        .host;
    // Local copy: widget fields are not promoted by flow analysis,
    // so the null check below would not apply to `identity` itself.
    final Identity? editedIdentity = identity;
    // §732: Gallery/Manga and Streaming/Multimedia
    // share this exact account-page shell/process.
    return AccountPageShell(
      title: signInOnly
          ? 'Sign in'
          : identity == null
          ? 'Add account'
          : 'Edit account',
      children: [
        AccountForm(
          identity: identity,
          initialHost: identity == null ? (initialHost ?? defaultHost) : null,
          onSubmitted: (created) => _onSubmitted(context, created),
          activateOnCreate: activateOnCreate,
          signInOnly: signInOnly,
          initialKomga: initialKomga,
        ),
        if (editedIdentity != null &&
            isPhilomenaHost(editedIdentity.host) &&
            editedIdentity.username != null)
          PhilomenaWebSessionSection(identity: editedIdentity),
        if (editedIdentity != null &&
            isFurAffinityHost(editedIdentity.host) &&
            editedIdentity.username != null)
          FurAffinityWebSessionSection(identity: editedIdentity),
        if (editedIdentity != null &&
            (isPixivHost(editedIdentity.host) ||
                isBoothHost(editedIdentity.host) ||
                isFanboxHost(editedIdentity.host)))
          PixivWebSessionSection(identity: editedIdentity),
        if (editedIdentity != null && isRedditHost(editedIdentity.host))
          RedditWebSessionSection(identity: editedIdentity),
        if (editedIdentity != null &&
            sourceWebsiteSessionOnly(editedIdentity.host) &&
            !isFurAffinityHost(editedIdentity.host) &&
            !isPixivHost(editedIdentity.host) &&
            !isBoothHost(editedIdentity.host) &&
            !isFanboxHost(editedIdentity.host) &&
            !isRedditHost(editedIdentity.host))
          CustomHostWebSessionSection(identity: editedIdentity),
        if (editedIdentity != null && isRule34Host(editedIdentity.host))
          Rule34WebSessionSection(identity: editedIdentity),
        if (editedIdentity != null && isWeasylHost(editedIdentity.host))
          WeasylWebSessionSection(identity: editedIdentity),
        if (editedIdentity != null && isInkbunnyHost(editedIdentity.host))
          InkbunnyWebSessionSection(identity: editedIdentity),
        if (editedIdentity != null && isItchHost(editedIdentity.host))
          ItchWebSessionSection(identity: editedIdentity),
        // §699: Danbooru family (e621/e926/blep)
        // sign-in in the app is username + API key,
        // never the password, so Edit account also
        // offers the embedded website session.
        if (editedIdentity != null && isDanbooruUploadHost(editedIdentity.host))
          CustomHostWebSessionSection(identity: editedIdentity),
        if (editedIdentity != null && isItakuHost(editedIdentity.host))
          ItakuWebSessionSection(identity: editedIdentity),
        if (editedIdentity != null && isWildDreamHost(editedIdentity.host))
          WildDreamWebSessionSection(identity: editedIdentity),
        if (editedIdentity != null && isBlueskyHost(editedIdentity.host))
          BlueskySessionSection(identity: editedIdentity),
        if (editedIdentity != null && isDeviantArtHost(editedIdentity.host))
          DeviantArtSessionSection(identity: editedIdentity),
        if (editedIdentity != null &&
            (jsonGallerySpecForHost(editedIdentity.host)?.authOAuth ?? false))
          JsonGalleryOAuthSection(identity: editedIdentity),
        if (editedIdentity != null && isSoFurryHost(editedIdentity.host))
          SoFurrySessionSection(identity: editedIdentity),
        if (editedIdentity != null && isTumblrHost(editedIdentity.host))
          TumblrOAuthSection(identity: editedIdentity),
      ],
    );
  }
}
