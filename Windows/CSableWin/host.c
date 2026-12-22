#ifdef _WIN32
#define UNICODE
#define _UNICODE
#define COBJMACROS
#define WIN32_LEAN_AND_MEAN
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#include <windows.h>
#include <initguid.h>
#include <ole2.h>
#include <commdlg.h>
#include <commctrl.h>
#include <richedit.h>
#include <richole.h>
#include <tom.h>
#include <dwmapi.h>
#include <uxtheme.h>
#include <shellapi.h>
#include <stdio.h>
#include "sable_win.h"
#include "controls.h"
#include "backdrop.h"

// Declared here because not every SDK exports it for C.
static const GUID IID_TextDocument = {0x8CC497C0, 0xA1DF, 0x11CE, {0x80, 0x98, 0x00, 0xAA, 0x00, 0x47, 0xBE, 0x5D}};

/// A pause this long between keystrokes ends one undo step and starts the next, as on the Mac.
static const ULONGLONG UNDO_PAUSE = 1500;

static HWND window, edit;
// Reading mode's page: a second control, so nothing it shows can touch the document or its undo history.
static HWND reader;
static ITextDocument *reader_document;
static int reading;
// The find bar: a label, the field, and a note such as "2 of 7".
static HWND find_label, find_field, find_note;
static int finding;
static ITextDocument *document;
/// What formatting applies to: the document, except while the reading page is being made.
static ITextDocument *canvas_document;
static SableCallbacks callbacks;
static uint32_t paper, ink;
static BSTR body_font, mono_font;
static HBRUSH paper_brush, chrome_brush;
/// Whether the page's paper color is clear, so the backdrop shows through.
static int clear_page;
int32_t sable_page_is_clear(void) { return clear_page; }
static UINT dpi = 96;
static int styling, composing, swallow_return, depth, restyled;
static ULONGLONG last_typed;
static const WCHAR APP_NAME[] = L"Sable Lightweight";

enum { MOST_MENUS = 32, MOST_SHORTCUTS = 64 };
static HMENU menu_bar, menus[MOST_MENUS];
static ACCEL shortcuts[MOST_SHORTCUTS];
static int menu_count, shortcut_count;
static WINDOWPLACEMENT before_full_screen;
static int page_width = 700, scrolling = SABLE_SCROLL_ROOM;

static int scaled(int value) { return MulDiv(value, (int)dpi, 96); }
static int zoomed(int value) { return MulDiv(scaled(value), sable_zoom(), 100); }
static void set_room(int pixels);
static int half_page(void);
static HWND page(void) { return reading ? reader : edit; }
static void focus_page(void) { SetFocus(page()); }
static int key_down(int key) { return (GetKeyState(key) & 0x8000) != 0; }

// The text sits in one centered column. The control fills the window, so its scroll bar stays at the edge.
static void lay_out(void) {
    RECT area;
    GetClientRect(window, &area);
    int band = toolbar_band(), bar = finding ? scaled(40) : 0;
    MoveWindow(edit, 0, band + bar, area.right, area.bottom - band - bar, TRUE);
    MoveWindow(reader, 0, band + bar, area.right, area.bottom - band - bar, TRUE);
    HWND held[] = {find_label, find_field, find_note};
    RECT strip = {0, band, area.right, band + bar};
    backdrop_place(area.right, area.bottom, &strip, held, finding ? 3 : 0);
    toolbar_place(band ? 0 : bar);
    if (finding) {
        int height = scaled(22), top = band + (bar - height) / 2, left = scaled(16), field = min(scaled(320), area.right / 2);
        MoveWindow(find_label, left, top, scaled(40), height, TRUE);
        MoveWindow(find_field, left + scaled(44), top, field, height, TRUE);
        MoveWindow(find_note, left + scaled(60) + field, top, max(0, area.right - left - scaled(60) - field), height, TRUE);
    }
    GetClientRect(edit, &area);
    int margin = max(scaled(24), (int)(area.right - zoomed(page_width)) / 2);
    RECT column = {margin, scaled(36), max(margin + scaled(80), area.right - margin), area.bottom};
    SendMessageW(edit, EM_SETRECT, 0, (LPARAM)&column);
    SendMessageW(reader, EM_SETRECT, 0, (LPARAM)&column);
    set_room(half_page());
    if (document) callbacks.laid_out();
}

// The empty space under the last line is spacing after the last paragraph, so it moves along when another becomes last.
// RichEdit counts it as part of the line, and scrolls to keep the whole line in view when you type there. So the room is
// half a window, as on the Mac, only while scrolling. While typing it's what already shows below the line, which leaves
// the page where it is.
static float room;

static float points(int pixels) { return (float)MulDiv(pixels, 72 * 100, (int)dpi) / (float)sable_zoom(); }
static int page_height(void) {
    RECT area;
    GetClientRect(edit, &area);
    return area.bottom;
}
static int half_page(void) {
    int half = max(0, page_height() / 2 - scaled(24));
    return scrolling == SABLE_SCROLL_STANDARD ? min(scaled(36), half) : half;
}
/// The least that stays empty under the line being written.
static int breathing_room(void) { return min(scaled(84), half_page()); }
static int line_top(int32_t position) {
    POINTL point = {0, 0};
    SendMessageW(edit, EM_POSFROMCHAR, (WPARAM)&point, position);
    return (int)point.y;
}
static int scroll_position(void) {
    POINT point = {0, 0};
    SendMessageW(edit, EM_GETSCROLLPOS, 0, (LPARAM)&point);
    return (int)point.y;
}

static void leave_room(void) {
    int32_t end = sable_text_length();
    ITextRange *range = NULL;
    ITextPara *paragraph = NULL;
    if (FAILED(ITextDocument_Range(document, end, end, &range)) || !range) return;
    if (SUCCEEDED(ITextRange_GetPara(range, &paragraph)) && paragraph) {
        float now = 0;
        ITextPara_GetSpaceAfter(paragraph, &now);
        if (now - room > 0.5f || room - now > 0.5f) ITextPara_SetSpaceAfter(paragraph, room);
        ITextPara_Release(paragraph);
    }
    ITextRange_Release(range);
}

static void set_room(int pixels) {
    float wanted = points(pixels);
    if (wanted - room < 0.5f && room - wanted < 0.5f) return;
    room = wanted;
    sable_begin_styling();
    sable_end_styling();
}

static void prepare_to_scroll(void) {
    set_room(half_page());
    line_top(sable_text_length()); // lays out the page to its end, or scrolling right after opening a file would stop short
}

static int line_height(void) { return zoomed(40); }

static void prepare_to_type(void) {
    int below = page_height() - line_top(sable_text_length()) - line_height();
    set_room(max(breathing_room(), min(half_page(), below)));
}

/// A new paragraph briefly has the room twice, which scrolls the page too far. Goes back to scrolling only as far as the
/// cursor needs.
static void settle(int before) {
    int now = scroll_position();
    if (now <= before) return;
    int32_t start, end;
    sable_get_selection(&start, &end);
    int top = line_top(end) + now - before;
    int wanted = before + max(0, top + line_height() + breathing_room() - page_height());
    if (top < 0 || wanted >= now) return;
    POINT point = {0, wanted};
    SendMessageW(edit, EM_SETSCROLLPOS, 0, (LPARAM)&point);
}

/// Keeps the line being written in the middle of the window, once there are enough lines above it.
static void center_line(void) {
    int32_t start, end;
    sable_get_selection(&start, &end);
    int now = scroll_position(), wanted = max(0, now + line_top(end) - page_height() / 2 + scaled(24));
    if (wanted == now) return;
    POINT point = {0, wanted};
    SendMessageW(edit, EM_SETSCROLLPOS, 0, (LPARAM)&point);
}

static void paste_plain(void) { SendMessageW(edit, EM_PASTESPECIAL, CF_UNICODETEXT, 0); }

static float size_of(ITextRange *range) {
    ITextFont *font = NULL;
    float size = 0;
    if (range && SUCCEEDED(ITextRange_GetFont(range, &font)) && font) {
        ITextFont_GetSize(font, &size);
        ITextFont_Release(font);
    }
    return size;
}

// RichEdit places the cursor from the line as it was before the styling changed it, and keeps the size it had for the next
// character, so it has to be told to look again. Going through the selection object keeps typing in one undo step.
static void place_cursor(void) {
    CHARRANGE range;
    SendMessageW(edit, EM_EXGETSEL, 0, (LPARAM)&range);
    if (range.cpMin != range.cpMax || GetFocus() != edit) return;
    ITextSelection *selection = NULL;
    ITextDocument_GetSelection(document, &selection);
    if (!selection) return;
    ITextRange *before = NULL;
    if (range.cpMin > 0) ITextDocument_Range(document, range.cpMin - 1, range.cpMin, &before);
    long character = 13;
    if (before) ITextRange_GetChar(before, &character);
    float wanted = size_of(before), current = size_of((ITextRange *)selection);
    // Stepping away and back picks up the new size. It ends the undo step, so only when the size really changed.
    if (character != 13 && wanted > 0 && wanted != current) ITextSelection_SetRange(selection, range.cpMin - 1, range.cpMin - 1);
    ITextSelection_SetRange(selection, range.cpMin, range.cpMin);
    if (before) ITextRange_Release(before);
    ITextSelection_Release(selection);
}

static LRESULT handle(HWND view, UINT message, WPARAM wide, LPARAM data);

static LRESULT CALLBACK edit_proc(HWND view, UINT message, WPARAM wide, LPARAM data, UINT_PTR id, DWORD_PTR context) {
    (void)id; (void)context;
    int types = 0, adds_lines = 0, before = 0, centers = 0, edits = 0;
    if (message == WM_MOUSEMOVE) toolbar_pointer();
    if (depth == 0) {
        edits = message == WM_KEYDOWN || message == WM_CHAR || message == WM_PASTE || message == WM_CUT || message == WM_IME_ENDCOMPOSITION;
        switch (message) {
        case WM_MOUSEWHEEL: case WM_VSCROLL: case WM_NCMOUSEMOVE: case WM_NCLBUTTONDOWN:
            prepare_to_scroll();
            break;
        case WM_KEYDOWN:
            types = wide != VK_PRIOR && wide != VK_NEXT && wide != VK_CONTROL && wide != VK_SHIFT;
            adds_lines = wide == VK_RETURN || (wide == 'V' && key_down(VK_CONTROL)) || (wide == VK_INSERT && key_down(VK_SHIFT));
            break;
        case WM_CHAR: case WM_LBUTTONDOWN: types = 1; break;
        case WM_PASTE: types = adds_lines = 1; break;
        }
    }
    if (types) {
        centers = scrolling == SABLE_SCROLL_CENTER && message != WM_LBUTTONDOWN;
        if (centers) { set_room(half_page()); adds_lines = 1; } else prepare_to_type();
        before = scroll_position();
        if (adds_lines) SendMessageW(edit, WM_SETREDRAW, FALSE, 0);
    }
    depth++;
    LRESULT result = handle(view, message, wide, data);
    if (depth == 1) {
        static CHARRANGE last;
        CHARRANGE range;
        SendMessageW(edit, EM_EXGETSEL, 0, (LPARAM)&range);
        if (range.cpMin != last.cpMin || range.cpMax != last.cpMax) {
            last = range;
            if (!styling && !composing && callbacks.moved) {
                // Following the cursor only changes colors, so it needs no placing, which would lose the up and down
                // arrows' column.
                int was = restyled;
                callbacks.moved();
                restyled = was;
            }
        }
    }
    if (edits && !composing) callbacks.edited();
    if (--depth == 0 && restyled) {
        restyled = 0;
        depth++;
        place_cursor();
        depth--;
    }
    if (centers) center_line(); else if (types) settle(before);
    if (adds_lines) {
        SendMessageW(edit, WM_SETREDRAW, TRUE, 0);
        InvalidateRect(edit, NULL, FALSE);
    }
    return result;
}

static LRESULT handle(HWND view, UINT message, WPARAM wide, LPARAM data) {
    switch (message) {
    case WM_PASTE:
        paste_plain();
        return 0;
    case WM_MOUSEWHEEL:
        if (GET_KEYSTATE_WPARAM(wide) & MK_CONTROL) {
            static int turned;
            turned += GET_WHEEL_DELTA_WPARAM(wide);
            int steps = turned / (WHEEL_DELTA / 2); // half a notch is 5%
            turned %= WHEEL_DELTA / 2;
            if (steps) sable_set_zoom(sable_zoom() + steps * 5);
            return 0;
        }
        break;
    case WM_IME_STARTCOMPOSITION:
        composing = 1;
        break;
    case WM_IME_ENDCOMPOSITION: {
        LRESULT result = DefSubclassProc(view, message, wide, data);
        composing = 0;
        if (callbacks.changed) callbacks.changed();
        return result;
    }
    case WM_KEYDOWN: {
        int control = key_down(VK_CONTROL) && !key_down(VK_MENU);
        if (wide == VK_RETURN && !control && !composing) {
            swallow_return = 0;
            if (SendMessageW(edit, EM_GETOPTIONS, 0, 0) & ECO_READONLY) break;
            SendMessageW(edit, EM_STOPGROUPTYPING, 0, 0);
            if (!key_down(VK_SHIFT) && callbacks.newline && callbacks.newline()) {
                swallow_return = 1;
                return 0;
            }
            if (key_down(VK_SHIFT)) {
                // RichEdit's soft break isn't Markdown, so Shift+Return is an ordinary new line.
                int32_t start, end;
                sable_get_selection(&start, &end);
                sable_replace(start, end, (const uint16_t *)L"\r", 1);
                sable_select(start + 1, start + 1);
                swallow_return = 1;
                return 0;
            }
            break;
        }
        if ((control && wide == 'V') || (wide == VK_INSERT && key_down(VK_SHIFT))) {
            paste_plain();
            return 0;
        }
        if (control && (wide == 'Z' || wide == 'Y')) {
            callbacks.step(wide == 'Y' || key_down(VK_SHIFT));
            return 0;
        }
        if (wide == VK_ESCAPE) {
            callbacks.escape();
            return 0;
        }
        if (wide == VK_F6) { toolbar_focus(); return 0; }
        if (control && (wide == VK_OEM_PLUS || wide == VK_ADD)) { sable_set_zoom(sable_zoom() + 5); return 0; }
        if (control && (wide == VK_OEM_MINUS || wide == VK_SUBTRACT)) { sable_set_zoom(sable_zoom() - 5); return 0; }
        if (control && (wide == '0' || wide == VK_NUMPAD0)) { sable_set_zoom(100); return 0; }
        // RichEdit has its own shortcuts for bold, alignment, and spacing. None of them exist in a Markdown file.
        if (control && ((wide >= '0' && wide <= '9') || (wide >= 'A' && wide <= 'Z') || wide >= VK_OEM_1)
            && !(wide == 'A' || wide == 'C' || wide == 'X')) return 0;
        break;
    }
    case WM_SYSKEYDOWN:
        if (wide == VK_BACK) { callbacks.step(key_down(VK_SHIFT)); return 0; } // Alt+Backspace, the old way to undo
        break;
    case WM_CHAR: {
        if (wide == '\r' && swallow_return) { swallow_return = 0; return 0; }
        if (key_down(VK_CONTROL) && !key_down(VK_MENU) && (wide < 32 || wide == 127)) return 0;
        ULONGLONG now = GetTickCount64();
        if (now - last_typed > UNDO_PAUSE) SendMessageW(edit, EM_STOPGROUPTYPING, 0, 0);
        last_typed = now;
        break;
    }
    }
    return DefSubclassProc(view, message, wide, data);
}

// MARK: Reading mode

/// The character under the pointer, or -1 when it's over empty paper.
static int32_t character_under(LPARAM data) {
    POINTL point = {(short)LOWORD(data), (short)HIWORD(data)}, left = {0, 0}, right = {0, 0};
    int32_t position = (int32_t)SendMessageW(reader, EM_CHARFROMPOS, 0, (LPARAM)&point);
    SendMessageW(reader, EM_POSFROMCHAR, (WPARAM)&left, position);
    SendMessageW(reader, EM_POSFROMCHAR, (WPARAM)&right, position + 1);
    int below = point.y >= left.y && point.y < left.y + line_height();
    return below && point.x >= left.x && (right.y != left.y || point.x < right.x) ? position : -1;
}

static LRESULT CALLBACK reader_proc(HWND view, UINT message, WPARAM wide, LPARAM data, UINT_PTR id, DWORD_PTR context) {
    (void)id; (void)context;
    switch (message) {
    case WM_MOUSEMOVE:
        toolbar_pointer();
        break;
    case WM_SETFOCUS: {
        LRESULT result = DefSubclassProc(view, message, wide, data);
        HideCaret(view);
        return result;
    }
    case WM_SETCURSOR: {
        POINT point;
        GetCursorPos(&point);
        ScreenToClient(view, &point);
        int32_t position = LOWORD(data) == HTCLIENT ? character_under(MAKELPARAM(point.x, point.y)) : -1;
        if (position < 0 || !callbacks.link(position, 0)) break;
        SetCursor(LoadCursorW(NULL, (LPCWSTR)IDC_HAND));
        return TRUE;
    }
    case WM_LBUTTONUP: {
        LRESULT result = DefSubclassProc(view, message, wide, data);
        CHARRANGE range;
        SendMessageW(view, EM_EXGETSEL, 0, (LPARAM)&range);
        int32_t position = range.cpMin == range.cpMax ? character_under(data) : -1;
        if (position >= 0) callbacks.link(position, 1);
        return result;
    }
    case WM_MOUSEWHEEL:
        if (GET_KEYSTATE_WPARAM(wide) & MK_CONTROL) return SendMessageW(edit, message, wide, data);
        break;
    case WM_KEYDOWN: {
        // There is no cursor to move, so the arrows move the page.
        int control = key_down(VK_CONTROL);
        if (control && (wide == VK_OEM_PLUS || wide == VK_ADD || wide == VK_OEM_MINUS || wide == VK_SUBTRACT || wide == '0' || wide == VK_NUMPAD0))
            return SendMessageW(edit, message, wide, data);
        if (key_down(VK_SHIFT) && wide != VK_SPACE) break;
        int scroll = wide == VK_UP ? SB_LINEUP : wide == VK_DOWN ? SB_LINEDOWN : wide == VK_PRIOR ? SB_PAGEUP
            : wide == VK_NEXT ? SB_PAGEDOWN : wide == VK_HOME ? SB_TOP : wide == VK_END ? SB_BOTTOM
            : wide == VK_SPACE ? (key_down(VK_SHIFT) ? SB_PAGEUP : SB_PAGEDOWN) : -1;
        if (scroll >= 0) { SendMessageW(view, WM_VSCROLL, (WPARAM)scroll, 0); return 0; }
        if (wide == VK_ESCAPE) { callbacks.escape(); return 0; }
        if (wide == VK_F6) { toolbar_focus(); return 0; }
        break;
    }
    }
    return DefSubclassProc(view, message, wide, data);
}

void sable_page_begin(const uint16_t *text, int32_t length) {
    long count;
    ITextRange *range = NULL;
    SendMessageW(reader, EM_SETREADONLY, FALSE, 0);
    canvas_document = reader_document;
    ITextDocument_Freeze(reader_document, &count);
    ITextDocument_Range(reader_document, 0, 0x3FFFFFFF, &range);
    if (!range) return;
    BSTR string = SysAllocStringLen((const OLECHAR *)text, (UINT)length);
    ITextRange_SetText(range, string);
    SysFreeString(string);
    ITextRange_Release(range);
}

void sable_page_end(void) {
    long count;
    ITextDocument_Unfreeze(reader_document, &count);
    canvas_document = document;
    SendMessageW(reader, EM_SETREADONLY, TRUE, 0);
}

void sable_page_paragraph(int32_t start, int32_t end, float line_spacing, float space_after, float indent, int32_t centered) {
    ITextRange *range = NULL;
    ITextPara *paragraph = NULL;
    ITextDocument_Range(reader_document, start, end, &range);
    if (range && SUCCEEDED(ITextRange_GetPara(range, &paragraph)) && paragraph) {
        ITextPara_SetLineSpacing(paragraph, tomLineSpaceMultiple, line_spacing);
        ITextPara_SetSpaceAfter(paragraph, space_after);
        ITextPara_SetIndents(paragraph, 0, indent, 0);
        ITextPara_SetAlignment(paragraph, centered ? tomAlignCenter : tomAlignLeft);
        ITextPara_Release(paragraph);
    }
    if (range) ITextRange_Release(range);
}

void sable_show_reading(int32_t on) {
    reading = on;
    ShowWindow(on ? reader : edit, SW_SHOWNA);
    ShowWindow(on ? edit : reader, SW_HIDE);
    focus_page();
}

void sable_page_select(int32_t start, int32_t end) {
    CHARRANGE range = {start, end};
    SendMessageW(reader, EM_EXSETSEL, 0, (LPARAM)&range);
    SendMessageW(reader, EM_SCROLLCARET, 0, 0);
}
void sable_page_selection(int32_t *start, int32_t *end) {
    CHARRANGE range;
    SendMessageW(reader, EM_EXGETSEL, 0, (LPARAM)&range);
    *start = range.cpMin;
    *end = range.cpMax;
}

int32_t sable_top_position(void) {
    return (int32_t)SendMessageW(page(), EM_LINEINDEX, (WPARAM)SendMessageW(page(), EM_GETFIRSTVISIBLELINE, 0, 0), 0);
}
void sable_scroll_to_position(int32_t position) {
    if (!reading) prepare_to_scroll();
    LRESULT line = SendMessageW(page(), EM_EXLINEFROMCHAR, 0, position);
    SendMessageW(page(), EM_LINESCROLL, 0, line - SendMessageW(page(), EM_GETFIRSTVISIBLELINE, 0, 0));
}

void sable_open_link(const uint16_t *address) { ShellExecuteW(window, L"open", (LPCWSTR)address, NULL, NULL, SW_SHOWNORMAL); }

static LRESULT CALLBACK find_proc(HWND view, UINT message, WPARAM wide, LPARAM data, UINT_PTR id, DWORD_PTR context) {
    (void)id; (void)context;
    if (message == WM_KEYDOWN) {
        switch (wide) {
        case VK_RETURN: callbacks.find(key_down(VK_SHIFT) ? SABLE_FIND_PREVIOUS : SABLE_FIND_NEXT); return 0;
        case VK_ESCAPE: callbacks.find(SABLE_FIND_CLOSE); return 0;
        case VK_TAB: focus_page(); return 0;
        }
    }
    if (message == WM_CHAR && (wide == '\r' || wide == '\t' || wide == 27)) return 0;
    return DefSubclassProc(view, message, wide, data);
}

// MARK: Menu bar colors

// Windows draws the menu bar light whatever the title bar does, and has no documented way to change that. What follows are
// the messages it sends itself while drawing one. Should a later Windows stop sending them, the bar just goes back to
// its usual look.
enum { DRAW_MENU_BAR = 0x0091, DRAW_MENU_BAR_ITEM = 0x0092 };
typedef struct { HMENU menu; HDC canvas; DWORD flags; } MenuBarDrawing;
typedef struct { DRAWITEMSTRUCT item; MenuBarDrawing bar; int position; } MenuBarItemDrawing; // more follows, unused here

/// A high contrast theme's colors were chosen for a reason, so they stay.
static int colors_menu_bar(void) {
    HIGHCONTRASTW contrast = {0};
    contrast.cbSize = sizeof contrast;
    return !(SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof contrast, &contrast, 0) && (contrast.dwFlags & HCF_HIGHCONTRASTON));
}

static void fill(HDC canvas, const RECT *area, COLORREF color) {
    HBRUSH brush = CreateSolidBrush(color);
    FillRect(canvas, area, brush);
    DeleteObject(brush);
}

/// Where the bar is, measured from the window's own corner.
static int menu_bar_area(RECT *area) {
    MENUBARINFO info = {0};
    RECT frame;
    info.cbSize = sizeof info;
    if (!GetMenuBarInfo(window, OBJID_MENU, 0, &info)) return 0;
    GetWindowRect(window, &frame);
    *area = info.rcBar;
    OffsetRect(area, -frame.left, -frame.top);
    return 1;
}

static void draw_menu_bar_item(const MenuBarItemDrawing *drawing) {
    WCHAR title[64] = L"";
    MENUITEMINFOW info = {0};
    info.cbSize = sizeof info;
    info.fMask = MIIM_STRING;
    info.dwTypeData = title;
    info.cch = 63;
    GetMenuItemInfoW(drawing->bar.menu, (UINT)drawing->position, TRUE, &info);
    UINT state = drawing->item.itemState;
    RECT area = drawing->item.rcItem;
    HDC canvas = drawing->bar.canvas;
    fill(canvas, &area, state & ODS_SELECTED ? tinted(20) : state & ODS_HOTLIGHT ? tinted(12) : backdrop_chrome());
    SetBkMode(canvas, TRANSPARENT);
    SetTextColor(canvas, state & (ODS_INACTIVE | ODS_GRAYED | ODS_DISABLED) ? tinted(60) : ink);
    DrawTextW(canvas, title, -1, &area, DT_CENTER | DT_SINGLELINE | DT_VCENTER | (state & ODS_NOACCEL ? DT_HIDEPREFIX : 0));
}

/// Windows leaves a pale line between the bar and the page.
static void cover_menu_line(void) {
    RECT line;
    if (!menu_bar_area(&line)) return;
    line.top = line.bottom;
    line.bottom += 1;
    HDC canvas = GetWindowDC(window);
    fill(canvas, &line, backdrop_chrome());
    ReleaseDC(window, canvas);
}

/// The menus that drop down follow the app's preferred mode, which Windows offers only by number.
static void color_drop_downs(int dark) {
    HMODULE themes = GetModuleHandleW(L"uxtheme.dll");
    if (!themes) return;
    int (WINAPI *prefer)(int) = (int (WINAPI *)(int))(void *)GetProcAddress(themes, MAKEINTRESOURCEA(135));
    void (WINAPI *flush)(void) = (void (WINAPI *)(void))(void *)GetProcAddress(themes, MAKEINTRESOURCEA(136));
    if (prefer) prefer(dark ? 2 : 3);
    if (flush) flush();
}

uint32_t sable_menu_bar_color(void) {
    RECT area;
    RedrawWindow(window, NULL, NULL, RDW_FRAME | RDW_INVALIDATE | RDW_UPDATENOW);
    if (!menu_bar_area(&area)) return CLR_INVALID;
    HDC canvas = GetWindowDC(window);
    COLORREF color = GetPixel(canvas, area.right - scaled(8), (area.top + area.bottom) / 2);
    ReleaseDC(window, canvas);
    return color;
}

/// Sent to the window itself, just after it comes to the front.
#define WAKE (WM_APP + 2)

static LRESULT CALLBACK window_proc(HWND view, UINT message, WPARAM wide, LPARAM data) {
    switch (message) {
    case WM_SIZE:
        if (edit && wide != SIZE_MINIMIZED) lay_out();
        return 0;
    case WM_SETFOCUS:
        if (edit) focus_page();
        return 0;
    case WM_MOUSEMOVE:
        toolbar_pointer();
        break;
    case WAKE:
        backdrop_wake();
        return 0;
    case RUN_COMMAND:
        if (!composing) callbacks.command((int32_t)wide);
        return 0;
    case WM_SYSCOMMAND:
        // Alt and F10 open the menus in full screen too, where there is no menu bar. Alt+Space is the window's own menu.
        if ((wide & 0xFFF0) == SC_KEYMENU && sable_full_screen() && data != ' ') { sable_show_menus(); return 0; }
        break;
    case WM_COMMAND:
        if ((HWND)data == edit && edit) {
            if (HIWORD(wide) == EN_CHANGE && !styling && !composing && callbacks.changed) callbacks.changed();
            return 0;
        }
        if ((HWND)data == find_field && find_field) {
            if (HIWORD(wide) == EN_CHANGE) callbacks.find(SABLE_FIND_CHANGED);
            return 0;
        }
        if (!data && edit) {
            // From the menu or a shortcut. A half-composed word belongs to the input method until it's done.
            if (!composing) callbacks.command(LOWORD(wide));
            return 0;
        }
        break;
    case DRAW_MENU_BAR: {
        RECT area;
        if (!data || !colors_menu_bar() || !menu_bar_area(&area)) break;
        fill(((const MenuBarDrawing *)data)->canvas, &area, backdrop_chrome());
        return 0;
    }
    case DRAW_MENU_BAR_ITEM: {
        if (!data || !colors_menu_bar()) break;
        draw_menu_bar_item((const MenuBarItemDrawing *)data);
        return 0;
    }
    case WM_NCPAINT:
    case WM_NCACTIVATE: {
        LRESULT result = DefWindowProcW(view, message, wide, data);
        if (window && colors_menu_bar()) cover_menu_line();
        return result;
    }
    case WM_CTLCOLOREDIT:
    case WM_CTLCOLORSTATIC:
        SetTextColor((HDC)wide, ink);
        SetBkColor((HDC)wide, backdrop_chrome());
        return (LRESULT)(chrome_brush ? chrome_brush : paper_brush);
    case WM_ACTIVATE:
        if (LOWORD(wide) != WA_INACTIVE && edit) {
            callbacks.activated();
            PostMessageW(view, WAKE, 0, 0); // once Windows agrees that it's in front
        }
        break;
    case WM_CLOSE:
        if (callbacks.may_close && !callbacks.may_close()) return 0;
        break;
    case WM_QUERYENDSESSION:
        return callbacks.may_close ? callbacks.may_close() : TRUE;
    case WM_DESTROY:
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(view, message, wide, data);
}

void sable_set_look(const SableLook *look) {
    HBRUSH old = paper_brush;
    paper = look->paper;
    ink = look->ink;
    SysFreeString(body_font);
    SysFreeString(mono_font);
    body_font = SysAllocString((const OLECHAR *)look->body_font);
    mono_font = SysAllocString((const OLECHAR *)look->mono_font);
    paper_brush = CreateSolidBrush(paper);
    controls_set_look(paper, ink, look->dark);
    if (window) {
        BOOL dark = look->dark;
        SetClassLongPtrW(window, GCLP_HBRBACKGROUND, (LONG_PTR)paper_brush);
        DwmSetWindowAttribute(window, 20 /* DWMWA_USE_IMMERSIVE_DARK_MODE */, &dark, sizeof dark);
        color_drop_downs(dark);
        DrawMenuBar(window);
        InvalidateRect(window, NULL, TRUE);
    }
    if (edit) {
        SendMessageW(edit, EM_SETBKGNDCOLOR, 0, paper);
        SetWindowTheme(edit, look->dark ? L"DarkMode_Explorer" : L"Explorer", NULL); // the scroll bar
        SendMessageW(reader, EM_SETBKGNDCOLOR, 0, paper);
        SetWindowTheme(reader, look->dark ? L"DarkMode_Explorer" : L"Explorer", NULL);
        clear_page = see_through(edit, paper, 255) && see_through(reader, paper, 255);
    }
    if (old) DeleteObject(old);
}

void sable_set_backdrop(const SableBackdrop *backdrop) {
    HBRUSH old = chrome_brush;
    backdrop_set(backdrop);
    chrome_brush = CreateSolidBrush(backdrop_chrome());
    if (old) DeleteObject(old);
    DrawMenuBar(window);
    RedrawWindow(window, NULL, NULL, RDW_INVALIDATE | RDW_ALLCHILDREN);
}

void sable_set_base(const SableFormat *format) {
    CHARFORMAT2W base = {0};
    base.cbSize = sizeof base;
    base.dwMask = CFM_FACE | CFM_SIZE | CFM_COLOR;
    base.yHeight = (LONG)(format->size * 20);
    base.crTextColor = format->color;
    lstrcpynW(base.szFaceName, body_font, LF_FACESIZE);
    styling++;
    SendMessageW(edit, EM_SETCHARFORMAT, SCF_DEFAULT, (LPARAM)&base);
    SendMessageW(edit, EM_SETCHARFORMAT, SCF_SELECTION, (LPARAM)&base);
    SendMessageW(edit, EM_EMPTYUNDOBUFFER, 0, 0);
    styling--;
}

int32_t sable_start(const SableCallbacks *functions, const SableLook *look, const int32_t *place) {
    callbacks = *functions;
    SetProcessDPIAware();
    if (FAILED(OleInitialize(NULL)) || !LoadLibraryExW(L"Msftedit.dll", NULL, LOAD_LIBRARY_SEARCH_SYSTEM32)) return 0;
    HDC screen = GetDC(NULL);
    dpi = (UINT)GetDeviceCaps(screen, LOGPIXELSX);
    ReleaseDC(NULL, screen);
    sable_set_look(look);

    WNDCLASSW class = {0};
    class.lpfnWndProc = window_proc;
    class.hInstance = GetModuleHandleW(NULL);
    class.hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW);
    class.hbrBackground = paper_brush;
    class.lpszClassName = L"SableLightweight";
    if (!RegisterClassW(&class)) return 0;

    window = CreateWindowExW(0, class.lpszClassName, APP_NAME, WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN, CW_USEDEFAULT, CW_USEDEFAULT,
                             scaled(960), scaled(720), NULL, menu_bar, class.hInstance, NULL);
    if (!window) return 0;

    edit = CreateWindowExW(0, MSFTEDIT_CLASS, L"", WS_CHILD | WS_VISIBLE | WS_CLIPSIBLINGS | WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_NOHIDESEL,
                           0, 0, 10, 10, window, NULL, class.hInstance, NULL);
    reader = CreateWindowExW(0, MSFTEDIT_CLASS, L"", WS_CHILD | WS_CLIPSIBLINGS | WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_NOHIDESEL | ES_READONLY,
                             0, 0, 10, 10, window, NULL, class.hInstance, NULL);
    if (!edit || !reader || !backdrop_start(window, dpi, page)) return 0;
    controls_start(window, dpi, focus_page);
    HFONT font = CreateFontW(-scaled(14), 0, 0, 0, FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0, CLEARTYPE_QUALITY, 0, L"Segoe UI");
    // The label comes just before the field, which is how a screen reader knows what the field is called.
    find_label = CreateWindowExW(0, L"STATIC", L"Find", WS_CHILD, 0, 0, 10, 10, window, NULL, class.hInstance, NULL);
    find_field = CreateWindowExW(0, L"EDIT", L"", WS_CHILD | WS_BORDER | ES_AUTOHSCROLL, 0, 0, 10, 10, window, NULL, class.hInstance, NULL);
    find_note = CreateWindowExW(0, L"STATIC", L"", WS_CHILD, 0, 0, 10, 10, window, NULL, class.hInstance, NULL);
    SendMessageW(find_label, WM_SETFONT, (WPARAM)font, 0);
    SendMessageW(find_field, WM_SETFONT, (WPARAM)font, 0);
    SendMessageW(find_note, WM_SETFONT, (WPARAM)font, 0);
    SetWindowSubclass(find_field, find_proc, 2, 0);
    sable_set_look(look);
    IRichEditOle *ole = NULL;
    SendMessageW(edit, EM_GETOLEINTERFACE, 0, (LPARAM)&ole);
    if (!ole || FAILED(IUnknown_QueryInterface((IUnknown *)ole, &IID_TextDocument, (void **)&document))) return 0;
    IUnknown_Release((IUnknown *)ole);
    canvas_document = document;
    ole = NULL;
    SendMessageW(reader, EM_GETOLEINTERFACE, 0, (LPARAM)&ole);
    if (!ole || FAILED(IUnknown_QueryInterface((IUnknown *)ole, &IID_TextDocument, (void **)&reader_document))) return 0;
    IUnknown_Release((IUnknown *)ole);
    SetWindowSubclass(reader, reader_proc, 4, 0);
    RevokeDragDrop(reader);
    SendMessageW(reader, EM_EXLIMITTEXT, 0, 0x7FFFFFFE);
    SendMessageW(reader, EM_SETEVENTMASK, 0, 0);
    SendMessageW(reader, EM_SETUNDOLIMIT, 0, 0);
    SetWindowSubclass(edit, edit_proc, 1, 0);
    RevokeDragDrop(edit); // dropped text could carry fonts and pictures
    SendMessageW(edit, EM_EXLIMITTEXT, 0, 0x7FFFFFFE);
    SendMessageW(edit, EM_SETEVENTMASK, 0, ENM_CHANGE);
    SendMessageW(edit, EM_SETUNDOLIMIT, 1000, 0);
    // No automatic font switching or keyboard-driven formatting: every attribute comes from the Markdown.
    SendMessageW(edit, EM_SETLANGOPTIONS, 0, SendMessageW(edit, EM_GETLANGOPTIONS, 0, 0) & ~(LRESULT)IMF_AUTOKEYBOARD);
    lay_out();
    if (place) {
        // Windows moves the window onto a screen by itself if the one it was on is gone.
        WINDOWPLACEMENT placement = {0};
        placement.length = sizeof placement;
        placement.showCmd = place[4] ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL;
        placement.rcNormalPosition = (RECT){place[0], place[1], place[2], place[3]};
        SetWindowPlacement(window, &placement);
    } else ShowWindow(window, SW_SHOWDEFAULT);
    UpdateWindow(window);
    SetFocus(edit);
    return 1;
}

int32_t sable_loop(void) {
    HACCEL accelerators = CreateAcceleratorTableW(shortcuts, shortcut_count);
    MSG message;
    while (GetMessageW(&message, NULL, 0, 0) > 0) {
        // A shortcut pressed in the settings window isn't meant for the page behind it.
        if (settings_message(&message)) continue;
        if (TranslateAcceleratorW(window, accelerators, &message)) continue;
        TranslateMessage(&message);
        DispatchMessageW(&message);
    }
    return (int32_t)message.wParam;
}

void sable_quit(void) { SendMessageW(window, WM_CLOSE, 0, 0); }

void sable_get_place(int32_t place[5]) {
    WINDOWPLACEMENT placement = {0};
    placement.length = sizeof placement;
    GetWindowPlacement(window, &placement);
    if (sable_full_screen()) placement = before_full_screen;
    RECT area = placement.rcNormalPosition;
    place[0] = area.left; place[1] = area.top; place[2] = area.right; place[3] = area.bottom;
    place[4] = placement.showCmd == SW_SHOWMAXIMIZED;
}

int32_t sable_full_screen(void) { return window && !(GetWindowLongPtrW(window, GWL_STYLE) & WS_CAPTION); }

void sable_set_full_screen(int32_t on) {
    if (!on == !sable_full_screen()) return;
    LONG_PTR style = GetWindowLongPtrW(window, GWL_STYLE);
    if (on) {
        MONITORINFO monitor = {0};
        monitor.cbSize = sizeof monitor;
        before_full_screen.length = sizeof before_full_screen;
        GetWindowPlacement(window, &before_full_screen);
        GetMonitorInfoW(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST), &monitor);
        SetMenu(window, NULL);
        toolbar_full_screen(1);
        SetWindowLongPtrW(window, GWL_STYLE, style & ~(LONG_PTR)WS_OVERLAPPEDWINDOW);
        SetWindowPos(window, HWND_TOP, monitor.rcMonitor.left, monitor.rcMonitor.top, monitor.rcMonitor.right - monitor.rcMonitor.left,
                     monitor.rcMonitor.bottom - monitor.rcMonitor.top, SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
    } else {
        SetWindowLongPtrW(window, GWL_STYLE, style | WS_OVERLAPPEDWINDOW);
        SetMenu(window, menu_bar);
        toolbar_full_screen(0);
        SetWindowPlacement(window, &before_full_screen);
        SetWindowPos(window, NULL, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
    }
}

// MARK: Menus

int32_t sable_add_menu(const uint16_t *title, int32_t parent) {
    if (menu_count == MOST_MENUS) return 0;
    if (!menu_bar) menu_bar = CreateMenu();
    menus[menu_count] = CreatePopupMenu();
    AppendMenuW(parent ? menus[parent - 1] : menu_bar, MF_POPUP, (UINT_PTR)menus[menu_count], (LPCWSTR)title);
    return ++menu_count;
}

void sable_add_item(int32_t menu, int32_t command, const uint16_t *title, int32_t key, int32_t modifiers) {
    if (menu < 1 || menu > menu_count) return;
    AppendMenuW(menus[menu - 1], command ? MF_STRING : MF_SEPARATOR, (UINT_PTR)command, command ? (LPCWSTR)title : NULL);
    if (!key || shortcut_count == MOST_SHORTCUTS) return;
    BYTE flags = FVIRTKEY | (modifiers & SABLE_CONTROL ? FCONTROL : 0) | (modifiers & SABLE_SHIFT ? FSHIFT : 0);
    shortcuts[shortcut_count++] = (ACCEL){flags, (WORD)key, (WORD)command};
}

void sable_clear_menu(int32_t menu) {
    if (menu < 1 || menu > menu_count) return;
    while (DeleteMenu(menus[menu - 1], 0, MF_BYPOSITION)) {}
}

void sable_check_item(int32_t command, int32_t on) {
    CheckMenuItem(menu_bar, (UINT)command, MF_BYCOMMAND | (on ? MF_CHECKED : MF_UNCHECKED));
    controls_check(command, on);
}
void sable_enable_item(int32_t command, int32_t on) {
    EnableMenuItem(menu_bar, (UINT)command, MF_BYCOMMAND | (on ? MF_ENABLED : MF_GRAYED));
    controls_enable(command, on);
}

/// The menu bar's menus in one list, borrowed while it's open.
void sable_show_menus(void) {
    HMENU list = CreatePopupMenu();
    int count = GetMenuItemCount(menu_bar);
    for (int index = 0; index < count; index++) {
        WCHAR title[64] = L"";
        GetMenuStringW(menu_bar, (UINT)index, title, 64, MF_BYPOSITION);
        AppendMenuW(list, MF_POPUP, (UINT_PTR)GetSubMenu(menu_bar, index), title);
    }
    RECT area;
    GetClientRect(window, &area);
    POINT corner = {area.right / 2 - scaled(60), scaled(56)};
    ClientToScreen(window, &corner);
    TrackPopupMenu(list, TPM_LEFTALIGN | TPM_TOPALIGN, corner.x, corner.y, 0, window, NULL);
    while (count-- > 0) RemoveMenu(list, (UINT)count, MF_BYPOSITION); // or they'd be destroyed with the list
    DestroyMenu(list);
}

void sable_lay_out(int32_t width, int32_t scroll) {
    page_width = width;
    scrolling = scroll;
    if (edit) lay_out();
}

void sable_edit(int32_t action) {
    HWND target = finding && GetFocus() == find_field ? find_field : page();
    switch (action) {
    case SABLE_UNDO: if (target == edit) callbacks.step(0); else SendMessageW(target, EM_UNDO, 0, 0); break;
    case SABLE_REDO: if (target == edit) callbacks.step(1); break;
    case SABLE_CUT: SendMessageW(target, WM_CUT, 0, 0); break;
    case SABLE_COPY: SendMessageW(target, WM_COPY, 0, 0); break;
    case SABLE_PASTE: SendMessageW(target, WM_PASTE, 0, 0); break;
    case SABLE_SELECT_ALL: SendMessageW(target, EM_SETSEL, 0, -1); break;
    }
}

// MARK: Find

void sable_show_find(int32_t on) {
    finding = on;
    int show = on ? SW_SHOW : SW_HIDE;
    if (!on) focus_page();
    ShowWindow(find_label, show);
    ShowWindow(find_field, show);
    ShowWindow(find_note, show);
    lay_out();
    if (on) {
        SetFocus(find_field);
        SendMessageW(find_field, EM_SETSEL, 0, -1);
    }
}
int32_t sable_find_shown(void) { return finding; }
int32_t sable_find_text(uint16_t *buffer, int32_t capacity) { return GetWindowTextW(find_field, (LPWSTR)buffer, capacity); }
void sable_set_find_text(const uint16_t *text) { SetWindowTextW(find_field, (LPCWSTR)text); }
void sable_set_find_note(const uint16_t *text) { SetWindowTextW(find_note, (LPCWSTR)text); }

// MARK: Text

static ITextRange *range_of(int32_t start, int32_t end) {
    ITextRange *range = NULL;
    ITextDocument_Range(canvas_document, start, end, &range);
    return range;
}

int32_t sable_text_length(void) {
    GETTEXTLENGTHEX query = {GTL_NUMCHARS | GTL_PRECISE, 1200};
    return (int32_t)SendMessageW(edit, EM_GETTEXTLENGTHEX, (WPARAM)&query, 0);
}

int32_t sable_get_text(uint16_t *buffer, int32_t capacity) {
    GETTEXTEX query = {(DWORD)capacity * sizeof(uint16_t), GT_DEFAULT, 1200, NULL, NULL};
    return (int32_t)SendMessageW(edit, EM_GETTEXTEX, (WPARAM)&query, (LPARAM)buffer);
}

static void put(int32_t start, int32_t end, const uint16_t *text, int32_t length) {
    // Through the object model rather than WM_SETTEXT, which would read text that begins "{\rtf" as formatting.
    ITextRange *range = range_of(start, end);
    if (!range) return;
    BSTR string = SysAllocStringLen((const OLECHAR *)text, (UINT)length);
    ITextRange_SetText(range, string);
    SysFreeString(string);
    ITextRange_Release(range);
}

void sable_set_text(const uint16_t *text, int32_t length) {
    styling++;
    put(0, sable_text_length(), text, length);
    SendMessageW(edit, EM_EMPTYUNDOBUFFER, 0, 0);
    sable_select(0, 0);
    styling--;
}

void sable_replace(int32_t start, int32_t end, const uint16_t *text, int32_t length) { put(start, end, text, length); }

void sable_get_selection(int32_t *start, int32_t *end) {
    CHARRANGE range;
    SendMessageW(edit, EM_EXGETSEL, 0, (LPARAM)&range);
    *start = range.cpMin;
    *end = range.cpMax;
}

void sable_select(int32_t start, int32_t end) {
    CHARRANGE range = {start, end};
    SendMessageW(edit, EM_EXSETSEL, 0, (LPARAM)&range);
    SendMessageW(edit, EM_SCROLLCARET, 0, 0);
}

void sable_set_read_only(int32_t read_only) { SendMessageW(edit, EM_SETREADONLY, (WPARAM)read_only, 0); }

// MARK: Styling

static int was_read_only;

void sable_begin_styling(void) {
    long count;
    // A page that can't be edited can't be styled either.
    if (styling++ == 0) {
        was_read_only = (SendMessageW(edit, EM_GETOPTIONS, 0, 0) & ECO_READONLY) != 0;
        if (was_read_only) SendMessageW(edit, EM_SETREADONLY, FALSE, 0);
    }
    ITextDocument_Freeze(document, &count);
    ITextDocument_Undo(document, tomSuspend, NULL);
}

void sable_end_styling(void) {
    long count;
    leave_room();
    ITextDocument_Undo(document, tomResume, NULL);
    ITextDocument_Unfreeze(document, &count);
    if (styling == 1 && was_read_only) SendMessageW(edit, EM_SETREADONLY, TRUE, 0);
    styling--;
    restyled = 1;
}

void sable_format(const SableFormat *format) {
    ITextRange *range = range_of(format->start, format->end);
    ITextFont *font = NULL;
    if (range && SUCCEEDED(ITextRange_GetFont(range, &font)) && font) {
        ITextFont_SetName(font, format->mono ? mono_font : body_font);
        ITextFont_SetSize(font, format->size);
        ITextFont_SetForeColor(font, (long)format->color);
        ITextFont_SetBackColor(font, format->background == SABLE_NO_COLOR ? tomAutoColor : (long)format->background);
        ITextFont_SetBold(font, format->bold ? tomTrue : tomFalse);
        ITextFont_SetItalic(font, format->italic ? tomTrue : tomFalse);
        ITextFont_SetStrikeThrough(font, format->strike ? tomTrue : tomFalse);
        ITextFont_SetUnderline(font, format->underline ? tomSingle : tomNone);
        ITextFont_Release(font);
    }
    if (range) ITextRange_Release(range);
}

void sable_tint(int32_t start, int32_t end, uint32_t color) {
    ITextRange *range = range_of(start, end);
    ITextFont *font = NULL;
    if (range && SUCCEEDED(ITextRange_GetFont(range, &font)) && font) {
        ITextFont_SetForeColor(font, (long)color);
        ITextFont_Release(font);
    }
    if (range) ITextRange_Release(range);
}

int32_t sable_line_start(int32_t position) {
    return (int32_t)SendMessageW(edit, EM_LINEINDEX, (WPARAM)SendMessageW(edit, EM_EXLINEFROMCHAR, 0, position), 0);
}
int32_t sable_next_line(int32_t position) {
    // Below the window RichEdit puts off breaking lines until something there is asked for, and says there are no more.
    line_top(min(position + 500, sable_text_length()));
    LRESULT line = SendMessageW(edit, EM_EXLINEFROMCHAR, 0, position);
    int32_t next = (int32_t)SendMessageW(edit, EM_LINEINDEX, (WPARAM)(line + 1), 0);
    return next > position ? next : sable_text_length();
}
int32_t sable_line_y(int32_t position) { return line_top(position); }
int32_t sable_pixels(float size) { return (int32_t)(size * (float)dpi / 72 * (float)sable_zoom() / 100); }

void sable_format_paragraphs(int32_t start, int32_t end, float line_spacing, float space_after) {
    ITextRange *range = range_of(start, end);
    ITextPara *paragraph = NULL;
    if (range && SUCCEEDED(ITextRange_GetPara(range, &paragraph)) && paragraph) {
        ITextPara_SetLineSpacing(paragraph, tomLineSpaceMultiple, line_spacing);
        ITextPara_SetSpaceAfter(paragraph, space_after);
        ITextPara_Release(paragraph);
    }
    if (range) ITextRange_Release(range);
}

void sable_history(int32_t redo) { SendMessageW(edit, redo ? EM_REDO : EM_UNDO, 0, 0); }
void sable_end_undo_step(void) { SendMessageW(edit, EM_STOPGROUPTYPING, 0, 0); }

int32_t sable_zoom(void) {
    int numerator = 0, denominator = 0;
    if (edit) SendMessageW(edit, EM_GETZOOM, (WPARAM)&numerator, (LPARAM)&denominator);
    return numerator > 0 && denominator > 0 ? MulDiv(numerator, 100, denominator) : 100;
}

void sable_set_zoom(int32_t percent) {
    percent = max(65, min(200, percent));
    if (percent == sable_zoom()) return;
    SendMessageW(edit, EM_SETZOOM, (WPARAM)percent, 100);
    SendMessageW(reader, EM_SETZOOM, (WPARAM)percent, 100);
    lay_out();
}

// MARK: Dialogs and files

void sable_set_title(const uint16_t *title) { SetWindowTextW(window, (LPCWSTR)title); }
void sable_alert(const uint16_t *message) { MessageBoxW(window, (LPCWSTR)message, APP_NAME, MB_OK | MB_ICONINFORMATION); }

int32_t sable_ask(const uint16_t *message, int32_t with_cancel) {
    int answer = MessageBoxW(window, (LPCWSTR)message, APP_NAME, (with_cancel ? MB_YESNOCANCEL : MB_YESNO | MB_DEFBUTTON2) | MB_ICONWARNING);
    return answer == IDYES ? 1 : answer == IDNO ? 0 : -1;
}

int32_t sable_choose_file(int32_t saving, uint16_t *path, int32_t capacity) {
    OPENFILENAMEW dialog = {0};
    dialog.lStructSize = sizeof dialog;
    dialog.hwndOwner = window;
    dialog.lpstrFilter = L"Markdown and text\0*.md;*.markdown;*.txt\0All files\0*.*\0";
    dialog.lpstrFile = (LPWSTR)path;
    dialog.nMaxFile = (DWORD)capacity;
    dialog.lpstrDefExt = L"md";
    dialog.Flags = OFN_EXPLORER | OFN_NOCHANGEDIR | (saving ? OFN_OVERWRITEPROMPT : OFN_FILEMUSTEXIST | OFN_HIDEREADONLY);
    return saving ? GetSaveFileNameW(&dialog) : GetOpenFileNameW(&dialog);
}

int32_t sable_choose_font(uint16_t *name) {
    LOGFONTW chosen = {0};
    CHOOSEFONTW dialog = {0};
    lstrcpynW(chosen.lfFaceName, (LPCWSTR)name, LF_FACESIZE);
    chosen.lfCharSet = DEFAULT_CHARSET;
    dialog.lStructSize = sizeof dialog;
    dialog.hwndOwner = window;
    dialog.lpLogFont = &chosen;
    dialog.Flags = CF_SCREENFONTS | CF_INITTOLOGFONTSTRUCT | CF_NOSIZESEL | CF_NOSTYLESEL | CF_NOSCRIPTSEL | CF_NOVERTFONTS | CF_FORCEFONTEXIST;
    if (!ChooseFontW(&dialog)) return 0;
    lstrcpynW((LPWSTR)name, chosen.lfFaceName, LF_FACESIZE);
    return 1;
}

uint32_t sable_write_file(const uint16_t *requested, const uint8_t *bytes, uint32_t length) {
    static WCHAR target[32768], fresh[32768], backup[32768];
    lstrcpynW(target, (LPCWSTR)requested, 32700);
    int exists = 0;
    // A link is followed, so saving changes the file it points to instead of replacing the link.
    HANDLE file = CreateFileW(target, 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, 0, NULL);
    if (file != INVALID_HANDLE_VALUE) {
        exists = 1;
        DWORD size = GetFinalPathNameByHandleW(file, target, 32700, 0);
        DWORD error = GetLastError();
        CloseHandle(file);
        if (size == 0 || size >= 32700) return size == 0 && error ? error : ERROR_BAD_PATHNAME;
    } else if (GetLastError() != ERROR_FILE_NOT_FOUND) {
        return GetLastError();
    }
    unsigned stamp = (unsigned)(GetTickCount64() ^ GetCurrentProcessId());
    _snwprintf(fresh, 32767, L"%ls.%08x.new", target, stamp);
    _snwprintf(backup, 32767, L"%ls.%08x.old", target, stamp);

    file = CreateFileW(fresh, GENERIC_WRITE, 0, NULL, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, NULL);
    if (file == INVALID_HANDLE_VALUE) return GetLastError();
    DWORD written = 0, error = 0;
    if (!WriteFile(file, bytes, length, &written, NULL) || !FlushFileBuffers(file)) error = GetLastError();
    else if (written != length) error = ERROR_WRITE_FAULT;
    CloseHandle(file);
    if (!error) {
        if (exists) {
            if (!ReplaceFileW(target, fresh, backup, 0, NULL, NULL)) {
                error = GetLastError();
                // The one failure that leaves the old file under its backup name: put it back.
                if (error == ERROR_UNABLE_TO_MOVE_REPLACEMENT_2) MoveFileW(backup, target);
            } else {
                DeleteFileW(backup);
            }
        } else if (!MoveFileW(fresh, target)) {
            error = GetLastError();
        }
    }
    if (error) DeleteFileW(fresh);
    return error;
}

// MARK: Self-test

void sable_type(uint16_t character) {
    SendMessageW(edit, WM_CHAR, character, 1);
    UpdateWindow(edit);
}
void sable_press_return(void) {
    SendMessageW(edit, WM_KEYDOWN, VK_RETURN, 1);
    SendMessageW(edit, WM_CHAR, '\r', 1);
    UpdateWindow(edit);
}
void sable_press_delete(void) {
    SendMessageW(edit, WM_KEYDOWN, VK_DELETE, 1);
    UpdateWindow(edit);
}
void sable_focus_bar(void) { toolbar_focus(); }

void sable_wait(int32_t milliseconds) {
    ULONGLONG end = GetTickCount64() + (ULONGLONG)milliseconds;
    MSG message;
    for (ULONGLONG now; (now = GetTickCount64()) < end;) {
        MsgWaitForMultipleObjects(0, NULL, FALSE, (DWORD)(end - now), QS_ALLINPUT);
        while (PeekMessageW(&message, NULL, 0, 0, PM_REMOVE)) DispatchMessageW(&message);
    }
}

int32_t sable_busy_milliseconds(void) {
    FILETIME began, ended, kernel, user;
    GetProcessTimes(GetCurrentProcess(), &began, &ended, &kernel, &user);
    ULONGLONG whole = ((ULONGLONG)kernel.dwHighDateTime << 32 | kernel.dwLowDateTime) + ((ULONGLONG)user.dwHighDateTime << 32 | user.dwLowDateTime);
    return (int32_t)(whole / 10000);
}

uint32_t sable_screen_color(int32_t across, int32_t down) {
    RECT area;
    GetClientRect(window, &area);
    POINT point = {(area.right - 1) * across / 100, (area.bottom - 1) * down / 100};
    ClientToScreen(window, &point);
    RedrawWindow(window, NULL, NULL, RDW_INVALIDATE | RDW_ALLCHILDREN | RDW_UPDATENOW);
    GdiFlush();
    DwmFlush();
    DwmFlush();
    HDC screen = GetDC(NULL);
    COLORREF color = GetPixel(screen, point.x, point.y);
    ReleaseDC(NULL, screen);
    return color;
}
int32_t sable_can_undo(void) { return (int32_t)SendMessageW(edit, EM_CANUNDO, 0, 0); }
void sable_read_cursor(int32_t *off_by, int32_t *height) {
    CHARRANGE range;
    POINTL expected = {0, 0};
    GUITHREADINFO shown = {0};
    shown.cbSize = sizeof shown;
    SendMessageW(edit, EM_EXGETSEL, 0, (LPARAM)&range);
    SendMessageW(edit, EM_POSFROMCHAR, (WPARAM)&expected, range.cpMin);
    GetGUIThreadInfo(GetCurrentThreadId(), &shown);
    *off_by = shown.hwndCaret == edit ? (int32_t)(shown.rcCaret.left - expected.x) : 9999;
    *height = (int32_t)(shown.rcCaret.bottom - shown.rcCaret.top);
}

int32_t sable_page_height(void) { return page_height(); }

int32_t sable_click(int32_t position) {
    POINTL point = {0, 0};
    SendMessageW(edit, EM_POSFROMCHAR, (WPARAM)&point, position);
    POINT place = {point.x + 1, point.y + scaled(8)};
    ClientToScreen(edit, &place);
    HWND under = WindowFromPoint(place);
    WCHAR name[32] = L"";
    GetClassNameW(under, name, 32);
    int found = under == edit ? 0 : lstrcmpW(name, L"SableBackdrop") ? 2 : 1;
    if (found == 2) under = edit;
    ScreenToClient(under, &place);
    LPARAM at = MAKELPARAM(place.x, place.y);
    SendMessageW(under, WM_LBUTTONDOWN, MK_LBUTTON, at);
    SendMessageW(GetCapture() ? edit : under, WM_LBUTTONUP, 0, at);
    return found;
}

int32_t sable_scroll_to(int32_t y) {
    prepare_to_scroll();
    POINT point = {0, y};
    SendMessageW(edit, EM_SETSCROLLPOS, 0, (LPARAM)&point);
    return scroll_position();
}

int32_t sable_scroll_bottom(void) {
    SendMessageW(edit, WM_VSCROLL, SB_BOTTOM, 0);
    return scroll_position();
}

int32_t sable_column_width(void) {
    RECT column;
    SendMessageW(edit, EM_GETRECT, 0, (LPARAM)&column);
    return (int32_t)(column.right - column.left);
}

void sable_read_format(int32_t position, SableFormat *format) {
    ZeroMemory(format, sizeof *format);
    ITextRange *range = range_of(position, position + 1);
    ITextFont *font = NULL;
    if (range && SUCCEEDED(ITextRange_GetFont(range, &font)) && font) {
        long value = 0;
        BSTR name = NULL;
        ITextFont_GetForeColor(font, &value); format->color = (uint32_t)value;
        ITextFont_GetBackColor(font, &value); format->background = value == tomAutoColor ? SABLE_NO_COLOR : (uint32_t)value;
        ITextFont_GetSize(font, &format->size);
        ITextFont_GetBold(font, &value); format->bold = value == tomTrue;
        ITextFont_GetItalic(font, &value); format->italic = value == tomTrue;
        ITextFont_GetStrikeThrough(font, &value); format->strike = value == tomTrue;
        ITextFont_GetUnderline(font, &value); format->underline = value != tomNone;
        if (SUCCEEDED(ITextFont_GetName(font, &name)) && name) { format->mono = lstrcmpiW(name, mono_font) == 0; SysFreeString(name); }
        ITextFont_Release(font);
    }
    if (range) ITextRange_Release(range);
}
#endif
