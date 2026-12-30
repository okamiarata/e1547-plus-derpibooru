import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1219 (Okami 2026-12-30): Commiss.io and FurTrack are
/// retired for now — FurTrack until its API access exists.
/// Not offered anywhere; existing user data keeps resolving.
void main() {
  test('retired hosts are not offered, siblings stay', () {
    final List<CustomHostSourceId> offered = offeredCustomHostGallerySources
        .map((source) => source.id)
        .toList();
    expect(offered, isNot(contains(CustomHostSourceId.commissIo)));
    expect(offered, isNot(contains(CustomHostSourceId.furTrack)));
    // Preserved siblings still offered.
    expect(offered, contains(CustomHostSourceId.commissionsGg));
    expect(offered, contains(CustomHostSourceId.artistAlley));
    expect(offered, contains(CustomHostSourceId.vgen));
  });

  test('retired detection covers host and link forms', () {
    expect(isRetiredCustomHostHost('commiss.io'), isTrue);
    expect(isRetiredCustomHostHost('https://commiss.io/someone'), isTrue);
    expect(isRetiredCustomHostHost('https://www.furtrack.com/p/1'), isTrue);
    expect(isRetiredCustomHostHost('commissions.gg'), isFalse);
  });

  test('existing data still resolves (nothing deleted)', () {
    // Registry/adapter recognition stays for saved identities,
    // bookmarks and downloads.
    expect(
      customHostGallerySourceForHost('commiss.io')?.id,
      CustomHostSourceId.commissIo,
    );
    expect(
      customHostGallerySourceForHost('www.furtrack.com')?.id,
      CustomHostSourceId.furTrack,
    );
    // Works tracked on Commiss.io keep their label.
    expect(commissionPlatformLabel('commiss-io'), 'Commiss.io');
  });

  test('catalog and directory seed no longer offer them', () {
    expect(
      commissionPlatforms.map((platform) => platform.id),
      isNot(contains('commiss-io')),
    );
    expect(
      usefulSeedPages372().any((page) => page.url.contains('furtrack.com')),
      isFalse,
    );
  });
}
