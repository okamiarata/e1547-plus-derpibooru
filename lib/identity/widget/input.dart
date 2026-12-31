import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class HostFormField extends StatefulWidget {
  const HostFormField({
    super.key,
    required this.controller,
    this.readOnly = false,
  });

  final TextEditingController controller;
  final bool readOnly;

  @override
  State<HostFormField> createState() => _HostFormFieldState();
}

class _HostFormFieldState extends State<HostFormField> {
  late final TextEditingController controller = TextEditingController(
    text: widget.controller.text,
  );
  final FocusNode focusNode = FocusNode();
  final GlobalKey<TooltipState> tooltipKey = GlobalKey<TooltipState>();
  bool isHttps = true;

  final String http = 'http://';
  final String https = 'https://';

  @override
  void initState() {
    super.initState();
    controller.addListener(_updateController);
    focusNode.addListener(_showReadOnlyHint);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _updateController();
    });
  }

  void _showReadOnlyHint() {
    if (!widget.readOnly) return;
    if (focusNode.hasFocus) {
      tooltipKey.currentState?.ensureTooltipVisible();
    } else {
      Tooltip.dismissAllToolTips();
    }
  }

  void _updateController() {
    if (controller.text.startsWith(http)) {
      setState(() => isHttps = false);
      controller.text = controller.text.replaceFirst(http, '');
    } else if (controller.text.startsWith(https)) {
      setState(() => isHttps = true);
      controller.text = controller.text.replaceFirst(https, '');
    }
    widget.controller.text = '${isHttps ? https : http}${controller.text}';
  }

  @override
  void dispose() {
    controller.removeListener(_updateController);
    focusNode.removeListener(_showReadOnlyHint);
    focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget field = TextFormField(
      controller: controller,
      focusNode: focusNode,
      readOnly: widget.readOnly,
      decoration: InputDecoration(
        labelText: 'Site',
        border: const OutlineInputBorder(),
        prefixIcon: const Icon(Icons.public),
        prefixText: isHttps ? 'https://' : 'http://',
      ),
      inputFormatters: [FilteringTextInputFormatter.deny(' ')],
      autofillHints: const [AutofillHints.url],
      textInputAction: TextInputAction.next,
      validator: (value) {
        if (value!.trim().isEmpty) {
          return 'You must provide a host URL.';
        }
        try {
          if (isHttps) {
            value = 'https://$value';
          } else {
            value = 'http://$value';
          }
          Uri.parse(value);
        } on FormatException {
          return 'Invalid host URL';
        }
        return null;
      },
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: widget.readOnly
          ? Tooltip(
              key: tooltipKey,
              triggerMode: TooltipTriggerMode.manual,
              verticalOffset: 44,
              message:
                  'Site can\'t be changed. '
                  'Add a new account to use a different one.',
              child: field,
            )
          : field,
    );
  }
}

class UsernameFormField extends StatelessWidget {
  const UsernameFormField({
    super.key,
    required this.controller,
    this.labelText = 'Username',
    this.helperText,
    this.optional = false,
  });

  final TextEditingController controller;
  final String labelText;
  final String? helperText;

  /// Rule34 (§211, §254): user_id may stay empty when
  /// signing in on Kurosearch Account right after adding.
  final bool optional;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: TextFormField(
        controller: controller,
        autocorrect: false,
        decoration: InputDecoration(
          labelText: labelText,
          helperText: helperText,
          helperMaxLines: 3,
          border: const OutlineInputBorder(),
          prefixIcon: const Icon(Icons.person_outline),
        ),
        inputFormatters: [FilteringTextInputFormatter.deny(' ')],
        autofillHints: const [AutofillHints.username],
        textInputAction: TextInputAction.next,
        validator: (value) {
          if (!optional && value!.trim().isEmpty) {
            return 'You must provide a ${labelText.toLowerCase()}.';
          }
          return null;
        },
      ),
    );
  }
}

class ApikeyFormField extends StatefulWidget {
  const ApikeyFormField({
    super.key,
    required this.controller,
    this.canOmit = false,
    this.philomena = false,
    this.bluesky = false,
    this.soFurry = false,
    this.rule34 = false,
    this.komga = false,
    this.inkbunny = false,
    this.weasyl = false,
    this.e621Like = false,
    this.customLabel,
    this.customHelper,
  });

  final TextEditingController controller;
  final bool canOmit;

  /// Whether the host is a Philomena host (Derpibooru, Furbooru,
  /// Ponybooru). Their API keys have a different shape than e621's
  /// (see the validator below), so they need their own check.
  final bool philomena;

  /// Whether the host is Bluesky: the field is an app password
  /// (grouped lowercase/digits, e.g. `xxxx-xxxx-xxxx-xxxx`), not
  /// an API key — only non-empty is checked, never a strict shape.
  final bool bluesky;

  /// Whether the host is SoFurry: the field is a Personal
  /// Access Token the user created in their own account
  /// settings — only non-empty is checked.
  final bool soFurry;

  /// Whether the host is Rule34 (§211, §254): the field may
  /// stay empty (Kurosearch Account sign-in next) or
  /// carry the whole `&api_key=...&user_id=...` line pasted
  /// entered in Kurosearch Account — no strict key shape.
  final bool rule34;

  /// Komga (§289): the user's own API key from their
  /// server (Account → API keys) — only non-empty checked.
  final bool komga;

  /// Inkbunny (§758): the account password. There is no
  /// API key (referral codes are invites); sign-in needs
  /// "Enable API Access" in Account Settings, the password
  /// goes once to api_login.php and only the sid is
  /// stored. Only non-empty is checked here.
  final bool inkbunny;

  /// Weasyl (§343): own API key from
  /// weasyl.com/control/apikeys — likewise not e621
  /// shaped; only non-empty checked, Weasyl validates.
  final bool weasyl;

  /// e621/e926/blep.art (§343 sweep): the only hosts
  /// whose API key really is the 24/32 alphanumeric
  /// shape. Every other source reaching this field
  /// without a reliable known format is only checked
  /// non-empty — the source itself validates at
  /// save/use with an honest error, never a guessed
  /// length/alphabet block.
  final bool e621Like;

  /// §354 Dev Tools source: field label/helper come from
  /// the spec's auth mode (API key vs PAT); only
  /// non-empty is checked, the source validates.
  final String? customLabel;
  final String? customHelper;

  @override
  State<ApikeyFormField> createState() => _ApikeyFormFieldState();
}

class _ApikeyFormFieldState extends State<ApikeyFormField> {
  final String apiKeyExample = '1ca1d165e973d7f8d35b7deb7a2ae54c';
  // Fake example, same shape as a real Derpibooru key: 20 characters
  // of URL-safe Base64 (letters, digits, - and _).
  final String philomenaApiKeyExample = 'Ab3dEf6hIj9kLm2nOp4q';
  bool obscurePassword = true;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: TextFormField(
        autocorrect: false,
        controller: widget.controller,
        decoration: InputDecoration(
          labelText:
              widget.customLabel ??
              (widget.bluesky
                  ? 'App password'
                  : widget.soFurry
                  ? 'Personal Access Token'
                  : widget.inkbunny
                  ? 'Password'
                  : 'API key'),
          helperText:
              widget.customHelper ??
              (widget.bluesky
                  ? 'Create one in Bluesky Settings → App passwords. '
                        'Never use your main password here.'
                  : widget.soFurry
                  ? 'Create one in SoFurry Settings → Personal '
                        'Access Tokens. Never use your main password here.'
                  : widget.komga
                  ? 'Create one in Komga → Account → API keys. '
                        'Never use your account password here.'
                  : widget.inkbunny
                  ? 'Your Inkbunny account password. Enable API '
                        'Access in Account Settings first; there '
                        'is no API key. The password is sent '
                        'once to sign in and never stored — '
                        'only the session id is kept.'
                  : widget.weasyl
                  ? 'Create one at weasyl.com/control/apikeys. '
                        'Never use your account password here.'
                  : widget.rule34
                  ? 'Optional: leave empty to sign in on '
                        'Kurosearch Account right after adding, '
                        'or paste the whole '
                        '&api_key=...&user_id=... line.'
                  : null),
          helperMaxLines: 3,
          border: const OutlineInputBorder(),
          prefixIcon: const Icon(Icons.key),
          suffixIcon: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: obscurePassword ? 'Show' : 'Hide',
                  icon: Icon(
                    obscurePassword ? Icons.visibility_off : Icons.visibility,
                  ),
                  onPressed: () =>
                      setState(() => obscurePassword = !obscurePassword),
                ),
              ],
            ),
          ),
        ),
        obscureText: obscurePassword,
        inputFormatters: [
          // §758: an Inkbunny password may contain spaces.
          if (!widget.inkbunny) FilteringTextInputFormatter.deny(' '),
          if (widget.canOmit) OmittedPasswordTextInputFormatter(),
        ],
        autofillHints: const [AutofillHints.password],
        textInputAction: TextInputAction.done,
        validator: (value) {
          if (widget.rule34) {
            // Empty = website sign-in next; a pasted line or
            // bare key is accepted as-is (§211).
            return null;
          }
          if (value!.isEmpty) {
            if (widget.bluesky) {
              return 'You must provide an app password.';
            }
            if (widget.soFurry) {
              return 'You must provide a Personal Access Token.';
            }
            if (widget.inkbunny) {
              return 'You must provide your Inkbunny password.';
            }
            return 'You must provide an API key.\n'
                'e.g. $apiKeyExample';
          }

          if (widget.canOmit &&
              value == OmittedPasswordTextInputFormatter.passwordOmitted) {
            return null;
          }

          if (widget.inkbunny) {
            // §758: any non-empty password; Inkbunny itself
            // validates it at api_login.php.
            return null;
          }
          if (widget.soFurry ||
              widget.komga ||
              widget.weasyl ||
              widget.customLabel != null) {
            if (value.trim().length < 4) {
              return 'That key looks too short.';
            }
            return null;
          }

          if (widget.bluesky) {
            // App passwords are grouped lowercase/digits with
            // dashes; do not over-validate a credential the server
            // is the authority on.
            if (value.trim().length < 4) {
              return 'That app password looks too short.';
            }
            return null;
          }

          if (widget.philomena) {
            // Philomena's API key is generated as 15 random bytes,
            // Base64 URL-safe encoded (`put_api_key` in Philomena's
            // `lib/philomena/users/user.ex`): exactly 20 characters
            // of {A..z}, {0..9}, `-` and `_`. e621's 24-or-32
            // alphanumeric check below rejects it, which is why a
            // correct Philomena key could not be entered at all.
            if (!RegExp(r'^[A-Za-z\d_-]{20}$').hasMatch(value)) {
              return 'Philomena API key is a 20-character sequence of '
                  '{A..z}, {0..9}, - and _\n'
                  'e.g. $philomenaApiKeyExample';
            }
            return null;
          }

          if (widget.e621Like) {
            if (!RegExp(r'^[A-z\d]{24,32}$').hasMatch(value)) {
              return 'API key is a 24 or 32-character sequence of {A..z} and {0..9}\n'
                  'e.g. $apiKeyExample';
            }
            return null;
          }

          // §343 sweep: no reliable format for this source;
          // do not block on length/alphabet.
          if (value.trim().length < 4) {
            return 'That key looks too short.';
          }
          return null;
        },
      ),
    );
  }
}

/// Optional masked field for the user's own SoFurry OAuth
/// client secret. Stored only on this device with the OAuth
/// session; never embedded, logged or shared. Blank means no
/// secret is sent (PAT mode remains available separately).
class SoFurryClientSecretFormField extends StatefulWidget {
  const SoFurryClientSecretFormField({
    super.key,
    required this.controller,
    this.canOmit = false,
  });

  final TextEditingController controller;
  final bool canOmit;

  @override
  State<SoFurryClientSecretFormField> createState() =>
      _SoFurryClientSecretFormFieldState();
}

class _SoFurryClientSecretFormFieldState
    extends State<SoFurryClientSecretFormField> {
  bool obscure = true;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: TextFormField(
        autocorrect: false,
        controller: widget.controller,
        decoration: InputDecoration(
          labelText: 'OAuth client secret (optional)',
          helperText:
              'Your own SoFurry application secret. Stored only '
              'on this device; never share it.',
          helperMaxLines: 3,
          border: const OutlineInputBorder(),
          prefixIcon: const Icon(Icons.key_outlined),
          suffixIcon: IconButton(
            tooltip: obscure ? 'Show' : 'Hide',
            icon: Icon(obscure ? Icons.visibility_off : Icons.visibility),
            onPressed: () => setState(() => obscure = !obscure),
          ),
        ),
        obscureText: obscure,
        inputFormatters: [
          FilteringTextInputFormatter.deny(' '),
          if (widget.canOmit) OmittedPasswordTextInputFormatter(),
        ],
        autofillHints: const [AutofillHints.password],
        textInputAction: TextInputAction.done,
      ),
    );
  }
}

/// §1287 masked Tumblr app credential (Consumer Key or
/// Secret Key). Stored only on this device; never logged.
class TumblrOAuthCredentialFormField extends StatefulWidget {
  const TumblrOAuthCredentialFormField({
    super.key,
    required this.controller,
    required this.labelText,
    this.canOmit = false,
  });
  final TextEditingController controller;
  final String labelText;
  final bool canOmit;
  @override
  State<TumblrOAuthCredentialFormField> createState() =>
      _TumblrOAuthCredentialFormFieldState();
}

class _TumblrOAuthCredentialFormFieldState
    extends State<TumblrOAuthCredentialFormField> {
  bool obscure = true;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: TextFormField(
        autocorrect: false,
        controller: widget.controller,
        decoration: InputDecoration(
          labelText: widget.labelText,
          helperText:
              'From your registered FluffyHoofs app on Tumblr. '
              'Stored only on this device; never share it.',
          helperMaxLines: 3,
          border: const OutlineInputBorder(),
          prefixIcon: const Icon(Icons.key_outlined),
          suffixIcon: IconButton(
            tooltip: obscure ? 'Show' : 'Hide',
            icon: Icon(obscure ? Icons.visibility_off : Icons.visibility),
            onPressed: () => setState(() => obscure = !obscure),
          ),
        ),
        obscureText: obscure,
        inputFormatters: [
          FilteringTextInputFormatter.deny(' '),
          if (widget.canOmit) OmittedPasswordTextInputFormatter(),
        ],
        autofillHints: const [AutofillHints.password],
        textInputAction: TextInputAction.done,
      ),
    );
  }
}

class OmittedPasswordTextInputFormatter extends TextInputFormatter {
  static final String passwordOmitted = '-' * 24;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (oldValue.text == passwordOmitted) {
      if (newValue.text.contains(passwordOmitted)) {
        newValue = newValue.copyWith(
          text: newValue.text.replaceAll(passwordOmitted, ''),
        );
      } else {
        newValue = newValue.copyWith(text: '');
      }
      newValue = newValue.copyWith(
        selection: TextSelection.collapsed(offset: newValue.text.length),
      );
    }
    return newValue;
  }
}
