// SPDX-License-Identifier: GPL-3.0-or-later
#include "my_application.h"

#include <flutter_linux/flutter_linux.h>

#include <cstring>

#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/gdkwayland.h>
#endif

#include "flutter/generated_plugin_registrant.h"
#include "keep_awake.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  // "palinsestra/window" channel: mini player always on top.
  FlMethodChannel* window_channel;
  GtkWindow* window;
  // Title bar for desktops that want it inside the window (GNOME and the like); on the others the
  // window manager draws it.
  GtkHeaderBar* header_bar;
  GtkCssProvider* title_style;
  gboolean mini;
  // Last size as a normal window: not maximised, full screen nor mini player.
  gint saved_width;
  gint saved_height;
  gboolean was_maximized;
  gboolean on_top;
  // Dark theme chosen in the desktop, before the app imposes its own.
  gboolean prefers_dark;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// The mini player may be asked while the window is still leaving full screen: the size to go back to
// cannot be read at that moment.
static void size_allocate_cb(MyApplication* self) {
  GdkWindow* window = gtk_widget_get_window(GTK_WIDGET(self->window));
  if (self->mini || window == nullptr) return;
  if ((gdk_window_get_state(window) &
       (GDK_WINDOW_STATE_MAXIMIZED | GDK_WINDOW_STATE_FULLSCREEN)) != 0) {
    return;
  }
  gtk_window_get_size(self->window, &self->saved_width, &self->saved_height);
}

// Mini player: small 16:9 window above the others, then back to the previous size.
static void set_mini_player(MyApplication* self, gboolean on) {
  GtkWindow* window = self->window;
  if (on && !self->mini) {
    self->was_maximized = gtk_window_is_maximized(window);
    gtk_window_unmaximize(window);
    gtk_window_resize(window, 480, 270);
    gtk_window_set_keep_above(window, TRUE);
    self->mini = TRUE;
  } else if (!on && self->mini) {
    gtk_window_set_keep_above(window, self->on_top);
    gtk_window_resize(window, self->saved_width, self->saved_height);
    if (self->was_maximized) {
      // First the normal size, for when it is no longer maximised.
      gtk_container_check_resize(GTK_CONTAINER(window));
      gtk_window_maximize(window);
    }
    self->mini = FALSE;
  }
}

// Window above the others, where the desktop allows it (can_keep_above).
static void set_always_on_top(MyApplication* self, gboolean on) {
  self->on_top = on;
  if (!self->mini) gtk_window_set_keep_above(self->window, on);
}

// The desktop lets the app decide to stay above other windows: never on Wayland, almost always on
// X11 (not with i3, for example).
static gboolean can_keep_above(MyApplication* self) {
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(self->window);
  if (GDK_IS_X11_SCREEN(screen)) {
    return gdk_x11_screen_supports_net_wm_hint(
        screen, gdk_atom_intern_static_string("_NET_WM_STATE_ABOVE"));
  }
#endif
  return FALSE;
}

// The desktop puts title and buttons in a bar drawn by the app.
static gboolean wants_header_bar() {
#ifdef GDK_WINDOWING_WAYLAND
  // Compositor that draws no bars: without ours, GTK adds one of its own with neither channel nor
  // colours.
  GdkDisplay* display = gdk_display_get_default();
  if (GDK_IS_WAYLAND_DISPLAY(display) &&
      !gdk_wayland_display_prefers_ssd(display)) {
    return TRUE;
  }
#endif
  const gchar* desktop = g_getenv("XDG_CURRENT_DESKTOP");
  if (desktop == nullptr) return FALSE;
  static const gchar* const names[] = {"GNOME", "Unity", "Pantheon", "Budgie"};
  for (const gchar* name : names) {
    if (strstr(desktop, name) != nullptr) return TRUE;
  }
  return FALSE;
}

// The desktop's GTK theme is dark. Needed where the portal does not say it (Xfce, MATE, LXQt): the
// background colour is checked, not the name, which is not enough.
static gboolean system_theme_dark(MyApplication* self) {
  if (self->prefers_dark) return TRUE;
  g_autofree gchar* name = nullptr;
  g_object_get(gtk_settings_get_default(), "gtk-theme-name", &name, nullptr);
  if (name == nullptr) return FALSE;
  g_autofree gchar* lower = g_ascii_strdown(name, -1);
  if (g_str_has_suffix(lower, "-dark")) return TRUE;
  g_autoptr(GtkStyleContext) style = gtk_style_context_new();
  GtkWidgetPath* path = gtk_widget_path_new();
  gtk_widget_path_append_type(path, GTK_TYPE_WINDOW);
  gtk_style_context_set_path(style, path);
  gtk_widget_path_unref(path);
  gtk_style_context_add_provider(
      style, GTK_STYLE_PROVIDER(gtk_css_provider_get_named(name, nullptr)),
      GTK_STYLE_PROVIDER_PRIORITY_USER);
  GdkRGBA color;
  if (!gtk_style_context_lookup_color(style, "theme_bg_color", &color)) {
    return FALSE;
  }
  return 0.299 * color.red + 0.587 * color.green + 0.114 * color.blue < 0.5;
}

static void theme_changed_cb(MyApplication* self) {
  g_autoptr(FlValue) dark = fl_value_new_bool(system_theme_dark(self));
  fl_method_channel_invoke_method(self->window_channel, "systemDark", dark,
                                  nullptr, nullptr, nullptr);
}

// The desktop can leave full screen too, with its own shortcuts.
static gboolean window_state_cb(MyApplication* self,
                                GdkEventWindowState* event) {
  if ((event->changed_mask & GDK_WINDOW_STATE_FULLSCREEN) != 0 &&
      (event->new_window_state & GDK_WINDOW_STATE_FULLSCREEN) == 0) {
    fl_method_channel_invoke_method(self->window_channel, "leftFullscreen",
                                    nullptr, nullptr, nullptr, nullptr);
  }
  return FALSE;
}

// Title and colours of the bar. FALSE if something is missing.
static gboolean set_title_bar(MyApplication* self, FlValue* bar) {
  FlValue* line = fl_value_lookup_string(bar, "line");
  FlValue* title = fl_value_lookup_string(bar, "title");
  FlValue* subtitle = fl_value_lookup_string(bar, "subtitle");
  FlValue* background = fl_value_lookup_string(bar, "background");
  FlValue* foreground = fl_value_lookup_string(bar, "foreground");
  FlValue* dark = fl_value_lookup_string(bar, "dark");
  if (line == nullptr || title == nullptr || subtitle == nullptr ||
      background == nullptr || foreground == nullptr || dark == nullptr) {
    return FALSE;
  }
  // Even without a bar of ours: many window managers follow it.
  g_object_set(gtk_settings_get_default(), "gtk-application-prefer-dark-theme",
               static_cast<gboolean>(fl_value_get_bool(dark)), nullptr);
  gtk_window_set_title(self->window, fl_value_get_string(line));
  if (self->header_bar == nullptr) return TRUE;
  const gchar* under = fl_value_get_string(subtitle);
  gtk_header_bar_set_title(self->header_bar, fl_value_get_string(title));
  gtk_header_bar_set_subtitle(self->header_bar,
                              *under == '\0' ? nullptr : under);
  g_autofree gchar* css = g_strdup_printf(
      "headerbar.palinsestra { background: #%06x; color: #%06x;"
      " border: none; box-shadow: none; }"
      // Some themes give text and buttons colours of their own.
      "headerbar.palinsestra .title, headerbar.palinsestra .subtitle,"
      "headerbar.palinsestra button.titlebutton { color: #%06x;"
      " text-shadow: none; -gtk-icon-shadow: none; }",
      static_cast<guint>(fl_value_get_int(background)),
      static_cast<guint>(fl_value_get_int(foreground)),
      static_cast<guint>(fl_value_get_int(foreground)));
  gtk_css_provider_load_from_data(self->title_style, css, -1, nullptr);
  return TRUE;
}

static void window_method_cb(FlMethodChannel* channel, FlMethodCall* call,
                             gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  FlValue* args = fl_method_call_get_args(call);
  g_autoptr(FlMethodResponse) response = nullptr;
  const gchar* method = fl_method_call_get_name(call);
  const bool is_bool =
      args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_BOOL;
  const bool mini = strcmp(method, "setMiniPlayer") == 0;
  const bool awake = strcmp(method, "setKeepAwake") == 0;
  const bool on_top = strcmp(method, "setAlwaysOnTop") == 0;
  const bool present = strcmp(method, "present") == 0;
  if (strcmp(method, "getSystemDark") == 0) {
    g_autoptr(FlValue) dark = fl_value_new_bool(system_theme_dark(self));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(dark));
  } else if (strcmp(method, "setTitleBar") == 0 && args != nullptr &&
      fl_value_get_type(args) == FL_VALUE_TYPE_MAP &&
      set_title_bar(self, args)) {
    g_autoptr(FlValue) ok = fl_value_new_bool(TRUE);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(ok));
  } else if (is_bool && (mini || awake || on_top || present)) {
    // False if the desktop does not allow staying above other windows.
    gboolean done = TRUE;
    if (present) {
      gtk_window_present(self->window);
    } else if (on_top) {
      set_always_on_top(self, fl_value_get_bool(args));
      done = can_keep_above(self);
    } else if (mini) {
      set_mini_player(self, fl_value_get_bool(args));
      done = can_keep_above(self);
    } else {
      keep_awake_set(GTK_APPLICATION(self), self->window,
                     fl_value_get_bool(args));
    }
    g_autoptr(FlValue) ok = fl_value_new_bool(done);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(ok));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  g_autoptr(GError) error = nullptr;
  if (!fl_method_call_respond(call, response, &error)) {
    g_warning("palinsestra/window: %s", error->message);
  }
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  g_object_get(gtk_settings_get_default(), "gtk-application-prefer-dark-theme",
               &self->prefers_dark, nullptr);

  // For bars and panels that do not trace back to the menu entry.
  g_autofree gchar* exe = g_file_read_link("/proc/self/exe", nullptr);
  if (exe != nullptr) {
    g_autofree gchar* folder = g_path_get_dirname(exe);
    g_autofree gchar* icon =
        g_build_filename(folder, "palinsestra.png", nullptr);
    gtk_window_set_default_icon_from_file(icon, nullptr);
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->saved_width = 1280;
  self->saved_height = 720;
  gtk_window_set_default_size(window, self->saved_width, self->saved_height);

  if (wants_header_bar()) {
    self->header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_header_bar_set_title(self->header_bar, "Palinsestra");
    gtk_header_bar_set_show_close_button(self->header_bar, TRUE);
    // Always the same height, with or without the programme under the channel.
    gtk_header_bar_set_has_subtitle(self->header_bar, TRUE);
    GtkStyleContext* style =
        gtk_widget_get_style_context(GTK_WIDGET(self->header_bar));
    gtk_style_context_add_class(style, "palinsestra");
    self->title_style = gtk_css_provider_new();
    // For the whole screen: otherwise it would not apply to title and buttons.
    gtk_style_context_add_provider_for_screen(
        gdk_screen_get_default(), GTK_STYLE_PROVIDER(self->title_style),
        GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
    gtk_widget_show(GTK_WIDGET(self->header_bar));
    gtk_window_set_titlebar(window, GTK_WIDGET(self->header_bar));
  }

  gtk_window_set_title(window, "Palinsestra");

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  self->window = window;
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->window_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "palinsestra/window", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->window_channel,
                                            window_method_cb, self, nullptr);
  g_signal_connect_swapped(window, "size-allocate",
                           G_CALLBACK(size_allocate_cb), self);
  g_signal_connect_swapped(window, "window-state-event",
                           G_CALLBACK(window_state_cb), self);
  g_signal_connect_swapped(gtk_settings_get_default(), "notify::gtk-theme-name",
                           G_CALLBACK(theme_changed_cb), self);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->window_channel);
  g_clear_object(&self->title_style);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
