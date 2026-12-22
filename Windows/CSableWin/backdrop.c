#ifdef _WIN32
#define UNICODE
#define _UNICODE
#define WIN32_LEAN_AND_MEAN
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#include <windows.h>
#include <math.h>
#include "backdrop.h"

enum { MOST_MOTES = 64, MOST_COLORS = 8, CLOUDS = 6, DRIFT = 1, ROWS_A_TICK = 16, STEP = 8 };
static const float TURN = 6.2831853f;

typedef struct { float x, y, size, speed, phase; int color; RECT drawn; } Mote; // positions are fractions of the page
typedef struct { float x, y, radius, wander, period, phase; int color; } Cloud;
typedef struct { HDC canvas; HBITMAP bitmap; HGDIOBJ old; uint32_t *pixels; } Picture;

static HWND view;
static HWND (*page)(void);
static UINT dpi = 96;
static SableBackdrop look;
static uint32_t mote_colors[MOST_COLORS], cloud_colors[MOST_COLORS];
static Mote motes[MOST_MOTES];
static Cloud clouds[CLOUDS];
/// The still part, and the same with the lights drawn on it, which is what the window shows.
static Picture still, frame;
static int width, height, plain, drifting, next_row;
static float *across; // one row's cloud colors, every STEP pixels
/// Seconds the lights have been moving, not counting the time they were held still.
static double moved_for;
static ULONGLONG last_tick;
static RECT strip;
static HWND in_strip[4];
static int in_strip_count;

static int always_animate;
void sable_always_animate(void) { always_animate = 1; }

int animations_allowed(void) {
    if (always_animate) return 1;
    BOOL on = TRUE;
    SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &on, 0);
    return on != FALSE;
}

int see_through(HWND child, COLORREF clear, int alpha) {
    LONG_PTR style = GetWindowLongPtrW(child, GWL_EXSTYLE);
    if (!(style & WS_EX_LAYERED)) SetWindowLongPtrW(child, GWL_EXSTYLE, style | WS_EX_LAYERED);
    return SetLayeredWindowAttributes(child, clear, (BYTE)alpha, LWA_COLORKEY | LWA_ALPHA) != FALSE;
}

// MARK: Drawing

/// The same field every time, so changing a setting doesn't reshuffle it.
static float random_between(uint32_t *seed, float low, float high) {
    *seed = *seed * 1664525u + 1013904223u;
    return low + (high - low) * (float)(*seed >> 8) / 16777216.0f;
}

static void release(Picture *picture) {
    if (!picture->canvas) return;
    SelectObject(picture->canvas, picture->old);
    DeleteObject(picture->bitmap);
    DeleteDC(picture->canvas);
    ZeroMemory(picture, sizeof *picture);
}

static int prepare(Picture *picture) {
    BITMAPINFO info = {0};
    info.bmiHeader.biSize = sizeof info.bmiHeader;
    info.bmiHeader.biWidth = width;
    info.bmiHeader.biHeight = -height; // rows from the top
    info.bmiHeader.biPlanes = 1;
    info.bmiHeader.biBitCount = 32;
    void *pixels = NULL;
    picture->bitmap = CreateDIBSection(NULL, &info, DIB_RGB_COLORS, &pixels, NULL, 0);
    if (!picture->bitmap) return 0;
    picture->canvas = CreateCompatibleDC(NULL);
    picture->old = SelectObject(picture->canvas, picture->bitmap);
    picture->pixels = pixels;
    return 1;
}

static float between(float at, float from, float to, float first, float last) { return first + (last - first) * (at - from) / (to - from); }

/// How opaque the edge color is, `at` from 0 to 1 down the page and across it. The Mac app's stops.
static float shade_down(float at) {
    if (at > 0.5f) at = 1 - at;
    float full = look.vertical, part = full * (0.24f / 0.66f);
    return at < 0.12f ? between(at, 0, 0.12f, full, part) : at < 0.30f ? between(at, 0.12f, 0.30f, part, 0) : 0;
}
static float shade_across(float at) {
    if (at > 0.5f) at = 1 - at;
    return at < 0.18f ? between(at, 0, 0.18f, look.horizontal, 0) : 0;
}

/// A dark page has too few colors for a slow fade, which would show as bands. Spreading each step over a fine pattern
/// hides them.
static float grain(int x, int y) {
    static const uint8_t order[4][4] = {{0, 8, 2, 10}, {12, 4, 14, 6}, {3, 11, 1, 9}, {15, 7, 13, 5}};
    return ((float)order[y & 3][x & 3] + 0.5f) / 16.0f;
}

static void draw_rows(int first, int last) {
    const float paper[3] = {GetRValue(look.paper), GetGValue(look.paper), GetBValue(look.paper)};
    const float edge[3] = {GetRValue(look.edge), GetGValue(look.edge), GetBValue(look.edge)};
    const float longest = (float)max(width, height);
    const int samples = width / STEP + 2;
    float center_x[CLOUDS], center_y[CLOUDS];
    for (int index = 0; index < CLOUDS; index++) {
        const Cloud *cloud = &clouds[index];
        float angle = (float)fmod(moved_for / cloud->period + cloud->phase, 1) * TURN;
        center_x[index] = (cloud->x + cloud->wander * cosf(angle)) * (float)width;
        center_y[index] = (cloud->y + cloud->wander * sinf(angle)) * (float)height;
    }
    for (int y = first; y < last; y++) {
        for (int sample = 0; sample < samples; sample++) {
            float *color = across + sample * 3;
            CopyMemory(color, paper, sizeof paper);
            for (int index = 0; index < CLOUDS && look.cloud_color_count; index++) {
                float dx = (float)(sample * STEP) - center_x[index], dy = (float)y - center_y[index];
                float away = sqrtf(dx * dx + dy * dy) / (clouds[index].radius * longest);
                if (away >= 1) continue;
                float alpha = look.cloud_opacity * (away < 0.45f ? between(away, 0, 0.45f, 1, 0.45f) : between(away, 0.45f, 1, 0.45f, 0));
                uint32_t its = cloud_colors[clouds[index].color];
                color[0] += ((float)GetRValue(its) - color[0]) * alpha;
                color[1] += ((float)GetGValue(its) - color[1]) * alpha;
                color[2] += ((float)GetBValue(its) - color[2]) * alpha;
            }
        }
        float down = 1 - shade_down(((float)y + 0.5f) / (float)height);
        uint32_t *row = still.pixels + (size_t)y * (size_t)width;
        for (int x = 0; x < width; x++) {
            const float *left = across + (x / STEP) * 3;
            float part = (float)(x % STEP) / STEP, light = down * (1 - shade_across(((float)x + 0.5f) / (float)width)), rounding = grain(x, y);
            uint32_t pixel = 0;
            for (int channel = 0; channel < 3; channel++) {
                float value = left[channel] + (left[channel + 3] - left[channel]) * part;
                pixel = pixel << 8 | (uint32_t)(edge[channel] + (value - edge[channel]) * light + rounding);
            }
            row[x] = pixel;
        }
    }
}

static int clipped(RECT *area) {
    RECT whole = {0, 0, width, height};
    return IntersectRect(area, area, &whole);
}

static void copy_still(RECT area) {
    if (!clipped(&area)) return;
    for (int y = area.top; y < area.bottom; y++) {
        size_t start = (size_t)y * (size_t)width + (size_t)area.left;
        CopyMemory(frame.pixels + start, still.pixels + start, (size_t)(area.right - area.left) * 4);
    }
}

static void draw_mote(Mote *mote) {
    float down = fmodf(mote->y - (float)fmod(moved_for * mote->speed * look.drift, 1) + 2, 1);
    float twinkle = 0.5f - 0.5f * cosf((float)fmod(moved_for * 0.3 / 3.14159265 + mote->phase, 1) * TURN);
    float brightness = (look.soft ? 0.22f : 0.55f) * (0.35f + 0.5f * twinkle);
    float x = mote->x * (float)width, y = down * (float)height, radius = mote->size * (float)dpi / 96 / 2;
    uint32_t color = mote_colors[mote->color];
    RECT area = {(int)(x - radius - 1), (int)(y - radius - 1), (int)(x + radius + 2), (int)(y + radius + 2)};
    mote->drawn = area;
    if (!clipped(&area)) return;
    for (int row = area.top; row < area.bottom; row++) {
        for (int column = area.left; column < area.right; column++) {
            float dx = (float)column + 0.5f - x, dy = (float)row + 0.5f - y, away = sqrtf(dx * dx + dy * dy), alpha;
            if (look.soft) {
                away /= radius;
                alpha = away >= 1 ? 0 : away < 0.55f ? between(away, 0, 0.55f, 1, 0.55f) : between(away, 0.55f, 1, 0.55f, 0);
            } else alpha = min(1, max(0, radius + 0.5f - away));
            alpha *= brightness;
            uint32_t *pixel = &frame.pixels[(size_t)row * (size_t)width + (size_t)column], old = *pixel;
            #define BLEND(under, over) (uint32_t)((float)(under) + ((float)(over) - (float)(under)) * alpha + 0.5f)
            *pixel = BLEND(old >> 16 & 255, GetRValue(color)) << 16 | BLEND(old >> 8 & 255, GetGValue(color)) << 8 | BLEND(old & 255, GetBValue(color));
            #undef BLEND
        }
    }
}

static void draw_all(void) {
    release(&still);
    release(&frame);
    HeapFree(GetProcessHeap(), 0, across);
    across = NULL;
    if (!plain && width > 0 && height > 0) {
        across = HeapAlloc(GetProcessHeap(), 0, (size_t)(width / STEP + 3) * 3 * sizeof(float));
        if (across && prepare(&still) && prepare(&frame)) {
            GdiFlush();
            draw_rows(0, height);
            copy_still((RECT){0, 0, width, height});
            for (int index = 0; index < look.mote_count; index++) draw_mote(&motes[index]);
        } else {
            release(&still);
            release(&frame);
        }
    }
    InvalidateRect(view, NULL, FALSE);
}

// MARK: Moving

static int in_front(void) {
    DWORD process = 0;
    GetWindowThreadProcessId(GetForegroundWindow(), &process);
    return process == GetCurrentProcessId() && !IsIconic(GetParent(view));
}

static void keep_strip_clear(HDC canvas) {
    if (IsRectEmpty(&strip)) return;
    ExcludeClipRect(canvas, strip.left, strip.top, strip.right, strip.bottom);
}

static void tick(void) {
    ULONGLONG now = GetTickCount64();
    if (!in_front() || !frame.pixels) {
        KillTimer(view, DRIFT);
        drifting = 0;
        return;
    }
    moved_for += (double)min(now - last_tick, 100) / 1000;
    last_tick = now;
    HDC canvas = GetDC(view);
    keep_strip_clear(canvas);
    GdiFlush();
    RECT rows = {0, 0, width, 0};
    if (look.cloud_color_count) {
        // The haze moves so slowly that a few rows at a time keep up with it, and no single step holds up the typing.
        rows.top = next_row;
        rows.bottom = min(height, next_row + ROWS_A_TICK);
        draw_rows(rows.top, rows.bottom);
        next_row = rows.bottom >= height ? 0 : rows.bottom;
    }
    RECT before[MOST_MOTES];
    for (int index = 0; index < look.mote_count; index++) copy_still(before[index] = motes[index].drawn);
    copy_still(rows);
    for (int index = 0; index < look.mote_count; index++) draw_mote(&motes[index]);
    if (rows.bottom > rows.top) BitBlt(canvas, 0, rows.top, width, rows.bottom - rows.top, frame.canvas, 0, rows.top, SRCCOPY);
    for (int index = 0; index < look.mote_count; index++) {
        RECT changed = motes[index].drawn;
        // One that went off one edge comes back at the other, so its two places are drawn apart.
        if (abs(changed.top - before[index].top) < 64) UnionRect(&changed, &changed, &before[index]);
        else BitBlt(canvas, before[index].left, before[index].top, before[index].right - before[index].left, before[index].bottom - before[index].top,
                    frame.canvas, before[index].left, before[index].top, SRCCOPY);
        BitBlt(canvas, changed.left, changed.top, changed.right - changed.left, changed.bottom - changed.top, frame.canvas, changed.left, changed.top, SRCCOPY);
    }
    ReleaseDC(view, canvas);
}

void backdrop_wake(void) {
    if (drifting || !view || !frame.pixels || !look.mote_count || !animations_allowed()) return;
    drifting = 1;
    last_tick = GetTickCount64();
    SetTimer(view, DRIFT, 33, NULL);
}
int32_t sable_lights_drift(void) { return drifting; }

// MARK: The window

/// Clear parts of a window let the pointer through, so it lands here. Hands it on to the page above.
static LRESULT pass_on(UINT message, WPARAM wide, LPARAM data) {
    POINT point = {(short)LOWORD(data), (short)HIWORD(data)};
    MapWindowPoints(view, page(), &point, 1);
    return SendMessageW(page(), message, wide, MAKELPARAM(point.x, point.y));
}

static LRESULT CALLBACK backdrop_proc(HWND its, UINT message, WPARAM wide, LPARAM data) {
    switch (message) {
    case WM_ERASEBKGND:
        return 1;
    case WM_PAINT: {
        PAINTSTRUCT paint;
        HDC canvas = BeginPaint(its, &paint);
        for (int index = 0; index < in_strip_count; index++) {
            RECT area;
            GetWindowRect(in_strip[index], &area);
            MapWindowPoints(NULL, its, (POINT *)&area, 2);
            ExcludeClipRect(canvas, area.left, area.top, area.right, area.bottom);
        }
        HBRUSH brush = CreateSolidBrush(backdrop_chrome());
        FillRect(canvas, &strip, brush);
        DeleteObject(brush);
        keep_strip_clear(canvas);
        RECT area = paint.rcPaint;
        if (frame.canvas) BitBlt(canvas, area.left, area.top, area.right - area.left, area.bottom - area.top, frame.canvas, area.left, area.top, SRCCOPY);
        else {
            brush = CreateSolidBrush(look.paper);
            FillRect(canvas, &area, brush);
            DeleteObject(brush);
        }
        EndPaint(its, &paint);
        return 0;
    }
    case WM_TIMER:
        tick();
        return 0;
    case WM_LBUTTONDOWN: case WM_LBUTTONUP: case WM_LBUTTONDBLCLK: case WM_RBUTTONDOWN: case WM_RBUTTONUP: case WM_RBUTTONDBLCLK:
    case WM_MBUTTONDOWN: case WM_MBUTTONUP: case WM_MBUTTONDBLCLK: case WM_MOUSEMOVE:
        return pass_on(message, wide, data);
    case WM_MOUSEWHEEL: case WM_MOUSEHWHEEL: // these measure from the screen's corner
        return SendMessageW(page(), message, wide, data);
    case WM_SETCURSOR: {
        POINT point;
        GetCursorPos(&point);
        ScreenToClient(its, &point);
        if (LOWORD(data) != HTCLIENT || PtInRect(&strip, point)) break;
        return SendMessageW(page(), message, (WPARAM)page(), data);
    }
    }
    return DefWindowProcW(its, message, wide, data);
}

COLORREF backdrop_chrome(void) { return plain ? look.paper : look.chrome; }

void backdrop_set(const SableBackdrop *wanted) {
    HIGHCONTRASTW contrast = {0};
    contrast.cbSize = sizeof contrast;
    int high = SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof contrast, &contrast, 0) && (contrast.dwFlags & HCF_HIGHCONTRASTON);
    look = *wanted;
    look.mote_count = animations_allowed() ? min(look.mote_count, MOST_MOTES) : 0;
    look.mote_color_count = min(look.mote_color_count, MOST_COLORS);
    look.cloud_color_count = min(look.cloud_color_count, MOST_COLORS);
    if (!look.mote_color_count) look.mote_count = 0;
    CopyMemory(mote_colors, wanted->mote_colors, (size_t)look.mote_color_count * 4);
    CopyMemory(cloud_colors, wanted->cloud_colors, (size_t)look.cloud_color_count * 4);
    look.mote_colors = mote_colors;
    look.cloud_colors = cloud_colors;
    plain = high || !(look.vertical > 0 || look.horizontal > 0 || look.mote_count || look.cloud_color_count);
    uint32_t seed = 7;
    for (int index = 0; index < look.mote_count; index++) {
        Mote *mote = &motes[index];
        mote->x = random_between(&seed, 0, 1);
        mote->y = random_between(&seed, 0, 1);
        mote->size = random_between(&seed, look.soft ? 3 : 1.2f, look.soft ? 12 : 2.8f);
        mote->speed = random_between(&seed, 0.012f, 0.05f);
        mote->phase = random_between(&seed, 0, 1);
        mote->color = index % look.mote_color_count;
    }
    seed = 11;
    for (int index = 0; index < CLOUDS && look.cloud_color_count; index++) {
        Cloud *cloud = &clouds[index];
        cloud->x = random_between(&seed, 0, 1);
        cloud->y = random_between(&seed, 0, 1);
        cloud->radius = random_between(&seed, 0.3f, 0.55f);
        cloud->wander = random_between(&seed, 0.04f, 0.09f);
        cloud->period = random_between(&seed, 120, 240);
        cloud->phase = random_between(&seed, 0, 1);
        cloud->color = index % look.cloud_color_count;
    }
    if (drifting) KillTimer(view, DRIFT);
    drifting = 0;
    draw_all();
    backdrop_wake();
}

void backdrop_place(int new_width, int new_height, const RECT *new_strip, const HWND *held, int count) {
    strip = *new_strip;
    in_strip_count = min(count, 4);
    for (int index = 0; index < in_strip_count; index++) in_strip[index] = held[index];
    SetWindowPos(view, HWND_BOTTOM, 0, 0, new_width, new_height, SWP_NOACTIVATE);
    if (new_width != width || new_height != height) {
        width = new_width;
        height = new_height;
        next_row = 0;
        draw_all();
        backdrop_wake();
    } else InvalidateRect(view, NULL, FALSE);
}

int backdrop_start(HWND window, UINT its_dpi, HWND (*its_page)(void)) {
    dpi = its_dpi;
    page = its_page;
    WNDCLASSW class = {0};
    class.style = CS_DBLCLKS;
    class.lpfnWndProc = backdrop_proc;
    class.hInstance = GetModuleHandleW(NULL);
    class.hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW);
    class.lpszClassName = L"SableBackdrop";
    RegisterClassW(&class);
    view = CreateWindowExW(0, class.lpszClassName, L"", WS_CHILD | WS_VISIBLE, 0, 0, 10, 10, window, NULL, class.hInstance, NULL);
    return view != NULL;
}
#endif
