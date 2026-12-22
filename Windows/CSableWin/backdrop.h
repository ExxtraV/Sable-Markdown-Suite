#ifndef SABLE_BACKDROP_H
#define SABLE_BACKDROP_H
#include <windows.h>
#include "sable_win.h"

// What is behind the words: the paper, its shading toward the edges, and the drifting lights some themes have. It is a
// window of its own under the page. The page treats its paper color as clear, so this shows between the letters.

/// `page` is the window the pointer should reach through this one.
int backdrop_start(HWND window, UINT dpi, HWND (*page)(void));
/// Fills the window. The find bar's strip stays plain, and what's in it is never drawn over.
void backdrop_place(int width, int height, const RECT *strip, const HWND *in_strip, int count);
void backdrop_set(const SableBackdrop *look);
/// The color along the top edge, which the menu bar and the find bar share.
COLORREF backdrop_chrome(void);
/// Lets the lights drift again. They stop by themselves when another program comes forward.
void backdrop_wake(void);

/// Makes a child window's `clear` color see-through, and all of it as solid as `alpha` says. Needs the app's manifest, or
/// Windows refuses and the window stays as it was. Returns nonzero when it worked.
int see_through(HWND view, COLORREF clear, int alpha);
/// Whether Windows is set to show animations.
int animations_allowed(void);
#endif
