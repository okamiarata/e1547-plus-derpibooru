import 'dart:io';

import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart' as urls;

class AccountForm extends StatefulWidget {
  const AccountForm({
    super.key,
    this.identity,
    this.initialHost,
    this.onSubmitted,
    this.activateOnCreate = true,
    this.signInOnly = false,
    this.initialKomga = false,
  });

  final Identity? identity;
  final String? initialHost;

  /// Called with the saved identity (null after an OAuth
  /// sign-in, which needs no website-session offer).
  final ValueSetter<Identity?>? onSubmitted;

  /// False when adding from Characters sources: the saved
  /// Gallery identity must not become the active Gallery
  /// source just because it was added for fanfics.
  final bool activateOnCreate;
  final bool signInOnly;

  /// §674: opened from the Komga Gallery preset.
  final bool initialKomga;

  @override
  State<AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<AccountForm> {
  final GlobalKey<FormState> formKey = GlobalKey<FormState>();
  late final TextEditingController hostController = TextEditingController(
    text: widget.identity?.host ?? widget.initialHost,
  );
  late final TextEditingController usernameController = TextEditingController(
    text: widget.identity?.username,
  );
  late final TextEditingController apikeyController = TextEditingController(
    text:
        widget.identity?.headers?[HttpHeaders.authorizationHeader] != null ||
            widget.identity?.headers?[philomenaApiKeyHeader] != null ||
            hasBlueskySession(widget.identity?.headers) ||
            komgaApiKey(widget.identity?.headers) != null ||
            yerfVclApiKey(widget.identity?.headers) != null ||
            (widget.identity?.headers?[weasylApiKeyHeader]?.isNotEmpty ??
                false) ||
            inkbunnySidFromHeaders(widget.identity?.headers) != null ||
            (widget.identity?.headers?[jsonGalleryApiKeyHeader]?.isNotEmpty ??
                false) ||
            (widget.identity?.headers?[jsonGalleryPatHeader]?.isNotEmpty ??
                false) ||
            soFurrySessionFromHeaders(widget.identity?.headers)?.method == 'pat'
        ? OmittedPasswordTextInputFormatter.passwordOmitted
        : null,
  );
  // The Nitter instance an existing Twitter identity searches
  // through (per-identity config, stored in the headers map —
  // never sent as a header). Twitter/Nitter are not offered as an
  // option or preset for now (2026-12-07; Bluesky is the offered
  // alternative), so no field edits this: the controller only
  // carries the stored value through an edit unchanged, and a
  // manually typed Twitter host starts on the default instance.
  // The code and research stay; no user data is deleted.
  late final TextEditingController nitterController = TextEditingController(
    text:
        widget.identity?.headers?[twitterNitterInstanceHeader] ??
        twitterDefaultNitterInstance,
  );
  late final TextEditingController subredditController = TextEditingController(
    text:
        widget.identity?.headers?[redditSubredditHeader] ??
        redditDefaultSubreddit,
  );

  /// Whether the home subreddit is marked NSFW (the optional
  /// checkbox under the field, starting from its saved mark).
  late bool subredditNsfw = redditSubredditIsNsfw(
    widget.identity?.headers,
    subredditController.text,
  );

  // §1038: guest-only sources (HentaiDB and sisters)
  // start on Guest even when a stale username is stored;
  // there is no sign-in to start from.
  late bool? withAuth = sourceGuestOnly(hostController.text)
      ? false
      : widget.signInOnly || widget.initialKomga
      ? true
      : isEditing
      ? widget.identity!.username != null
      : null;

  /// SoFurry has exactly three exclusive sign-in modes. The
  /// selector starts from the stored session when editing.
  late _SoFurryAuthMode? soFurryMode = isEditing
      ? (widget.identity!.username == null
            ? _SoFurryAuthMode.guest
            : soFurrySessionFromHeaders(widget.identity?.headers)?.method ==
                  'oauth'
            ? _SoFurryAuthMode.oauth
            : _SoFurryAuthMode.pat)
      : null;

  late final TextEditingController soFurryClientSecretController =
      TextEditingController(
        text:
            soFurrySessionFromHeaders(widget.identity?.headers)?.clientSecret !=
                null
            ? OmittedPasswordTextInputFormatter.passwordOmitted
            : null,
      );
  // §1287 Tumblr own-app OAuth credentials, masked and
  // omitted when already stored (never shown back).
  late final TextEditingController tumblrConsumerKeyController =
      TextEditingController(
        text: tumblrOAuthFromHeaders(widget.identity?.headers) != null
            ? OmittedPasswordTextInputFormatter.passwordOmitted
            : null,
      );
  late final TextEditingController tumblrSecretKeyController =
      TextEditingController(
        text: tumblrOAuthFromHeaders(widget.identity?.headers) != null
            ? OmittedPasswordTextInputFormatter.passwordOmitted
            : null,
      );
  String? error;

  /// Komga self-hosted template (§289): arbitrary server
  /// URL + own API key, no guest, no password.
  late bool _komgaMode =
      widget.initialKomga || isKomgaIdentity(widget.identity?.headers);

  /// Bumped when a preset is picked, so the host field (which keeps
  /// its own text controller) is rebuilt from the new host instead
  /// of showing the old one.
  int _hostFieldVersion = 0;

  bool get isEditing => widget.identity != null;

  /// §354 Dev Tools spec for the typed host, if any.
  JsonGallerySpec? get _jsonSpec => jsonGallerySpecForHost(hostController.text);

  bool get isFulfilled {
    if (isEditing) return true;
    if (_komgaMode) {
      return normalizeKomgaServerUrl(hostController.text) != null &&
          apikeyController.text.trim().isNotEmpty;
    }
    switch (withAuth) {
      case null:
        return false;
      case false:
        // §681 Tumblr guest is one public blog: the blog
        // username is the whole setup, so it is required.
        if (isTumblrHost(hostController.text)) {
          return normalizeTumblrBlogUsername(usernameController.text) != null;
        }
        return true;
      case true:
        // FurAffinity has no API key: the username alone is enough
        // (the website session is connected right after adding).
        // Pixiv and Reddit are the same. DeviantArt sign-in is
        // OAuth in the in-app WebView: no fields at all.
        // SoFurry OAuth needs no field either (the client
        // secret is optional and local).
        if (isDeviantArtHost(hostController.text) ||
            (isSoFurryHost(hostController.text) &&
                soFurryMode == _SoFurryAuthMode.oauth)) {
          return true;
        }
        // Rule34 (§211, §254): fields are optional — leaving
        // them empty adds the source and opens the Kurosearch
        // Preferences sign-in right after.
        if (isRule34Host(hostController.text)) return true;
        // §1287 Tumblr OAuth: both app credentials (typed or
        // stored) are enough; username comes from user/info.
        if (isTumblrHost(hostController.text) &&
            ((tumblrConsumerKeyController.text.trim().isNotEmpty &&
                    tumblrSecretKeyController.text.trim().isNotEmpty) ||
                tumblrOAuthFromHeaders(widget.identity?.headers) != null)) {
          return true;
        }
        if (isFurAffinityHost(hostController.text) ||
            isPixivHost(hostController.text) ||
            isBoothHost(hostController.text) ||
            isFanboxHost(hostController.text) ||
            isRedditHost(hostController.text) ||
            isFListHost(hostController.text) ||
            isWildDreamHost(hostController.text) ||
            isItakuHost(hostController.text) ||
            // §672 PawPalz / §673 Hanime: no API sign-in —
            // username + manual website session only.
            sourceWebsiteSessionOnly(hostController.text)) {
          return usernameController.text.trim().isNotEmpty;
        }
        final JsonGallerySpec? jsonSpec = _jsonSpec;
        if (jsonSpec != null) {
          if (!jsonSpec.needsSignIn) return true;
          if (usernameController.text.trim().isEmpty) return false;
          // Web/OAuth connect after adding; API key/PAT are
          // typed here (or kept when editing).
          if (jsonSpec.authApiKey || jsonSpec.authPat) {
            return apikeyController.text.trim().isNotEmpty;
          }
          return true;
        }
        return usernameController.text.trim().isNotEmpty &&
            apikeyController.text.trim().isNotEmpty;
    }
  }

  @override
  void initState() {
    super.initState();
    hostController.addListener(_onHostChanged);
    JsonGallerySpecs.instance.load().then((_) {
      if (mounted) setState(_onHostChanged);
    });
    _onHostChanged();
    _prefillFamilyUsername();
  }

  /// BOOTH/FANBOX username (§109): prefilled from a named
  /// Pixiv-family identity when the field is empty, editable
  /// either way, so the saved identity carries the name
  /// instead of Anonymous.
  Future<void> _prefillFamilyUsername() async {
    if (usernameController.text.trim().isNotEmpty) return;
    if (!isBoothHost(hostController.text) &&
        !isFanboxHost(hostController.text)) {
      return;
    }
    try {
      final List<Identity> all = await context
          .read<IdentityClient>()
          .all()
          .stream
          .first;
      if (!mounted || usernameController.text.trim().isNotEmpty) return;
      for (final Identity other in all) {
        if (other.id == widget.identity?.id) continue;
        if ((isPixivHost(other.host) ||
                isBoothHost(other.host) ||
                isFanboxHost(other.host)) &&
            (other.username?.isNotEmpty ?? false)) {
          setState(() {
            usernameController.text = other.username!;
            withAuth = true;
          });
          return;
        }
      }
    } on Object {
      // Prefill is a convenience; the field stays editable.
    }
  }

  /// FurAffinity is login-only: there is no guest mode, so the form
  /// switches to sign-in mode (and hides Guest) as soon as its host
  /// is typed or picked. Twitter is the opposite — guest-only, no
  /// sign-in — so the form switches to Guest (and hides Sign in)
  /// as soon as its host is typed or picked. §1038: every
  /// [sourceGuestOnly] source (HentaiDB, Yerf, anthro.art,
  /// db.fursuit.me, FurPic, IWIFTP) does the same, also while
  /// editing a stored identity that still carries a username.
  /// Reddit, WildDream and DeviantArt keep both modes: guest,
  /// or sign in (website session / OAuth).
  void _onHostChanged() {
    if (!isEditing &&
        (isFurAffinityHost(hostController.text) ||
            isPawpalzHost(hostController.text) ||
            isRule34Host(hostController.text)) &&
        withAuth != true) {
      setState(() => withAuth = true);
    }
    if ((sourceGuestOnly(hostController.text) ||
            (!isEditing && isTwitterHost(hostController.text))) &&
        withAuth != false) {
      setState(() => withAuth = false);
    }
  }

  @override
  void dispose() {
    hostController.removeListener(_onHostChanged);
    hostController.dispose();
    usernameController.dispose();
    apikeyController.dispose();
    soFurryClientSecretController.dispose();
    tumblrConsumerKeyController.dispose();
    tumblrSecretKeyController.dispose();
    nitterController.dispose();
    subredditController.dispose();
    super.dispose();
  }

  void submit() {
    if (!formKey.currentState!.validate()) return;
    if (withAuth == null) return;
    // §1219: Commiss.io/FurTrack retired for now (FurTrack
    // until its API exists); existing identities still edit.
    if (!isEditing && isRetiredCustomHostHost(hostController.text)) {
      setState(
        () => error =
            'This source is retired for now and cannot be '
            'added. FurTrack returns when its API access '
            'exists.',
      );
      return;
    }
    if (!isEditing && isCustomHostOnlySource(hostController.text)) {
      bool enabled = true;
      try {
        enabled = context.read<Settings>().customHostsEnabled.value;
      } on Object catch (_) {
        enabled = true;
      }
      if (!enabled) {
        setState(
          () => error =
              'Enable custom hosts in Sources before adding '
              'this manually added host.',
        );
        return;
      }
    }
    // DeviantArt sign-in is OAuth in the in-app WebView, run
    // here instead of the loading dialog: a new source or an
    // expired session connects; an already-connected identity
    // just saves through the dialog below (session kept).
    if (isDeviantArtHost(hostController.text) &&
        withAuth == true &&
        !hasDeviantArtSession(widget.identity?.headers)) {
      _submitDeviantArtOAuth();
      return;
    }
    // SoFurry OAuth is its own exclusive mode: no handle or
    // PAT rides along, only the optional local client secret.
    if (isSoFurryHost(hostController.text) &&
        soFurryMode == _SoFurryAuthMode.oauth) {
      _submitSoFurryOAuth();
      return;
    }
    // §1287 Tumblr OAuth when both credentials are typed, or
    // stored but not yet connected. Blank/omitted while
    // already connected (or no credentials at all) keeps the
    // existing website-session save below untouched.
    if (isTumblrHost(hostController.text) && withAuth == true) {
      final String enteredKey = tumblrConsumerKeyController.text.trim();
      final String enteredSecret = tumblrSecretKeyController.text.trim();
      final bool omitted =
          enteredKey == OmittedPasswordTextInputFormatter.passwordOmitted &&
          enteredSecret == OmittedPasswordTextInputFormatter.passwordOmitted;
      final TumblrOAuthSession? stored = tumblrOAuthFromHeaders(
        widget.identity?.headers,
      );
      if (!omitted && (enteredKey.isNotEmpty || enteredSecret.isNotEmpty)) {
        if (enteredKey.isEmpty || enteredSecret.isEmpty) {
          setState(
            () => error =
                'Enter both the Tumblr Consumer Key and '
                'Secret Key, or leave both blank to keep '
                'the website session only.',
          );
          return;
        }
        _submitTumblrOAuth(enteredKey, enteredSecret);
        return;
      }
      if (omitted && stored != null && !stored.connected) {
        _submitTumblrOAuth(stored.consumerKey, stored.secretKey);
        return;
      }
    }
    // FurAffinity has no API key: pass null, so no Authorization
    // header is stored (see LoginLoadingDialog). An empty string
    // here would instead store a Basic header with an empty
    // password.
    final bool furAffinity = isFurAffinityHost(hostController.text);
    final bool pixiv =
        isPixivHost(hostController.text) ||
        isBoothHost(hostController.text) ||
        isFanboxHost(hostController.text);
    final bool redditHost = isRedditHost(hostController.text);
    final bool customHost =
        isCustomHostGalleryHost(hostController.text) ||
        isTailspaceHost(hostController.text);
    final bool wildDream = isWildDreamHost(hostController.text);
    final bool itaku = isItakuHost(hostController.text);
    final bool websiteSessionOnly = sourceWebsiteSessionOnly(
      hostController.text,
    );
    if (_komgaMode && normalizeKomgaServerUrl(hostController.text) == null) {
      setState(() => error = komgaServerUrlError(hostController.text));
      return;
    }
    // An existing Twitter identity keeps its stored Nitter
    // instance (per-identity config in the headers map, never sent
    // as a header) through this edit unchanged; there is no field
    // for it while Twitter/Nitter are not offered.
    final bool twitter = isTwitterHost(hostController.text);
    final bool reddit = redditHost;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => LoginLoadingDialog(
        identity: widget.identity,
        host: _komgaMode
            ? normalizeKomgaServerUrl(hostController.text)!
            : hostController.text,
        username: withAuth!
            ? (isDeviantArtHost(hostController.text)
                  ? deviantArtSessionFromHeaders(
                      widget.identity?.headers,
                    )?.username
                  : isTumblrHost(hostController.text)
                  ? normalizeTumblrBlogUsername(usernameController.text) ??
                        usernameController.text
                  : usernameController.text)
            // §681: Tumblr guest keeps the blog username;
            // it is not an anonymous global home.
            : isTumblrHost(hostController.text)
            ? normalizeTumblrBlogUsername(usernameController.text)
            : null,
        apikey:
            withAuth! &&
                !furAffinity &&
                !pixiv &&
                !reddit &&
                !customHost &&
                !wildDream &&
                !itaku &&
                !websiteSessionOnly
            ? apikeyController.text
            : null,
        extraHeaders:
            (_jsonSpec != null &&
                withAuth! &&
                (_jsonSpec!.authApiKey || _jsonSpec!.authPat) &&
                apikeyController.text.trim().isNotEmpty &&
                apikeyController.text.trim() !=
                    OmittedPasswordTextInputFormatter.passwordOmitted)
            ? {
                if (_jsonSpec!.authApiKey)
                  jsonGalleryApiKeyHeader: apikeyController.text.trim(),
                if (_jsonSpec!.authPat)
                  jsonGalleryPatHeader: apikeyController.text.trim(),
              }
            : _komgaMode
            ? const {komgaSourceHeader: 'komga'}
            : twitter
            ? {
                twitterNitterInstanceHeader: normalizeTwitterNitterInstance(
                  nitterController.text,
                ),
              }
            : reddit
            ? {
                // Saving the form keeps every saved subreddit:
                // the home one is added/updated (with its NSFW
                // mark) and selected, the rest survive the edit.
                // Only the two config keys ride along — spreading
                // the whole headers map would resurrect a session
                // cookie the guest save just cleared.
                for (final MapEntry<String, String> entry
                    in redditAddSavedSubreddit(
                      widget.identity?.headers,
                      name:
                          normalizeRedditSubreddit(subredditController.text) ??
                          redditDefaultSubreddit,
                      nsfw: subredditNsfw,
                    ).entries)
                  if (entry.key == redditSubredditHeader ||
                      entry.key == redditSubredditsHeader)
                    entry.key: entry.value,
              }
            : null,
        activate: !isEditing && widget.activateOnCreate,
        onError: (value) => setState(() {
          value ??= 'Check your network connection and login details';
          error = 'Failed to log in. \n$value';
        }),
        onDone: widget.onSubmitted,
      ),
    );
  }

  Future<void> _submitSoFurryOAuth() async {
    setState(() => error = null);
    final String entered = soFurryClientSecretController.text.trim();
    try {
      await connectSoFurry(
        context,
        identity: widget.identity,
        activateOnCreate: widget.activateOnCreate,
        clientSecret:
            entered == OmittedPasswordTextInputFormatter.passwordOmitted
            ? null
            : entered.isEmpty
            ? null
            : entered,
        clientSecretProvided:
            entered != OmittedPasswordTextInputFormatter.passwordOmitted,
      );
      widget.onSubmitted?.call(null);
    } on Object catch (e) {
      if (mounted) {
        setState(() => error = 'Failed to log in. \n${redactError(e)}');
      }
    }
  }

  Future<void> _submitDeviantArtOAuth() async {
    setState(() => error = null);
    try {
      await connectDeviantArt(
        context,
        identity: widget.identity,
        activateOnCreate: widget.activateOnCreate,
      );
      widget.onSubmitted?.call(null);
    } on Object catch (e) {
      if (mounted) {
        setState(() => error = 'Failed to log in. \n${redactError(e)}');
      }
    }
  }

  Future<void> _submitTumblrOAuth(String consumerKey, String secretKey) async {
    setState(() => error = null);
    try {
      await connectTumblrOAuth(
        context,
        identity: widget.identity,
        consumerKey: consumerKey,
        secretKey: secretKey,
        username:
            normalizeTumblrBlogUsername(usernameController.text) ??
            (usernameController.text.trim().isEmpty
                ? null
                : usernameController.text.trim()),
        activateOnCreate: widget.activateOnCreate,
      );
      widget.onSubmitted?.call(null);
    } on Object catch (e) {
      if (mounted) {
        setState(() => error = 'Failed to log in. \n${redactError(e)}');
      }
    }
  }

  Widget apiKeyLink() {
    return ListenableBuilder(
      listenable: hostController,
      builder: (context, _) {
        ClientFactory factory = context.watch<ClientFactory>();
        String? apiKeysUrl = factory.apiKeysUrl(hostController.text);
        String? registrationUrl = factory.registrationUrl(hostController.text);
        if (apiKeysUrl != null) {
          return Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => showOAuthWebView(
                context,
                title: context.tr('Where do I find my API key?'),
                authorizeUri: Uri.parse(apiKeysUrl),
                isCallback: (_) => false,
                manualConfirm: false,
              ),
              child: Text(context.tr('Where do I find my API key?')),
            ),
          );
        }
        if (registrationUrl != null) {
          return Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => showOAuthWebView(
                context,
                title: context.tr('Sign up'),
                authorizeUri: Uri.parse(registrationUrl),
                isCallback: (_) => false,
                manualConfirm: false,
              ),
              child: Text(context.tr('Don\'t have an account? Sign up here')),
            ),
          );
        }
        return const SizedBox.shrink();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!isEditing)
            _SourcePresetPicker(
              controller: hostController,
              komgaMode: _komgaMode,
              onPresetSelected: (preset) {
                _komgaMode = false;
                hostController.text = preset.host;
                setState(() => _hostFieldVersion++);
              },
              onKomgaSelected: () {
                setState(() {
                  _komgaMode = true;
                  withAuth = true;
                  hostController.text = '';
                  _hostFieldVersion++;
                });
              },
              onCustomSelected: () => setState(() => _komgaMode = false),
            ),
          HostFormField(
            key: ValueKey(_hostFieldVersion),
            controller: hostController,
            readOnly: isEditing,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              context.tr('The site is where your posts and account live.'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          if (!isEditing)
            ListenableBuilder(
              listenable: hostController,
              builder: (context, _) {
                if (_komgaMode) {
                  return const _KomgaAddInfoCard();
                }
                if (isPhilomenaHost(hostController.text)) {
                  return const _PhilomenaAddInfoCard();
                }
                if (isFurAffinityHost(hostController.text)) {
                  return const _FurAffinityAddInfoCard();
                }
                if (isPawpalzHost(hostController.text)) {
                  return const _PawPalzAddInfoCard();
                }
                if (isHanimeHost(hostController.text)) {
                  return const _HanimeAddInfoCard();
                }
                if (isYerfVclHost(hostController.text)) {
                  return const _YerfVclAddInfoCard();
                }
                if (isPawchiveHost(hostController.text)) {
                  return const _PawchiveAddInfoCard();
                }
                if (isBlueskyHost(hostController.text)) {
                  return const _BlueskyAddInfoCard();
                }
                if (isDeviantArtHost(hostController.text)) {
                  return const _DeviantArtAddInfoCard();
                }
                if (isSoFurryHost(hostController.text)) {
                  return const _SoFurryAddInfoCard();
                }
                if (isPixivHost(hostController.text)) {
                  return const _PixivAddInfoCard();
                }
                if (isRedditHost(hostController.text)) {
                  return const _RedditAddInfoCard();
                }
                if (isAnthroArtHost(hostController.text)) {
                  return const _AnthroArtAddInfoCard();
                }
                if (isInkbunnyHost(hostController.text)) {
                  return const _InkbunnyAddInfoCard();
                }
                if (isRule34Host(hostController.text)) {
                  return const _Rule34AddInfoCard();
                }
                if (isWeasylHost(hostController.text)) {
                  return const _WeasylAddInfoCard();
                }
                if (isItakuHost(hostController.text)) {
                  return const _ItakuAddInfoCard();
                }
                if (isFursuitDbHost(hostController.text)) {
                  return const _FursuitDbAddInfoCard();
                }
                if (isWildDreamHost(hostController.text)) {
                  return const _WildDreamAddInfoCard();
                }
                if (isMangaDexHost(hostController.text)) {
                  return const _MangaDexAddInfoCard();
                }
                if (isToonkotsuHost(hostController.text)) {
                  return const _ToonkotsuAddInfoCard();
                }
                if (isBoothHost(hostController.text)) {
                  return const _BoothAddInfoCard();
                }
                if (isItchHost(hostController.text)) {
                  return const _ItchAddInfoCard();
                }
                if (isTailspaceHost(hostController.text)) {
                  return const _TailspaceAddInfoCard();
                }
                if (isFurPicHost(hostController.text)) {
                  return const _FurPicAddInfoCard();
                }
                if (isHentaiDbHost(hostController.text)) {
                  return const _HentaiDbAddInfoCard();
                }
                // §1042: no sign-in exists on either site.
                if (isVerComicsPornoHost(hostController.text) ||
                    isVerMangaPornoHost(hostController.text) ||
                    isNyiffHost(hostController.text) ||
                    isLionWebsiteHost(hostController.text) ||
                    isYiffPartyHost(hostController.text)) {
                  return const _VerGuestAddInfoCard();
                }
                final String? method = customHostSignInMethod(
                  hostController.text,
                );
                if (method != null) {
                  return Card(
                    margin: const EdgeInsets.only(top: 12),
                    child: ListTile(
                      leading: const Icon(Icons.language),
                      title: Text(context.tr('Custom host detected')),
                      subtitle: Text(
                        'Sign-in: $method. Custom hosts are '
                        'added manually only; no preset or '
                        'recommendation.'
                        '${method.contains('Website session') ? ' Guest reads public content; sign-in connects the website session after adding (no password or API key in the app).' : ''}',
                      ),
                    ),
                  );
                }
                return const SizedBox.shrink();
              },
            ),
          ListenableBuilder(
            listenable: hostController,
            builder: (context, _) {
              if (!isRedditHost(hostController.text)) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: subredditController,
                      decoration: const InputDecoration(
                        labelText: 'Home subreddit',
                        border: OutlineInputBorder(),
                        prefixText: 'r/',
                        helperText:
                            'Shown on the home grid. Saved subreddits '
                            'live in the second dropdown next to the '
                            'source switcher.',
                      ),
                      validator: (value) =>
                          normalizeRedditSubreddit(value) == null
                          ? 'Enter a subreddit name, e.g. furry'
                          : null,
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text('NSFW'),
                      subtitle: Text(
                        context.tr('Mark this subreddit as adult content.'),
                      ),
                      value: subredditNsfw,
                      onChanged: (value) =>
                          setState(() => subredditNsfw = value ?? false),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          ListenableBuilder(
            listenable: hostController,
            builder: (context, _) => isSoFurryHost(hostController.text)
                ? _SoFurryAuthModeSelector(
                    mode: soFurryMode,
                    onChanged: (mode) => setState(() {
                      soFurryMode = mode;
                      withAuth = mode != _SoFurryAuthMode.guest;
                      error = null;
                    }),
                  )
                : AuthModeSelector(
                    withAuth: withAuth,
                    // FurAffinity is login-only: no guest mode.
                    showGuest:
                        !_komgaMode && sourceGuestAllowed(hostController.text),
                    // §1038 guest-only sources (HentaiDB and
                    // sisters) and Twitter: no sign-in.
                    // DeviantArt sign-in is OAuth.
                    showSignIn:
                        (_jsonSpec == null || _jsonSpec!.needsSignIn) &&
                        !isTwitterHost(hostController.text) &&
                        !sourceGuestOnly(hostController.text),
                    onChanged: (value) => setState(() {
                      withAuth = value;
                      error = null;
                    }),
                  ),
          ),
          AnimatedSize(
            duration: defaultAnimationDuration,
            alignment: Alignment.topCenter,
            child: withAuth == true
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 12),
                      ListenableBuilder(
                        listenable: hostController,
                        builder: (context, _) {
                          if (isDeviantArtHost(hostController.text)) {
                            return Padding(
                              padding: EdgeInsets.symmetric(horizontal: 12),
                              child: Text(
                                context.tr(
                                  'Sign-in opens DeviantArt inside the app (OAuth). No password is entered in the app.',
                                ),
                              ),
                            );
                          }
                          if (isSoFurryHost(hostController.text) &&
                              soFurryMode == _SoFurryAuthMode.oauth) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 12),
                                  child: Text(
                                    context.tr(
                                      'OAuth opens SoFurry inside the app. No handle or Personal Access Token is used in this mode.',
                                    ),
                                  ),
                                ),
                                SoFurryClientSecretFormField(
                                  controller: soFurryClientSecretController,
                                  canOmit: isEditing,
                                ),
                              ],
                            );
                          }
                          return UsernameFormField(
                            controller: usernameController,
                            labelText: isSoFurryHost(hostController.text)
                                ? 'Handle'
                                : isBlueskyHost(hostController.text)
                                ? 'Identifier'
                                : isPixivHost(hostController.text)
                                ? 'Pixiv user ID'
                                : isBoothHost(hostController.text)
                                ? 'BOOTH username'
                                : isFanboxHost(hostController.text)
                                ? 'FANBOX username'
                                : isTumblrHost(hostController.text)
                                ? 'Blog username'
                                : isRule34Host(hostController.text)
                                ? 'user_id (optional)'
                                : _komgaMode
                                ? 'Komga username (optional)'
                                : 'Username',
                            helperText: _komgaMode
                                ? 'Optional: read from your API key '
                                      'when empty. No password is '
                                      'entered here.'
                                : isSoFurryHost(hostController.text)
                                ? 'Your SoFurry handle (sofurry.com/u/<handle>).'
                                : isBlueskyHost(hostController.text)
                                ? 'Your handle (name.bsky.social), email '
                                      'or DID.'
                                : isPixivHost(hostController.text)
                                ? 'The number in your profile URL '
                                      '(pixiv.net/users/<id>).'
                                : isBoothHost(hostController.text) ||
                                      isFanboxHost(hostController.text)
                                ? 'Your username on that site (same '
                                      'Pixiv account). The website '
                                      'session is connected after '
                                      'adding; no password is entered '
                                      'here.'
                                : isRedditHost(hostController.text)
                                ? 'Your Reddit username, without u/.'
                                : isWildDreamHost(hostController.text)
                                ? 'Your WildDream username. The '
                                      'website session is connected '
                                      'after adding; no password or '
                                      'API key is entered here.'
                                : isItakuHost(hostController.text)
                                ? 'Your Itaku username. The '
                                      'website session is connected '
                                      'after adding; no password or '
                                      'API key is entered here.'
                                : _jsonSpec != null
                                ? 'Your username on ${_jsonSpec!.name}. '
                                      'Sign-in: ${_jsonSpec!.authModeLabel}. '
                                      'Secrets stay on this device and '
                                      'are never exported with the spec.'
                                : sourceWebsiteSessionOnly(hostController.text)
                                ? 'Your username/handle on that site. '
                                      'The website session is connected '
                                      'after adding; no password or '
                                      'API key is entered here.'
                                : isTumblrHost(hostController.text)
                                ? 'Your Tumblr blog name. Guest and '
                                      'sign-in both read blogs by '
                                      'username; search user:<blog> '
                                      'in Gallery for another blog. '
                                      'No password is entered here.'
                                : isRule34Host(hostController.text)
                                ? 'Leave empty to sign in on '
                                      'Kurosearch Account right '
                                      'after adding; your user_id '
                                      'is saved from there.'
                                : isInkbunnyHost(hostController.text)
                                ? 'Your Inkbunny username. Below '
                                      'is your account password '
                                      '(enable API Access in Inkbunny '
                                      'Account Settings first); only '
                                      'the session id is stored.'
                                : isWeasylHost(hostController.text)
                                ? 'Your Weasyl username. The API '
                                      'key below is your own from '
                                      'weasyl.com/control/apikeys; '
                                      'no password is entered here.'
                                : isItchHost(hostController.text)
                                ? 'Your itch.io username. The API '
                                      'key below is your own from '
                                      'itch.io account settings; '
                                      'no password is entered here.'
                                : isYerfVclHost(hostController.text)
                                ? 'Your Yerf VCL username. Sign '
                                      'in on the site inside the '
                                      'app with the link below to '
                                      'create your API key; no '
                                      'password is entered here.'
                                : null,
                            optional:
                                isRule34Host(hostController.text) || _komgaMode,
                          );
                        },
                      ),
                      ListenableBuilder(
                        listenable: hostController,
                        builder: (context, _) {
                          if (!isTumblrHost(hostController.text)) {
                            return const SizedBox.shrink();
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding: EdgeInsets.symmetric(horizontal: 12),
                                child: Text(
                                  context.tr(
                                    'Optional OAuth with your own '
                                    'registered FluffyHoofs app: '
                                    'enter both keys and save to '
                                    'connect inside the app '
                                    '(redirect '
                                    'http://localhost:3000/oauth/tumblr). '
                                    'Leave both blank for website '
                                    'session only.',
                                  ),
                                ),
                              ),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  onPressed: () => urls.launchUrl(
                                    Uri.parse(tumblrOAuthRegisterAppUrl),
                                    mode: urls.LaunchMode.externalApplication,
                                  ),
                                  icon: const Icon(Icons.open_in_browser),
                                  label: Text(
                                    context.tr(
                                      'Register your Tumblr app '
                                      '(tumblr.com/oauth/apps)',
                                    ),
                                  ),
                                ),
                              ),
                              TumblrOAuthCredentialFormField(
                                controller: tumblrConsumerKeyController,
                                labelText: 'OAuth Consumer Key',
                                canOmit: isEditing,
                              ),
                              TumblrOAuthCredentialFormField(
                                controller: tumblrSecretKeyController,
                                labelText: 'OAuth Secret Key',
                                canOmit: isEditing,
                              ),
                            ],
                          );
                        },
                      ),
                      ListenableBuilder(
                        listenable: hostController,
                        builder: (context, _) {
                          // FurAffinity has no API key: the website
                          // session is the login, connected right
                          // after adding. Pixiv and Reddit neither.
                          if (!sourceOffersApiKeyField(hostController.text) ||
                              (isCustomHostGalleryHost(hostController.text) &&
                                  !(_jsonSpec?.authApiKey ?? false) &&
                                  !(_jsonSpec?.authPat ?? false)) ||
                              (isSoFurryHost(hostController.text) &&
                                  soFurryMode != _SoFurryAuthMode.pat)) {
                            return const SizedBox.shrink();
                          }
                          return ApikeyFormField(
                            controller: apikeyController,
                            canOmit: isEditing,
                            philomena: isPhilomenaHost(hostController.text),
                            bluesky: isBlueskyHost(hostController.text),
                            soFurry: isSoFurryHost(hostController.text),
                            rule34: isRule34Host(hostController.text),
                            komga: _komgaMode,
                            inkbunny: isInkbunnyHost(hostController.text),
                            weasyl: isWeasylHost(hostController.text),
                            e621Like: isDanbooruUploadHost(hostController.text),
                            customLabel: isYerfVclHost(hostController.text)
                                ? 'Yerf VCL API key'
                                : isItchHost(hostController.text)
                                ? 'itch.io API key'
                                : _jsonSpec == null
                                ? null
                                : _jsonSpec!.authPat && !_jsonSpec!.authApiKey
                                ? 'Personal Access Token'
                                : 'API key',
                            customHelper: isYerfVclHost(hostController.text)
                                ? 'Your own API key from Account, '
                                      'API Keys on vcl.yerf.org, '
                                      'validated when saved and '
                                      'stored only on this device. '
                                      'Never your account password.'
                                : isItchHost(hostController.text)
                                ? 'Your own API key from itch.io '
                                      'account settings, stored '
                                      'only on this device. Never '
                                      'your account password.'
                                : _jsonSpec == null
                                ? null
                                : 'Your own ${_jsonSpec!.authPat && !_jsonSpec!.authApiKey ? 'Personal Access Token' : 'API key'} '
                                      'for ${_jsonSpec!.name}, stored '
                                      'only on this device. Never '
                                      'your account password.',
                          );
                        },
                      ),
                      apiKeyLink(),
                    ],
                  )
                : const SizedBox(width: double.infinity),
          ),
          // §681 Tumblr guest form: only the blog username,
          // no password/API key. Other blogs are read by
          // searching user:<blog> in Gallery.
          ListenableBuilder(
            listenable: hostController,
            builder: (context, _) {
              if (withAuth != false || !isTumblrHost(hostController.text)) {
                return const SizedBox.shrink();
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  UsernameFormField(
                    controller: usernameController,
                    labelText: 'Blog username',
                    helperText:
                        'Guest reads this public blog by its RSS '
                        '(<blog>.tumblr.com) — no password or API '
                        'key. To read another blog later, search '
                        'user:<blog> in Gallery.',
                  ),
                ],
              );
            },
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Icon(
                    Icons.warning_amber,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          IgnorePointer(
            ignoring: withAuth == null,
            child: ExcludeSemantics(
              excluding: withAuth == null,
              child: AnimatedOpacity(
                opacity: withAuth == null ? 0 : 1,
                duration: defaultAnimationDuration,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 16),
                    ListenableBuilder(
                      listenable: Listenable.merge([
                        usernameController,
                        apikeyController,
                        tumblrConsumerKeyController,
                        tumblrSecretKeyController,
                      ]),
                      builder: (context, _) {
                        Widget child = Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                isEditing
                                    ? 'Save'
                                    : (withAuth == true
                                          ? 'Log in'
                                          : 'Browse anonymously'),
                              ),
                              if (!isEditing) ...[
                                const SizedBox(width: 8),
                                const Icon(Icons.arrow_forward, size: 18),
                              ],
                            ],
                          ),
                        );
                        return isFulfilled
                            ? ElevatedButton(onPressed: submit, child: child)
                            : OutlinedButton(onPressed: submit, child: child);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SourcePresetPicker extends StatelessWidget {
  const _SourcePresetPicker({
    required this.controller,
    required this.onPresetSelected,
    this.komgaMode = false,
    this.onKomgaSelected,
    this.onCustomSelected,
  });

  final TextEditingController controller;
  final ValueChanged<SourcePreset> onPresetSelected;
  final bool komgaMode;
  final VoidCallback? onKomgaSelected;
  final VoidCallback? onCustomSelected;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final SourcePreset? active = sourcePresetForHost(controller.text);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: DropdownButtonFormField<Object>(
            // The field keeps its own state after creation, so the
            // key recreates it whenever the host text matches a
            // different preset (or stops matching any).
            key: ValueKey<Object>(
              komgaMode ? _komgaHost : (active ?? _customHost),
            ),
            initialValue: komgaMode ? _komgaHost : (active ?? _customHost),
            decoration: const InputDecoration(
              labelText: 'Source',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.public),
            ),
            items: [
              for (final SourcePreset preset in sourcePresets.where(
                (preset) =>
                    !sourceHiddenWhenNsfwOff(preset.host) ||
                    !context.read<Settings>().hideNsfwPublished.value,
              ))
                DropdownMenuItem<Object>(
                  value: preset,
                  child: Text(
                    '${preset.name} · '
                    '${sourceCategoryForHost(preset.host).label} · '
                    '${sourceDefaultClassLabel(preset.host)}',
                  ),
                ),
              DropdownMenuItem<Object>(
                value: _komgaHost,
                child: Text(
                  context.tr('Komga (self-hosted) · General · Mixed'),
                ),
              ),
              DropdownMenuItem<Object>(
                value: _customHost,
                child: Text(context.tr('Custom host...')),
              ),
            ],
            onChanged: (value) {
              if (value is SourcePreset) {
                onPresetSelected(value);
              } else if (value == _komgaHost) {
                onKomgaSelected?.call();
              } else if (value == _customHost) {
                onCustomSelected?.call();
              }
            },
          ),
        );
      },
    );
  }
}

/// The value of the "Custom host..." picker entry.
const String _customHost = 'custom';

/// The value of the "Komga (self-hosted)" picker entry.
const String _komgaHost = 'komga';

/// Tells the user, before submitting, that a Philomena source needs
/// two steps: the API key below, and the website sign-in that opens
/// right after adding (needed for likes and votes). The sign-in
/// itself already happens on submit; this only makes the step
/// visible while adding, instead of discovering it later while
/// editing the account.
class _PhilomenaAddInfoCard extends StatelessWidget {
  const _PhilomenaAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.info_outline, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('Two steps to connect'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    context.tr(
                      '1. Sign in below with your username and API key.\n2. Right after adding, sign in on the website to connect your web session — likes and votes need it.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tells the user, before submitting, that a FurAffinity source
/// needs the website sign-in that opens right after adding: the
/// site has no API, so the session is the whole login, and without
/// it nothing loads at all. The sign-in itself already happens on
/// submit; this only makes the step visible while adding, instead
/// of discovering it later while editing the account.
/// §672 PawPalz: 18+ social with no API sign-in (Okami
/// 2026-12-17); manual website session, no guest, HAR
/// wires the feed.
class _PawPalzAddInfoCard extends StatelessWidget {
  const _PawPalzAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.info_outline, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                context.tr(
                  'PawPalz has no API key: right after adding, sign in on the website and tap the check to connect your session. It is 18+, so there is no guest mode.',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// §673 Hanime: no Hanime API exists (Okami) — guest
/// public browse/images + optional manual website
/// session, NSFW gate, never an API key field.
class _HanimeAddInfoCard extends StatelessWidget {
  const _HanimeAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: ListTile(
        leading: const Icon(Icons.language),
        title: Text(context.tr('Hanime has no API key')),
        subtitle: Text(
          context.tr(
            'Browse as guest, or sign in with your username '
            'and connect the website session right after '
            'adding (tap the check there). No password or '
            'API key is entered in the app. Hanime is NSFW: '
            'hidden while NSFW is off.',
          ),
        ),
      ),
    );
  }
}

/// §678/§680 Yerf VCL: guest reads its read-only API;
/// the site has login, so sign-in opens inside the app
/// to create the optional own API key (higher quota).
class _YerfVclAddInfoCard extends StatelessWidget {
  const _YerfVclAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: ListTile(
        leading: const Icon(Icons.language),
        title: Text(context.tr('Guest, or sign in for an API key')),
        subtitle: Text(
          context.tr(
            'Yerf VCL has accounts and reads through its '
            'read-only API: browse and search as guest, or '
            'sign in on the site inside the app (link '
            'below) and create an API key under Account, '
            'API Keys for a higher quota and your '
            'favourites list. Favoriting, voting and '
            'uploading stay on the site; the key never '
            'leaves this device except to vcl.yerf.org.',
          ),
        ),
      ),
    );
  }
}

/// §689 Pawchive: guest archive reads; optional manual
/// website session for account favorites, no API key.
class _PawchiveAddInfoCard extends StatelessWidget {
  const _PawchiveAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: ListTile(
        leading: const Icon(Icons.language),
        title: Text(context.tr('Guest, or sign in for favorites')),
        subtitle: Text(
          context.tr(
            'Pawchive is a public creator archive '
            '(Patreon, Fanbox, SubscribeStar): browse and '
            'search as guest, or sign in on the site '
            'inside the app and save the session with the '
            'checkmark for your favorites. No password or '
            'API key is entered in the app. Pawchive is '
            'NSFW: hidden while NSFW is off.',
          ),
        ),
      ),
    );
  }
}

class _FurAffinityAddInfoCard extends StatelessWidget {
  const _FurAffinityAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.info_outline, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('Sign in on the website to connect'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    context.tr(
                      'FurAffinity has no API key: right after adding, sign in on the website to connect your session. Without it, nothing loads at all.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tells the user what Bluesky guest vs sign-in means before
/// submitting: guest reads profiles/feeds/threads, sign-in (app
/// password, never the main password) unlocks hashtag/text
/// search, the timeline and likes. Ratings come from content
/// labels and are approximate.
class _BlueskyAddInfoCard extends StatelessWidget {
  const _BlueskyAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.info_outline, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('Guest or sign in — your choice'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    context.tr(
                      'As guest you can read profiles, author feeds, public feeds and threads. Signing in with an app password (Bluesky Settings → App passwords, never your main password) unlocks hashtag/text search, your timeline and likes. Post ratings come from content labels and are approximate.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tells the user what DeviantArt guest vs sign-in means before
/// submitting: guest reads galleries and text search through
/// RSS, sign-in (OAuth in the in-app WebView, no password)
/// unlocks galleries/collections/favourites through the API,
/// the watched feed, faving and mature content as the account
/// allows. Text search stays on RSS either way.
class _DeviantArtAddInfoCard extends StatelessWidget {
  const _DeviantArtAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.info_outline, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('Guest or sign in — your choice'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    context.tr(
                      'As guest you can browse galleries and search (RSS). Signing in opens DeviantArt inside the app (OAuth, no password in the app) and unlocks your collections and favourites, your watched feed, faving, and mature content as your account allows. Uploading asks for one extra permission later, in Edit account.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tells the user SoFurry has three exclusive modes: PAT,
/// OAuth or Guest. Guest browses/searches and reads
/// authors/likes/folders/details (incl. Writing); PAT and
/// OAuth add your own folders/likes. Adult is hidden from
/// guests.
class _SoFurryAddInfoCard extends StatelessWidget {
  const _SoFurryAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.info_outline, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('Guest or sign in — your choice'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    context.tr(
                      'Choose one mode: PAT, OAuth or Guest. Guest browses the global home, searches by text, and opens authors (user:<handle>), their likes (fav:<handle>), folders and submissions, including Writing. PAT (SoFurry Settings → Personal Access Tokens, never your main password) and OAuth (inside the app, optional local client secret) add your own gallery, likes and folders. Adult content is hidden from guests.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tells the user what Pixiv guest vs sign-in means: guest reads
/// public works, sign-in is a website session connected right
/// after adding (no API key) unlocking R18 and bookmarks.
class _PixivAddInfoCard extends StatelessWidget {
  const _PixivAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.info_outline, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('Guest or sign in — your choice'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    context.tr(
                      'As guest you can browse public works and the daily ranking. Signing in connects your website session right after adding (Pixiv has no API key) and unlocks R18 works and bookmarks.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _SoFurryAuthMode { pat, oauth, guest }

/// SoFurry's clear three-mode selector: PAT, OAuth or Guest.
/// Credentials from one mode are never used in another.
class _SoFurryAuthModeSelector extends StatelessWidget {
  const _SoFurryAuthModeSelector({required this.mode, required this.onChanged});

  final _SoFurryAuthMode? mode;
  final ValueChanged<_SoFurryAuthMode> onChanged;

  @override
  Widget build(BuildContext context) {
    ColorScheme scheme = Theme.of(context).colorScheme;
    ButtonStyle? themeStyle = TextButtonTheme.of(context).style;
    Widget segment(String label, _SoFurryAuthMode value) {
      final bool selected = mode == value;
      return Expanded(
        child: TextButton(
          onPressed: () => onChanged(value),
          style: TextButton.styleFrom(
            foregroundColor: scheme.onSurface,
            backgroundColor: selected
                ? scheme.primary.withValues(alpha: 0.08)
                : null,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
              side: BorderSide(
                color: selected ? scheme.primary : Colors.transparent,
              ),
            ),
            padding: const EdgeInsets.symmetric(vertical: 12),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.standard,
            textStyle: TextStyle(
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ).merge(themeStyle),
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      );
    }

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        children: [
          segment('PAT', _SoFurryAuthMode.pat),
          segment('OAuth', _SoFurryAuthMode.oauth),
          segment('Guest', _SoFurryAuthMode.guest),
        ],
      ),
    );
  }
}

/// §674: Gallery Guest/Sign in selector, shared with
/// Multimedia Add account so both sign-in menus are the
/// same widget, not a look-alike copy.
class AuthModeSelector extends StatelessWidget {
  const AuthModeSelector({
    required this.withAuth,
    required this.onChanged,
    this.showGuest = true,
    this.showSignIn = true,
    this.extraSegmentLabel,
    this.extraSelected = false,
    this.onExtraTap,
  });

  final bool? withAuth;
  final ValueChanged<bool> onChanged;

  /// Whether the Guest segment is shown. FurAffinity is login-only,
  /// so its form hides it.
  final bool showGuest;

  /// Whether the Sign in segment is shown. Twitter is guest-only,
  /// so its form hides it.
  final bool showSignIn;

  /// §674: optional third segment (Multimedia
  /// 'Add a creator'); Gallery never passes it.
  final String? extraSegmentLabel;
  final bool extraSelected;
  final VoidCallback? onExtraTap;

  @override
  Widget build(BuildContext context) {
    ColorScheme scheme = Theme.of(context).colorScheme;
    ButtonStyle? themeStyle = TextButtonTheme.of(context).style;

    Widget segment(String label, bool selected, VoidCallback onTap) {
      return Expanded(
        child: TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(
            foregroundColor: scheme.onSurface,
            backgroundColor: selected
                ? scheme.primary.withValues(alpha: 0.08)
                : null,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
              side: BorderSide(
                color: selected ? scheme.primary : Colors.transparent,
              ),
            ),
            padding: const EdgeInsets.symmetric(vertical: 12),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.standard,
            textStyle: TextStyle(
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ).merge(themeStyle),
          child: Text(label),
        ),
      );
    }

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        children: [
          if (showSignIn)
            segment(
              'Sign in',
              withAuth == true && !extraSelected,
              () => onChanged(true),
            ),
          if (showGuest)
            segment(
              'Guest',
              withAuth == false && !extraSelected,
              () => onChanged(false),
            ),
          if (extraSegmentLabel != null)
            segment(
              extraSegmentLabel!,
              extraSelected,
              () => onExtraTap?.call(),
            ),
        ],
      ),
    );
  }
}

/// Tells the user what Reddit guest vs sign-in means: guest
/// reads public JSON where Reddit serves it, sign-in connects
/// the website session right after adding (no API key) for
/// connections where guest JSON is walled off. Read-only either
/// way.
class _RedditAddInfoCard extends StatelessWidget {
  const _RedditAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('Guest or sign in — your choice'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(
              context.tr(
                'Reddit is read-only through old.reddit.com JSON. As guest you can browse where Reddit serves guest JSON; signing in connects your website session right after adding (Reddit has no API key) for connections where guest reading is blocked. Choose the home subreddit below; search r/<name> for another one. Votes and saves stay unavailable.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _MangaDexAddInfoCard extends StatelessWidget {
  const _MangaDexAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: ListTile(
        leading: const Icon(Icons.menu_book),
        title: const Text('MangaDex'),
        subtitle: Text(
          context.tr(
            'Guest manga gallery; optional website session for follows. Manga are pools; choose the chapter language in the pool (preferred from the app language). Scanlation groups are credited on each chapter.',
          ),
        ),
      ),
    );
  }
}

class _ToonkotsuAddInfoCard extends StatelessWidget {
  const _ToonkotsuAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: ListTile(
        leading: const Icon(Icons.menu_book),
        title: const Text('ToonKotsu'),
        subtitle: Text(
          context.tr(
            'Guest manga gallery, alternative to MangaDex: manga are pools, chapters open in the reader. Optional website session; no API key is entered in the app.',
          ),
        ),
      ),
    );
  }
}

class _BoothAddInfoCard extends StatelessWidget {
  const _BoothAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.only(top: 12),
      child: ListTile(
        leading: Icon(Icons.storefront),
        title: Text('BOOTH'),
        subtitle: Text(
          context.tr(
            'Guest shop gallery: no account or sign-in. Search items, or user:<shop> for a creator shop. Prices in yen; buying stays manual on BOOTH.',
          ),
        ),
      ),
    );
  }
}

class _ItchAddInfoCard extends StatelessWidget {
  const _ItchAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.only(top: 12),
      child: ListTile(
        leading: Icon(Icons.storefront),
        title: Text('itch.io'),
        subtitle: Text(
          context.tr(
            'Shop gallery. Guest searches projects (tag:<tag>, category:comics, user:<creator>). Sign in with your username and your own API key to sync collections and favorites (your Favorites collection); connect the website session after adding for follows/feed. Buying and downloading stay manual on itch.io.',
          ),
        ),
      ),
    );
  }
}

class _WildDreamAddInfoCard extends StatelessWidget {
  const _WildDreamAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          context.tr(
            'WildDream Art: browse the newest works, search by keyword/tag (mostly Chinese tags, glossed in Spanish on post chips) and open artist galleries. Guest is complete; signing in (username only, then the website session right after adding — no password or API key in the app) unlocks favorites and the heart. Guest reads try www.wilddream.net first and fall back to its static mirror when www walls the connection; the session only ever travels to www.',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }
}

class _AnthroArtAddInfoCard extends StatelessWidget {
  const _AnthroArtAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          context.tr(
            'anthro.art is guest-only and read-only in the app: browse and search Everyone+Teen posts, with no account, API key, favorites or votes. Adult posts are hidden from guests by the site itself.',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }
}

class _InkbunnyAddInfoCard extends StatelessWidget {
  const _InkbunnyAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          context.tr(
            'Browse, keyword search, artists and pools through the official API as guest, or sign in with your username and password (enable API Access in Inkbunny Account Settings first; there is no API key and referral codes are invites — only the session id is stored, never your password) for Post Updates and your favourites. Follow/Follows/favorites also use a website session you save manually in Edit account. NSFW filtering is local.',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }
}

class _WeasylAddInfoCard extends StatelessWidget {
  const _WeasylAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.only(top: 12),
      child: ListTile(
        leading: Icon(Icons.pets),
        title: Text('Weasyl'),
        subtitle: Text(
          context.tr(
            'Official API: guest sees the frontpage and public artist galleries. Sign in with your username and your own API key (weasyl.com/control/apikeys) for your rating settings and favorites. Search reads the public web search and enriches each result through the API; as guest it may only see general ratings. No password is entered in the app.',
          ),
        ),
      ),
    );
  }
}

class _KomgaAddInfoCard extends StatelessWidget {
  const _KomgaAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          context.tr(
            'Komga is your own comics/manga/eBook server: enter its URL (port/subpath included) and your own API key from Komga → Account → API keys. No password and no guest mode. Series open as pools, books as posts with their pages in the reader, authors are selectable, and read progress syncs with your server. Komga has no like, so none is shown. HTTPS is required outside your local network.',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }
}

class _ItakuAddInfoCard extends StatelessWidget {
  const _ItakuAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          context.tr(
            'Itaku guest reads public content: tag search, artist galleries, text posts and gallery sections as pools through its JSON. Sign in with your username to connect the website session after adding (no password or API key in the app) for account/mature content the site gates behind login. Reading stays read-only and NSFW filtering is local.',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }
}

class _Rule34AddInfoCard extends StatelessWidget {
  const _Rule34AddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr(
                'Rule34 (Kurosearch) is read-only tag search with no guest mode: the official API needs your own credentials and Kurosearch guest browsing runs through its own backend, which FluffyHoofs will not borrow. Sign in on Kurosearch Account right after adding, enter or save your user_id and api_key there, and tap the lit check when the Account page shows the complete pair. Or paste the whole credential line into the API key field instead. Use exactly one key per account. The key stays on this device and is sent only to the official API.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Kurosearch search: +tag includes, -tag excludes, ~tag optional (two or more, at least one matches). Sort by Date, Score or Updated and filter by score in advanced search. Supertags group tags locally: search super:<name>, or -super:<name> to exclude them all.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (context) => const _KurosearchSupertagsDialog(),
                  ),
                  icon: const Icon(Icons.label_outline),
                  label: Text(context.tr('Supertags')),
                ),
                TextButton.icon(
                  onPressed: () => urls.launchUrl(
                    Uri.parse(rule34KurosearchHelpUrl),
                    mode: urls.LaunchMode.externalApplication,
                  ),
                  icon: const Icon(Icons.help_outline),
                  label: Text(context.tr('Kurosearch help')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// §688 local Kurosearch supertags editor (help: groups
/// of tags saved between visits, e.g. all your exclude
/// tags in one supertag).
class _KurosearchSupertagsDialog extends StatefulWidget {
  const _KurosearchSupertagsDialog();

  @override
  State<_KurosearchSupertagsDialog> createState() =>
      _KurosearchSupertagsDialogState();
}

class _KurosearchSupertagsDialogState
    extends State<_KurosearchSupertagsDialog> {
  final TextEditingController nameController = TextEditingController();
  final TextEditingController tagsController = TextEditingController();
  Map<String, List<String>> supertags = {};

  @override
  void initState() {
    super.initState();
    KurosearchSupertags.instance.all().then((value) {
      if (mounted) setState(() => supertags = value);
    });
  }

  @override
  void dispose() {
    nameController.dispose();
    tagsController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await KurosearchSupertags.instance.save(
      nameController.text,
      tagsController.text.split(RegExp(r'[\s,]+')),
    );
    nameController.clear();
    tagsController.clear();
    final Map<String, List<String>> value = await KurosearchSupertags.instance
        .all();
    if (mounted) setState(() => supertags = value);
  }

  @override
  Widget build(BuildContext context) {
    final List<String> names = supertags.keys.toList()..sort();
    return AlertDialog(
      title: Text(context.tr('Supertags')),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr(
                  'A supertag groups tags under one name, saved on this device. Search super:<name> to use it, -super:<name> to exclude every tag in it.',
                ),
              ),
              for (final String name in names)
                ListTile(
                  dense: true,
                  title: Text('super:$name (${supertags[name]!.length})'),
                  subtitle: Text(supertags[name]!.join(' ')),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      await KurosearchSupertags.instance.remove(name);
                      final Map<String, List<String>> value =
                          await KurosearchSupertags.instance.all();
                      if (mounted) setState(() => supertags = value);
                    },
                  ),
                  onTap: () => setState(() {
                    nameController.text = name;
                    tagsController.text = supertags[name]!.join(' ');
                  }),
                ),
              TextField(
                controller: nameController,
                decoration: InputDecoration(
                  labelText: context.tr('Supertag name'),
                ),
              ),
              TextField(
                controller: tagsController,
                decoration: InputDecoration(
                  labelText: context.tr('Tags, separated by spaces'),
                  helperText: '+tag -tag ~tag',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Close')),
        ),
        FilledButton(onPressed: _save, child: Text(context.tr('Save'))),
      ],
    );
  }
}

class _FursuitDbAddInfoCard extends StatelessWidget {
  const _FursuitDbAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          context.tr(
            'db.fursuit.me is guest-only and read-only in the app: browse and search fursuits (multi-photo suits open as parent + child photos), with no account, API key, favorites or votes.',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }
}

class _TailspaceAddInfoCard extends StatelessWidget {
  const _TailspaceAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: EdgeInsets.all(12),
        child: Text(
          context.tr(
            'Custom Host only: Tailspace is not a preset or a recommended source. Adding it is your decision and responsibility. Guest reads public comics and posts; Sign in connects the website session after adding for your personal feed and saved comics. No password or API key is entered in the app.',
          ),
        ),
      ),
    );
  }
}

class _FurPicAddInfoCard extends StatelessWidget {
  const _FurPicAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: EdgeInsets.all(12),
        child: Text(
          context.tr(
            'Custom Host only: FurPic is not a preset or a recommended source. Adding it is your decision and responsibility, including checking its current terms. It is guest-only and read-only in the app: browse drawings and photos, no account.',
          ),
        ),
      ),
    );
  }
}

/// §1038: HentaiDB is guest only (§996/§1009) — say so
/// in Add/Edit instead of offering a sign-in that
/// cannot exist.
/// §1042 (Okami 2026-12-25 20:38 CST): VerComicsPorno
/// and VerMangaPorno really have no sign-in; guest is
/// the complete setup and Bookmarks save works.
class _VerGuestAddInfoCard extends StatelessWidget {
  const _VerGuestAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          context.tr(
            'This source is guest-only: the site has no sign-in, so there is no account, password, API key or website session. Guest browsing is the complete setup; save works with Bookmarks.',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }
}

class _HentaiDbAddInfoCard extends StatelessWidget {
  const _HentaiDbAddInfoCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          context.tr(
            'HentaiDB has no sign-in on the site, so it is guest-only here: no account, password, API key or website session to add. Guest browsing is the complete setup; save works with Bookmarks.',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }
}
