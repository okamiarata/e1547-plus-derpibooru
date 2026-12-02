Name: e1547
Version: %{version}
Release: %{release}%{?dist}
Summary: A sophisticated e621 browser
License: GPL-3.0-only
URL: https://github.com/okamiarata/e1547-plus-derpibooru
BuildArch: x86_64
Requires: libgtk-3.so.0()(64bit), libmpv.so.2()(64bit), libEGL.so.1()(64bit), libGLESv2.so.2()(64bit), libwebkit2gtk-4.1.so.0()(64bit), hicolor-icon-theme

%description
e1547 is a sophisticated e621 browser. This fork adapts it for
Derpibooru and Tantabus (Philomena) as first-class sources.

%install
# The bundle is already staged by the fastlane linux install lane
# (dist/linux/root): /opt/e1547, /usr/bin/e1547, desktop file, icon.
# Copy only opt/ and usr/: the staging root also holds DEBIAN/control
# (written by the pkgdeb lane), which must NOT ship in the RPM —
# rpmbuild fails on it as an unpackaged file.
# The /usr/bin/e1547 symlink is absolute in the staging root; make
# it relative here (rpmbuild flags absolute symlinks).
mkdir -p %{buildroot}
cp -a %{root}/opt %{root}/usr %{buildroot}/
ln -sf ../../opt/e1547/e1547 %{buildroot}/usr/bin/e1547

%files
/opt/e1547
/usr/bin/e1547
/usr/share/applications/net.e1547.desktop
/usr/share/icons/hicolor/256x256/apps/e1547.png
