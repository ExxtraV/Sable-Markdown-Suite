#ifndef SABLE_CONTROLS_H
#define SABLE_CONTROLS_H
#include <windows.h>

// The toolbar and the settings window, both made of plain Windows buttons that draw themselves in the theme's colors.
// Being real buttons, they can be reached by keyboard and read aloud. host.c owns the window they belong to.

/// Sent to the main window when a button is pressed. Posted, so a button can be replaced by what it does.
#define RUN_COMMAND (WM_APP + 1)

void controls_start(HWND window, UINT dpi, void (*focus_page)(void));
void controls_set_look(COLORREF paper, COLORREF ink, int dark);
COLORREF tinted(int percent);

/// How much of the window's top edge belongs to the toolbar: nothing while it floats over the page.
int toolbar_band(void);
/// Puts the toolbar in its place, `below` pixels from the top.
void toolbar_place(int below);
/// The pointer moved somewhere over the page.
void toolbar_pointer(void);
void toolbar_focus(void);
void toolbar_full_screen(int on);

/// Lets the settings window have its Tab, Return, and Escape. Nonzero when the message was one of its own.
int settings_message(MSG *message);
int settings_owns(HWND view);

void controls_check(int command, int on);
void controls_enable(int command, int on);
#endif
