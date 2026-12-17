import 'dart:convert';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter_test/flutter_test.dart';

Identity identity(String host) =>
    Identity(id: 646, host: host, username: 'okamiarata', headers: const {});

void main() {
  group('§646 Sheezy.Art submit', () {
    test('types Journal/Literature/Artwork map to content types', () {
      expect(SheezyPostType.values.map((t) => t.label), [
        'Journal',
        'Literature',
        'Artwork',
      ]);
      expect(SheezyPostType.journal.contentType, UploadContentType.writing);
      expect(SheezyPostType.literature.contentType, UploadContentType.writing);
      expect(SheezyPostType.artwork.contentType, UploadContentType.artwork);
    });

    test('Journal: title/content required, 25000, min 1 tag, G/M/X', () {
      const SheezySubmissionDetails empty = SheezySubmissionDetails();
      expect(empty.problems.join(' '), contains('requires a title'));
      expect(empty.problems.join(' '), contains('requires some content'));
      expect(empty.problems.join(' '), contains('at least 1 custom'));
      expect(SheezyRating.values.map((r) => r.code), ['G', 'M', 'X']);
      expect(SheezyRating.fromUploadRating('explicit'), SheezyRating.explicit);
      expect(
        SheezyRating.fromUploadRating('questionable'),
        SheezyRating.mature,
      );
      expect(SheezyRating.fromUploadRating('safe'), SheezyRating.general);
      final SheezySubmissionDetails long = SheezySubmissionDetails(
        title: 'T',
        content: 'x' * (sheezyJournalContentMax + 1),
        customTags: 'furry',
      );
      expect(long.problems.join(' '), contains('25000'));
      expect(SheezyTagGroup.values.map((g) => g.label), [
        'Accessibility',
        'Gore & Violence',
        'Nudity',
        'Sensitive Topics',
        'Sexual Content',
        'Substances',
      ]);
    });

    test('Literature/Artwork: main file + thumbnail, min 3 tags, '
        'visibility/comments options, limit 5/24h', () {
      const SheezySubmissionDetails lit = SheezySubmissionDetails(
        type: SheezyPostType.literature,
        title: 'Story',
        content: 'text',
        customTags: 'a b',
      );
      expect(lit.minCustomTags, 3);
      expect(lit.problems.join(' '), contains('requires a main file'));
      expect(lit.problems.join(' '), contains('requires a thumbnail'));
      expect(lit.problems.join(' '), contains('at least 3'));
      expect(
        lit
            .problemsFor(mainFileAttached: true, thumbnailAttached: true)
            .join(' '),
        isNot(contains('requires a main file')),
      );
      expect(sheezyVisibilityOptions, [
        'Only me',
        'Everyone',
        'Members',
        'Select people',
      ]);
      expect(sheezyCommentOptions, [
        'Disabled',
        'Followers',
        'Mutuals',
        'Friends',
        'Only me',
        'Everyone',
      ]);
      const SheezySubmissionDetails capped = SheezySubmissionDetails(
        type: SheezyPostType.artwork,
        title: 'Art',
        content: 'desc',
        customTags: 'a b c',
        mainFile: 'art.png',
        thumbnail: 'thumb.png',
        uploadedLast24h: 5,
      );
      expect(capped.uploadLimitReached, isTrue);
      expect(capped.problems.join(' '), contains('5 artworks every 24'));
    });

    test('Artwork formats and description required 300', () {
      for (final String name in [
        'a.png',
        'a.jpg',
        'a.procreate',
        'a.psd',
        'a.mp3',
        'a.mp4',
        'a.swf',
      ]) {
        expect(validateSheezyArtworkFileName(name), isNull, reason: name);
      }
      expect(validateSheezyArtworkFileName('a.zip'), contains('Procreate'));
      const SheezySubmissionDetails noDesc = SheezySubmissionDetails(
        type: SheezyPostType.artwork,
        title: 'Art',
        customTags: 'a b c',
        mainFile: 'a.psd',
        thumbnail: 't.png',
        account: 'okamiarata',
      );
      expect(noDesc.problems.join(' '), contains('requires a description'));
      final SheezySubmissionDetails longDesc = noDesc.copyWith(
        content: 'x' * (sheezyArtworkDescriptionMax + 1),
      );
      expect(longDesc.problems.join(' '), contains('300'));
    });

    test('guard/adaptation/multi honest, draft round trip', () {
      final Identity sheezy = identity('sheezy.art');
      expect(uploadTargetGuard(sheezy).eligible, isFalse);
      expect(uploadTargetGuard(sheezy).reason, contains('HAR'));
      expect(
        uploadMultiBlockReason('sheezy.art', UploadContentType.artwork),
        contains('not wired'),
      );
      const SheezySubmissionDetails details = SheezySubmissionDetails(
        type: SheezyPostType.artwork,
        title: 'Art',
        content: 'desc',
        tagGroups: {SheezyTagGroup.nudity},
        customTags: 'a b c',
        rating: SheezyRating.mature,
        visibility: 'Members',
        comments: 'Friends',
        mainFile: 'a.mp4',
        thumbnail: 't.png',
        account: 'okamiarata',
      );
      final SheezySubmissionDetails? back =
          SheezySubmissionDetails.fromJsonString(details.toJsonString());
      expect(back?.tagGroups, {SheezyTagGroup.nudity});
      expect(back?.visibility, 'Members');
      expect(back?.account, 'okamiarata');
    });
  });

  group('§646 Tumblr base source', () {
    test('host/blog/feed url without OAuth or API key', () {
      expect(isTumblrHost('https://www.tumblr.com'), isTrue);
      expect(isTumblrHost('okamiarata.tumblr.com'), isTrue);
      expect(isTumblrHost('example.com'), isFalse);
      expect(tumblrBlogName('okamiarata'), 'okamiarata');
      expect(
        tumblrBlogName('https://okamiarata.tumblr.com/post/1'),
        'okamiarata',
      );
      expect(
        tumblrBlogFeedUrl('okamiarata'),
        'https://okamiarata.tumblr.com/rss',
      );
      expect(tumblrBlogName('https://example.com/x'), isNull);
    });

    test('prepare only: guard blocked, problems honest, round trip', () {
      final Identity tumblr = identity('www.tumblr.com');
      expect(uploadTargetGuard(tumblr).eligible, isFalse);
      expect(uploadTargetGuard(tumblr).reason, contains('OAuth'));
      const TumblrSubmissionDetails details = TumblrSubmissionDetails(
        blog: 'okamiarata.tumblr.com',
        title: 'Art',
        tags: 'furry, art',
      );
      expect(details.blogName, 'okamiarata');
      expect(details.tagList, ['furry', 'art']);
      expect(details.problems.join(' '), contains('never'));
      expect(
        TumblrSubmissionDetails.fromJsonString(details.toJsonString())?.blog,
        'okamiarata.tumblr.com',
      );
    });
  });

  group('§646 Telegram/Discord destinations', () {
    test('channel validation and secret-free draft', () {
      expect(
        ChannelDestinationDetails.validateTelegramChannel('@okamiart'),
        isNull,
      );
      expect(
        ChannelDestinationDetails.validateTelegramChannel(
          'https://t.me/okamiart',
        ),
        isNull,
      );
      expect(
        ChannelDestinationDetails.validateTelegramChannel('okami'),
        contains('@username'),
      );
      expect(
        ChannelDestinationDetails.validateDiscordWebhookUrl(
          'https://discord.com/api/webhooks/1/abc',
        ),
        isNull,
      );
      expect(
        ChannelDestinationDetails.validateDiscordWebhookUrl(
          'https://example.com/api/webhooks/1/abc',
        ),
        contains('webhook'),
      );
      const ChannelDestinationDetails details = ChannelDestinationDetails(
        telegramEnabled: true,
        telegramChannel: '@okamiart',
        telegramHashtags: 'art furry',
        discordEnabled: true,
        discordChannel: 'server/art',
      );
      expect(details.telegramHashtagList, ['#art', '#furry']);
      expect(details.problems.join(' '), contains('never'));
      expect(
        details
            .problemsFor(telegramSecretTyped: true, discordSecretTyped: true)
            .join(' '),
        isNot(contains('bot token typed')),
      );
      final Map<String, dynamic> json =
          jsonDecode(details.toJsonString()) as Map<String, dynamic>;
      expect(json.keys.any((k) => k.contains('token')), isFalse);
      expect(json.keys.any((k) => k.contains('webhook')), isFalse);
      expect(
        ChannelDestinationDetails.fromJsonString(
          details.toJsonString(),
        )?.telegramChannel,
        '@okamiart',
      );
    });

    test('BOOTH/itch out of Submit with reasons', () {
      expect(uploadTargetGuard(identity('booth.pm')).reason, contains('shop'));
      expect(
        uploadTargetGuard(identity('itch.io')).reason,
        contains('apps/games'),
      );
    });
  });

  group('§646 Newgrounds submit', () {
    test('types and formats, own work only', () {
      expect(NewgroundsPostType.values.map((t) => t.label), [
        'Game',
        'Animation',
        'Audio',
        'Art',
        'Dump',
        'Blog',
      ]);
      expect(
        validateNewgroundsFile(
          type: NewgroundsPostType.game,
          fileName: 'g.swf',
        ),
        isNull,
      );
      expect(
        validateNewgroundsFile(
          type: NewgroundsPostType.game,
          fileName: 'g.zip',
        ),
        isNull,
      );
      expect(
        validateNewgroundsFile(
          type: NewgroundsPostType.animation,
          fileName: 'a.wmv',
        ),
        isNull,
      );
      expect(
        validateNewgroundsFile(
          type: NewgroundsPostType.audio,
          fileName: 'a.ogg',
        ),
        isNull,
      );
      expect(
        validateNewgroundsFile(
          type: NewgroundsPostType.art,
          fileName: 'a.webp',
        ),
        isNull,
      );
      expect(
        validateNewgroundsFile(type: NewgroundsPostType.art, fileName: 'a.psd'),
        contains('webp'),
      );
      const NewgroundsSubmissionDetails notOwn = NewgroundsSubmissionDetails(
        title: 'Art',
        mainFile: 'a.png',
      );
      expect(notOwn.problems.join(' '), contains('own work'));
    });

    test('Game caps, short desc, rating axes, tags 12, schedule tz', () {
      expect(
        validateNewgroundsFile(
          type: NewgroundsPostType.game,
          fileName: 'g.swf',
          fileSizeBytes: 251 * 1024 * 1024,
        ),
        contains('250 MB'),
      );
      expect(
        validateNewgroundsFile(
          type: NewgroundsPostType.game,
          fileName: 'g.zip',
          fileSizeBytes: 4 * 1024 * 1024 * 1024,
        ),
        contains('3 GB'),
      );
      const NewgroundsSubmissionDetails game = NewgroundsSubmissionDetails(
        type: NewgroundsPostType.game,
        title: 'Game',
        mainFile: 'g.zip',
        ownWork: true,
        nudity: NewgroundsRatingAmount.some,
        violence: NewgroundsRatingAmount.lots,
        explicitAudioText: true,
        adultCommentary: true,
        tags: 'a b c d e f g h i j k l m',
        scheduleDate: '2026-12-20',
      );
      expect(game.problems.join(' '), contains('short description'));
      expect(game.problems.join(' '), contains('at most 12 tags'));
      expect(game.problems.join(' '), contains('timezone'));
      final NewgroundsSubmissionDetails? back =
          NewgroundsSubmissionDetails.fromJsonString(
            game
                .copyWith(
                  shortDescription: 'fun',
                  icon: 'icon.png',
                  genre: 'platformer',
                  advanced: 'x',
                  allowEmbedding: true,
                  requireLogin: true,
                  awards: 'daily',
                  projectVars: 'score',
                  scheduleTimezone: 'America/Mexico_City',
                  template: 't',
                  credits: 'me',
                  team: 'us',
                  preview: 'p',
                  api: 'a',
                )
                .toJsonString(),
          );
      expect(back?.violence, NewgroundsRatingAmount.lots);
      expect(back?.scheduleTimezone, 'America/Mexico_City');
      expect(back?.projectVars, 'score');
      expect(
        uploadTargetGuard(identity('www.newgrounds.com')).reason,
        contains('own work only'),
      );
    });
  });
}
