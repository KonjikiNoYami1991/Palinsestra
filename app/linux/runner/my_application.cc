// SPDX-License-Identifier: GPL-3.0-or-later
#include "my_application.h"

#include <flutter_linux/flutter_linux.h>

#include <cstring>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  // Canale "palinsestra/window": mini lettore sempre in primo piano.
  FlMethodChannel* window_channel;
  GtkWindow* window;
  // Barra del titolo dei desktop che la vogliono dentro la finestra (GNOME e
  // simili); negli altri la disegna il gestore delle finestre.
  GtkHeaderBar* header_bar;
  GtkCssProvider* title_style;
  gboolean mini;
  gint saved_width;
  gint saved_height;
  // Schermo acceso durante la visione (0 = nessuna richiesta attiva).
  gboolean on_top;
  guint inhibit_cookie;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Mini lettore: finestra 16:9 piccola e sopra le altre, poi ritorno alla
// dimensione di prima.
static void set_mini_player(MyApplication* self, gboolean on) {
  GtkWindow* window = self->window;
  if (on && !self->mini) {
    gtk_window_get_size(window, &self->saved_width, &self->saved_height);
    gtk_window_unmaximize(window);
    gtk_window_resize(window, 480, 270);
    gtk_window_set_keep_above(window, TRUE);
    self->mini = TRUE;
  } else if (!on && self->mini) {
    gtk_window_set_keep_above(window, self->on_top);
    gtk_window_resize(window, self->saved_width, self->saved_height);
    self->mini = FALSE;
  }
}

// Finestra sopra le altre (su Wayland decide il desktop, e può ignorarlo).
static void set_always_on_top(MyApplication* self, gboolean on) {
  self->on_top = on;
  if (!self->mini) gtk_window_set_keep_above(self->window, on);
}

// Niente salvaschermo né sospensione mentre si guarda (tramite la sessione
// del desktop: GNOME, KDE e gli altri che seguono le specifiche freedesktop).
static void set_keep_awake(MyApplication* self, gboolean on) {
  if (on && self->inhibit_cookie == 0) {
    self->inhibit_cookie = gtk_application_inhibit(
        GTK_APPLICATION(self), self->window,
        static_cast<GtkApplicationInhibitFlags>(GTK_APPLICATION_INHIBIT_IDLE |
                                                GTK_APPLICATION_INHIBIT_SUSPEND),
        "Riproduzione video in corso");
  } else if (!on && self->inhibit_cookie != 0) {
    gtk_application_uninhibit(GTK_APPLICATION(self), self->inhibit_cookie);
    self->inhibit_cookie = 0;
  }
}

// Il desktop mette titolo e pulsanti in una barra disegnata dall'app.
static gboolean wants_header_bar() {
  const gchar* desktop = g_getenv("XDG_CURRENT_DESKTOP");
  if (desktop == nullptr) return FALSE;
  static const gchar* const names[] = {"GNOME", "Unity", "Pantheon", "Budgie"};
  for (const gchar* name : names) {
    if (strstr(desktop, name) != nullptr) return TRUE;
  }
  return FALSE;
}

// Titolo e colori della barra. FALSE se manca qualcosa.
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
  // Anche senza barra nostra: molti gestori di finestre lo seguono.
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
      " border: none; box-shadow: none; }",
      static_cast<guint>(fl_value_get_int(background)),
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
  if (strcmp(method, "setTitleBar") == 0 && args != nullptr &&
      fl_value_get_type(args) == FL_VALUE_TYPE_MAP &&
      set_title_bar(self, args)) {
    g_autoptr(FlValue) ok = fl_value_new_bool(TRUE);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(ok));
  } else if (is_bool && (mini || awake || on_top || present)) {
    if (present) {
      gtk_window_present(self->window);
    } else if (on_top) {
      set_always_on_top(self, fl_value_get_bool(args));
    } else if (mini) {
      set_mini_player(self, fl_value_get_bool(args));
    } else {
      set_keep_awake(self, fl_value_get_bool(args));
    }
    g_autoptr(FlValue) ok = fl_value_new_bool(TRUE);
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

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  gtk_window_set_default_size(window, 1280, 720);

  if (wants_header_bar()) {
    self->header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_header_bar_set_title(self->header_bar, "Palinsestra");
    gtk_header_bar_set_show_close_button(self->header_bar, TRUE);
    // Sempre alta uguale, con o senza il programma sotto il canale.
    gtk_header_bar_set_has_subtitle(self->header_bar, TRUE);
    GtkStyleContext* style =
        gtk_widget_get_style_context(GTK_WIDGET(self->header_bar));
    gtk_style_context_add_class(style, "palinsestra");
    self->title_style = gtk_css_provider_new();
    gtk_style_context_add_provider(style,
                                   GTK_STYLE_PROVIDER(self->title_style),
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
