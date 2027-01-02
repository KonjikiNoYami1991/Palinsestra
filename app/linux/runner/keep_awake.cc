// SPDX-License-Identifier: GPL-3.0-or-later
#include "keep_awake.h"

#include <gio/gio.h>

#include <cstring>

#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/gdkwayland.h>
#include <wayland-client.h>
#endif

namespace {

// Shown by the desktop beside the name of the app.
const char* reason() {
  const char* language = g_getenv("PALINSESTRA_LANG");
  if (language == nullptr) language = g_get_language_names()[0];
  return g_str_has_prefix(language, "it") ? "Riproduzione video in corso"
                                          : "Playing video";
}

// ---------------------------------------------------------------- D-Bus

struct Service {
  const char* name;
  const char* path;
  const char* interface;
  gboolean wanted;
  gboolean busy;  // Request sent, answer not arrived yet.
  guint32 cookie;
};

Service services[] = {
    {"org.freedesktop.ScreenSaver", "/org/freedesktop/ScreenSaver",
     "org.freedesktop.ScreenSaver", FALSE, FALSE, 0},
    {"org.freedesktop.PowerManagement",
     "/org/freedesktop/PowerManagement/Inhibit",
     "org.freedesktop.PowerManagement.Inhibit", FALSE, FALSE, 0},
};

void service_update(GDBusConnection* bus, Service* service);

void service_inhibited(GObject* source, GAsyncResult* result, gpointer data) {
  Service* service = static_cast<Service*>(data);
  service->busy = FALSE;
  // An error means this desktop does not have the service: never mind.
  g_autoptr(GVariant) reply = g_dbus_connection_call_finish(
      G_DBUS_CONNECTION(source), result, nullptr);
  if (reply == nullptr) return;
  g_variant_get(reply, "(u)", &service->cookie);
  // Meanwhile the video may have stopped.
  if (!service->wanted) service_update(G_DBUS_CONNECTION(source), service);
}

void service_update(GDBusConnection* bus, Service* service) {
  if (service->busy) return;
  if (service->wanted && service->cookie == 0) {
    service->busy = TRUE;
    g_dbus_connection_call(
        bus, service->name, service->path, service->interface, "Inhibit",
        g_variant_new("(ss)", "Palinsestra", reason()), G_VARIANT_TYPE("(u)"),
        G_DBUS_CALL_FLAGS_NO_AUTO_START, -1, nullptr, service_inhibited,
        service);
  } else if (!service->wanted && service->cookie != 0) {
    g_dbus_connection_call(bus, service->name, service->path,
                           service->interface, "UnInhibit",
                           g_variant_new("(u)", service->cookie), nullptr,
                           G_DBUS_CALL_FLAGS_NO_AUTO_START, -1, nullptr,
                           nullptr, nullptr);
    service->cookie = 0;
  }
}

// -------------------------------------------------------------- Wayland

#ifdef GDK_WINDOWING_WAYLAND
// Minimal description of the idle-inhibit-unstable-v1 protocol: only the requests needed, without
// generating code during compilation.
extern const wl_interface inhibitor_interface;
const wl_interface* const create_types[] = {&inhibitor_interface,
                                            &wl_surface_interface};
const wl_message inhibitor_requests[] = {{"destroy", "", nullptr}};
const wl_message manager_requests[] = {
    {"destroy", "", nullptr},
    {"create_inhibitor", "no", const_cast<const wl_interface**>(create_types)}};
const wl_interface inhibitor_interface = {
    "zwp_idle_inhibitor_v1", 1, 1, inhibitor_requests, 0, nullptr};
const wl_interface manager_interface = {
    "zwp_idle_inhibit_manager_v1", 1, 2, manager_requests, 0, nullptr};

wl_proxy* manager = nullptr;
wl_proxy* inhibitor = nullptr;

void global_added(void*, wl_registry* registry, uint32_t name,
                  const char* interface, uint32_t) {
  if (manager == nullptr && strcmp(interface, manager_interface.name) == 0) {
    manager = static_cast<wl_proxy*>(
        wl_registry_bind(registry, name, &manager_interface, 1));
  }
}
void global_removed(void*, wl_registry*, uint32_t) {}
const wl_registry_listener registry_listener = {global_added, global_removed};

void find_manager(wl_display* display) {
  static gboolean searched = FALSE;
  if (searched) return;
  searched = TRUE;
  // Separate queue: GTK's events are not touched.
  wl_event_queue* queue = wl_display_create_queue(display);
  wl_display* wrapper =
      static_cast<wl_display*>(wl_proxy_create_wrapper(display));
  wl_proxy_set_queue(reinterpret_cast<wl_proxy*>(wrapper), queue);
  wl_registry* registry = wl_display_get_registry(wrapper);
  wl_proxy_wrapper_destroy(wrapper);
  wl_registry_add_listener(registry, &registry_listener, nullptr);
  wl_display_roundtrip_queue(display, queue);
  wl_registry_destroy(registry);
  // The manager sends no events, but it must not stay on a destroyed queue.
  if (manager != nullptr) wl_proxy_set_queue(manager, nullptr);
  wl_event_queue_destroy(queue);
}

void wayland_update(GtkWindow* window, gboolean on) {
  GdkWindow* surface = gtk_widget_get_window(GTK_WIDGET(window));
  if (surface == nullptr || !GDK_IS_WAYLAND_WINDOW(surface)) return;
  wl_display* display =
      gdk_wayland_display_get_wl_display(gdk_window_get_display(surface));
  if (on && inhibitor == nullptr) {
    find_manager(display);
    wl_surface* target = gdk_wayland_window_get_wl_surface(surface);
    if (manager == nullptr || target == nullptr) return;
    inhibitor = wl_proxy_marshal_constructor(manager, 1, &inhibitor_interface,
                                             nullptr, target);
  } else if (!on && inhibitor != nullptr) {
    wl_proxy_marshal(inhibitor, 0);
    wl_proxy_destroy(inhibitor);
    inhibitor = nullptr;
  }
  wl_display_flush(display);
}
#endif

// ------------------------------------------------------------------ X11

#ifdef GDK_WINDOWING_X11
guint x11_timer = 0;

gboolean x11_reset(gpointer) {
  XResetScreenSaver(GDK_DISPLAY_XDISPLAY(gdk_display_get_default()));
  XFlush(GDK_DISPLAY_XDISPLAY(gdk_display_get_default()));
  return G_SOURCE_CONTINUE;
}

void x11_update(gboolean on) {
  if (!GDK_IS_X11_DISPLAY(gdk_display_get_default())) return;
  if (on && x11_timer == 0) {
    x11_reset(nullptr);
    // Less than a minute, the shortest timeout one can usually choose.
    x11_timer = g_timeout_add_seconds(30, x11_reset, nullptr);
  } else if (!on && x11_timer != 0) {
    g_source_remove(x11_timer);
    x11_timer = 0;
  }
}
#endif

}  // namespace

void keep_awake_set(GtkApplication* application, GtkWindow* window,
                    gboolean on) {
  static guint session = 0;
  if (on && session == 0) {
    session = gtk_application_inhibit(
        application, window,
        static_cast<GtkApplicationInhibitFlags>(GTK_APPLICATION_INHIBIT_IDLE |
                                                GTK_APPLICATION_INHIBIT_SUSPEND),
        reason());
  } else if (!on && session != 0) {
    gtk_application_uninhibit(application, session);
    session = 0;
  }
  GDBusConnection* bus =
      g_application_get_dbus_connection(G_APPLICATION(application));
  if (bus != nullptr) {
    for (Service& service : services) {
      service.wanted = on;
      service_update(bus, &service);
    }
  }
#ifdef GDK_WINDOWING_WAYLAND
  wayland_update(window, on);
#endif
#ifdef GDK_WINDOWING_X11
  x11_update(on);
#endif
}
