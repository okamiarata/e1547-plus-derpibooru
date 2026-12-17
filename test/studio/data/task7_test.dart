import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    '§176 catalog: every named platform + existing section, manual only',
    () {
      expect(commissionPlatforms.map((p) => p.name), [
        'VGen',
        'YCH.art',
        'YCH.Commishes',
        'Artist Alley',
        'Commiss.io',
        'Ko-fi',
        'Commissions.gg',
        'Patreon',
        'FurForge',
        'FurYCH',
        'werewolves.art',
        'The Dealers Den',
        'Behance',
        'Unvale',
        // §204 additions.
        'Etsy',
        'Instagram',
        'Gumroad',
        'ArtStation',
        'Artconomy',
        'Itaku',
        'Picarto Commissions',
        'Picarto Shop',
        'Picarto Artwork',
        'BOOTH',
        'Tailspace',
        'DeviantArt',
        'Pixiv',
        'Pixiv Requests',
        'Derpibooru Commission Directory',
        'FurAffinity /commissions',
        'anthro.art commission badge',
        'Fursuit builders (getfursu.it)',
      ]);
      expect(
        commissionPlatforms.map((p) => p.id).toSet(),
        hasLength(commissionPlatforms.length),
      );
      for (final CommissionPlatform platform in commissionPlatforms) {
        expect(platform.url, startsWith('https://'), reason: platform.name);
        expect(isValidExternalWorkUrl(platform.url), isTrue);
      }
      // Gallery candidates stay Custom Hosts only, exactly the
      // eight already supported that way plus Tailspace (§204).
      expect(
        commissionPlatforms
            .where((p) => p.galleryCustomHost)
            .map((p) => p.name),
        [
          'VGen',
          'YCH.art',
          'YCH.Commishes',
          'Artist Alley',
          'Commiss.io',
          'Commissions.gg',
          'FurForge',
          'FurYCH',
          'Tailspace',
        ],
      );
      // §204: BOOTH, Tailspace, DeviantArt and Pixiv are
      // existing sources; the other additions are platforms.
      for (final String id in ['booth', 'tailspace', 'deviantart', 'pixiv']) {
        expect(
          commissionPlatformById(id)!.group,
          CommissionPlatformGroup.existing,
          reason: id,
        );
      }
      for (final String id in [
        'etsy',
        'instagram',
        'gumroad',
        'artstation',
        'artconomy',
        'itaku',
      ]) {
        expect(
          commissionPlatformById(id)!.group,
          CommissionPlatformGroup.platforms,
          reason: id,
        );
        if (id != 'itaku') {
          expect(
            commissionPlatformById(id)!.note,
            contains('not a Gallery source'),
            reason: id,
          );
        }
      }
      expect(commissionPlatformLabel('etsy'), 'Etsy');
      expect(commissionPlatformLabel('booth'), 'BOOTH');
      // No preset/recommendation was added for any of them, and
      // the manual-only platforms are not Gallery presets either.
      const List<String> noPresetHosts = [
        'vgen.co',
        'ych.art',
        'ych.commishes.com',
        'artistalley.org',
        'commiss.io',
        'ko-fi.com',
        'commissions.gg',
        'patreon.com',
        'furforge.com',
        'furych.com',
        'werewolves.art',
        'thedealersden.com',
        'behance.net',
        'unvale.io',
        // §204 manual-only additions are not Gallery presets.
        'etsy.com',
        'instagram.com',
        'gumroad.com',
        'artstation.com',
        'artconomy.com',
        'tailspace.com',
      ];
      for (final String host in noPresetHosts) {
        expect(
          sourcePresets.any((preset) => preset.host.contains(host)),
          isFalse,
          reason: host,
        );
      }
      // Honest Patreon/Ko-fi limits, in the entry itself.
      expect(
        commissionPlatformById('patreon')!.note,
        contains('only your own campaign'),
      );
      expect(commissionPlatformById('patreon')!.note, contains('no secret'));
      expect(commissionPlatformById('ko-fi')!.note, contains('backend'));
      expect(commissionPlatformLabel('vgen'), 'VGen');
      expect(commissionPlatformLabel('unknown-x'), 'unknown-x');
      expect(isValidExternalWorkUrl(''), isTrue);
      expect(isValidExternalWorkUrl('not a url'), isFalse);
      expect(isValidExternalWorkUrl('ftp://example.com/x'), isFalse);
    },
  );

  test('§176 work platform/link round-trips on schema v40', () async {
    final AppDatabase db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    expect(db.schemaVersion, greaterThanOrEqualTo(49));
    final StudioRepository repo = StudioRepository(database: db);
    final int id = await repo.insertWork(
      StudioWork(
        title: 'YCH slot',
        platform: 'ych-art',
        externalUrl: 'https://ych.art/auction/1',
      ),
    );
    StudioWork work = (await repo.getWork(id))!;
    expect(work.platform, 'ych-art');
    expect(work.externalUrl, 'https://ych.art/auction/1');
    await repo.updateWork(
      work.copyWith(platform: 'ko-fi', externalUrl: 'https://ko-fi.com/x'),
    );
    work = (await repo.getWork(id))!;
    expect(work.platform, 'ko-fi');
    expect(work.externalUrl, 'https://ko-fi.com/x');
    // A plain manual request keeps empty platform/link.
    final int plainId = await repo.insertWork(StudioWork(title: 'Plain'));
    final StudioWork plain = (await repo.getWork(plainId))!;
    expect(plain.platform, '');
    expect(plain.externalUrl, '');
  });
}
