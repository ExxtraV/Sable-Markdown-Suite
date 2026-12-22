#ifdef _WIN32
#define UNICODE
#define _UNICODE
#define WIN32_LEAN_AND_MEAN
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#include <windows.h>
#include <commctrl.h>
#include <dwmapi.h>
#include <uxtheme.h>
#include "sable_win.h"
#include "controls.h"
#include "backdrop.h"

enum { SWATCH = 100 };
typedef struct {
    HWND view;
    int command, kind, toggles, hot;
    WCHAR title[96], glyph[8];
    COLORREF paper, ink; // a swatch's own
} Control;
typedef struct { Control items[64]; int count; } Controls;

enum { MOST_COMMANDS = 2048 };
static BYTE checked[MOST_COMMANDS], disabled[MOST_COMMANDS];

static HWND window, bar, tips, settings;
static Controls tools, choices;
static void (*focus_page)(void);
static COLORREF paper, ink;
static int is_dark;
static UINT dpi = 96;
static HBRUSH paper_brush;
static HFONT plain, heading, fine, icons, letter, letter_bold, letter_italic, letter_struck, specimen;
/// Whether the keyboard moved the focus last, which is when the focused button needs an outline.
static int by_keyboard;

static int scaled(int value) { return MulDiv(value, (int)dpi, 96); }

COLORREF tinted(int percent) {
    #define MIX(part) (BYTE)((part(paper) * (100 - percent) + part(ink) * percent) / 100)
    return RGB(MIX(GetRValue), MIX(GetGValue), MIX(GetBValue));
    #undef MIX
}

static HFONT font(int size, int weight, int italic, int struck, const WCHAR *face) {
    return CreateFontW(-scaled(size), 0, 0, 0, weight, (DWORD)italic, 0, (DWORD)struck, DEFAULT_CHARSET, 0, 0, CLEARTYPE_QUALITY, 0, face);
}

static void rounded(HDC canvas, const RECT *area, int radius, COLORREF fill, COLORREF edge, int width) {
    HBRUSH brush = CreateSolidBrush(fill);
    HPEN pen = CreatePen(PS_INSIDEFRAME, max(1, width), edge);
    HGDIOBJ old_brush = SelectObject(canvas, brush), old_pen = SelectObject(canvas, pen);
    RoundRect(canvas, area->left, area->top, area->right, area->bottom, scaled(radius), scaled(radius));
    SelectObject(canvas, old_brush);
    SelectObject(canvas, old_pen);
    DeleteObject(brush);
    DeleteObject(pen);
}

static void words(HDC canvas, const WCHAR *text, RECT area, HFONT face, COLORREF color, UINT flags) {
    HGDIOBJ old = SelectObject(canvas, face);
    SetBkMode(canvas, TRANSPARENT);
    SetTextColor(canvas, color);
    DrawTextW(canvas, text, -1, &area, flags | DT_NOPREFIX);
    SelectObject(canvas, old);
}

// MARK: Buttons

static COLORREF bar_color(void) { return tinted(8); }

/// Three lines of writing with one of them lit.
static void draw_focus_lines(HDC canvas, RECT area, COLORREF lit) {
    int middle = (area.top + area.bottom) / 2, center = (area.left + area.right) / 2, half = scaled(8);
    for (int line = -1; line <= 1; line++) {
        RECT stroke = {center - half, middle + line * scaled(5) - scaled(1), center + half, 0};
        stroke.bottom = stroke.top + scaled(2);
        HBRUSH brush = CreateSolidBrush(line == 0 ? lit : tinted(38));
        FillRect(canvas, &stroke, brush);
        DeleteObject(brush);
    }
}

static void draw(const DRAWITEMSTRUCT *item) {
    const Control *control = (const Control *)GetWindowLongPtrW(item->hwndItem, GWLP_USERDATA);
    if (!control) return;
    HDC canvas = item->hDC;
    RECT area = item->rcItem;
    int on = checked[control->command], pressed = (item->itemState & ODS_SELECTED) != 0, on_bar = GetParent(item->hwndItem) == bar;
    COLORREF surface = on_bar ? bar_color() : paper;
    COLORREF color = item->itemState & ODS_DISABLED ? tinted(35) : ink;
    HBRUSH brush = CreateSolidBrush(surface);
    FillRect(canvas, &area, brush);
    DeleteObject(brush);
    COLORREF fill = pressed ? tinted(28) : on ? tinted(24) : control->hot ? tinted(16) : on_bar || control->kind == SABLE_SWITCH ? surface : tinted(9);
    const UINT middle = DT_CENTER | DT_VCENTER | DT_SINGLELINE;

    if (control->kind == SWATCH) {
        RECT page = {area.left, area.top, area.right, area.bottom - scaled(22)}, name = {area.left, page.bottom, area.right, area.bottom};
        rounded(canvas, &page, 10, control->paper, on ? ink : tinted(control->hot ? 50 : 25), on ? scaled(2) : 1);
        words(canvas, L"Aa", page, specimen, control->ink, middle);
        words(canvas, control->title, name, fine, on ? ink : tinted(70), middle);
    } else if (control->kind == SABLE_SWITCH) {
        RECT text = {area.left, area.top, area.right - scaled(48), area.bottom};
        RECT track = {area.right - scaled(38), (area.top + area.bottom) / 2 - scaled(10), area.right - scaled(2), 0};
        track.bottom = track.top + scaled(20);
        words(canvas, control->title, text, plain, color, DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
        rounded(canvas, &track, 20, tinted(on ? 72 : control->hot ? 26 : 18), tinted(on ? 72 : 40), 1);
        RECT knob = {on ? track.right - scaled(17) : track.left + scaled(3), track.top + scaled(3), 0, track.bottom - scaled(3)};
        knob.right = knob.left + scaled(14);
        rounded(canvas, &knob, 14, on ? paper : tinted(60), on ? paper : tinted(60), 1);
    } else {
        rounded(canvas, &area, 8, fill, fill, 1);
        HFONT face = plain;
        switch (control->kind) {
        case SABLE_ICON: face = icons; break;
        case SABLE_LETTER: face = letter; break;
        case SABLE_LETTER_BOLD: face = letter_bold; break;
        case SABLE_LETTER_ITALIC: face = letter_italic; break;
        case SABLE_LETTER_STRUCK: face = letter_struck; break;
        }
        if (control->kind == SABLE_FOCUS_LINES) draw_focus_lines(canvas, area, color);
        else words(canvas, control->glyph[0] ? control->glyph : control->title, area, face, color, middle);
    }
    if ((item->itemState & ODS_FOCUS) && by_keyboard) {
        HGDIOBJ old_brush = SelectObject(canvas, GetStockObject(NULL_BRUSH));
        HPEN pen = CreatePen(PS_INSIDEFRAME, scaled(2), tinted(80));
        HGDIOBJ old_pen = SelectObject(canvas, pen);
        RoundRect(canvas, area.left, area.top, area.right, area.bottom, scaled(8), scaled(8));
        SelectObject(canvas, old_pen);
        SelectObject(canvas, old_brush);
        DeleteObject(pen);
    }
}

/// What a screen reader says: the title, and whether it's on.
static void name_control(const Control *control) {
    WCHAR name[128];
    int on = checked[control->command];
    lstrcpyW(name, control->title);
    if (control->toggles) lstrcatW(name, on ? L", on" : L", off");
    else if (on) lstrcatW(name, L", selected");
    SetWindowTextW(control->view, name);
}

static void step_along_bar(HWND from, int step) {
    for (int index = 0; index < tools.count; index++) {
        if (tools.items[index].view != from) continue;
        for (int tried = 0, next = index; tried < tools.count; tried++) {
            next = (next + step + tools.count) % tools.count;
            if (!IsWindowEnabled(tools.items[next].view)) continue;
            SetFocus(tools.items[next].view);
            return;
        }
    }
}

static LRESULT CALLBACK control_proc(HWND view, UINT message, WPARAM wide, LPARAM data, UINT_PTR id, DWORD_PTR context) {
    (void)id; (void)context;
    Control *control = (Control *)GetWindowLongPtrW(view, GWLP_USERDATA);
    switch (message) {
    case WM_ERASEBKGND:
        return 1;
    case WM_MOUSEMOVE:
        if (control && !control->hot) {
            TRACKMOUSEEVENT track = {sizeof track, TME_LEAVE, view, 0};
            TrackMouseEvent(&track);
            control->hot = 1;
            InvalidateRect(view, NULL, FALSE);
        }
        break;
    case WM_MOUSELEAVE:
        if (control) control->hot = 0;
        InvalidateRect(view, NULL, FALSE);
        break;
    case WM_LBUTTONDBLCLK: // two quick clicks are two clicks
        message = WM_LBUTTONDOWN;
        by_keyboard = 0;
        break;
    case WM_LBUTTONDOWN:
        by_keyboard = 0;
        break;
    case WM_KEYDOWN:
        by_keyboard = 1;
        if (GetParent(view) != bar) break;
        switch (wide) {
        case VK_LEFT: step_along_bar(view, -1); return 0;
        case VK_RIGHT: step_along_bar(view, 1); return 0;
        case VK_TAB: step_along_bar(view, GetKeyState(VK_SHIFT) & 0x8000 ? -1 : 1); return 0;
        case VK_RETURN: SendMessageW(view, BM_CLICK, 0, 0); return 0;
        case VK_ESCAPE: case VK_F6: focus_page(); return 0;
        }
        break;
    }
    return DefSubclassProc(view, message, wide, data);
}

static Control *add(Controls *group, HWND parent, int command, int kind, const uint16_t *title, int toggles, int x, int y, int width, int height) {
    if (group->count == (int)(sizeof group->items / sizeof group->items[0]) || command < 1 || command >= MOST_COMMANDS) return NULL;
    Control *control = &group->items[group->count];
    ZeroMemory(control, sizeof *control);
    control->command = command;
    control->kind = kind;
    control->toggles = toggles;
    lstrcpynW(control->title, (LPCWSTR)title, 96);
    control->view = CreateWindowExW(0, L"BUTTON", control->title, WS_CHILD | WS_VISIBLE | WS_TABSTOP | BS_OWNERDRAW | (disabled[command] ? WS_DISABLED : 0),
                                    x, y, width, height, parent, (HMENU)(INT_PTR)command, GetModuleHandleW(NULL), NULL);
    if (!control->view) return NULL;
    SetWindowLongPtrW(control->view, GWLP_USERDATA, (LONG_PTR)control);
    SetWindowSubclass(control->view, control_proc, 3, 0);
    name_control(control);
    group->count++;
    return control;
}

static void remove_all(Controls *group) {
    for (int index = 0; index < group->count; index++) {
        SetWindowLongPtrW(group->items[index].view, GWLP_USERDATA, 0);
        DestroyWindow(group->items[index].view);
    }
    group->count = 0;
}

static void refresh(Controls *group, int command) {
    for (int index = 0; index < group->count; index++) {
        Control *control = &group->items[index];
        if (control->command != command) continue;
        EnableWindow(control->view, !disabled[command]);
        name_control(control);
        InvalidateRect(control->view, NULL, FALSE);
    }
}

void controls_check(int command, int on) {
    if (command < 0 || command >= MOST_COMMANDS || checked[command] == (on != 0)) return;
    checked[command] = on != 0;
    refresh(&tools, command);
    refresh(&choices, command);
}
void controls_enable(int command, int on) {
    if (command < 0 || command >= MOST_COMMANDS || disabled[command] == !on) return;
    disabled[command] = !on;
    refresh(&tools, command);
    refresh(&choices, command);
}

// MARK: Toolbar

// Like the Mac app's: it waits out of sight and comes when the pointer nears the top edge, unless told to stay. In full
// screen it is also the way to the menus, so there it comes even when it's turned off.
enum { GLIDE = 1, WATCH = 2 };
static int enabled = 1, hides = 1, full, revealed, starts_group[64];
/// Checks in a row, 100 ms apart, that found the pointer far away. Below zero, it stays a while whatever the pointer does.
static int away;

static int floats(void) {
    BOOL reader = FALSE;
    SystemParametersInfoW(SPI_GETSCREENREADER, 0, &reader, 0);
    // A bar that only appears for a pointer is no use to someone listening to the screen.
    return !(enabled && (!hides || reader));
}
static int bar_height(void) { return scaled(42); }
int toolbar_band(void) { return floats() ? 0 : bar_height() + scaled(12); }

/// Nonzero when the pointer is within `reach` of the window's top edge.
static int pointer_near(int reach) {
    POINT point;
    RECT area;
    GetCursorPos(&point);
    ScreenToClient(window, &point);
    GetClientRect(window, &area);
    return point.x >= 0 && point.x < area.right && point.y > -scaled(48) && point.y < scaled(reach);
}

/// Where the bar sits once it's in, and how much of the way in it is, from 0 to 1.
static POINT home;
static float glided;
static ULONGLONG glide_tick;
static int belongs(void) { return tools.count > 0 && (!floats() || revealed); }

static void draw_glide(void) {
    float eased = glided * glided * (3 - 2 * glided);
    see_through(bar, paper, (int)(255 * eased));
    SetWindowPos(bar, HWND_TOP, home.x, home.y - (int)((1 - eased) * (float)scaled(56)), 0, 0,
                 SWP_NOSIZE | SWP_NOACTIVATE | (glided > 0 ? SWP_SHOWWINDOW : SWP_HIDEWINDOW));
}

/// Slides and fades in or out over a third of a second, like the Mac's. It can turn around halfway.
static void glide(void) {
    ULONGLONG now = GetTickCount64();
    float step = (float)(now - glide_tick) / 320;
    glide_tick = now;
    glided = !animations_allowed() ? (float)belongs() : belongs() ? min(1, glided + step) : max(0, glided - step);
    draw_glide();
    if (glided == (float)belongs()) KillTimer(bar, GLIDE);
}

static void show_bar(int on) {
    revealed = on;
    if (on && floats()) SetTimer(bar, WATCH, 100, NULL); else KillTimer(bar, WATCH);
    if (glided == (float)belongs()) { draw_glide(); return; }
    glide_tick = GetTickCount64();
    SetTimer(bar, GLIDE, 10, NULL);
    // There from the first moment, so the keyboard can go to it at once.
    if (belongs()) glided = max(glided, 0.05f);
    glide();
}

void toolbar_pointer(void) {
    if (!bar || !floats() || revealed || !(enabled || full)) return;
    // Not while a selection is being dragged up there.
    if (pointer_near(84) && !(GetKeyState(VK_LBUTTON) & 0x8000)) { away = 0; show_bar(1); }
}

static void tick(UINT_PTR timer) {
    if (timer == GLIDE) { glide(); return; }
    if (pointer_near(128) || GetParent(GetFocus()) == bar) { if (away > 0) away = 0; }
    else if (++away >= 8) show_bar(0);
}

void toolbar_place(int below) {
    if (!bar) return;
    RECT area;
    GetClientRect(window, &area);
    int gaps = 0, pad = scaled(8), gap = scaled(11);
    for (int index = 1; index < tools.count; index++) gaps += starts_group[index];
    int room = area.right - scaled(24) - pad * 2 - gaps * gap;
    int width = tools.count ? max(scaled(18), min(scaled(36), room / tools.count)) : 0;
    int total = pad * 2 + gaps * gap + width * tools.count, x = pad;
    for (int index = 0; index < tools.count; index++) {
        if (index && starts_group[index]) x += gap;
        MoveWindow(tools.items[index].view, x, scaled(6), width, bar_height() - scaled(12), TRUE);
        x += width;
    }
    home = (POINT){(area.right - total) / 2, below + scaled(floats() ? 10 : 6)};
    SetWindowPos(bar, NULL, 0, 0, total, bar_height(), SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE);
    show_bar(revealed);
    InvalidateRect(bar, NULL, TRUE);
}

void toolbar_focus(void) {
    if (!tools.count || !(enabled || full)) return;
    by_keyboard = 1;
    away = 0;
    show_bar(1);
    SetFocus(tools.items[0].view);
}

void toolbar_full_screen(int on) {
    full = on;
    // Shown for a few seconds on the way in, so it's plain where the menus went.
    away = on ? -30 : 0;
    revealed = on;
}

static LRESULT CALLBACK bar_proc(HWND view, UINT message, WPARAM wide, LPARAM data) {
    switch (message) {
    case WM_ERASEBKGND:
        return 1;
    case WM_PAINT: {
        PAINTSTRUCT paint;
        RECT area;
        HDC canvas = BeginPaint(view, &paint);
        GetClientRect(view, &area);
        HBRUSH brush = CreateSolidBrush(paper);
        FillRect(canvas, &area, brush);
        DeleteObject(brush);
        rounded(canvas, &area, 16, bar_color(), tinted(20), 1);
        for (int index = 1; index < tools.count; index++) {
            if (!starts_group[index]) continue;
            RECT button, line;
            GetWindowRect(tools.items[index].view, &button);
            MapWindowPoints(NULL, view, (POINT *)&button, 2);
            line = (RECT){button.left - scaled(6), scaled(11), button.left - scaled(6) + 1, area.bottom - scaled(11)};
            brush = CreateSolidBrush(tinted(25));
            FillRect(canvas, &line, brush);
            DeleteObject(brush);
        }
        EndPaint(view, &paint);
        return 0;
    }
    case WM_DRAWITEM:
        draw((const DRAWITEMSTRUCT *)data);
        return TRUE;
    case WM_COMMAND:
        if (HIWORD(wide) == BN_CLICKED) {
            focus_page();
            PostMessageW(window, RUN_COMMAND, LOWORD(wide), 0);
        }
        return 0;
    case WM_TIMER:
        tick(wide);
        return 0;
    }
    return DefWindowProcW(view, message, wide, data);
}

void sable_bar_clear(void) {
    if (GetParent(GetFocus()) == bar) focus_page();
    remove_all(&tools);
    if (tips) DestroyWindow(tips);
    tips = CreateWindowExW(WS_EX_TOPMOST, TOOLTIPS_CLASSW, NULL, WS_POPUP | TTS_NOPREFIX | TTS_ALWAYSTIP, CW_USEDEFAULT, CW_USEDEFAULT,
                           CW_USEDEFAULT, CW_USEDEFAULT, window, NULL, GetModuleHandleW(NULL), NULL);
    SendMessageW(tips, TTM_SETMAXTIPWIDTH, 0, scaled(300));
    if (is_dark) SetWindowTheme(tips, L"DarkMode_Explorer", NULL);
}

void sable_bar_add(int32_t command, int32_t kind, const uint16_t *glyph, const uint16_t *title, const uint16_t *tip, int32_t toggles, int32_t new_group) {
    Control *control = add(&tools, bar, command, kind, title, toggles, 0, 0, scaled(36), scaled(30));
    if (!control) return;
    lstrcpynW(control->glyph, (LPCWSTR)glyph, 8);
    starts_group[tools.count - 1] = new_group;
    TTTOOLINFOW info = {0};
    info.cbSize = TTTOOLINFOW_V1_SIZE; // the size every version of the control accepts
    info.uFlags = TTF_IDISHWND | TTF_SUBCLASS;
    info.hwnd = bar;
    info.uId = (UINT_PTR)control->view;
    info.lpszText = (LPWSTR)tip;
    SendMessageW(tips, TTM_ADDTOOLW, 0, (LPARAM)&info);
}

void sable_bar_set(int32_t shows, int32_t hides_itself) {
    enabled = shows;
    hides = hides_itself;
}
int32_t sable_bar_shown(void) { return belongs(); }
int32_t sable_bar_glide(void) { return (int32_t)(glided * 100); }
int32_t sable_bar_count(void) { return tools.count; }

// MARK: Settings window

static int column, row, line_height, row_starts;
static int margin(void) { return scaled(24); }
static int content_width(void) { return scaled(520); }

static HWND label(const uint16_t *text, HFONT face, int x, int y, int width, int height, int id, int muted) {
    HWND view = CreateWindowExW(0, L"STATIC", (LPCWSTR)text, WS_CHILD | WS_VISIBLE | SS_NOPREFIX | (height <= scaled(30) ? SS_CENTERIMAGE : 0),
                                x, y, width, height, settings, (HMENU)(INT_PTR)id, GetModuleHandleW(NULL), NULL);
    SetWindowLongPtrW(view, GWLP_USERDATA, muted);
    SendMessageW(view, WM_SETFONT, (WPARAM)face, FALSE);
    return view;
}

static SIZE measure(const WCHAR *text, HFONT face) {
    SIZE size;
    HDC canvas = GetDC(window);
    HGDIOBJ old = SelectObject(canvas, face);
    GetTextExtentPoint32W(canvas, text, lstrlenW(text), &size);
    SelectObject(canvas, old);
    ReleaseDC(window, canvas);
    return size;
}

static void end_row(void) {
    row += line_height;
    line_height = 0;
    column = row_starts = margin();
}

static LRESULT CALLBACK settings_proc(HWND view, UINT message, WPARAM wide, LPARAM data) {
    switch (message) {
    case WM_ERASEBKGND: {
        RECT area;
        GetClientRect(view, &area);
        FillRect((HDC)wide, &area, paper_brush);
        return 1;
    }
    case WM_CTLCOLORSTATIC:
        SetTextColor((HDC)wide, GetWindowLongPtrW((HWND)data, GWLP_USERDATA) ? tinted(68) : ink);
        SetBkColor((HDC)wide, paper);
        return (LRESULT)paper_brush;
    case WM_DRAWITEM:
        draw((const DRAWITEMSTRUCT *)data);
        return TRUE;
    case WM_COMMAND:
        if (data && HIWORD(wide) == BN_CLICKED) PostMessageW(window, RUN_COMMAND, LOWORD(wide), 0);
        return 0;
    case WM_DESTROY:
        choices.count = 0;
        settings = NULL;
        return 0;
    case WM_CLOSE:
        // The page first, or Windows would bring some other program forward.
        SetForegroundWindow(window);
        focus_page();
        break;
    }
    return DefWindowProcW(view, message, wide, data);
}

int32_t sable_settings_shown(void) { return settings != NULL; }
void sable_settings_close(void) { if (settings) SendMessageW(settings, WM_CLOSE, 0, 0); }

void sable_settings_begin(const uint16_t *title) {
    static ATOM registered;
    if (!registered) {
        WNDCLASSW class = {0};
        class.lpfnWndProc = settings_proc;
        class.hInstance = GetModuleHandleW(NULL);
        class.hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW);
        class.lpszClassName = L"SableSettings";
        registered = RegisterClassW(&class);
    }
    if (!settings) {
        settings = CreateWindowExW(0, L"SableSettings", (LPCWSTR)title, WS_POPUP | WS_CAPTION | WS_SYSMENU | WS_CLIPCHILDREN,
                                   0, 0, 10, 10, window, NULL, GetModuleHandleW(NULL), NULL);
        BOOL dark = is_dark;
        DwmSetWindowAttribute(settings, 20 /* DWMWA_USE_IMMERSIVE_DARK_MODE */, &dark, sizeof dark);
    }
    SendMessageW(settings, WM_SETREDRAW, FALSE, 0);
    choices.count = 0;
    HWND child;
    while ((child = GetWindow(settings, GW_CHILD))) {
        SetWindowLongPtrW(child, GWLP_USERDATA, 0);
        DestroyWindow(child);
    }
    row = scaled(16);
    line_height = 0;
    column = row_starts = margin();
}

void sable_settings_heading(const uint16_t *text) {
    end_row();
    row += scaled(10);
    label(text, heading, margin(), row, content_width(), scaled(26), 0, 0);
    row += scaled(32);
}

void sable_settings_note(const uint16_t *text) {
    end_row();
    RECT area = {0, 0, content_width(), 0};
    HDC canvas = GetDC(window);
    HGDIOBJ old = SelectObject(canvas, fine);
    DrawTextW(canvas, (LPCWSTR)text, -1, &area, DT_WORDBREAK | DT_CALCRECT | DT_NOPREFIX);
    SelectObject(canvas, old);
    ReleaseDC(window, canvas);
    label(text, fine, margin(), row + scaled(2), content_width(), max(area.bottom, scaled(31)), 0, 1);
    row += area.bottom + scaled(12);
}

void sable_settings_row(const uint16_t *text) {
    end_row();
    label(text, plain, margin(), row, scaled(124), scaled(30), 0, 0);
    column = row_starts = margin() + scaled(130);
    line_height = scaled(38);
}

static void place(int width, int height, int *x, int *y) {
    if (column > row_starts && column + width > margin() + content_width()) {
        row += height + scaled(8);
        column = row_starts;
    }
    *x = column;
    *y = row;
    column += width + scaled(6);
    line_height = height + scaled(8);
}

void sable_settings_add(int32_t command, int32_t kind, const uint16_t *title, const uint16_t *glyph) {
    int x, y;
    if (kind == SABLE_SWITCH) {
        end_row();
        add(&choices, settings, command, kind, title, 1, margin(), row, content_width(), scaled(30));
        row += scaled(36);
        return;
    }
    const WCHAR *shown = glyph[0] ? (LPCWSTR)glyph : (LPCWSTR)title;
    place(max(scaled(34), measure(shown, plain).cx + scaled(24)), scaled(30), &x, &y);
    Control *control = add(&choices, settings, command, kind, title, 0, x, y, max(scaled(34), measure(shown, plain).cx + scaled(24)), scaled(30));
    if (control) lstrcpynW(control->glyph, (LPCWSTR)glyph, 8);
}

void sable_settings_swatch(int32_t command, const uint16_t *title, uint32_t its_paper, uint32_t its_ink) {
    int x, y, width = (content_width() - scaled(6) * 3) / 4;
    place(width, scaled(72), &x, &y);
    Control *control = add(&choices, settings, command, SWATCH, title, 0, x, y, width, scaled(72));
    if (control) { control->paper = its_paper; control->ink = its_ink; }
}

void sable_settings_value(int32_t id, const uint16_t *text) {
    int x, y;
    place(scaled(64), scaled(30), &x, &y);
    SetWindowLongPtrW(label(text, plain, x, y, scaled(64), scaled(30), id, 0), GWL_STYLE,
                      WS_CHILD | WS_VISIBLE | SS_NOPREFIX | SS_CENTERIMAGE | SS_CENTER);
}
void sable_settings_set_value(int32_t id, const uint16_t *text) { if (settings) SetDlgItemTextW(settings, id, (LPCWSTR)text); }

void sable_settings_show(int32_t focused_command) {
    end_row();
    RECT area = {0, 0, content_width() + margin() * 2, row + scaled(14)}, home;
    AdjustWindowRectEx(&area, (DWORD)GetWindowLongPtrW(settings, GWL_STYLE), FALSE, 0);
    int width = area.right - area.left, height = area.bottom - area.top, visible = IsWindowVisible(settings);
    if (!visible) {
        // To the right, so the page shows each change, and all of it on the screen.
        MONITORINFO monitor = {0};
        monitor.cbSize = sizeof monitor;
        GetMonitorInfoW(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST), &monitor);
        GetWindowRect(window, &home);
        int x = home.right - scaled(220), y = home.top + scaled(90);
        x = max(monitor.rcWork.left, min(x, monitor.rcWork.right - width));
        y = max(monitor.rcWork.top, min(y, monitor.rcWork.bottom - height));
        SetWindowPos(settings, NULL, x, y, width, height, SWP_NOZORDER | SWP_NOACTIVATE);
    } else SetWindowPos(settings, NULL, 0, 0, width, height, SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE);
    SendMessageW(settings, WM_SETREDRAW, TRUE, 0);
    // Turning redrawing back on marks the window visible without quite showing it.
    if (!visible) { ShowWindow(settings, SW_HIDE); ShowWindow(settings, SW_SHOW); }
    RedrawWindow(settings, NULL, NULL, RDW_INVALIDATE | RDW_ERASE | RDW_ALLCHILDREN | RDW_FRAME);
    HWND focused = GetDlgItem(settings, focused_command);
    if (!focused && choices.count) focused = choices.items[0].view;
    if (focused) SetFocus(focused);
}

int settings_owns(HWND view) { return settings && (view == settings || IsChild(settings, view)); }

int settings_message(MSG *message) {
    if (!settings_owns(message->hwnd)) return 0;
    if (message->message == WM_KEYDOWN) {
        by_keyboard = 1;
        if (message->wParam == VK_ESCAPE) { sable_settings_close(); return 1; }
        if (message->wParam == VK_RETURN) { SendMessageW(message->hwnd, BM_CLICK, 0, 0); return 1; }
    }
    return IsDialogMessageW(settings, message);
}

// MARK: Self-test

int32_t sable_settings_count(void) {
    RECT area, button;
    if (!settings) return 0;
    GetClientRect(settings, &area);
    for (int index = 0; index < choices.count; index++) {
        GetWindowRect(choices.items[index].view, &button);
        MapWindowPoints(NULL, settings, (POINT *)&button, 2);
        if (button.left < 0 || button.top < 0 || button.right > area.right || button.bottom > area.bottom) return -1;
    }
    return choices.count;
}

void sable_press_button(int32_t command) {
    for (int group = 0; group < 2; group++) {
        Controls *controls = group ? &choices : &tools;
        for (int index = 0; index < controls->count; index++) {
            if (controls->items[index].command != command) continue;
            SendMessageW(controls->items[index].view, BM_CLICK, 0, 0);
            MSG message;
            while (PeekMessageW(&message, window, RUN_COMMAND, RUN_COMMAND, PM_REMOVE)) DispatchMessageW(&message);
            return;
        }
    }
}

// MARK: Starting

void controls_set_look(COLORREF new_paper, COLORREF new_ink, int dark) {
    HBRUSH old = paper_brush;
    paper = new_paper;
    ink = new_ink;
    is_dark = dark;
    paper_brush = CreateSolidBrush(paper);
    if (bar) {
        draw_glide();
        RedrawWindow(bar, NULL, NULL, RDW_INVALIDATE | RDW_ALLCHILDREN);
    }
    if (tips) SetWindowTheme(tips, dark ? L"DarkMode_Explorer" : NULL, NULL);
    if (settings) {
        BOOL title = dark;
        DwmSetWindowAttribute(settings, 20 /* DWMWA_USE_IMMERSIVE_DARK_MODE */, &title, sizeof title);
        RedrawWindow(settings, NULL, NULL, RDW_INVALIDATE | RDW_ERASE | RDW_ALLCHILDREN | RDW_FRAME);
    }
    if (old) DeleteObject(old);
}

void controls_start(HWND owner, UINT its_dpi, void (*focus)(void)) {
    window = owner;
    dpi = its_dpi;
    focus_page = focus;
    INITCOMMONCONTROLSEX common = {sizeof common, ICC_BAR_CLASSES};
    InitCommonControlsEx(&common);
    plain = font(14, FW_NORMAL, 0, 0, L"Segoe UI");
    fine = font(12, FW_NORMAL, 0, 0, L"Segoe UI");
    heading = font(16, FW_SEMIBOLD, 0, 0, L"Segoe UI");
    icons = font(16, FW_NORMAL, 0, 0, L"Segoe MDL2 Assets"); // comes with Windows 10 and 11
    letter = font(17, FW_NORMAL, 0, 0, L"Georgia");
    letter_bold = font(17, FW_BOLD, 0, 0, L"Georgia");
    letter_italic = font(17, FW_NORMAL, 1, 0, L"Georgia");
    letter_struck = font(17, FW_NORMAL, 0, 1, L"Georgia");
    specimen = font(20, FW_NORMAL, 0, 0, L"Georgia");
    WNDCLASSW class = {0};
    class.lpfnWndProc = bar_proc;
    class.hInstance = GetModuleHandleW(NULL);
    class.hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW);
    class.lpszClassName = L"SableToolbar";
    RegisterClassW(&class);
    bar = CreateWindowExW(0, class.lpszClassName, L"Writing toolbar", WS_CHILD | WS_CLIPCHILDREN | WS_CLIPSIBLINGS, 0, 0, 10, 10, window, NULL,
                          class.hInstance, NULL);
}
#endif
