// SPDX-License-Identifier: GPL-3.0-or-later
#include <dlfcn.h>

#include "my_application.h"

// Flutter loads OpenGL ES by itself and, when it is missing, ends the program without a word:
// better to say which package to install.
static gboolean has_opengl_es() {
  if (dlopen("libGLESv2.so.2", RTLD_LAZY) != nullptr) return TRUE;
  const gchar* language = g_getenv("PALINSESTRA_LANG");
  if (language == nullptr) language = g_get_language_names()[0];
  const gchar* text =
      g_str_has_prefix(language, "it")
          ? "Manca la libreria libGLESv2.so.2, che serve a disegnare la finestra.\n"
            "Su Debian e Ubuntu: sudo apt install libgles2"
          : "The library libGLESv2.so.2, needed to draw the window, is missing.\n"
            "On Debian and Ubuntu: sudo apt install libgles2";
  g_printerr("Palinsestra: %s\n", text);
  if (gtk_init_check(nullptr, nullptr)) {
    GtkWidget* dialog =
        gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_ERROR,
                               GTK_BUTTONS_CLOSE, "%s", text);
    gtk_window_set_title(GTK_WINDOW(dialog), "Palinsestra");
    gtk_dialog_run(GTK_DIALOG(dialog));
    gtk_widget_destroy(dialog);
  }
  return FALSE;
}

int main(int argc, char** argv) {
  if (!has_opengl_es()) return 1;
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
