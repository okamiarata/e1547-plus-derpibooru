Name: e1547
Version: %{version}
Release: %{release}%{?dist}
Summary: A sophisticated e621 browser
License: GPL-3.0-only
URL: https://github.com/okamiarata/e1547-plus-derpibooru
BuildArch: x86_64
Requires: libgtk-3.so.0()(64bit), libmpv.so.2()(64bit), libEGL.so.1()(64bit), libGLESv2.so.2()(64bit), hicolor-icon-theme

%description
e1547 is a sophisticated e621 browser. This fork adapts it for
Derpibooru and Tantabus (Philomena) as first-class sources.

%install
# The bundle is already staged by the fastlane linux install lane
# (dist/linux/root): /opt/e1547, /usr/bin/e1547, desktop file, icon.
mkdir -p %{buildroot}
cp -a %{root}/* %{buildroot}/

%files
/opt/e1547
/usr/bin/e1547
/usr/share/applications/net.e1547.desktop
/usr/share/icons/hicolor/256x256/apps/e1547.png
