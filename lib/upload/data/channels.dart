import 'dart:convert';

/// §646 Telegram channel and Discord webhook as Submit
/// destinations (Okami, 2026-12-16). Secrets (bot token,
/// webhook URL) live only in the app: they are typed in
/// the panel, never asked for in chat, never embedded,
/// and never written into the draft JSON — the draft
/// keeps only the non-secret destination and whether a
/// secret was configured. Nothing is sent without that
/// configuration, and no send route is claimed here.
class ChannelDestinationDetails {
  const ChannelDestinationDetails({
    this.telegramEnabled = false,
    this.telegramChannel = '',
    this.telegramCaption = '',
    this.telegramHashtags = '',
    this.telegramSecretConfigured = false,
    this.discordEnabled = false,
    this.discordChannel = '',
    this.discordMessage = '',
    this.discordSecretConfigured = false,
  });

  final bool telegramEnabled;

  /// Channel @username or t.me link (not a secret).
  final String telegramChannel;
  final String telegramCaption;

  /// Hashtags for the caption, `#art #furry` style.
  final String telegramHashtags;

  /// A bot token was typed in the app (the token itself
  /// is never stored in the draft).
  final bool telegramSecretConfigured;

  final bool discordEnabled;

  /// Server/channel label as written (not a secret; the
  /// webhook URL itself is the secret).
  final String discordChannel;
  final String discordMessage;
  final bool discordSecretConfigured;

  bool get anyEnabled => telegramEnabled || discordEnabled;

  List<String> get telegramHashtagList => [
    for (final String raw in telegramHashtags.split(RegExp(r'[\s,]+')))
      if (raw.trim().isNotEmpty)
        raw.trim().startsWith('#') ? raw.trim() : '#${raw.trim()}',
  ];

  /// Why a Telegram channel value would be rejected.
  static String? validateTelegramChannel(String raw) {
    final String value = raw.trim();
    if (value.isEmpty) return 'Telegram channel is required.';
    if (RegExp(r'^@[A-Za-z0-9_]{5,}$').hasMatch(value)) return null;
    final Uri? uri = Uri.tryParse(value);
    if (uri != null &&
        (uri.host == 't.me' || uri.host == 'telegram.me') &&
        uri.pathSegments.isNotEmpty) {
      return null;
    }
    return 'Telegram channel must be @username or a '
        't.me link.';
  }

  /// Why a Discord webhook URL would be rejected. The
  /// URL is a secret: it is validated in the app and
  /// never stored in the draft or shown back.
  static String? validateDiscordWebhookUrl(String raw) {
    final Uri? uri = Uri.tryParse(raw.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        !(uri.host == 'discord.com' ||
            uri.host == 'discordapp.com' ||
            uri.host.endsWith('.discord.com')) ||
        !uri.path.startsWith('/api/webhooks/')) {
      return 'Discord destination needs a webhook URL '
          'from the channel settings (typed only in the '
          'app, never in chat).';
    }
    return null;
  }

  List<String> problemsFor({
    bool telegramSecretTyped = false,
    bool discordSecretTyped = false,
  }) => [
    if (telegramEnabled)
      if (validateTelegramChannel(telegramChannel)
          case final String channelProblem)
        channelProblem,
    if (telegramEnabled && !telegramSecretTyped && !telegramSecretConfigured)
      'Telegram channel needs its bot token typed in '
          'the app before anything can be sent — never '
          'send it in chat.',
    if (discordEnabled && !discordSecretTyped && !discordSecretConfigured)
      'Discord channel needs its webhook URL typed in '
          'the app before anything can be sent — never '
          'send it in chat.',
    if (anyEnabled)
      'Telegram/Discord sending is prepared only: '
          'nothing is sent from here until the '
          'destination is configured in the app and a '
          'send route is wired and proven.',
  ];

  List<String> get problems => problemsFor();

  ChannelDestinationDetails copyWith({
    bool? telegramEnabled,
    String? telegramChannel,
    String? telegramCaption,
    String? telegramHashtags,
    bool? telegramSecretConfigured,
    bool? discordEnabled,
    String? discordChannel,
    String? discordMessage,
    bool? discordSecretConfigured,
  }) => ChannelDestinationDetails(
    telegramEnabled: telegramEnabled ?? this.telegramEnabled,
    telegramChannel: telegramChannel ?? this.telegramChannel,
    telegramCaption: telegramCaption ?? this.telegramCaption,
    telegramHashtags: telegramHashtags ?? this.telegramHashtags,
    telegramSecretConfigured:
        telegramSecretConfigured ?? this.telegramSecretConfigured,
    discordEnabled: discordEnabled ?? this.discordEnabled,
    discordChannel: discordChannel ?? this.discordChannel,
    discordMessage: discordMessage ?? this.discordMessage,
    discordSecretConfigured:
        discordSecretConfigured ?? this.discordSecretConfigured,
  );

  /// Non-secret fields only, by design.
  Map<String, dynamic> toJson() => {
    'telegram_enabled': telegramEnabled,
    'telegram_channel': telegramChannel,
    'telegram_caption': telegramCaption,
    'telegram_hashtags': telegramHashtags,
    'telegram_secret_configured': telegramSecretConfigured,
    'discord_enabled': discordEnabled,
    'discord_channel': discordChannel,
    'discord_message': discordMessage,
    'discord_secret_configured': discordSecretConfigured,
  };

  factory ChannelDestinationDetails.fromJson(Map<String, dynamic> json) =>
      ChannelDestinationDetails(
        telegramEnabled: json['telegram_enabled'] as bool? ?? false,
        telegramChannel: json['telegram_channel'] as String? ?? '',
        telegramCaption: json['telegram_caption'] as String? ?? '',
        telegramHashtags: json['telegram_hashtags'] as String? ?? '',
        telegramSecretConfigured:
            json['telegram_secret_configured'] as bool? ?? false,
        discordEnabled: json['discord_enabled'] as bool? ?? false,
        discordChannel: json['discord_channel'] as String? ?? '',
        discordMessage: json['discord_message'] as String? ?? '',
        discordSecretConfigured:
            json['discord_secret_configured'] as bool? ?? false,
      );

  String toJsonString() => jsonEncode(toJson());

  static ChannelDestinationDetails? fromJsonString(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return ChannelDestinationDetails.fromJson(
          decoded.cast<String, dynamic>(),
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}
