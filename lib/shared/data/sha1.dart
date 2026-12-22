/// Pure-Dart SHA-1 (FIPS 180-4), so the YouTube
/// SAPISIDHASH session signature (§889) needs no new
/// dependency (`crypto` is only transitive), like the
/// hand-rolled MD5/SHA-256 beside it. Verified against
/// the standard vectors in the §889 tests.
List<int> sha1Digest(List<int> input) {
  int rotl(int x, int n) => ((x << n) | (x >> (32 - n))) & 0xffffffff;

  final List<int> data = List<int>.of(input);
  final int bitLength = input.length * 8;
  data.add(0x80);
  while (data.length % 64 != 56) {
    data.add(0);
  }
  for (int i = 7; i >= 0; i--) {
    data.add((bitLength >> (8 * i)) & 0xff);
  }

  int h0 = 0x67452301;
  int h1 = 0xefcdab89;
  int h2 = 0x98badcfe;
  int h3 = 0x10325476;
  int h4 = 0xc3d2e1f0;
  final List<int> w = List<int>.filled(80, 0);
  for (int chunk = 0; chunk < data.length; chunk += 64) {
    for (int i = 0; i < 16; i++) {
      final int j = chunk + i * 4;
      w[i] =
          (data[j] << 24) |
          (data[j + 1] << 16) |
          (data[j + 2] << 8) |
          data[j + 3];
    }
    for (int i = 16; i < 80; i++) {
      w[i] = rotl(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
    }
    int a = h0;
    int b = h1;
    int c = h2;
    int d = h3;
    int e = h4;
    for (int i = 0; i < 80; i++) {
      final int f;
      final int k;
      if (i < 20) {
        f = (b & c) | ((~b & 0xffffffff) & d);
        k = 0x5a827999;
      } else if (i < 40) {
        f = b ^ c ^ d;
        k = 0x6ed9eba1;
      } else if (i < 60) {
        f = (b & c) | (b & d) | (c & d);
        k = 0x8f1bbcdc;
      } else {
        f = b ^ c ^ d;
        k = 0xca62c1d6;
      }
      final int temp = (rotl(a, 5) + f + e + k + w[i]) & 0xffffffff;
      e = d;
      d = c;
      c = rotl(b, 30);
      b = a;
      a = temp;
    }
    h0 = (h0 + a) & 0xffffffff;
    h1 = (h1 + b) & 0xffffffff;
    h2 = (h2 + c) & 0xffffffff;
    h3 = (h3 + d) & 0xffffffff;
    h4 = (h4 + e) & 0xffffffff;
  }
  return [
    for (final int h in [h0, h1, h2, h3, h4])
      for (int i = 3; i >= 0; i--) (h >> (8 * i)) & 0xff,
  ];
}

String sha1Hex(List<int> input) => sha1Digest(
  input,
).map((int b) => b.toRadixString(16).padLeft(2, '0')).join();
