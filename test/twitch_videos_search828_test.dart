import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §828 Twitch Videos search fell to general Search
/// because submitting forced Home mode.
void main() {
  test('§828 search inside Twitch Clips/Videos stays in section', () {
    expect(
      streamingSearchModeAfterSubmit(
        StreamingSourceKind.twitch,
        StreamingBrowseMode.clips,
      ),
      StreamingBrowseMode.clips,
    );
  });

  test('§828 other searches keep the Home behaviour', () {
    expect(
      streamingSearchModeAfterSubmit(
        StreamingSourceKind.twitch,
        StreamingBrowseMode.newStreams,
      ),
      StreamingBrowseMode.newStreams,
    );
    expect(
      streamingSearchModeAfterSubmit(
        StreamingSourceKind.kick,
        StreamingBrowseMode.clips,
      ),
      StreamingBrowseMode.newStreams,
    );
  });
}
