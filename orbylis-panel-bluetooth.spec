
Name:           orbylis-panel-bluetooth
Version:        27.0
Release:        %autorelease -b 6
Summary:        Bluetooth indicator for the panel
License:        GPL-3.0-or-later AND LGPL-2.1-or-later
URL:            https://github.com/orbylis/orbylis-panel-bluetooth
# This spec lives in the source repository; the archive is "git archive" of the released commit
Source0:        %{name}-%{version}.tar.gz

BuildRequires:  meson
BuildRequires:  gcc
BuildRequires:  vala
BuildRequires:  gettext
BuildRequires:  desktop-file-utils
BuildRequires:  libappstream-glib
BuildRequires:  sassc
BuildRequires:  git
BuildRequires:  pkgconfig(glib-2.0)
BuildRequires:  pkgconfig(gobject-2.0)
BuildRequires:  pkgconfig(granite-9)
BuildRequires:  pkgconfig(gtk4)
BuildRequires:  pkgconfig(orbylispanel)
Requires:       orbylis-bluetooth-daemon

BuildRequires:  dbus-daemon
BuildRequires:  xorg-x11-server-Xvfb

%description
The panel indicator that turns Bluetooth on and off and connects paired
devices.

It originated at elementary OS (https://github.com/elementary/panel-bluetooth)
and is now maintained by Orbylis Desktop.

%prep
%autosetup

%build
%meson 
%meson_build

%install
%meson_install
%find_lang org.orbylis.panel.bluetooth

%check
# as the repositories' CI runs them: a virtual X display, no accessibility bus, software rendering
export LANG=C.UTF-8 NO_AT_BRIDGE=1 GTK_A11Y=none GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GDK_BACKEND=x11
export XDG_RUNTIME_DIR="$(mktemp -d)"
xvfb-run -a -s '-screen 0 1280x800x24' dbus-run-session -- meson test -C %{_vpath_builddir} --print-errorlogs --timeout-multiplier 3

%files -f org.orbylis.panel.bluetooth.lang
%license COPYING
%{_libdir}/orbylispanel/
%{_metainfodir}/org.orbylis.wingpanel.bluetooth.metainfo.xml

%changelog
%autochangelog
