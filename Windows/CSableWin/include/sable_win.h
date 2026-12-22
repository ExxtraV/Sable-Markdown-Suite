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
    void (*escape)(void);         // Escape was pressed on the page
    int32_t (*link)(int32_t position, int32_t open); // nonzero when that character on the reading page is a link
    void (*activated)(void);      // the window came to the front
    int32_t (*may_close)(void);
    void (*edited)(void);         // a key, a paste, or an undo is done with, so it's safe to change the text again
    void (*step)(int32_t redo);   // undo or redo was asked for
    void (*laid_out)(void);       // lines may break in other places now
} SableCallbacks;

typedef struct {
    uint32_t paper, ink;
    int32_t dark;
    const uint16_t *body_font, *mono_font;
} SableLook;

/// What is drawn behind the words. A theme without shading, clouds, or lights is only its paper.
typedef struct {
    uint32_t paper, edge;
    uint32_t chrome;                // the color along the top edge, for the bars that sit there
    float vertical, horizontal;     // how opaque the edge color is at the top and bottom, and at the sides
    const uint32_t *cloud_colors;
    int32_t cloud_color_count;
    float cloud_opacity;
    const uint32_t *mote_colors;
    int32_t mote_color_count, mote_count;
    float drift;                    // 1 rises at an easy pace; a negative number falls
    int32_t soft;                   // large, out-of-focus lights instead of small sharp ones
} SableBackdrop;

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
#define SABLE_SCROLL_STANDARD 0
#define SABLE_SCROLL_ROOM 1
#define SABLE_SCROLL_CENTER 2
// How a button looks.
#define SABLE_ICON 0
#define SABLE_LETTER 1
#define SABLE_LETTER_BOLD 2
#define SABLE_LETTER_ITALIC 3
#define SABLE_LETTER_STRUCK 4
#define SABLE_FOCUS_LINES 5
#define SABLE_BUTTON 6
#define SABLE_SWITCH 7

/// Menus are added before the window opens. A parent of 0 is the menu bar. A command of 0 is a separator, and a key of 0
/// means the item has no shortcut of its own.
int32_t sable_add_menu(const uint16_t *title, int32_t parent);
void sable_add_item(int32_t menu, int32_t command, const uint16_t *title, int32_t key, int32_t modifiers);
void sable_clear_menu(int32_t menu);
void sable_check_item(int32_t command, int32_t on);
void sable_enable_item(int32_t command, int32_t on);
/// Every menu in one list, for full screen, where there is no menu bar.
void sable_show_menus(void);

/// The toolbar. Whether a button is on or grayed out follows its command, as it does for menu items.
void sable_bar_clear(void);
void sable_bar_add(int32_t command, int32_t kind, const uint16_t *glyph, const uint16_t *title, const uint16_t *tip, int32_t toggles, int32_t new_group);
void sable_bar_set(int32_t shows, int32_t hides_itself);

/// The settings window, filled from the top down. Beginning again replaces what's in it.
void sable_settings_begin(const uint16_t *title);
void sable_settings_heading(const uint16_t *text);
void sable_settings_note(const uint16_t *text);
/// A name on the left; what is added next goes to the right of it.
void sable_settings_row(const uint16_t *text);
void sable_settings_add(int32_t command, int32_t kind, const uint16_t *title, const uint16_t *glyph);
void sable_settings_swatch(int32_t command, const uint16_t *title, uint32_t paper, uint32_t ink);
void sable_settings_value(int32_t id, const uint16_t *text);
void sable_settings_set_value(int32_t id, const uint16_t *text);
void sable_settings_show(int32_t focused_command);
void sable_settings_close(void);
int32_t sable_settings_shown(void);

/// The text column's width at 100%, and what the page does as you write: SABLE_SCROLL_...
void sable_lay_out(int32_t width, int32_t scrolling);

/// `place` is left, top, right, bottom, and whether the window was maximized, or null for wherever Windows likes.
int32_t sable_start(const SableCallbacks *callbacks, const SableLook *look, const int32_t *place);
void sable_get_place(int32_t place[5]);
void sable_set_look(const SableLook *look);
void sable_set_backdrop(const SableBackdrop *backdrop);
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

/// Reading mode's page. `sable_format` applies to it between these two.
void sable_page_begin(const uint16_t *text, int32_t length);
void sable_page_paragraph(int32_t start, int32_t end, float line_spacing, float space_after, float indent, int32_t centered);
void sable_page_end(void);
void sable_show_reading(int32_t on);
void sable_page_select(int32_t start, int32_t end);
void sable_page_selection(int32_t *start, int32_t *end);
/// The first character of the line at the top of the window, in the document or on the reading page, whichever shows.
int32_t sable_top_position(void);
void sable_scroll_to_position(int32_t position);
void sable_open_link(const uint16_t *address);

/// Formatting between these two is drawn once, at the end, and never becomes an undo step.
void sable_begin_styling(void);
void sable_end_styling(void);
void sable_format(const SableFormat *format);
/// Only the color of some text, for paragraph focus.
void sable_tint(int32_t start, int32_t end, uint32_t color);
/// The look of the first character typed on an empty page.
void sable_set_base(const SableFormat *format);
void sable_format_paragraphs(int32_t start, int32_t end, float line_spacing, float space_after);

void sable_set_title(const uint16_t *title);
void sable_alert(const uint16_t *message);
/// 1 for yes, 0 for no, -1 for cancel.
int32_t sable_ask(const uint16_t *message, int32_t with_cancel);
int32_t sable_choose_file(int32_t saving, uint16_t *path, int32_t capacity);
/// `name` holds at least 32 units: the font in use, and then the one chosen. Returns 0 when nothing was.
int32_t sable_choose_font(uint16_t *name);
/// Writes beside the file and swaps it in, so a failure leaves the old file whole. Returns 0 or a Windows error code.
uint32_t sable_write_file(const uint16_t *path, const uint8_t *bytes, uint32_t length);

void sable_history(int32_t redo);
/// The line on the page, as it is broken now, that holds a character: where it starts, and how far down it is in pixels.
int32_t sable_line_start(int32_t position);
int32_t sable_next_line(int32_t position);
int32_t sable_line_y(int32_t position);
/// Points on the page as pixels, at the zoom in use.
int32_t sable_pixels(float points);

/// Ends the current undo step, so what follows is taken back on its own.
void sable_end_undo_step(void);
/// Percent, held to the Mac editor's range. The text column grows and shrinks with it, so lines keep their length.
void sable_set_zoom(int32_t percent);
int32_t sable_zoom(void);

// For the self-test: the same messages a keyboard sends.
void sable_type(uint16_t character);
void sable_press_return(void);
void sable_press_delete(void);
int32_t sable_can_undo(void);
/// How far the drawn cursor is from where the next character goes, sideways in pixels, and how tall it is.
void sable_read_cursor(int32_t *off_by, int32_t *height);
int32_t sable_column_width(void);
int32_t sable_bar_shown(void);
/// How far in the toolbar has glided, in percent.
int32_t sable_bar_glide(void);
void sable_focus_bar(void);
/// Animates whatever Windows is set to: the machines that run the checks have animations turned off.
void sable_always_animate(void);
/// Lets the window go about its business for a while.
void sable_wait(int32_t milliseconds);
/// How long this program has kept the processor busy so far.
int32_t sable_busy_milliseconds(void);
/// Whether what's behind the page shows through it.
int32_t sable_page_is_clear(void);
/// Whether the theme's lights are moving.
int32_t sable_lights_drift(void);
/// The color on the screen at a place in the window, in percent across and down.
uint32_t sable_screen_color(int32_t across, int32_t down);
int32_t sable_bar_count(void);
/// How many buttons the settings window has, or -1 when one of them doesn't fit in it.
int32_t sable_settings_count(void);
void sable_press_button(int32_t command);
/// How tall the window is, in pixels.
int32_t sable_page_height(void);
/// Scroll, and give back where the page ended up.
int32_t sable_scroll_to(int32_t y);
int32_t sable_scroll_bottom(void);
/// Clicks whichever part of the window Windows says is there: 0 for the page, 1 for what's behind it, or 2 for neither, in
/// which case the page is clicked anyway.
int32_t sable_click(int32_t position);
void sable_read_format(int32_t position, SableFormat *format);
#endif
