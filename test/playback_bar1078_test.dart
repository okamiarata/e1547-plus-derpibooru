import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

// §1078 (Okami, 2026-12-26 11:36-11:37 CST, Anikoto
// PC): «La barra de reproducción sigue sin estar
// sincronizada correctamente con el contenido» —
// «La de arriba dice 00:27 y en la barra de
// reproducción se quedo estancada en 00:23 despues de
// entrar y salir de la pantalla completa». §1067 made
// every bar read its player's real position, so two
// disagreeing bars were reading two players: the
// integrated registry was keyed by exact URL, and the
// playback bar never re-resolved its player after a
// fullscreen surface released it.
void main() {
  test('§1078 URL variants of one episode share one player key', () {
    const String detail = 'https://anikoto.cz/watch/episode-9?lang=sub';
    const String session =
        'https://anikoto.cz/watch/episode-9/?server=megaplay&token=abc';
    expect(integratedPlayerKey(detail), integratedPlayerKey(session));
  });

  test('§1078 params naming a different work still split', () {
    expect(
      integratedPlayerKey('https://www.youtube.com/watch?v=aaa&t=30'),
      isNot(integratedPlayerKey('https://www.youtube.com/watch?v=bbb')),
    );
    expect(
      integratedPlayerKey('https://www.bilibili.com/video/BV1xx?p=1'),
      isNot(integratedPlayerKey('https://www.bilibili.com/video/BV1xx?p=2')),
    );
    expect(
      integratedPlayerKey('https://anikoto.cz/watch/episode-9'),
      isNot(integratedPlayerKey('https://anikoto.cz/watch/episode-10')),
    );
  });

  test('§1078 bar re-resolves player on registry change', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    expect(video, contains('integratedPlayersVersion'));
    expect(video, contains('_desktopIntegratedPlayers[integratedPlayerKey'));
    expect(
      playlist,
      contains('Listenable.merge([session, integratedPlayersVersion])'),
    );
  });
}
