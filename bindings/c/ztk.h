/* The native C ABI of ztk. Written by tools/api-gen.zig from src/api/: do not edit.
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * libztk has it beside the C API of Tcl and Tk. A ztk_ui is the app of
 * an interp after Tk_Init; a ztk_widget is a handle of a widget, which
 * gives ZTK_ERR_DESTROYED after the widget is destroyed. 0 is no
 * widget. Each call gives ZTK_OK or a ZTK_ERR_* code, and
 * ztk_last_error gives the name of the last error. */
#ifndef ZTK_H
#define ZTK_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct Tcl_Interp Tcl_Interp;
typedef struct ztk_ui ztk_ui;
typedef uint64_t ztk_widget;

enum {
    ZTK_OK = 0,
    ZTK_ERR_DESTROYED = 1,
    ZTK_ERR_NO_WIDGET = 2,
    ZTK_ERR_NOT_ANOTEBOOK = 3,
    ZTK_ERR_CANNOT_MANAGE = 4,
    ZTK_ERR_NOT_APAGE = 5,
    ZTK_ERR_PAGE_DISABLED = 6,
    ZTK_ERR_OUT_OF_MEMORY = 7,
    ZTK_ERR_BAD_ARGUMENT = 8,
    ZTK_ERR_REFUSED = 9,
};

/* The ztk_ui of the app of interp, or NULL before Tk_Init. */
ztk_ui *ztk_ui_of(Tcl_Interp *interp);
/* The handle of the widget of a Tk path, such as ".nb". */
int ztk_widget_of(ztk_ui *ui, const char *path, ztk_widget *out);
/* The Tk path of a widget. Valid until the next call. */
int ztk_widget_path(ztk_ui *ui, ztk_widget w, const char **out);
/* The name of the last error, such as "PageDisabled". */
const char *ztk_last_error(ztk_ui *ui);

/* ttk::notebook */

enum {
    ZTK_NOTEBOOK_TAB_STATE_NORMAL = 0,
    ZTK_NOTEBOOK_TAB_STATE_DISABLED = 1,
    ZTK_NOTEBOOK_TAB_STATE_HIDDEN = 2,
};

typedef struct {
    const char *text;
    bool set_state;
    int state;
    bool set_sticky;
    int64_t sticky;
    const char *image;
    const char *compound;
    bool set_underline;
    int64_t underline;
} ztk_notebook_tab_options;

int ztk_notebook_add(ztk_ui *ui, ztk_widget notebook, ztk_widget page, const ztk_notebook_tab_options *opts);

int ztk_notebook_insert(ztk_ui *ui, ztk_widget notebook, size_t at, ztk_widget page, const ztk_notebook_tab_options *opts);

int ztk_notebook_forget(ztk_ui *ui, ztk_widget notebook, ztk_widget page);

int ztk_notebook_hide(ztk_ui *ui, ztk_widget notebook, ztk_widget page);

int ztk_notebook_select(ztk_ui *ui, ztk_widget notebook, ztk_widget page);

int ztk_notebook_selected(ztk_ui *ui, ztk_widget notebook, ztk_widget *out);

int ztk_notebook_count(ztk_ui *ui, ztk_widget notebook, size_t *out);

int ztk_notebook_index(ztk_ui *ui, ztk_widget notebook, ztk_widget page, size_t *out);

int ztk_notebook_page_at(ztk_ui *ui, ztk_widget notebook, size_t at, ztk_widget *out);

int ztk_notebook_set_tab(ztk_ui *ui, ztk_widget notebook, ztk_widget page, const ztk_notebook_tab_options *opts);

int ztk_notebook_tab_text(ztk_ui *ui, ztk_widget notebook, ztk_widget page, const char **out, size_t *out_len);

int ztk_notebook_tab_state(ztk_ui *ui, ztk_widget notebook, ztk_widget page, int *out);

/* A callback of an option such as command: f(data, widget). */
typedef void (*ztk_callback)(void *data, ztk_widget w);
/* A variable of a widget, such as the text of an entry. 0 is none. */
typedef uint64_t ztk_var;

/* A variable with the text initial. */
int ztk_var_new(ztk_ui *ui, const char *initial, ztk_var *out);
int ztk_var_set(ztk_ui *ui, ztk_var v, const char *text);
/* The text of a variable. Valid until the next call. */
int ztk_var_get(ztk_ui *ui, ztk_var v, const char **out, size_t *out_len);
/* Destroys a widget and its children. */
int ztk_widget_destroy(ztk_ui *ui, ztk_widget w);

/* The values of the enum options. */
enum {
    ZTK_SIDE_TOP = 0,
    ZTK_SIDE_BOTTOM = 1,
    ZTK_SIDE_LEFT = 2,
    ZTK_SIDE_RIGHT = 3,
};
enum {
    ZTK_FILL_NONE = 0,
    ZTK_FILL_X = 1,
    ZTK_FILL_Y = 2,
    ZTK_FILL_BOTH = 3,
};
enum {
    ZTK_ANCHOR_N = 0,
    ZTK_ANCHOR_NE = 1,
    ZTK_ANCHOR_E = 2,
    ZTK_ANCHOR_SE = 3,
    ZTK_ANCHOR_S = 4,
    ZTK_ANCHOR_SW = 5,
    ZTK_ANCHOR_W = 6,
    ZTK_ANCHOR_NW = 7,
    ZTK_ANCHOR_CENTER = 8,
};
enum {
    ZTK_RELIEF_FLAT = 0,
    ZTK_RELIEF_RAISED = 1,
    ZTK_RELIEF_SUNKEN = 2,
    ZTK_RELIEF_GROOVE = 3,
    ZTK_RELIEF_RIDGE = 4,
    ZTK_RELIEF_SOLID = 5,
};
enum {
    ZTK_STATE_NORMAL = 0,
    ZTK_STATE_ACTIVE = 1,
    ZTK_STATE_DISABLED = 2,
};
enum {
    ZTK_ENTRY_STATE_NORMAL = 0,
    ZTK_ENTRY_STATE_DISABLED = 1,
    ZTK_ENTRY_STATE_READONLY = 2,
};
enum {
    ZTK_JUSTIFY_LEFT = 0,
    ZTK_JUSTIFY_CENTER = 1,
    ZTK_JUSTIFY_RIGHT = 2,
};
enum {
    ZTK_ORIENT_HORIZONTAL = 0,
    ZTK_ORIENT_VERTICAL = 1,
};
enum {
    ZTK_EDIT_STATE_NORMAL = 0,
    ZTK_EDIT_STATE_DISABLED = 1,
};
enum {
    ZTK_SELECT_MODE_BROWSE = 0,
    ZTK_SELECT_MODE_SINGLE = 1,
    ZTK_SELECT_MODE_MULTIPLE = 2,
    ZTK_SELECT_MODE_EXTENDED = 3,
};
enum {
    ZTK_WRAP_NONE = 0,
    ZTK_WRAP_CHAR = 1,
    ZTK_WRAP_WORD = 2,
};

/* frame: create, set, and get */

typedef struct {
    bool set_width;
    int64_t width;
    bool set_height;
    int64_t height;
    bool set_relief;
    int relief;
    bool set_borderwidth;
    int64_t borderwidth;
    const char *background;
    const char *a11y_name;
    const char *a11y_description;
} ztk_frame_options;

/* Makes a frame under parent (0 for "."). opts may be NULL. */
int ztk_frame_create(ztk_ui *ui, ztk_widget parent, const ztk_frame_options *opts, ztk_widget *out);
/* Sets the fields of opts that are set: a string that is not NULL, a
 * flag set_NAME, a callback that is not NULL, a variable that is not 0. */
int ztk_frame_set(ztk_ui *ui, ztk_widget w, const ztk_frame_options *opts);
int ztk_frame_get_width(ztk_ui *ui, ztk_widget w, int64_t *out);
int ztk_frame_get_height(ztk_ui *ui, ztk_widget w, int64_t *out);
int ztk_frame_get_relief(ztk_ui *ui, ztk_widget w, int *out);
int ztk_frame_get_borderwidth(ztk_ui *ui, ztk_widget w, int64_t *out);
int ztk_frame_get_background(ztk_ui *ui, ztk_widget w, const char **out, size_t *out_len);

/* label: create, set, and get */

typedef struct {
    const char *text;
    bool set_anchor;
    int anchor;
    bool set_wraplength;
    int64_t wraplength;
    const char *foreground;
    const char *background;
    const char *a11y_name;
    const char *a11y_description;
} ztk_label_options;

/* Makes a label under parent (0 for "."). opts may be NULL. */
int ztk_label_create(ztk_ui *ui, ztk_widget parent, const ztk_label_options *opts, ztk_widget *out);
/* Sets the fields of opts that are set: a string that is not NULL, a
 * flag set_NAME, a callback that is not NULL, a variable that is not 0. */
int ztk_label_set(ztk_ui *ui, ztk_widget w, const ztk_label_options *opts);
int ztk_label_get_text(ztk_ui *ui, ztk_widget w, const char **out, size_t *out_len);
int ztk_label_get_anchor(ztk_ui *ui, ztk_widget w, int *out);
int ztk_label_get_wraplength(ztk_ui *ui, ztk_widget w, int64_t *out);
int ztk_label_get_foreground(ztk_ui *ui, ztk_widget w, const char **out, size_t *out_len);
int ztk_label_get_background(ztk_ui *ui, ztk_widget w, const char **out, size_t *out_len);

/* button: create, set, and get */

typedef struct {
    const char *text;
    ztk_callback command;
    void *command_data;
    bool set_state;
    int state;
    bool set_width;
    int64_t width;
    bool set_anchor;
    int anchor;
    const char *a11y_name;
    const char *a11y_description;
} ztk_button_options;

/* Makes a button under parent (0 for "."). opts may be NULL. */
int ztk_button_create(ztk_ui *ui, ztk_widget parent, const ztk_button_options *opts, ztk_widget *out);
/* Sets the fields of opts that are set: a string that is not NULL, a
 * flag set_NAME, a callback that is not NULL, a variable that is not 0. */
int ztk_button_set(ztk_ui *ui, ztk_widget w, const ztk_button_options *opts);
int ztk_button_get_text(ztk_ui *ui, ztk_widget w, const char **out, size_t *out_len);
int ztk_button_get_state(ztk_ui *ui, ztk_widget w, int *out);
int ztk_button_get_width(ztk_ui *ui, ztk_widget w, int64_t *out);
int ztk_button_get_anchor(ztk_ui *ui, ztk_widget w, int *out);

/* entry: create, set, and get */

typedef struct {
    bool set_width;
    int64_t width;
    const char *show;
    bool set_state;
    int state;
    bool set_justify;
    int justify;
    ztk_var textvariable;
    const char *a11y_name;
    const char *a11y_description;
} ztk_entry_options;

/* Makes a entry under parent (0 for "."). opts may be NULL. */
int ztk_entry_create(ztk_ui *ui, ztk_widget parent, const ztk_entry_options *opts, ztk_widget *out);
/* Sets the fields of opts that are set: a string that is not NULL, a
 * flag set_NAME, a callback that is not NULL, a variable that is not 0. */
int ztk_entry_set(ztk_ui *ui, ztk_widget w, const ztk_entry_options *opts);
int ztk_entry_get_width(ztk_ui *ui, ztk_widget w, int64_t *out);
int ztk_entry_get_show(ztk_ui *ui, ztk_widget w, const char **out, size_t *out_len);
int ztk_entry_get_state(ztk_ui *ui, ztk_widget w, int *out);
int ztk_entry_get_justify(ztk_ui *ui, ztk_widget w, int *out);

/* checkbutton: create, set, and get */

typedef struct {
    const char *text;
    ztk_callback command;
    void *command_data;
    bool set_state;
    int state;
    ztk_var variable;
    const char *a11y_name;
    const char *a11y_description;
} ztk_checkbutton_options;

/* Makes a checkbutton under parent (0 for "."). opts may be NULL. */
int ztk_checkbutton_create(ztk_ui *ui, ztk_widget parent, const ztk_checkbutton_options *opts, ztk_widget *out);
/* Sets the fields of opts that are set: a string that is not NULL, a
 * flag set_NAME, a callback that is not NULL, a variable that is not 0. */
int ztk_checkbutton_set(ztk_ui *ui, ztk_widget w, const ztk_checkbutton_options *opts);
int ztk_checkbutton_get_text(ztk_ui *ui, ztk_widget w, const char **out, size_t *out_len);
int ztk_checkbutton_get_state(ztk_ui *ui, ztk_widget w, int *out);

/* radiobutton: create, set, and get */

typedef struct {
    const char *text;
    const char *value;
    ztk_var variable;
    ztk_callback command;
    void *command_data;
    bool set_state;
    int state;
    const char *a11y_name;
    const char *a11y_description;
} ztk_radiobutton_options;

/* Makes a radiobutton under parent (0 for "."). opts may be NULL. */
int ztk_radiobutton_create(ztk_ui *ui, ztk_widget parent, const ztk_radiobutton_options *opts, ztk_widget *out);
/* Sets the fields of opts that are set: a string that is not NULL, a
 * flag set_NAME, a callback that is not NULL, a variable that is not 0. */
int ztk_radiobutton_set(ztk_ui *ui, ztk_widget w, const ztk_radiobutton_options *opts);
int ztk_radiobutton_get_text(ztk_ui *ui, ztk_widget w, const char **out, size_t *out_len);
int ztk_radiobutton_get_value(ztk_ui *ui, ztk_widget w, const char **out, size_t *out_len);
int ztk_radiobutton_get_state(ztk_ui *ui, ztk_widget w, int *out);

/* scale: create, set, and get */

typedef struct {
    bool set_from;
    double from;
    bool set_to;
    double to;
    bool set_resolution;
    double resolution;
    bool set_orient;
    int orient;
    bool set_length;
    int64_t length;
    bool set_showvalue;
    bool showvalue;
    const char *label;
    ztk_var variable;
    ztk_callback command;
    void *command_data;
    bool set_state;
    int state;
    const char *a11y_name;
    const char *a11y_description;
} ztk_scale_options;

/* Makes a scale under parent (0 for "."). opts may be NULL. */
int ztk_scale_create(ztk_ui *ui, ztk_widget parent, const ztk_scale_options *opts, ztk_widget *out);
/* Sets the fields of opts that are set: a string that is not NULL, a
 * flag set_NAME, a callback that is not NULL, a variable that is not 0. */
int ztk_scale_set(ztk_ui *ui, ztk_widget w, const ztk_scale_options *opts);
int ztk_scale_get_from(ztk_ui *ui, ztk_widget w, double *out);
int ztk_scale_get_to(ztk_ui *ui, ztk_widget w, double *out);
int ztk_scale_get_resolution(ztk_ui *ui, ztk_widget w, double *out);
int ztk_scale_get_orient(ztk_ui *ui, ztk_widget w, int *out);
int ztk_scale_get_length(ztk_ui *ui, ztk_widget w, int64_t *out);
int ztk_scale_get_showvalue(ztk_ui *ui, ztk_widget w, bool *out);
int ztk_scale_get_label(ztk_ui *ui, ztk_widget w, const char **out, size_t *out_len);
int ztk_scale_get_state(ztk_ui *ui, ztk_widget w, int *out);

/* spinbox: create, set, and get */

typedef struct {
    bool set_from;
    double from;
    bool set_to;
    double to;
    bool set_increment;
    double increment;
    bool set_wrap;
    bool wrap;
    bool set_width;
    int64_t width;
    bool set_state;
    int state;
    bool set_justify;
    int justify;
    ztk_var textvariable;
    ztk_callback command;
    void *command_data;
    const char *a11y_name;
    const char *a11y_description;
} ztk_spinbox_options;

/* Makes a spinbox under parent (0 for "."). opts may be NULL. */
int ztk_spinbox_create(ztk_ui *ui, ztk_widget parent, const ztk_spinbox_options *opts, ztk_widget *out);
/* Sets the fields of opts that are set: a string that is not NULL, a
 * flag set_NAME, a callback that is not NULL, a variable that is not 0. */
int ztk_spinbox_set(ztk_ui *ui, ztk_widget w, const ztk_spinbox_options *opts);
int ztk_spinbox_get_from(ztk_ui *ui, ztk_widget w, double *out);
int ztk_spinbox_get_to(ztk_ui *ui, ztk_widget w, double *out);
int ztk_spinbox_get_increment(ztk_ui *ui, ztk_widget w, double *out);
int ztk_spinbox_get_wrap(ztk_ui *ui, ztk_widget w, bool *out);
int ztk_spinbox_get_width(ztk_ui *ui, ztk_widget w, int64_t *out);
int ztk_spinbox_get_state(ztk_ui *ui, ztk_widget w, int *out);
int ztk_spinbox_get_justify(ztk_ui *ui, ztk_widget w, int *out);

/* listbox: create, set, and get */

typedef struct {
    bool set_height;
    int64_t height;
    bool set_width;
    int64_t width;
    bool set_selectmode;
    int selectmode;
    bool set_state;
    int state;
    const char *a11y_name;
    const char *a11y_description;
} ztk_listbox_options;

/* Makes a listbox under parent (0 for "."). opts may be NULL. */
int ztk_listbox_create(ztk_ui *ui, ztk_widget parent, const ztk_listbox_options *opts, ztk_widget *out);
/* Sets the fields of opts that are set: a string that is not NULL, a
 * flag set_NAME, a callback that is not NULL, a variable that is not 0. */
int ztk_listbox_set(ztk_ui *ui, ztk_widget w, const ztk_listbox_options *opts);
int ztk_listbox_get_height(ztk_ui *ui, ztk_widget w, int64_t *out);
int ztk_listbox_get_width(ztk_ui *ui, ztk_widget w, int64_t *out);
int ztk_listbox_get_selectmode(ztk_ui *ui, ztk_widget w, int *out);
int ztk_listbox_get_state(ztk_ui *ui, ztk_widget w, int *out);

/* text: create, set, and get */

typedef struct {
    bool set_width;
    int64_t width;
    bool set_height;
    int64_t height;
    bool set_wrap;
    int wrap;
    bool set_state;
    int state;
    bool set_undo;
    bool undo;
    const char *a11y_name;
    const char *a11y_description;
} ztk_text_options;

/* Makes a text under parent (0 for "."). opts may be NULL. */
int ztk_text_create(ztk_ui *ui, ztk_widget parent, const ztk_text_options *opts, ztk_widget *out);
/* Sets the fields of opts that are set: a string that is not NULL, a
 * flag set_NAME, a callback that is not NULL, a variable that is not 0. */
int ztk_text_set(ztk_ui *ui, ztk_widget w, const ztk_text_options *opts);
int ztk_text_get_width(ztk_ui *ui, ztk_widget w, int64_t *out);
int ztk_text_get_height(ztk_ui *ui, ztk_widget w, int64_t *out);
int ztk_text_get_wrap(ztk_ui *ui, ztk_widget w, int *out);
int ztk_text_get_state(ztk_ui *ui, ztk_widget w, int *out);
int ztk_text_get_undo(ztk_ui *ui, ztk_widget w, bool *out);

/* ttk::notebook: create, set, and get */

typedef struct {
    bool set_width;
    int64_t width;
    bool set_height;
    int64_t height;
    const char *a11y_name;
    const char *a11y_description;
} ztk_notebook_options;

/* Makes a ttk::notebook under parent (0 for "."). opts may be NULL. */
int ztk_notebook_create(ztk_ui *ui, ztk_widget parent, const ztk_notebook_options *opts, ztk_widget *out);
/* Sets the fields of opts that are set: a string that is not NULL, a
 * flag set_NAME, a callback that is not NULL, a variable that is not 0. */
int ztk_notebook_set(ztk_ui *ui, ztk_widget w, const ztk_notebook_options *opts);
int ztk_notebook_get_width(ztk_ui *ui, ztk_widget w, int64_t *out);
int ztk_notebook_get_height(ztk_ui *ui, ztk_widget w, int64_t *out);

/* menu: create, set, and get */

typedef struct {
    bool set_tearoff;
    bool tearoff;
    const char *a11y_name;
    const char *a11y_description;
} ztk_menu_options;

/* Makes a menu under parent (0 for "."). opts may be NULL. */
int ztk_menu_create(ztk_ui *ui, ztk_widget parent, const ztk_menu_options *opts, ztk_widget *out);
/* Sets the fields of opts that are set: a string that is not NULL, a
 * flag set_NAME, a callback that is not NULL, a variable that is not 0. */
int ztk_menu_set(ztk_ui *ui, ztk_widget w, const ztk_menu_options *opts);
int ztk_menu_get_tearoff(ztk_ui *ui, ztk_widget w, bool *out);

#ifdef __cplusplus
}
#endif
#endif
