#!/usr/bin/env bash
# §1092: keep the WPE WebKit inline-login plugin (§1074,
# telosnex_inappwebview_linux) out of the Linux binary.
#
# Okami's Bazzite PC, 2026-12-26: with the §1088 library closure the
# AppImage got past the loader and then died at startup with
#   Overriding existing handler for signal 10. Set JSC_SIGNAL_FOR_GC…
#   pas panic: deallocation did fail … Large heap did not find object
# The app already links WebKitGTK (desktop_webview_window, the hidden
# session legs), so loading the WPE SDK puts a second JavaScriptCore
# — with its own PAS allocator interposing malloc — in the same
# process. Two JSCs in one process is fatal before any login opens.
#
# Linux sign-in therefore falls back to the WebKitGTK window
# (InlineDesktopWebView's Linux branch); Windows keeps the inline
# WebView2 surface. This script removes the plugin from the files
# `flutter pub get` regenerates, so it is neither compiled nor
# linked. Run it after every pub get, before building. Idempotent.
set -euo pipefail

root=${1:-.}
registrant="$root/linux/flutter/generated_plugin_registrant.cc"
plugins="$root/linux/flutter/generated_plugins.cmake"
for f in "$registrant" "$plugins"; do
  [ -f "$f" ] || { echo "missing $f (run flutter pub get first)" >&2; exit 1; }
done

# Drop the include and the three registration lines.
sed -i '/telosnex_inappwebview_linux/d' "$registrant"
sed -i '/TelosnexInappwebviewLinuxPlugin/d' "$registrant"
# Drop the plugin from FLUTTER_PLUGIN_LIST.
sed -i '/^  telosnex_inappwebview_linux$/d' "$plugins"

if grep -qi telosnex "$registrant" "$plugins"; then
  echo "telosnex still present in generated Linux plugin files" >&2
  grep -in telosnex "$registrant" "$plugins" >&2
  exit 1
fi
echo "linux: telosnex WPE plugin excluded from the binary (§1092)"
