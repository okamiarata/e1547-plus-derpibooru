#!/usr/bin/env bash
# §1088: bundle the runtime-library closure of the Linux release bundle.
#
# The inline-login plugin (§1074, telosnex_inappwebview_linux) bundles a
# WPE WebKit SDK built on Ubuntu 26.04. The SDK ships its own libraries
# but expects its OS runtime packages (libjpeg.so.8, libicu78, libabsl…,
# see runtime-packages.txt in the SDK) from the system. Those sonames do
# not exist on Fedora-family systems (Bazzite ships libjpeg.so.62), and
# the plugin is linked into the executable, so the loader killed the app
# before main() with "libjpeg.so.8: cannot open shared object file"
# (Okami's PC, 2026-12-26; glibc 2.44 there was fine).
#
# This script walks DT_NEEDED of the executable, lib/*.so* and the
# libexec helpers, copies every needed library that is not already in
# the bundle and not on the system excludelist below into bundle/lib
# under its soname, and gives every bundled ELF an $ORIGIN-relative
# RUNPATH so the closure resolves inside the bundle on any distro.
# It runs once on the release bundle, before DEB/tar/AppImage/RPM/
# Flatpak packaging, so every Linux artifact inherits the closure.
#
# Excludelist = libraries that must come from the host: glibc core and
# the C++ runtime (mixing them breaks), the graphics/display stack
# (drivers), and the GTK/glib stack plus libmpv/webkit2gtk, which are
# declared system dependencies with stable sonames across distros.
set -euo pipefail

bundle=${1:?usage: linux_bundle_runtime_deps.sh <bundle-dir>}
[ -d "$bundle/lib" ] || { echo "no lib/ in $bundle" >&2; exit 1; }
command -v readelf >/dev/null || { echo "readelf required" >&2; exit 1; }
if ! command -v patchelf >/dev/null; then
  echo "patchelf required (apt-get install patchelf)" >&2
  exit 1
fi

excluded() {
  case "$1" in
    ld-linux*.so*|libc.so.6|libm.so.6|libdl.so.2|libpthread.so.0|\
    librt.so.1|libresolv.so.2|libutil.so.1|libanl.so.1|\
    libstdc++.so.6|libgcc_s.so.1|libatomic.so.1|\
    libGL.so.1|libEGL.so.1|libGLESv2.so.2|libGLdispatch.so.0|\
    libGLX.so.0|libOpenGL.so.0|libdrm.so.2|libgbm.so.1|libvulkan.so.1|\
    libX11.so.6|libX11-xcb.so.1|libxcb.so.1|libxcb-*.so.*|\
    libXext.so.6|libXfixes.so.3|libXrender.so.1|libXi.so.6|\
    libXrandr.so.2|libXcursor.so.1|libXinerama.so.1|libXdamage.so.1|\
    libXcomposite.so.1|libXss.so.1|libXtst.so.6|\
    libwayland-client.so.0|libwayland-server.so.0|\
    libwayland-cursor.so.0|libwayland-egl.so.1|libxkbcommon.so.0|\
    libgtk-3.so.0|libgdk-3.so.0|libglib-2.0.so.0|libgobject-2.0.so.0|\
    libgio-2.0.so.0|libgmodule-2.0.so.0|libgthread-2.0.so.0|\
    libpango-1.0.so.0|libpangocairo-1.0.so.0|libpangoft2-1.0.so.0|\
    libcairo.so.2|libcairo-gobject.so.2|libatk-1.0.so.0|\
    libatk-bridge-2.0.so.0|libatspi.so.0|libgdk_pixbuf-2.0.so.0|\
    libharfbuzz.so.0|libfontconfig.so.1|libfreetype.so.6|\
    libmpv.so.2|libwebkit2gtk-4.1.so.0|libjavascriptcoregtk-4.1.so.0|\
    libsoup-3.0.so.0|libjvm.so)
      return 0 ;;
    *) return 1 ;;
  esac
}

# §1092: the §1088 AppImage still did not open on Okami's Bazzite PC.
# Harden every way the closure could silently ship broken: materialize
# symlinks (a dangling or absolute symlink in lib/ is invisible to
# find -type f, gets no RUNPATH, and cp onto it writes through to the
# target outside the bundle), take only loader-cache entries for this
# architecture (an i386 entry for the same soname must never win), and
# verify each copied library matches the executable's ELF class/machine.
is_elf() { head -c4 "$1" 2>/dev/null | grep -q "$(printf '\177ELF')"; }

while IFS= read -r link; do
  if [ ! -e "$link" ]; then
    echo "dangling symlink in bundle: ${link#"$bundle"/} -> $(readlink "$link")" >&2
    exit 1
  fi
  tmp="$link.materialize.$$"
  cp -L "$link" "$tmp"
  chmod --reference="$link" "$tmp" 2>/dev/null || true
  mv "$tmp" "$link"
done < <(find "$bundle" -maxdepth 1 -type l
         find "$bundle/lib" "$bundle/libexec" -type l 2>/dev/null)

case "$(uname -m)" in
  x86_64) ldarch='x86-64' ;;
  aarch64|arm64) ldarch='AArch64' ;;
  *) ldarch=$(uname -m) ;;
esac
declare -A cache=()
while read -r soname _ path _; do
  [ -n "${path:-}" ] && cache["$soname"]="$path"
done < <(ldconfig -p 2>/dev/null |
         sed -n "s/^\t\([^ ]*\) (libc6,$ldarch) => \(.*\)\$/\1 x \2/p")

elf_id() { readelf -h "$1" 2>/dev/null | sed -n 's/^ *Class: *//p;s/^ *Machine: *//p' | paste -sd/ -; }
exe_id=""
while IFS= read -r f; do
  if is_elf "$f"; then exe_id=$(elf_id "$f"); break; fi
done < <(find "$bundle" -maxdepth 1 -type f)

# Seed queue: executable(s), bundled libraries, helper processes.
queue=()
while IFS= read -r f; do is_elf "$f" && queue+=("$f"); done < <(
  find "$bundle" -maxdepth 1 -type f
  find "$bundle/lib" "$bundle/libexec" -type f 2>/dev/null
)

declare -A seen=()
copied=()
missing=()
while [ ${#queue[@]} -gt 0 ]; do
  elf=${queue[0]}; queue=("${queue[@]:1}")
  [ -n "${seen[$elf]:-}" ] && continue
  seen["$elf"]=1
  while read -r soname; do
    [ -n "$soname" ] || continue
    [ -e "$bundle/lib/$soname" ] && continue
    excluded "$soname" && continue
    src=${cache[$soname]:-}
    if [ -z "$src" ] || [ ! -e "$src" ]; then
      missing+=("$soname (needed by ${elf#"$bundle"/})")
      continue
    fi
    if [ -n "$exe_id" ] && [ "$(elf_id "$src")" != "$exe_id" ]; then
      missing+=("$soname (wrong ELF class/machine: $(elf_id "$src") != $exe_id)")
      continue
    fi
    rm -f "$bundle/lib/$soname"
    cp -L "$src" "$bundle/lib/$soname"
    chmod u+w "$bundle/lib/$soname"
    copied+=("$soname")
    queue+=("$bundle/lib/$soname")
  done < <(readelf -d "$elf" 2>/dev/null |
             sed -n 's/.*(NEEDED).*\[\(.*\)\].*/\1/p')
done

if [ ${#missing[@]} -gt 0 ]; then
  echo "unresolved runtime libraries (install them on the builder):" >&2
  printf '  %s\n' "${missing[@]}" >&2
  exit 1
fi

# $ORIGIN-relative RUNPATH on every bundled ELF: root executable looks
# in lib/, libraries look next to themselves, helpers in libexec/<dir>/
# look back up to lib/. Existing RUNPATH entries are kept after ours.
while IFS= read -r f; do
  is_elf "$f" || continue
  rel=${f#"$bundle"/}
  case "$rel" in
    */*) depth=$(awk -F/ '{print NF-1}' <<<"$rel")
         up=$(printf '../%.0s' $(seq 1 "$depth")); want="\$ORIGIN/${up}lib" ;;
    *)   want='$ORIGIN/lib' ;;
  esac
  [ "${rel#lib/}" != "$rel" ] && [ "$(awk -F/ '{print NF}' <<<"$rel")" -eq 2 ] &&
    want='$ORIGIN'
  old=$(patchelf --print-rpath "$f" 2>/dev/null || true)
  case ":$old:" in *":$want:"*) continue ;; esac
  patchelf --set-rpath "$want${old:+:$old}" "$f"
done < <(find "$bundle" -maxdepth 1 -type f
         find "$bundle/lib" "$bundle/libexec" -type f 2>/dev/null)

# Final audit: every DT_NEEDED of every bundled ELF is either inside
# the bundle or on the host excludelist; anything else fails CI here
# instead of shipping an AppImage that does not open. The excludelist
# actually relied on is printed so a missing host library is named in
# the log before Okami's PC has to find it.
declare -A relied=()
unresolved=()
while IFS= read -r f; do
  is_elf "$f" || continue
  while read -r soname; do
    [ -n "$soname" ] || continue
    [ -e "$bundle/lib/$soname" ] && continue
    if excluded "$soname"; then relied["$soname"]=1; continue; fi
    unresolved+=("$soname (needed by ${f#"$bundle"/})")
  done < <(readelf -d "$f" 2>/dev/null |
           sed -n 's/.*(NEEDED).*\[\(.*\)\].*/\1/p')
done < <(find "$bundle" -maxdepth 1 -type f
         find "$bundle/lib" "$bundle/libexec" -type f 2>/dev/null)
if [ ${#unresolved[@]} -gt 0 ]; then
  echo "DT_NEEDED not in bundle and not host-excluded:" >&2
  printf '  %s\n' "${unresolved[@]}" >&2
  exit 1
fi

echo "bundled ${#copied[@]} runtime libraries into $bundle/lib:"
printf '  %s\n' "${copied[@]}" | sort
echo "host libraries relied on (excludelist):"
printf '  %s\n' "${!relied[@]}" | sort
