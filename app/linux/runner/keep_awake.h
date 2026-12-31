// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef RUNNER_KEEP_AWAKE_H_
#define RUNNER_KEEP_AWAKE_H_

#include <gtk/gtk.h>

// No screen saver or suspension while watching.
//
// No single way works for all desktops, so all are taken: asking for the same thing twice does no
// harm.
// - session (GTK): GNOME, Cinnamon, MATE, Budgie;
// - freedesktop services on D-Bus: KDE Plasma, Xfce, LXQt and others;
// - Wayland's idle-inhibit protocol: Sway, Hyprland, COSMIC, KWin, Mutter…;
// - resetting X11's idle time: i3, Openbox and the like, without services.
void keep_awake_set(GtkApplication* application, GtkWindow* window,
                    gboolean on);

#endif  // RUNNER_KEEP_AWAKE_H_
