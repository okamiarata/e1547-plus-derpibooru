import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1314 amendment BOOTH signed capture reference', () {
    // Okami 2026-12-31 15:20 CST, PC: «Deberia verse asi» —
    // signed BOOTH home: account name + bell/heart/cart in
    // nav, no guest Sign In label, banner Signed in.
    const String signedNav =
        'BOOTH Search Okami Arata English '
        'https://accounts.booth.pm/wish_lists '
        'https://accounts.booth.pm/library '
        'Featured Links';
    const String guestNav =
        'BOOTH Search Sign In About BOOTH Create Shop English '
        'Featured Links';

    test('signed page proves sign-in, guest page does not', () {
      expect(boothPageSignedIn(signedNav), isTrue);
      expect(boothPageSignedIn(guestNav), isFalse);
    });

    test('plaza seed once on parent domain, sisters own domain', () {
      final seeds = pixivFamilySeedCookies(const {
        '_plaza_session_other': 'signed',
        'adult': 't',
        'PHPSESSID': '123_token',
        'FANBOXSESSID': 'fanbox',
        'cf_clearance': 'transport',
      });
      expect(seeds.where((s) => s.name.startsWith('_plaza')), hasLength(1));
      expect(
        seeds.singleWhere((s) => s.name.startsWith('_plaza')).domain,
        '.booth.pm',
      );
      expect(
        seeds.singleWhere((s) => s.name == 'PHPSESSID').domain,
        '.pixiv.net',
      );
      expect(
        seeds.singleWhere((s) => s.name == 'FANBOXSESSID').domain,
        '.fanbox.cc',
      );
      expect(seeds.map((s) => s.name), isNot(contains('cf_clearance')));
    });
  });
}
