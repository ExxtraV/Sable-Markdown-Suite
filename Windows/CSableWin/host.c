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
#include <stdio.h>
#include "sable_win.h"

// Declared here because not every SDK exports it for C.
static const GUID IID_TextDocument = {0x8CC497C0, 0xA1DF, 0x11CE, {0x80, 0x98, 0x00, 0xAA, 0x00, 0x47, 0xBE, 0x5D}};

enum { CMD_OPEN = 100, CMD_SAVE, CMD_SAVE_AS, CMD_QUIT };
/// A pause this long between keystrokes ends one undo step and starts the next, as on the Mac.
static const ULONGLONG UNDO_PAUSE = 1500;

static HWND window, edit;
static ITextDocument *document;
static SableCallbacks callbacks;
static uint32_t paper;
static BSTR body_font, mono_font;
static HBRUSH paper_brush;
static UINT dpi = 96;
static int styling, composing, swallow_return, depth, restyled;
static ULONGLONG last_typed;

static int scaled(int value) { return MulDiv(value, (int)dpi, 96); }
static int zoomed(int value) { return MulDiv(scaled(value), sable_zoom(), 100); }
static void set_room(int pixels);
static int half_page(void);
static int key_down(int key) { return (GetKeyState(key) & 0x8000) != 0; }

// The text sits in one centered column. The control fills the window, so its scroll bar stays at the edge.
static void lay_out(void) {
    RECT area;
    GetClientRect(window, &area);
    MoveWindow(edit, 0, 0, area.right, area.bottom, TRUE);
    GetClientRect(edit, &area);
    int margin = max(scaled(24), (int)(area.right - zoomed(700)) / 2);
    RECT column = {margin, scaled(36), max(margin + scaled(80), area.right - margin), area.bottom};
    SendMessageW(edit, EM_SETRECT, 0, (LPARAM)&column);
    set_room(half_page());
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
static int half_page(void) { return max(0, page_height() / 2 - scaled(24)); }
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
    int types = 0, adds_lines = 0, before = 0;
    if (depth == 0) {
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
        prepare_to_type();
        before = scroll_position();
        if (adds_lines) SendMessageW(edit, WM_SETREDRAW, FALSE, 0);
    }
    depth++;
    LRESULT result = handle(view, message, wide, data);
    if (--depth == 0 && restyled) {
        restyled = 0;
        depth++;
        place_cursor();
        depth--;
    }
    if (types) settle(before);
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
        if (control && (wide == 'B' || wide == 'I') && !key_down(VK_SHIFT)) {
            if (callbacks.emphasize && !composing && !(SendMessageW(edit, EM_GETOPTIONS, 0, 0) & ECO_READONLY)) callbacks.emphasize(wide == 'B');
            return 0;
        }
        if (control && (wide == VK_OEM_PLUS || wide == VK_ADD)) { sable_set_zoom(sable_zoom() + 5); return 0; }
        if (control && (wide == VK_OEM_MINUS || wide == VK_SUBTRACT)) { sable_set_zoom(sable_zoom() - 5); return 0; }
        if (control && (wide == '0' || wide == VK_NUMPAD0)) { sable_set_zoom(100); return 0; }
        // RichEdit has its own shortcuts for bold, alignment, and spacing. None of them exist in a Markdown file.
        if (control && ((wide >= '0' && wide <= '9') || (wide >= 'A' && wide <= 'Z') || wide >= VK_OEM_1)
            && !(wide == 'A' || wide == 'C' || wide == 'X' || wide == 'Y' || wide == 'Z')) return 0;
        break;
    }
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

static LRESULT CALLBACK window_proc(HWND view, UINT message, WPARAM wide, LPARAM data) {
    switch (message) {
    case WM_SIZE:
        if (edit && wide != SIZE_MINIMIZED) lay_out();
        return 0;
    case WM_SETFOCUS:
        if (edit) SetFocus(edit);
        return 0;
    case WM_COMMAND:
        if ((HWND)data == edit && edit) {
            if (HIWORD(wide) == EN_CHANGE && !styling && !composing && callbacks.changed) callbacks.changed();
            return 0;
        }
        switch (LOWORD(wide)) {
        case CMD_OPEN: if (callbacks.open) callbacks.open(); return 0;
        case CMD_SAVE: if (callbacks.save) callbacks.save(0); return 0;
        case CMD_SAVE_AS: if (callbacks.save) callbacks.save(1); return 0;
        case CMD_QUIT: SendMessageW(view, WM_CLOSE, 0, 0); return 0;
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

int32_t sable_start(const SableCallbacks *functions, const SableLook *look, int32_t visible) {
    callbacks = *functions;
    paper = look->paper;
    body_font = SysAllocString((const OLECHAR *)look->body_font);
    mono_font = SysAllocString((const OLECHAR *)look->mono_font);
    SetProcessDPIAware();
    if (FAILED(OleInitialize(NULL)) || !LoadLibraryExW(L"Msftedit.dll", NULL, LOAD_LIBRARY_SEARCH_SYSTEM32)) return 0;
    HDC screen = GetDC(NULL);
    dpi = (UINT)GetDeviceCaps(screen, LOGPIXELSX);
    ReleaseDC(NULL, screen);
    paper_brush = CreateSolidBrush(paper);

    WNDCLASSW class = {0};
    class.lpfnWndProc = window_proc;
    class.hInstance = GetModuleHandleW(NULL);
    class.hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW);
    class.hbrBackground = paper_brush;
    class.lpszClassName = L"SableEditorTest";
    if (!RegisterClassW(&class)) return 0;

    HMENU file = CreatePopupMenu(), bar = CreateMenu();
    AppendMenuW(file, MF_STRING, CMD_OPEN, L"&Open\x2026\tCtrl+O");
    AppendMenuW(file, MF_STRING, CMD_SAVE, L"&Save\tCtrl+S");
    AppendMenuW(file, MF_STRING, CMD_SAVE_AS, L"Save &As\x2026\tCtrl+Shift+S");
    AppendMenuW(file, MF_SEPARATOR, 0, NULL);
    AppendMenuW(file, MF_STRING, CMD_QUIT, L"E&xit");
    AppendMenuW(bar, MF_POPUP, (UINT_PTR)file, L"&File");
    window = CreateWindowExW(0, class.lpszClassName, L"Sable", WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN, CW_USEDEFAULT, CW_USEDEFAULT,
                             scaled(960), scaled(720), NULL, bar, class.hInstance, NULL);
    if (!window) return 0;
    BOOL dark = look->dark;
    DwmSetWindowAttribute(window, 20 /* DWMWA_USE_IMMERSIVE_DARK_MODE */, &dark, sizeof dark);

    edit = CreateWindowExW(0, MSFTEDIT_CLASS, L"", WS_CHILD | WS_VISIBLE | WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_NOHIDESEL,
                           0, 0, 10, 10, window, NULL, class.hInstance, NULL);
    if (!edit) return 0;
    IRichEditOle *ole = NULL;
    SendMessageW(edit, EM_GETOLEINTERFACE, 0, (LPARAM)&ole);
    if (!ole || FAILED(IUnknown_QueryInterface((IUnknown *)ole, &IID_TextDocument, (void **)&document))) return 0;
    IUnknown_Release((IUnknown *)ole);
    SetWindowSubclass(edit, edit_proc, 1, 0);
    RevokeDragDrop(edit); // dropped text could carry fonts and pictures
    SendMessageW(edit, EM_SETBKGNDCOLOR, 0, paper);
    SendMessageW(edit, EM_EXLIMITTEXT, 0, 0x7FFFFFFE);
    SendMessageW(edit, EM_SETEVENTMASK, 0, ENM_CHANGE);
    SendMessageW(edit, EM_SETUNDOLIMIT, 1000, 0);
    // No automatic font switching or keyboard-driven formatting: every attribute comes from the Markdown.
    SendMessageW(edit, EM_SETLANGOPTIONS, 0, SendMessageW(edit, EM_GETLANGOPTIONS, 0, 0) & ~(LRESULT)IMF_AUTOKEYBOARD);
    lay_out();
    if (visible) {
        ShowWindow(window, SW_SHOWDEFAULT);
        UpdateWindow(window);
        SetFocus(edit);
    }
    return 1;
}

int32_t sable_loop(void) {
    ACCEL keys[] = {{FCONTROL | FVIRTKEY, 'O', CMD_OPEN}, {FCONTROL | FVIRTKEY, 'S', CMD_SAVE}, {FCONTROL | FSHIFT | FVIRTKEY, 'S', CMD_SAVE_AS}};
    HACCEL accelerators = CreateAcceleratorTableW(keys, 3);
    MSG message;
    while (GetMessageW(&message, NULL, 0, 0) > 0) {
        if (TranslateAcceleratorW(window, accelerators, &message)) continue;
        TranslateMessage(&message);
        DispatchMessageW(&message);
    }
    return (int32_t)message.wParam;
}

// MARK: Text

static ITextRange *range_of(int32_t start, int32_t end) {
    ITextRange *range = NULL;
    ITextDocument_Range(document, start, end, &range);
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

void sable_begin_styling(void) {
    long count;
    styling++;
    ITextDocument_Freeze(document, &count);
    ITextDocument_Undo(document, tomSuspend, NULL);
}

void sable_end_styling(void) {
    long count;
    leave_room();
    ITextDocument_Undo(document, tomResume, NULL);
    ITextDocument_Unfreeze(document, &count);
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
    lay_out();
}

// MARK: Dialogs and files

void sable_set_title(const uint16_t *title) { SetWindowTextW(window, (LPCWSTR)title); }
void sable_alert(const uint16_t *message) { MessageBoxW(window, (LPCWSTR)message, L"Sable", MB_OK | MB_ICONINFORMATION); }

int32_t sable_ask(const uint16_t *message, int32_t with_cancel) {
    int answer = MessageBoxW(window, (LPCWSTR)message, L"Sable", (with_cancel ? MB_YESNOCANCEL : MB_YESNO | MB_DEFBUTTON2) | MB_ICONWARNING);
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
void sable_undo(void) { SendMessageW(edit, EM_UNDO, 0, 0); }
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

int32_t sable_line_y(int32_t position) { return line_top(position); }
int32_t sable_page_height(void) { return page_height(); }

void sable_click(int32_t position) {
    POINTL point = {0, 0};
    SendMessageW(edit, EM_POSFROMCHAR, (WPARAM)&point, position);
    LPARAM at = MAKELPARAM(point.x + 1, point.y + scaled(8));
    SendMessageW(edit, WM_LBUTTONDOWN, MK_LBUTTON, at);
    SendMessageW(edit, WM_LBUTTONUP, 0, at);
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
