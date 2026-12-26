// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef RUNNER_KEEP_AWAKE_H_
#define RUNNER_KEEP_AWAKE_H_

#include <gtk/gtk.h>

// Niente salvaschermo né sospensione mentre si guarda.
//
// Nessuna strada vale per tutti i desktop, quindi si percorrono tutte: chiedere
// due volte la stessa cosa non fa danni.
// - sessione (GTK): GNOME, Cinnamon, MATE, Budgie;
// - servizi freedesktop su D-Bus: KDE Plasma, Xfce, LXQt e altri;
// - protocollo idle-inhibit di Wayland: Sway, Hyprland, COSMIC, KWin, Mutter…;
// - azzeramento dell'inattività di X11: i3, Openbox e simili, senza servizi.
void keep_awake_set(GtkApplication* application, GtkWindow* window,
                    gboolean on);

#endif  // RUNNER_KEEP_AWAKE_H_
