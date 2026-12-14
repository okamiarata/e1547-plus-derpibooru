import 'dart:convert';
import 'dart:typed_data';

import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §319 (Okami 2026-12-13): imported songs showed the
/// generic note while Android's picker showed their
/// embedded cover. The parser must read album art from
/// ID3 APIC, FLAC PICTURE, MP4 covr and Ogg picture
/// comments, and stay quiet (null) without art.
void main() {
  final Uint8List jpeg = Uint8List.fromList([
    0xFF,
    0xD8,
    0xFF,
    0xE0,
    1,
    2,
    3,
    4,
    5,
    6,
    0xFF,
    0xD9,
  ]);

  Uint8List u32be(int v) => Uint8List.fromList([
    (v >> 24) & 255,
    (v >> 16) & 255,
    (v >> 8) & 255,
    v & 255,
  ]);

  Uint8List flacPicture() {
    final BytesBuilder b = BytesBuilder()
      ..add(u32be(3))
      ..add(u32be(10))
      ..add(latin1.encode('image/jpeg'))
      ..add(u32be(0))
      ..add(u32be(1))
      ..add(u32be(1))
      ..add(u32be(24))
      ..add(u32be(0))
      ..add(u32be(jpeg.length))
      ..add(jpeg);
    return b.toBytes();
  }

  test('ID3v2 APIC (mp3)', () {
    final BytesBuilder frame = BytesBuilder()
      ..add([0])
      ..add(latin1.encode('image/jpeg'))
      ..add([0, 3, 0])
      ..add(jpeg);
    final Uint8List frameBytes = frame.toBytes();
    final int tagSize = 10 + frameBytes.length;
    final BytesBuilder file = BytesBuilder()
      ..add(latin1.encode('ID3'))
      ..add([3, 0, 0])
      ..add([
        (tagSize >> 21) & 127,
        (tagSize >> 14) & 127,
        (tagSize >> 7) & 127,
        tagSize & 127,
      ])
      ..add(latin1.encode('APIC'))
      ..add(u32be(frameBytes.length))
      ..add([0, 0])
      ..add(frameBytes)
      ..add([0xFF, 0xFB, 0, 0]);
    expect(extractEmbeddedAudioCoverFromBytes(file.toBytes()), jpeg);
  });

  test('FLAC PICTURE block', () {
    final Uint8List picture = flacPicture();
    final BytesBuilder file = BytesBuilder()
      ..add(latin1.encode('fLaC'))
      ..add([
        0x86,
        (picture.length >> 16) & 255,
        (picture.length >> 8) & 255,
        picture.length & 255,
      ])
      ..add(picture);
    expect(extractEmbeddedAudioCoverFromBytes(file.toBytes()), jpeg);
  });

  test('MP4 covr (m4a)', () {
    Uint8List box(String type, List<int> body) {
      final BytesBuilder b = BytesBuilder()
        ..add(u32be(body.length + 8))
        ..add(latin1.encode(type))
        ..add(body);
      return b.toBytes();
    }

    final Uint8List data = box('data', [0, 0, 0, 13, 0, 0, 0, 0, ...jpeg]);
    final Uint8List covr = box('covr', data);
    final Uint8List ilst = box('ilst', covr);
    final Uint8List meta = box('meta', [0, 0, 0, 0, ...ilst]);
    final Uint8List udta = box('udta', meta);
    final Uint8List moov = box('moov', udta);
    final Uint8List ftyp = box('ftyp', latin1.encode('M4A '));
    final BytesBuilder file = BytesBuilder()
      ..add(ftyp)
      ..add(moov);
    expect(extractEmbeddedAudioCoverFromBytes(file.toBytes()), jpeg);
  });

  test('Ogg METADATA_BLOCK_PICTURE (opus/vorbis)', () {
    final String encoded = base64Encode(flacPicture());
    final BytesBuilder file = BytesBuilder()
      ..add(latin1.encode('OggS'))
      ..add(List.filled(23, 0))
      ..add(latin1.encode('OpusTags'))
      ..add(latin1.encode('METADATA_BLOCK_PICTURE=$encoded'))
      ..add([0, 0, 0]);
    expect(extractEmbeddedAudioCoverFromBytes(file.toBytes()), jpeg);
  });

  test('no art stays null, extension by magic', () {
    expect(
      extractEmbeddedAudioCoverFromBytes(
        Uint8List.fromList(latin1.encode('fLaC............')),
      ),
      isNull,
    );
    expect(
      extractEmbeddedAudioCoverFromBytes(Uint8List.fromList([1, 2, 3])),
      isNull,
    );
    expect(embeddedCoverExtension(jpeg), 'jpg');
  });

  test('§365 Ogg picture packet split across pages (large art)', () {
    Uint8List u32le(int v) => Uint8List.fromList([
      v & 255,
      (v >> 8) & 255,
      (v >> 16) & 255,
      (v >> 24) & 255,
    ]);
    final Uint8List bigJpeg = Uint8List.fromList([
      0xFF,
      0xD8,
      ...List.filled(600, 7),
      0xFF,
      0xD9,
    ]);
    final BytesBuilder picture = BytesBuilder()
      ..add(u32be(3))
      ..add(u32be(10))
      ..add(latin1.encode('image/jpeg'))
      ..add(u32be(0))
      ..add(u32be(1))
      ..add(u32be(1))
      ..add(u32be(24))
      ..add(u32be(0))
      ..add(u32be(bigJpeg.length))
      ..add(bigJpeg);
    final String field =
        'METADATA_BLOCK_PICTURE=${base64Encode(picture.toBytes())}';
    final BytesBuilder packet = BytesBuilder()
      ..add(latin1.encode('OpusTags'))
      ..add(u32le(0))
      ..add(u32le(1))
      ..add(u32le(field.length))
      ..add(latin1.encode(field));
    final Uint8List packetBytes = packet.toBytes();
    // Split into 40-byte page payloads with 255-lacing style
    // segment tables (each page one segment < 255 would end
    // the packet, so use full 255 segments by padding the
    // split at 255 boundaries instead).
    final BytesBuilder file = BytesBuilder();
    int at = 0;
    while (at < packetBytes.length) {
      final int take = (packetBytes.length - at) > 255
          ? 255
          : packetBytes.length - at;
      file
        ..add(latin1.encode('OggS'))
        ..add(List.filled(22, 0))
        ..add([1, take])
        ..add(packetBytes.sublist(at, at + take));
      at += take;
    }
    expect(extractEmbeddedAudioCoverFromBytes(file.toBytes()), bigJpeg);
  });

  test('§365 ID3v2.2 PIC and unsynchronised APIC', () {
    final BytesBuilder pic = BytesBuilder()
      ..add([0])
      ..add(latin1.encode('JPG'))
      ..add([3, 0])
      ..add(jpeg);
    final Uint8List picBytes = pic.toBytes();
    final int tagSize = 6 + picBytes.length;
    final BytesBuilder v22 = BytesBuilder()
      ..add(latin1.encode('ID3'))
      ..add([2, 0, 0])
      ..add([
        (tagSize >> 21) & 127,
        (tagSize >> 14) & 127,
        (tagSize >> 7) & 127,
        tagSize & 127,
      ])
      ..add(latin1.encode('PIC'))
      ..add([
        (picBytes.length >> 16) & 255,
        (picBytes.length >> 8) & 255,
        picBytes.length & 255,
      ])
      ..add(picBytes);
    expect(extractEmbeddedAudioCoverFromBytes(v22.toBytes()), jpeg);

    // Unsynchronised v2.3: every 0xFF in the body is escaped.
    final BytesBuilder frame = BytesBuilder()
      ..add([0])
      ..add(latin1.encode('image/jpeg'))
      ..add([0, 3, 0])
      ..add(jpeg);
    final BytesBuilder rawBody = BytesBuilder()
      ..add(latin1.encode('APIC'))
      ..add(u32be(frame.length))
      ..add([0, 0])
      ..add(frame.toBytes());
    final BytesBuilder escaped = BytesBuilder();
    for (final int byte in rawBody.toBytes()) {
      escaped.addByte(byte);
      if (byte == 0xFF) escaped.addByte(0);
    }
    final int size = escaped.length;
    final BytesBuilder v23 = BytesBuilder()
      ..add(latin1.encode('ID3'))
      ..add([3, 0, 0x80])
      ..add([
        (size >> 21) & 127,
        (size >> 14) & 127,
        (size >> 7) & 127,
        size & 127,
      ])
      ..add(escaped.toBytes());
    expect(extractEmbeddedAudioCoverFromBytes(v23.toBytes()), jpeg);
  });
}
