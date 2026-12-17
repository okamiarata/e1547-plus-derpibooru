Name: fluffyhoofs
Version: %{version}
Release: %{release}%{?dist}
Summary: FluffyHoofs art browser
License: GPL-3.0-only
URL: https://github.com/okamiarata/e1547-plus-derpibooru
BuildArch: x86_64
Requires: libgtk-3.so.0()(64bit), libmpv.so.2()(64bit), libEGL.so.1()(64bit), libGLESv2.so.2()(64bit), libwebkit2gtk-4.1.so.0()(64bit), hicolor-icon-theme

%description
FluffyHoofs is a fork of e1547 adapting Derpibooru and
Tantabus (Philomena) and many furry/brony sources as first-class.

%install
# The bundle is already staged by the fastlane linux install lane
# (dist/linux/root): /opt/fluffyhoofs, /usr/bin/fluffyhoofs, desktop file, icon.
# Copy only opt/ and usr/: the staging root also holds DEBIAN/control
# (written by the pkgdeb lane), which must NOT ship in the RPM —
# rpmbuild fails on it as an unpackaged file.
# The /usr/bin/fluffyhoofs symlink is absolute in the staging root; make
# it relative here (rpmbuild flags absolute symlinks).
mkdir -p %{buildroot}
cp -a %{root}/opt %{root}/usr %{buildroot}/
ln -sf ../../opt/fluffyhoofs/fluffyhoofs %{buildroot}/usr/bin/fluffyhoofs

%files
/opt/fluffyhoofs
/usr/bin/fluffyhoofs
/usr/share/applications/xyz.okamiarata.fluffyhoofs.desktop
/usr/share/icons/hicolor/256x256/apps/fluffyhoofs.png
