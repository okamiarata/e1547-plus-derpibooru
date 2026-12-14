import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

/// §319 embedded album art for locally imported audio.
///
/// Okami's phone showed the embedded cover in the Android
/// picker while Playlist showed the generic note: import
/// never read the tags at all. This is a bounded, pure-Dart
/// extractor for the containers Playlist accepts — ID3v2
/// APIC (MP3, and ID3 chunks in WAV/AIFF), MP4 `covr`
/// (M4A/M4B), FLAC PICTURE blocks and Ogg Vorbis/Opus
/// METADATA_BLOCK_PICTURE comments. It runs in an isolate
/// over at most the head/tail of the file, so a large song
/// never blocks the UI, and every failure is a quiet null:
/// import/backfill continue with the generic icon.
///
/// §365: Ogg picture comments split across Ogg pages are
/// reassembled packet by packet, MP4 `moov` is found by
/// seeking top-level boxes anywhere in a large file, ID3v2.2
/// PIC and unsynchronised ID3 tags are handled, and Android
/// adds a MediaMetadataRetriever fallback (embedded picture
/// or a useful video frame) in the Playlist layer.

/// Largest embedded image accepted (bytes).
const int maxEmbeddedCoverBytes = 16 * 1024 * 1024;

/// Bytes scanned from each end of a large file.
const int _scanBytes = 24 * 1024 * 1024;

/// Extracts embedded cover bytes from the audio file at
/// [path], or null when there is none / it cannot be read.
Future<Uint8List?> extractEmbeddedAudioCover(String path) async {
  try {
    return await Isolate.run(() => _extractFromFile(path));
  } on Object {
    return null;
  }
}

Uint8List? _extractFromFile(String path) {
  final File file = File(path);
  if (!file.existsSync()) return null;
  final int length = file.lengthSync();
  if (length == 0) return null;
  final RandomAccessFile raf = file.openSync();
  try {
    // §365 seek-based passes first: a large MP4/MKV-era file
    // keeps `moov` wherever the muxer put it, an Ogg comment
    // packet can span many pages, and an ID3 tag declares
    // its exact size. None of these need the whole file.
    final Uint8List magic = raf.readSync(length < 16 ? length : 16);
    raf.setPositionSync(0);
    if (_startsWith(magic, 0, 'OggS')) {
      final Uint8List? image = _fromOggFile(raf, length);
      if (image != null) return image;
      raf.setPositionSync(0);
    }
    if (_startsWith(magic, 4, 'ftyp') || _startsWith(magic, 4, 'moov')) {
      final Uint8List? image = _fromMp4File(raf, length);
      if (image != null) return image;
      raf.setPositionSync(0);
    }
    if (_startsWith(magic, 0, 'ID3') && length >= 10) {
      final Uint8List header = raf.readSync(10);
      final int tagSize =
          ((header[6] & 0x7F) << 21) |
          ((header[7] & 0x7F) << 14) |
          ((header[8] & 0x7F) << 7) |
          (header[9] & 0x7F);
      final int want = (10 + tagSize).clamp(0, length);
      if (want <= 64 * 1024 * 1024) {
        raf.setPositionSync(0);
        final Uint8List? image = _fromId3(raf.readSync(want));
        if (image != null) return image;
      }
      raf.setPositionSync(0);
    }
    if (length <= _scanBytes * 2) {
      return extractEmbeddedAudioCoverFromBytes(raf.readSync(length));
    }
    final Uint8List head = raf.readSync(_scanBytes);
    raf.setPositionSync(length - _scanBytes);
    final Uint8List tail = raf.readSync(_scanBytes);
    return extractEmbeddedAudioCoverFromBytes(head) ??
        extractEmbeddedAudioCoverFromBytes(tail);
  } finally {
    raf.closeSync();
  }
}

/// §365 MP4: walk top-level boxes by seeking (mdat can be
/// gigabytes), read only `moov` (bounded) and parse covr.
Uint8List? _fromMp4File(RandomAccessFile raf, int length) {
  int offset = 0;
  while (offset + 8 <= length) {
    raf.setPositionSync(offset);
    final Uint8List header = raf.readSync(16);
    if (header.length < 8) return null;
    int size = _u32be(header, 0);
    final String type = latin1.decode(header.sublist(4, 8));
    int headerSize = 8;
    if (size == 1 && header.length >= 16) {
      size = (_u32be(header, 8) << 32) | _u32be(header, 12);
      headerSize = 16;
    } else if (size == 0) {
      size = length - offset;
    }
    if (size < headerSize) return null;
    if (type == 'moov') {
      final int want = size.clamp(0, 64 * 1024 * 1024);
      raf.setPositionSync(offset);
      return _mp4Boxes(raf.readSync(want), 0, want, 0);
    }
    offset += size;
  }
  return null;
}

/// §365 Ogg: reassemble packets across pages (continued
/// flag + segment lacing) until the Vorbis/Opus comment
/// packet is complete, then read its picture field. Bounded
/// to the first 96 MB / 64 MB packet.
Uint8List? _fromOggFile(RandomAccessFile raf, int length) {
  final BytesBuilder packet = BytesBuilder();
  bool inPacket = false;
  int offset = 0;
  final int limit = length < 96 * 1024 * 1024 ? length : 96 * 1024 * 1024;
  while (offset + 27 <= limit) {
    raf.setPositionSync(offset);
    final Uint8List header = raf.readSync(27);
    if (header.length < 27 || !_startsWith(header, 0, 'OggS')) return null;
    final int segments = header[26];
    final Uint8List table = raf.readSync(segments);
    if (table.length < segments) return null;
    int payload = 0;
    for (final int n in table) {
      payload += n;
    }
    final Uint8List body = raf.readSync(payload);
    if (body.length < payload) return null;
    int at = 0;
    for (final int n in table) {
      if (!inPacket) {
        packet.clear();
        inPacket = true;
      }
      packet.add(body.sublist(at, at + n));
      at += n;
      if (packet.length > 64 * 1024 * 1024) return null;
      if (n < 255) {
        final Uint8List done = packet.takeBytes();
        inPacket = false;
        final Uint8List? image = _oggCommentPicture(done);
        if (image != null) return image;
        // Identification + comment are the first packets;
        // after a few non-comment packets there is no art.
        if (offset > 8 * 1024 * 1024) return null;
      }
    }
    offset += 27 + segments + payload;
  }
  return null;
}

/// Picture from one reassembled Vorbis/Opus comment packet.
Uint8List? _oggCommentPicture(Uint8List packet) {
  int start = -1;
  if (_startsWith(packet, 0, '\x03vorbis')) {
    start = 7;
  } else if (_startsWith(packet, 0, 'OpusTags')) {
    start = 8;
  } else {
    return null;
  }
  int o = start;
  bool fits(int n) => o + n <= packet.length;
  if (!fits(4)) return null;
  final int vendorLength = _u32le(packet, o);
  o += 4 + vendorLength;
  if (!fits(4)) return null;
  final int count = _u32le(packet, o);
  o += 4;
  for (int i = 0; i < count && fits(4); i++) {
    final int fieldLength = _u32le(packet, o);
    o += 4;
    if (!fits(fieldLength)) return null;
    final String field = latin1.decode(
      packet.sublist(o, o + fieldLength),
      allowInvalid: true,
    );
    o += fieldLength;
    final int eq = field.indexOf('=');
    if (eq > 0 &&
        field.substring(0, eq).toUpperCase() == 'METADATA_BLOCK_PICTURE') {
      try {
        final Uint8List decoded = base64Decode(field.substring(eq + 1));
        return _flacPicture(decoded, 0, decoded.length);
      } on Object {
        return null;
      }
    }
  }
  return null;
}

/// Parser over raw bytes (test seam). Format is detected
/// from magic bytes, not the extension, so a misnamed file
/// still yields its art.
Uint8List? extractEmbeddedAudioCoverFromBytes(Uint8List bytes) {
  if (bytes.length < 12) return null;
  return _fromFlac(bytes) ??
      _fromMp4(bytes) ??
      _fromOgg(bytes) ??
      _fromId3(bytes);
}

bool _startsWith(Uint8List b, int offset, String ascii) {
  if (offset + ascii.length > b.length) return false;
  for (int i = 0; i < ascii.length; i++) {
    if (b[offset + i] != ascii.codeUnitAt(i)) return false;
  }
  return true;
}

int _u32be(Uint8List b, int o) =>
    (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

int _u32le(Uint8List b, int o) =>
    b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);

Uint8List? _imageSlice(Uint8List b, int start, int length) {
  if (length <= 0 || length > maxEmbeddedCoverBytes) return null;
  if (start < 0 || start + length > b.length) return null;
  final Uint8List image = Uint8List.sublistView(b, start, start + length);
  return _looksLikeImage(image) ? Uint8List.fromList(image) : null;
}

bool _looksLikeImage(Uint8List b) {
  if (b.length < 8) return false;
  // JPEG, PNG, GIF, WebP, BMP.
  if (b[0] == 0xFF && b[1] == 0xD8) return true;
  if (_startsWith(b, 0, '\x89PNG')) return true;
  if (_startsWith(b, 0, 'GIF8')) return true;
  if (_startsWith(b, 0, 'RIFF') && _startsWith(b, 8, 'WEBP')) return true;
  if (_startsWith(b, 0, 'BM')) return true;
  return false;
}

/// File extension for extracted cover [bytes] by magic.
String embeddedCoverExtension(Uint8List bytes) {
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
    return 'jpg';
  }
  if (_startsWith(bytes, 0, '\x89PNG')) return 'png';
  if (_startsWith(bytes, 0, 'GIF8')) return 'gif';
  if (_startsWith(bytes, 0, 'RIFF')) return 'webp';
  return 'img';
}

// ---------------------------------------------------------------------------
// FLAC PICTURE block (also the payload of Ogg picture comments)
// ---------------------------------------------------------------------------

Uint8List? _flacPicture(Uint8List b, int start, int length) {
  int o = start;
  final int end = start + length;
  bool fits(int n) => o + n <= end && o + n <= b.length;
  if (!fits(8)) return null;
  o += 4; // picture type
  final int mimeLength = _u32be(b, o);
  o += 4;
  if (!fits(mimeLength + 4)) return null;
  o += mimeLength;
  final int descLength = _u32be(b, o);
  o += 4;
  if (!fits(descLength + 20)) return null;
  o += descLength + 16; // width/height/depth/colors
  final int dataLength = _u32be(b, o);
  o += 4;
  return _imageSlice(b, o, dataLength);
}

Uint8List? _fromFlac(Uint8List b) {
  if (!_startsWith(b, 0, 'fLaC')) return null;
  int o = 4;
  while (o + 4 <= b.length) {
    final int type = b[o] & 0x7F;
    final bool last = b[o] & 0x80 != 0;
    final int length = (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
    o += 4;
    if (type == 6) return _flacPicture(b, o, length);
    o += length;
    if (last) break;
  }
  return null;
}

// ---------------------------------------------------------------------------
// Ogg Vorbis / Opus METADATA_BLOCK_PICTURE
// ---------------------------------------------------------------------------

Uint8List? _fromOgg(Uint8List b) {
  if (!_startsWith(b, 0, 'OggS')) return null;
  // §365 reassemble packets across pages first (large art
  // splits the base64 across page headers, which used to
  // truncate it and lose the cover entirely).
  {
    final BytesBuilder packet = BytesBuilder();
    bool inPacket = false;
    int offset = 0;
    while (offset + 27 <= b.length) {
      if (!_startsWith(b, offset, 'OggS')) break;
      final int segments = b[offset + 26];
      final int tableAt = offset + 27;
      if (tableAt + segments > b.length) break;
      int payload = 0;
      for (int i = 0; i < segments; i++) {
        payload += b[tableAt + i];
      }
      final int bodyAt = tableAt + segments;
      if (bodyAt + payload > b.length) break;
      int at = bodyAt;
      for (int i = 0; i < segments; i++) {
        final int n = b[tableAt + i];
        if (!inPacket) {
          packet.clear();
          inPacket = true;
        }
        packet.add(b.sublist(at, at + n));
        at += n;
        if (n < 255) {
          final Uint8List done = packet.takeBytes();
          inPacket = false;
          final Uint8List? image = _oggCommentPicture(done);
          if (image != null) return image;
        }
      }
      offset = bodyAt + payload;
    }
  }
  const String marker = 'METADATA_BLOCK_PICTURE=';
  // Legacy single-page fallback (lowercase field names).
  final String text = latin1.decode(b, allowInvalid: true);
  final int at = text.indexOf(marker);
  if (at < 0) return null;
  int start = at + marker.length;
  int end = start;
  while (end < text.length) {
    final int c = text.codeUnitAt(end);
    final bool base64Char =
        (c >= 65 && c <= 90) ||
        (c >= 97 && c <= 122) ||
        (c >= 48 && c <= 57) ||
        c == 43 ||
        c == 47 ||
        c == 61;
    if (!base64Char) break;
    end++;
  }
  if (end - start < 32) return null;
  try {
    final Uint8List decoded = base64Decode(text.substring(start, end));
    return _flacPicture(decoded, 0, decoded.length);
  } on Object {
    return null;
  }
}

// ---------------------------------------------------------------------------
// ID3v2 APIC (MP3; ID3 chunk inside WAV/AIFF)
// ---------------------------------------------------------------------------

Uint8List? _fromId3(Uint8List b) {
  // The tag is at the start of MP3s; WAV/AIFF carry it in a
  // chunk, so scan the scanned window for the header.
  final int limit = b.length > 1024 * 1024 ? 1024 * 1024 : b.length;
  for (int at = 0; at + 10 <= limit; at++) {
    if (!_startsWith(b, at, 'ID3')) continue;
    final Uint8List? image = _id3Tag(b, at);
    if (image != null) return image;
    if (at == 0) return null;
  }
  return null;
}

Uint8List? _id3Tag(Uint8List b, int at) {
  final int major = b[at + 3];
  if (major < 2 || major > 4) return null;
  final int tagSize =
      ((b[at + 6] & 0x7F) << 21) |
      ((b[at + 7] & 0x7F) << 14) |
      ((b[at + 8] & 0x7F) << 7) |
      (b[at + 9] & 0x7F);
  // §365 unsynchronisation: 0xFF 0x00 escapes in the tag
  // body must be undone or the APIC image bytes corrupt.
  if (b[at + 5] & 0x80 != 0) {
    final int tagEnd = (at + 10 + tagSize).clamp(0, b.length);
    final BytesBuilder clean = BytesBuilder()..add(b.sublist(0, at + 10));
    for (int i = at + 10; i < tagEnd; i++) {
      clean.addByte(b[i]);
      if (b[i] == 0xFF && i + 1 < tagEnd && b[i + 1] == 0) i++;
    }
    clean.add(b.sublist(tagEnd));
    final Uint8List decoded = clean.takeBytes();
    // Re-enter with the flag cleared.
    decoded[at + 5] &= ~0x80;
    return _id3Tag(decoded, at);
  }
  int o = at + 10;
  final int end = (at + 10 + tagSize).clamp(0, b.length);
  // Extended header (v2.3/v2.4 flag 0x40): skip it.
  if (b[at + 5] & 0x40 != 0 && o + 4 <= end) {
    final int ext = major == 4
        ? (((b[o] & 0x7F) << 21) |
              ((b[o + 1] & 0x7F) << 14) |
              ((b[o + 2] & 0x7F) << 7) |
              (b[o + 3] & 0x7F))
        : _u32be(b, o) + 4;
    o += ext;
  }
  if (major == 2) {
    // ID3v2.2: 3-char frame ids, 3-byte sizes, PIC frame
    // (encoding + 3-char format + type + description).
    while (o + 6 <= end) {
      final String id = latin1.decode(b.sublist(o, o + 3), allowInvalid: true);
      if (id.trim().isEmpty || b[o] == 0) break;
      final int size = (b[o + 3] << 16) | (b[o + 4] << 8) | b[o + 5];
      final int body = o + 6;
      if (size < 0 || body + size > b.length) break;
      if (id == 'PIC' && size > 5) {
        final int encoding = b[body];
        int at2 = body + 5;
        if (encoding == 1 || encoding == 2) {
          while (at2 + 1 < body + size && !(b[at2] == 0 && b[at2 + 1] == 0)) {
            at2 += 2;
          }
          at2 += 2;
        } else {
          while (at2 < body + size && b[at2] != 0) {
            at2++;
          }
          at2++;
        }
        final Uint8List? image = _imageSlice(b, at2, body + size - at2);
        if (image != null) return image;
      }
      o = body + size;
    }
    return null;
  }
  while (o + 10 <= end) {
    final String id = latin1.decode(b.sublist(o, o + 4), allowInvalid: true);
    if (id.trim().isEmpty || b[o] == 0) break;
    final int size = major == 4
        ? (((b[o + 4] & 0x7F) << 21) |
              ((b[o + 5] & 0x7F) << 14) |
              ((b[o + 6] & 0x7F) << 7) |
              (b[o + 7] & 0x7F))
        : _u32be(b, o + 4);
    final int body = o + 10;
    if (size < 0 || body + size > b.length) break;
    if (id == 'APIC') {
      final Uint8List? image = _apic(b, body, size);
      if (image != null) return image;
    }
    o = body + size;
  }
  return null;
}

Uint8List? _apic(Uint8List b, int start, int length) {
  final int end = start + length;
  if (length < 4 || end > b.length) return null;
  final int encoding = b[start];
  int o = start + 1;
  // MIME type, null-terminated ASCII.
  while (o < end && b[o] != 0) {
    o++;
  }
  o++; // mime terminator
  if (o >= end) return null;
  o++; // picture type
  // Description, terminated per text encoding.
  if (encoding == 1 || encoding == 2) {
    while (o + 1 < end && !(b[o] == 0 && b[o + 1] == 0)) {
      o += 2;
    }
    o += 2;
  } else {
    while (o < end && b[o] != 0) {
      o++;
    }
    o++;
  }
  if (o >= end) return null;
  return _imageSlice(b, o, end - o);
}

// ---------------------------------------------------------------------------
// MP4 covr (M4A/M4B): moov > udta > meta > ilst > covr > data
// ---------------------------------------------------------------------------

Uint8List? _fromMp4(Uint8List b) {
  if (!_startsWith(b, 4, 'ftyp') && !_startsWith(b, 4, 'moov')) {
    // Tail scans of large files start mid-file; a covr box
    // can still be found by walking from any box boundary
    // the scan happens to land on — try the raw search.
    return _mp4CovrSearch(b);
  }
  return _mp4Boxes(b, 0, b.length, 0) ?? _mp4CovrSearch(b);
}

Uint8List? _mp4Boxes(Uint8List b, int start, int end, int depth) {
  if (depth > 8) return null;
  int o = start;
  while (o + 8 <= end && o + 8 <= b.length) {
    int size = _u32be(b, o);
    final String type = latin1.decode(b.sublist(o + 4, o + 8));
    int header = 8;
    if (size == 1 && o + 16 <= b.length) {
      size = (_u32be(b, o + 8) << 32) | _u32be(b, o + 12);
      header = 16;
    } else if (size == 0) {
      size = end - o;
    }
    if (size < header) return null;
    final int boxEnd = (o + size).clamp(0, b.length);
    if (type == 'covr') {
      final Uint8List? image = _mp4CovrData(b, o + header, boxEnd);
      if (image != null) return image;
    }
    if (type == 'moov' || type == 'udta' || type == 'ilst') {
      final Uint8List? image = _mp4Boxes(b, o + header, boxEnd, depth + 1);
      if (image != null) return image;
    } else if (type == 'meta') {
      // meta carries 4 bytes of version/flags before children.
      final Uint8List? image = _mp4Boxes(b, o + header + 4, boxEnd, depth + 1);
      if (image != null) return image;
    }
    o += size;
  }
  return null;
}

Uint8List? _mp4CovrData(Uint8List b, int start, int end) {
  // covr > data: size + 'data' + type flags (4) + locale (4).
  int o = start;
  while (o + 16 <= end && o + 16 <= b.length) {
    final int size = _u32be(b, o);
    if (size < 16) return null;
    if (_startsWith(b, o + 4, 'data')) {
      return _imageSlice(b, o + 16, size - 16);
    }
    o += size;
  }
  return null;
}

Uint8List? _mp4CovrSearch(Uint8List b) {
  final String text = latin1.decode(b, allowInvalid: true);
  int at = text.indexOf('covr');
  while (at >= 4) {
    final Uint8List? image = _mp4CovrData(b, at + 4, b.length);
    if (image != null) return image;
    at = text.indexOf('covr', at + 4);
  }
  return null;
}

/// WAV files can also carry a plain `LIST INFO` cover in
/// rare encoders; the ID3 chunk scan above covers the
/// common case, so nothing extra is guessed here.
int wavId3ChunkOffset(Uint8List b) {
  if (!_startsWith(b, 0, 'RIFF')) return -1;
  int o = 12;
  while (o + 8 <= b.length) {
    final int size = _u32le(b, o + 4);
    if (_startsWith(b, o, 'id3 ') || _startsWith(b, o, 'ID3 ')) {
      return o + 8;
    }
    o += 8 + size + (size.isOdd ? 1 : 0);
  }
  return -1;
}
