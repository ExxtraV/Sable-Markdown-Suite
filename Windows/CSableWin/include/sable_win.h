#ifndef SABLE_WIN_H
#define SABLE_WIN_H
#include <stdint.h>

// The Win32 side of Sable Lightweight for Windows: one window holding one RichEdit control. It knows nothing about Markdown.
// Text crosses this boundary as UTF-16 with "\r" between paragraphs, which is how RichEdit counts characters.
// Built on Windows only; see docs/windows-spike.md.

typedef struct {
    int32_t start, end;
    uint32_t color;       // 0x00BBGGRR
    uint32_t background;  // the same, or SABLE_NO_COLOR
    float size;           // points
    uint8_t bold, italic, strike, underline, mono;
} SableFormat;
#define SABLE_NO_COLOR 0xFFFFFFFFu

typedef struct {
    void (*changed)(void);        // the text may have changed
    int32_t (*newline)(void);     // Return was pressed; nonzero when it was dealt with
    void (*moved)(void);          // the cursor or the selection changed
    void (*command)(int32_t id);  // a menu item or its shortcut
    void (*find)(int32_t action); // something happened in the find bar: SABLE_FIND_...
    void (*activated)(void);      // the window came to the front
    int32_t (*may_close)(void);
} SableCallbacks;

typedef struct {
    uint32_t paper, ink;
    int32_t dark;
    const uint16_t *body_font, *mono_font;
} SableLook;

// Macros rather than enums, so Swift sees plain Int32 constants.
#define SABLE_FIND_CHANGED 0
#define SABLE_FIND_NEXT 1
#define SABLE_FIND_PREVIOUS 2
#define SABLE_FIND_CLOSE 3
#define SABLE_CONTROL 1
#define SABLE_SHIFT 2
#define SABLE_UNDO 0
#define SABLE_REDO 1
#define SABLE_CUT 2
#define SABLE_COPY 3
#define SABLE_PASTE 4
#define SABLE_SELECT_ALL 5

/// Menus are added before the window opens. A parent of 0 is the menu bar. A command of 0 is a separator, and a key of 0
/// means the item has no shortcut of its own.
int32_t sable_add_menu(const uint16_t *title, int32_t parent);
void sable_add_item(int32_t menu, int32_t command, const uint16_t *title, int32_t key, int32_t modifiers);
void sable_clear_menu(int32_t menu);
void sable_check_item(int32_t command, int32_t on);
void sable_enable_item(int32_t command, int32_t on);

/// `place` is left, top, right, bottom, and whether the window was maximized, or null for wherever Windows likes.
int32_t sable_start(const SableCallbacks *callbacks, const SableLook *look, const int32_t *place);
void sable_get_place(int32_t place[5]);
void sable_set_look(const SableLook *look);
/// The color the menu bar really has on screen, for the self-test.
uint32_t sable_menu_bar_color(void);
int32_t sable_full_screen(void);
void sable_set_full_screen(int32_t on);
void sable_quit(void);
int32_t sable_loop(void);

int32_t sable_text_length(void);
int32_t sable_get_text(uint16_t *buffer, int32_t capacity);
/// Replaces the whole document and forgets the undo history.
void sable_set_text(const uint16_t *text, int32_t length);
/// Replaces a range as one undo step.
void sable_replace(int32_t start, int32_t end, const uint16_t *text, int32_t length);
void sable_get_selection(int32_t *start, int32_t *end);
void sable_select(int32_t start, int32_t end);
void sable_set_read_only(int32_t read_only);
/// What an ordinary Edit menu item does, in the find field when that's where the cursor is.
void sable_edit(int32_t action);

void sable_show_find(int32_t on);
int32_t sable_find_shown(void);
int32_t sable_find_text(uint16_t *buffer, int32_t capacity);
void sable_set_find_text(const uint16_t *text);
void sable_set_find_note(const uint16_t *text);

/// Formatting between these two is drawn once, at the end, and never becomes an undo step.
void sable_begin_styling(void);
void sable_end_styling(void);
void sable_format(const SableFormat *format);
/// The look of the first character typed on an empty page.
void sable_set_base(const SableFormat *format);
void sable_format_paragraphs(int32_t start, int32_t end, float line_spacing, float space_after);

void sable_set_title(const uint16_t *title);
void sable_alert(const uint16_t *message);
/// 1 for yes, 0 for no, -1 for cancel.
int32_t sable_ask(const uint16_t *message, int32_t with_cancel);
int32_t sable_choose_file(int32_t saving, uint16_t *path, int32_t capacity);
/// Writes beside the file and swaps it in, so a failure leaves the old file whole. Returns 0 or a Windows error code.
uint32_t sable_write_file(const uint16_t *path, const uint8_t *bytes, uint32_t length);

/// Ends the current undo step, so what follows is taken back on its own.
void sable_end_undo_step(void);
/// Percent, held to the Mac editor's range. The text column grows and shrinks with it, so lines keep their length.
void sable_set_zoom(int32_t percent);
int32_t sable_zoom(void);

// For the self-test: the same messages a keyboard sends.
void sable_type(uint16_t character);
void sable_press_return(void);
void sable_undo(void);
int32_t sable_can_undo(void);
/// How far the drawn cursor is from where the next character goes, sideways in pixels, and how tall it is.
void sable_read_cursor(int32_t *off_by, int32_t *height);
int32_t sable_column_width(void);
/// Where a character's line starts in the window, and how tall the window is, in pixels.
int32_t sable_line_y(int32_t position);
int32_t sable_page_height(void);
/// Scroll, and give back where the page ended up.
int32_t sable_scroll_to(int32_t y);
int32_t sable_scroll_bottom(void);
void sable_click(int32_t position);
void sable_read_format(int32_t position, SableFormat *format);
#endif
