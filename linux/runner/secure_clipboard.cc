#include "secure_clipboard.h"

#include <gtk/gtk.h>

#include <cstring>

namespace {

constexpr char kChannelName[] = "com.keevault.keevault/secure_clipboard";
constexpr char kPasswordManagerHint[] = "x-kde-passwordManagerHint";
constexpr guint kInfoText = 0;
constexpr guint kInfoHint = 1;

// The clipboard owner (us) has to hand out the data whenever another app asks
// for it, so keep a private copy until ownership is lost.
struct SecretText {
  char* text;
  gsize length;
};

void get_cb(GtkClipboard*, GtkSelectionData* selection, guint info,
            gpointer user_data) {
  auto* secret = static_cast<SecretText*>(user_data);
  if (info == kInfoHint) {
    gtk_selection_data_set(selection, gdk_atom_intern(kPasswordManagerHint, FALSE),
                           8, reinterpret_cast<const guchar*>("secret"), 6);
  } else {
    gtk_selection_data_set_text(selection, secret->text,
                                static_cast<gint>(secret->length));
  }
}

// Called when something else takes the clipboard (including Dart clearing it).
void clear_cb(GtkClipboard*, gpointer user_data) {
  auto* secret = static_cast<SecretText*>(user_data);
  memset(secret->text, 0, secret->length);
  g_free(secret->text);
  g_free(secret);
}

bool copy_sensitive(const char* text) {
  static const GtkTargetEntry targets[] = {
      {const_cast<gchar*>("UTF8_STRING"), 0, kInfoText},
      {const_cast<gchar*>("text/plain;charset=utf-8"), 0, kInfoText},
      {const_cast<gchar*>("STRING"), 0, kInfoText},
      {const_cast<gchar*>("TEXT"), 0, kInfoText},
      {const_cast<gchar*>(kPasswordManagerHint), 0, kInfoHint},
  };
  auto* secret = static_cast<SecretText*>(g_malloc0(sizeof(SecretText)));
  secret->length = strlen(text);
  secret->text = g_strndup(text, secret->length);
  GtkClipboard* clipboard = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
  // On success GTK keeps our data until clear_cb. On failure it never calls it.
  if (!gtk_clipboard_set_with_data(clipboard, targets, G_N_ELEMENTS(targets),
                                   get_cb, clear_cb, secret)) {
    memset(secret->text, 0, secret->length);
    g_free(secret->text);
    g_free(secret);
    return false;
  }
  return true;
}

void method_call_cb(FlMethodChannel*, FlMethodCall* method_call, gpointer) {
  g_autoptr(FlMethodResponse) response = nullptr;
  if (strcmp(fl_method_call_get_name(method_call), "copySensitive") == 0) {
    FlValue* args = fl_method_call_get_args(method_call);
    FlValue* text = args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP
                        ? fl_value_lookup_string(args, "text")
                        : nullptr;
    if (text == nullptr || fl_value_get_type(text) != FL_VALUE_TYPE_STRING) {
      response = FL_METHOD_RESPONSE(fl_method_error_response_new(
          "INVALID_ARGUMENT", "Text cannot be null", nullptr));
    } else if (!copy_sensitive(fl_value_get_string(text))) {
      response = FL_METHOD_RESPONSE(fl_method_error_response_new(
          "CLIPBOARD_FAILED", "Could not take ownership of the clipboard",
          nullptr));
    } else {
      // false: the OS did not tell the user about the copy so the app should
      response = FL_METHOD_RESPONSE(
          fl_method_success_response_new(fl_value_new_bool(FALSE)));
    }
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(method_call, response, nullptr);
}

}  // namespace

void secure_clipboard_register(FlBinaryMessenger* messenger) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  // Lives for the whole life of the process
  FlMethodChannel* channel = fl_method_channel_new(
      messenger, kChannelName, FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, method_call_cb, nullptr,
                                            nullptr);
}
