// Stub for libmedia_kit_video_plugin.so, used ONLY in the Flatpak build.
//
// The GNOME runtime ships no libmpv, and the real video plugin links
// libmpv.so.2 at load time (its only NEEDED entry beyond the Flutter
// and GTK libs), so without it the process dies in the dynamic loader
// before any Dart code runs — that is why the Flatpak never opened at
// all. Bundling Ubuntu's libmpv is not viable: its shared-library
// closure is 92 libraries / 162 MB the runtime does not provide
// (ffmpeg 6's libavcodec.so.60, while the runtime ships .61, plus
// libass, libplacebo, codec libs and more — measured 2026-12-02),
// and the real fix, building mpv from source against the runtime's
// ffmpeg, is future work.
//
// This stub exports the single symbol the Flutter plugin registrant
// calls (media_kit_video_plugin_register_with_registrar) as a no-op,
// so the loader is satisfied and the app starts. Video then fails
// gracefully instead of killing startup: VideoService.ensureInitialized
// throws when it cannot load libmpv, and AppInit catches that (see
// lib/app/widget/initialize.dart). Everything but video playback
// works in the Flatpak.
//
// Verified 2026-12-02: the release bundle with this stub, run with
// libmpv hidden from the loader, opens to the onboarding screen and
// stays alive; without the stub the same bundle exits 127 in the
// loader. Never use this stub outside the Flatpak: the AppImage,
// tarball, DEB and RPM keep the real plugin and need system libmpv2
// for video.
void media_kit_video_plugin_register_with_registrar(void *registrar) {
  (void)registrar;
}
