#include "flutter_window.h"

#include <imm.h>
#pragma comment(lib, "imm32.lib")

#include <algorithm>
#include <array>
#include <cmath>
#include <cstring>
#include <dwmapi.h>
#include <gdiplus.h>
#include <optional>
#include <shobjidl.h>
#include <string>
#include <vector>
#include <windowsx.h>

#include "flutter/generated_plugin_registrant.h"

#ifndef WM_DWMSENDICONICTHUMBNAIL
#define WM_DWMSENDICONICTHUMBNAIL 0x0323
#endif
#ifndef WM_DWMSENDICONICLIVEPREVIEWBITMAP
#define WM_DWMSENDICONICLIVEPREVIEWBITMAP 0x0326
#endif
#ifndef DWMWA_FORCE_ICONIC_REPRESENTATION
#define DWMWA_FORCE_ICONIC_REPRESENTATION 7
#endif
#ifndef DWMWA_EXTENDED_FRAME_BOUNDS
#define DWMWA_EXTENDED_FRAME_BOUNDS 9
#endif
#ifndef DWMWA_HAS_ICONIC_BITMAP
#define DWMWA_HAS_ICONIC_BITMAP 10
#endif
#ifndef DWM_SIT_DISPLAYFRAME
#define DWM_SIT_DISPLAYFRAME 0x00000001
#endif
#ifndef PW_CLIENTONLY
#define PW_CLIENTONLY 0x00000001
#endif
#ifndef PW_RENDERFULLCONTENT
#define PW_RENDERFULLCONTENT 0x00000002
#endif

namespace {
constexpr UINT kPreviousButton = 4101;
constexpr UINT kPlayButton = 4102;
constexpr UINT kNextButton = 4103;
constexpr UINT kDesktopLyricsCloseButton = 4104;
constexpr UINT kDesktopLyricsLockChangedNotify = 4105;
constexpr UINT kDesktopLyricsMovedNotify = 4106;
constexpr wchar_t kDesktopLyricClass[] = L"QingTingDesktopLyric";
constexpr UINT_PTR kDesktopLyricTimer = 1;
constexpr UINT kDesktopLyricFrameMs = 25;
constexpr int kDesktopLyricControlCount = 7;
constexpr int kDesktopLyricUnlockControl = 100;
constexpr double kDesktopLyricMinFontSize = 20.0;
constexpr double kDesktopLyricMaxFontSize = 44.0;
constexpr double kDesktopLyricToolbarHeight = 43.0;
constexpr double kDesktopLyricTitleGap = 4.0;
constexpr double kDesktopLyricBottomPadding = 20.0;
constexpr UINT kDesktopLyricsFontSizeChangedNotify = 4107;

struct DesktopLyricState {
  HWND window = nullptr;
  HWND owner = nullptr;
  std::wstring text;
  std::wstring secondary;
  double progress = 0.0;
  bool dark = false;
  bool playing = false;
  bool hovered = false;
  bool tracking_mouse = false;
  int hot_control = -1;
  int pressed_control = -1;
  bool drag_pending = false;
  bool dragging = false;
  POINT drag_start = {};
  RECT drag_window = {};
  double hover_amount = 0.0;
  double progress_velocity = 0.0;
  ULONGLONG progress_tick = 0;
  COLORREF accent = RGB(47, 139, 255);
  // User style pushed from Dart (logical px / ARGB values).
  double font_size = 28.0;
  unsigned int text_color = 0;    // ARGB, 0 = auto by theme.
  unsigned int stroke_color = 0;  // ARGB, 0 = auto by theme.
  double stroke_width = 1.6;      // Logical px, 0 = stroke disabled.
  bool locked = false;
  bool has_saved_position = false;
  double saved_x = 0.0;  // Logical px, window top-left on screen.
  double saved_y = 0.0;
  // Locked-mode interaction runtime state.
  bool click_through = false;
  bool cursor_inside = false;
  bool unlock_hot = false;
  ULONGLONG locked_hover_until = 0;
  ULONG_PTR gdiplus_token = 0;
  HDC buffer_dc = nullptr;
  HBITMAP buffer_bitmap = nullptr;
  HGDIOBJ buffer_old_bitmap = nullptr;
  void* buffer_bits = nullptr;
  int buffer_width = 0;
  int buffer_height = 0;
} g_lyric;

float LyricScale(HWND hwnd) {
  const UINT dpi = hwnd ? GetDpiForWindow(hwnd) : GetDpiForSystem();
  return std::max(1.0f, static_cast<float>(dpi) / 96.0f);
}

RECT LyricControlRect(HWND hwnd, const RECT& client, int index) {
  const float scale = LyricScale(hwnd);
  const int button = static_cast<int>(32 * scale);
  const int gap = static_cast<int>(8 * scale);
  if (g_lyric.locked && index == 5) {
    const int left = (client.right - button) / 2;
    const int top = static_cast<int>(7 * scale);
    return {left, top, left + button, top + button};
  }
  constexpr int count = kDesktopLyricControlCount;
  const int total = button * count + gap * (count - 1);
  const int left = (client.right - total) / 2 + index * (button + gap);
  const int top = static_cast<int>(7 * scale);
  return {left, top, left + button, top + button};
}

int HitLyricControl(HWND hwnd, POINT point) {
  RECT client;
  GetClientRect(hwnd, &client);
  if (g_lyric.locked) {
    RECT target = LyricControlRect(hwnd, client, 5);
    return PtInRect(&target, point) ? 5 : -1;
  }
  for (int index = 0; index < kDesktopLyricControlCount; ++index) {
    RECT target = LyricControlRect(hwnd, client, index);
    if (PtInRect(&target, point)) return index;
  }
  return -1;
}

void ReleaseLyricBuffer() {
  if (g_lyric.buffer_dc) {
    if (g_lyric.buffer_old_bitmap)
      SelectObject(g_lyric.buffer_dc, g_lyric.buffer_old_bitmap);
    DeleteDC(g_lyric.buffer_dc);
  }
  if (g_lyric.buffer_bitmap) DeleteObject(g_lyric.buffer_bitmap);
  g_lyric.buffer_dc = nullptr;
  g_lyric.buffer_bitmap = nullptr;
  g_lyric.buffer_old_bitmap = nullptr;
  g_lyric.buffer_bits = nullptr;
  g_lyric.buffer_width = 0;
  g_lyric.buffer_height = 0;
}

bool EnsureLyricBuffer(HWND hwnd, int width, int height) {
  if (g_lyric.buffer_dc && g_lyric.buffer_width == width &&
      g_lyric.buffer_height == height)
    return true;
  ReleaseLyricBuffer();
  BITMAPINFO info = {};
  info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  info.bmiHeader.biWidth = width;
  info.bmiHeader.biHeight = -height;
  info.bmiHeader.biPlanes = 1;
  info.bmiHeader.biBitCount = 32;
  info.bmiHeader.biCompression = BI_RGB;
  HDC screen = GetDC(hwnd);
  g_lyric.buffer_dc = CreateCompatibleDC(screen);
  g_lyric.buffer_bitmap = CreateDIBSection(
      screen, &info, DIB_RGB_COLORS, &g_lyric.buffer_bits, nullptr, 0);
  ReleaseDC(hwnd, screen);
  if (!g_lyric.buffer_dc || !g_lyric.buffer_bitmap || !g_lyric.buffer_bits) {
    ReleaseLyricBuffer();
    return false;
  }
  g_lyric.buffer_old_bitmap =
      SelectObject(g_lyric.buffer_dc, g_lyric.buffer_bitmap);
  g_lyric.buffer_width = width;
  g_lyric.buffer_height = height;
  return true;
}

void AddRoundedRectPath(Gdiplus::GraphicsPath& path,
                        const Gdiplus::RectF& rect, float radius) {
  const float diameter = radius * 2.0f;
  path.AddArc(rect.X, rect.Y, diameter, diameter, 180, 90);
  path.AddArc(rect.GetRight() - diameter, rect.Y, diameter, diameter, 270, 90);
  path.AddArc(rect.GetRight() - diameter, rect.GetBottom() - diameter,
              diameter, diameter, 0, 90);
  path.AddArc(rect.X, rect.GetBottom() - diameter, diameter, diameter, 90, 90);
  path.CloseFigure();
}

Gdiplus::Color LyricAccent(BYTE alpha = 255) {
  return Gdiplus::Color(alpha, GetRValue(g_lyric.accent),
                        GetGValue(g_lyric.accent), GetBValue(g_lyric.accent));
}

double RenderedLyricProgress() {
  if (!g_lyric.playing || g_lyric.progress_tick == 0)
    return std::clamp(g_lyric.progress, 0.0, 1.0);
  const double elapsed = static_cast<double>(std::min<ULONGLONG>(
                             GetTickCount64() - g_lyric.progress_tick, 140)) /
                         1000.0;
  return std::clamp(g_lyric.progress + g_lyric.progress_velocity * elapsed,
                    0.0, 1.0);
}

void RenderDesktopLyricWindow(HWND hwnd) {
  if (!hwnd || !IsWindowVisible(hwnd)) return;
  RECT client = {};
  GetClientRect(hwnd, &client);
  const int width = client.right - client.left;
  const int height = client.bottom - client.top;
  if (width <= 0 || height <= 0 || !EnsureLyricBuffer(hwnd, width, height))
    return;
  memset(g_lyric.buffer_bits, 0, static_cast<size_t>(width) * height * 4);
  Gdiplus::Bitmap bitmap(width, height, width * 4,
                         PixelFormat32bppPARGB,
                         static_cast<BYTE*>(g_lyric.buffer_bits));
  Gdiplus::Graphics graphics(&bitmap);
  graphics.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
  graphics.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
  // Layered windows cannot use ClearType safely. Grid-fitted grayscale text
  // stays crisp on both light and dark desktops without colour fringes.
  graphics.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);
  const float scale = LyricScale(hwnd);

  if (!g_lyric.locked && g_lyric.hover_amount > 0.01) {
    const BYTE panel_alpha = static_cast<BYTE>(142 * g_lyric.hover_amount);
    Gdiplus::GraphicsPath panel;
    AddRoundedRectPath(
        panel,
        Gdiplus::RectF(1.0f * scale, 1.0f * scale, width - 2.0f * scale,
                       height - 2.0f * scale),
        14.0f * scale);
    Gdiplus::SolidBrush panel_brush(Gdiplus::Color(panel_alpha, 20, 24, 31));
    graphics.FillPath(&panel_brush, &panel);
    Gdiplus::Pen panel_border(
        Gdiplus::Color(static_cast<BYTE>(72 * g_lyric.hover_amount), 255, 255, 255),
        1.0f * scale);
    graphics.DrawPath(&panel_border, &panel);
  }

  Gdiplus::FontFamily lyric_family(L"Noto Sans SC");
  Gdiplus::FontFamily fallback_family(L"Microsoft YaHei UI");
  Gdiplus::FontFamily* active_family = lyric_family.IsAvailable()
                                             ? &lyric_family
                                             : &fallback_family;
  Gdiplus::StringFormat format;
  format.SetAlignment(Gdiplus::StringAlignmentCenter);
  format.SetLineAlignment(Gdiplus::StringAlignmentCenter);
  format.SetTrimming(Gdiplus::StringTrimmingEllipsisCharacter);
  format.SetFormatFlags(Gdiplus::StringFormatFlagsNoWrap);
  const float toolbar_height =
      static_cast<float>(kDesktopLyricToolbarHeight) * scale;
  const float title_height = static_cast<float>(
      (std::max)(46.0, g_lyric.font_size * 1.30) * scale);
  Gdiplus::RectF title_rect(26.0f * scale, toolbar_height,
                            width - 52.0f * scale, title_height);
  Gdiplus::RectF secondary_rect(
      28.0f * scale,
      toolbar_height + title_height +
          static_cast<float>(kDesktopLyricTitleGap) * scale,
                                width - 56.0f * scale, 30.0f * scale);
  Gdiplus::Font title_font(active_family,
                           static_cast<float>(g_lyric.font_size) * scale,
                           Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
  Gdiplus::RectF measured;
  graphics.MeasureString(g_lyric.text.c_str(), -1, &title_font,
                         Gdiplus::PointF(0, 0), &format, &measured);
  float highlight_left =
      title_rect.X + (std::max)(0.0f, (title_rect.Width - measured.Width) / 2);
  if (measured.Width > title_rect.Width) {
    const float overflow = measured.Width - title_rect.Width + 18.0f * scale;
    const float scroll_offset = std::round(
        -overflow * static_cast<float>(RenderedLyricProgress()));
    title_rect.X += (std::min)(0.0f, scroll_offset);
    title_rect.Width = measured.Width + 60.0f * scale;
    highlight_left = title_rect.X;
    format.SetAlignment(Gdiplus::StringAlignmentNear);
    format.SetTrimming(Gdiplus::StringTrimmingNone);
  }
  Gdiplus::SolidBrush title_brush(Gdiplus::Color(245, 244, 247, 251));
  Gdiplus::SolidBrush title_shadow(Gdiplus::Color(110, 0, 0, 0));
  Gdiplus::RectF title_shadow_rect = title_rect;
  title_shadow_rect.Offset(0.65f * scale, 0.85f * scale);
  graphics.DrawString(g_lyric.text.c_str(), -1, &title_font,
                      title_shadow_rect, &format, &title_shadow);
  graphics.DrawString(g_lyric.text.c_str(), -1, &title_font, title_rect,
                      &format, &title_brush);
  const float highlight_width = static_cast<float>(
      measured.Width * RenderedLyricProgress());
  graphics.SetClip(Gdiplus::RectF(highlight_left, title_rect.Y,
                                  highlight_width, title_rect.Height));
  Gdiplus::SolidBrush accent_brush(LyricAccent());
  graphics.DrawString(g_lyric.text.c_str(), -1, &title_font, title_rect,
                      &format, &accent_brush);
  graphics.ResetClip();
  if (!g_lyric.secondary.empty()) {
    Gdiplus::StringFormat secondary_format;
    secondary_format.SetAlignment(Gdiplus::StringAlignmentCenter);
    secondary_format.SetLineAlignment(Gdiplus::StringAlignmentCenter);
    secondary_format.SetTrimming(
        Gdiplus::StringTrimmingEllipsisCharacter);
    secondary_format.SetFormatFlags(Gdiplus::StringFormatFlagsNoWrap);
    Gdiplus::Font secondary_font(
        active_family, static_cast<float>(g_lyric.font_size * 0.60) * scale,
                                 Gdiplus::FontStyleRegular,
                                 Gdiplus::UnitPixel);
    Gdiplus::SolidBrush secondary_brush(Gdiplus::Color(220, 188, 197, 211));
    Gdiplus::SolidBrush secondary_shadow(Gdiplus::Color(85, 0, 0, 0));
    Gdiplus::RectF secondary_shadow_rect = secondary_rect;
    secondary_shadow_rect.Offset(0.5f * scale, 0.6f * scale);
    graphics.DrawString(g_lyric.secondary.c_str(), -1, &secondary_font,
                        secondary_shadow_rect, &secondary_format,
                        &secondary_shadow);
    graphics.DrawString(g_lyric.secondary.c_str(), -1, &secondary_font,
                        secondary_rect, &secondary_format, &secondary_brush);
  }

  if (g_lyric.hover_amount > 0.02) {
    Gdiplus::FontFamily icon_family(L"Segoe MDL2 Assets");
    Gdiplus::Font icon_font(&icon_family, 16.0f * scale,
                            Gdiplus::FontStyleRegular, Gdiplus::UnitPixel);
    const wchar_t* glyphs[kDesktopLyricControlCount] = {
        L"\xE892", g_lyric.playing ? L"\xE769" : L"\xE768", L"\xE893",
        L"\xE738", L"\xE710", g_lyric.locked ? L"\xE72E" : L"\xE785",
        L"\xE8BB"};
    for (int index = 0; index < kDesktopLyricControlCount; ++index) {
      if (g_lyric.locked && index != 5) continue;
      const RECT source = LyricControlRect(hwnd, client, index);
      Gdiplus::RectF button(static_cast<float>(source.left),
                            static_cast<float>(source.top),
                            static_cast<float>(source.right - source.left),
                            static_cast<float>(source.bottom - source.top));
      if (g_lyric.hot_control == index || g_lyric.pressed_control == index) {
        Gdiplus::GraphicsPath button_path;
        AddRoundedRectPath(button_path, button, 9.0f * scale);
        Gdiplus::SolidBrush button_fill(
            index == 1
                ? Gdiplus::Color(static_cast<BYTE>(150 * g_lyric.hover_amount),
                                 GetRValue(g_lyric.accent),
                                 GetGValue(g_lyric.accent),
                                 GetBValue(g_lyric.accent))
                : (g_lyric.dark
                       ? Gdiplus::Color(static_cast<BYTE>(76 * g_lyric.hover_amount), 255, 255, 255)
                       : Gdiplus::Color(static_cast<BYTE>(62 * g_lyric.hover_amount), 36, 48, 65)));
        graphics.FillPath(&button_fill, &button_path);
      }
      Gdiplus::SolidBrush icon_brush(
          index == 1 && g_lyric.hot_control == 1
              ? Gdiplus::Color(245, 255, 255, 255)
              : (g_lyric.dark ? Gdiplus::Color(240, 229, 234, 242)
                              : Gdiplus::Color(235, 71, 82, 99)));
      graphics.DrawString(glyphs[index], -1, &icon_font, button, &format,
                          &icon_brush);
    }
  }

  RECT window_rect = {};
  GetWindowRect(hwnd, &window_rect);
  POINT destination = {window_rect.left, window_rect.top};
  SIZE size = {width, height};
  POINT source = {0, 0};
  BLENDFUNCTION blend = {AC_SRC_OVER, 0, 255, AC_SRC_ALPHA};
  HDC screen = GetDC(nullptr);
  UpdateLayeredWindow(hwnd, screen, &destination, &size, g_lyric.buffer_dc,
                      &source, 0, &blend, ULW_ALPHA);
  ReleaseDC(nullptr, screen);
}

std::wstring Utf8ToWide(const std::string& value) {
  if (value.empty()) return L"";
  const int size = MultiByteToWideChar(CP_UTF8, 0, value.c_str(),
                                       static_cast<int>(value.size()), nullptr, 0);
  std::wstring result(size, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, value.c_str(),
                      static_cast<int>(value.size()), result.data(), size);
  return result;
}

HICON CreateMediaIcon(int type, unsigned int argb_color = 0xFF2788F5) {
  constexpr int size = 32;
  BITMAPINFO info = {};
  info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  info.bmiHeader.biWidth = size;
  info.bmiHeader.biHeight = -size;
  info.bmiHeader.biPlanes = 1;
  info.bmiHeader.biBitCount = 32;
  info.bmiHeader.biCompression = BI_RGB;
  void* raw = nullptr;
  HDC screen = GetDC(nullptr);
  HBITMAP color = CreateDIBSection(screen, &info, DIB_RGB_COLORS, &raw, nullptr, 0);
  ReleaseDC(nullptr, screen);
  if (!color || !raw) return nullptr;
  auto* pixels = static_cast<unsigned int*>(raw);
  const unsigned int pixel_color = (argb_color & 0x00FFFFFFu) | 0xFF000000u;
  auto put = [&](int x, int y) {
    if (x >= 0 && x < size && y >= 0 && y < size)
      pixels[y * size + x] = pixel_color;
  };
  auto bar = [&](int x) {
    for (int y = 8; y <= 24; ++y)
      for (int dx = 0; dx < 3; ++dx) put(x + dx, y);
  };
  auto triangle = [&](bool right, int center_x) {
    for (int y = -8; y <= 8; ++y) {
      const int width = 8 - std::abs(y);
      for (int x = 0; x <= width; ++x) put(center_x + (right ? x : -x), 16 + y);
    }
  };
  if (type == 0) { bar(7); triangle(false, 23); }
  if (type == 1) triangle(true, 11);
  if (type == 2) { bar(10); bar(19); }
  if (type == 3) { triangle(true, 9); bar(23); }
  HBITMAP mask = CreateBitmap(size, size, 1, 1, nullptr);
  ICONINFO icon_info = {TRUE, 0, 0, mask, color};
  HICON icon = CreateIconIndirect(&icon_info);
  DeleteObject(mask);
  DeleteObject(color);
  return icon;
}

LRESULT CALLBACK DesktopLyricProc(HWND hwnd, UINT message, WPARAM wparam,
                                  LPARAM lparam) {
  switch (message) {
    case WM_NCHITTEST:
      return HTCLIENT;
    case WM_MOUSEMOVE: {
      POINT point = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      if (!g_lyric.tracking_mouse) {
        TRACKMOUSEEVENT tracking = {sizeof(TRACKMOUSEEVENT), TME_LEAVE, hwnd, 0};
        TrackMouseEvent(&tracking);
        g_lyric.tracking_mouse = true;
      }
      g_lyric.hovered = true;
      if (g_lyric.locked)
        g_lyric.locked_hover_until = GetTickCount64() + 720;
      const int hot_control = HitLyricControl(hwnd, point);
      if (hot_control != g_lyric.hot_control) {
        g_lyric.hot_control = hot_control;
        RenderDesktopLyricWindow(hwnd);
      }
      if (!g_lyric.locked && (g_lyric.drag_pending || g_lyric.dragging)) {
        POINT cursor;
        GetCursorPos(&cursor);
        const int dx = cursor.x - g_lyric.drag_start.x;
        const int dy = cursor.y - g_lyric.drag_start.y;
        const int threshold = static_cast<int>(3 * LyricScale(hwnd));
        if (!g_lyric.dragging &&
            (std::abs(dx) >= threshold || std::abs(dy) >= threshold)) {
          g_lyric.dragging = true;
        }
        if (g_lyric.dragging) {
          SetWindowPos(hwnd, HWND_TOPMOST, g_lyric.drag_window.left + dx,
                       g_lyric.drag_window.top + dy, 0, 0,
                       SWP_NOSIZE | SWP_NOACTIVATE);
        }
      }
      return 0;
    }
    case WM_MOUSELEAVE:
      g_lyric.tracking_mouse = false;
      g_lyric.hovered = false;
      if (g_lyric.locked)
        g_lyric.locked_hover_until = GetTickCount64() + 720;
      g_lyric.hot_control = -1;
      return 0;
    case WM_SETCURSOR: {
      POINT point;
      GetCursorPos(&point);
      ScreenToClient(hwnd, &point);
      if (HitLyricControl(hwnd, point) >= 0) {
        SetCursor(LoadCursor(nullptr, IDC_HAND));
        return TRUE;
      }
      break;
    }
    case WM_LBUTTONDOWN: {
      SetCapture(hwnd);
      POINT point = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      g_lyric.pressed_control = HitLyricControl(hwnd, point);
      if (!g_lyric.locked && g_lyric.pressed_control < 0) {
        g_lyric.drag_pending = true;
        g_lyric.dragging = false;
        GetCursorPos(&g_lyric.drag_start);
        GetWindowRect(hwnd, &g_lyric.drag_window);
      }
      RenderDesktopLyricWindow(hwnd);
      return 0;
    }
    case WM_LBUTTONUP: {
      POINT point = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      const int action = HitLyricControl(hwnd, point);
      const bool activate = !g_lyric.dragging && action >= 0 &&
                            action == g_lyric.pressed_control;
      ReleaseCapture();
      g_lyric.drag_pending = false;
      g_lyric.dragging = false;
      g_lyric.pressed_control = -1;
      if (activate && action == 0 && g_lyric.owner)
        PostMessage(g_lyric.owner, WM_COMMAND, kPreviousButton, 0);
      if (activate && action == 1 && g_lyric.owner)
        PostMessage(g_lyric.owner, WM_COMMAND, kPlayButton, 0);
      if (activate && action == 2 && g_lyric.owner)
        PostMessage(g_lyric.owner, WM_COMMAND, kNextButton, 0);
      if (activate && (action == 3 || action == 4)) {
        const double delta = action == 3 ? -2.0 : 2.0;
        g_lyric.font_size = std::clamp(
            g_lyric.font_size + delta, kDesktopLyricMinFontSize,
            kDesktopLyricMaxFontSize);
        if (g_lyric.owner)
          PostMessage(g_lyric.owner, WM_COMMAND,
                      kDesktopLyricsFontSizeChangedNotify, 0);
      }
      if (activate && action == 5) {
        g_lyric.locked = !g_lyric.locked;
        if (g_lyric.owner)
          PostMessage(g_lyric.owner, WM_COMMAND, kDesktopLyricsLockChangedNotify,
                      static_cast<LPARAM>(g_lyric.locked));
      }
      if (activate && action == 6) {
        ShowWindow(hwnd, SW_HIDE);
        KillTimer(hwnd, kDesktopLyricTimer);
        if (g_lyric.owner)
          PostMessage(g_lyric.owner, WM_COMMAND, kDesktopLyricsCloseButton, 0);
      }
      RenderDesktopLyricWindow(hwnd);
      return 0;
    }
    case WM_CAPTURECHANGED:
    case WM_CANCELMODE:
      g_lyric.drag_pending = false;
      g_lyric.dragging = false;
      g_lyric.pressed_control = -1;
      return 0;
    case WM_MOUSEWHEEL: {
      if ((GET_KEYSTATE_WPARAM(wparam) & MK_CONTROL) == 0) return 0;
      const int direction = GET_WHEEL_DELTA_WPARAM(wparam) > 0 ? 1 : -1;
      g_lyric.font_size = std::clamp(g_lyric.font_size + direction * 2.0,
                                     kDesktopLyricMinFontSize,
                                     kDesktopLyricMaxFontSize);
      if (g_lyric.owner) {
        PostMessage(g_lyric.owner, WM_COMMAND,
                    kDesktopLyricsFontSizeChangedNotify, 0);
      }
      RenderDesktopLyricWindow(hwnd);
      return 0;
    }
    case WM_TIMER: {
      // A locked lyric window keeps its compact control strip available, as
      // in EchoMusic. Unlocking restores the normal hover-to-reveal behavior.
      const bool keep_locked_unlock_button =
          g_lyric.locked && GetTickCount64() < g_lyric.locked_hover_until;
      const double target = g_lyric.hovered || keep_locked_unlock_button ? 1.0 : 0.0;
      const double step = g_lyric.hovered || keep_locked_unlock_button ? 0.12 : 0.10;
      const double previous_hover = g_lyric.hover_amount;
      if (g_lyric.hover_amount < target)
        g_lyric.hover_amount = std::min(target, g_lyric.hover_amount + step);
      else if (g_lyric.hover_amount > target)
        g_lyric.hover_amount = std::max(target, g_lyric.hover_amount - step);
      if (g_lyric.playing || previous_hover != g_lyric.hover_amount)
        RenderDesktopLyricWindow(hwnd);
      return 0;
    }
    case WM_ERASEBKGND:
      return 1;
    case WM_PAINT: {
      PAINTSTRUCT paint;
      BeginPaint(hwnd, &paint);
      EndPaint(hwnd, &paint);
      RenderDesktopLyricWindow(hwnd);
      return 0;
    }
    case WM_DPICHANGED: {
      const RECT* suggested = reinterpret_cast<RECT*>(lparam);
      SetWindowPos(hwnd, HWND_TOPMOST, suggested->left, suggested->top,
                   suggested->right - suggested->left,
                   suggested->bottom - suggested->top,
                   SWP_NOACTIVATE);
      ReleaseLyricBuffer();
      RenderDesktopLyricWindow(hwnd);
      return 0;
    }
    case WM_DESTROY:
      KillTimer(hwnd, kDesktopLyricTimer);
      ReleaseLyricBuffer();
      return 0;
  }
  return DefWindowProc(hwnd, message, wparam, lparam);
}

void EnsureGdiplusInitialized() {
  if (g_lyric.gdiplus_token) return;
  Gdiplus::GdiplusStartupInput input;
  Gdiplus::GdiplusStartup(&g_lyric.gdiplus_token, &input, nullptr);
  wchar_t executable_path[MAX_PATH] = {};
  GetModuleFileNameW(nullptr, executable_path, MAX_PATH);
  std::wstring font_path(executable_path);
  const size_t slash = font_path.find_last_of(L"\\/");
  if (slash != std::wstring::npos) font_path.resize(slash + 1);
  font_path += L"data\\flutter_assets\\assets\\fonts\\NotoSansSC-Variable.ttf";
  AddFontResourceExW(font_path.c_str(), FR_PRIVATE, nullptr);
}

void DrawImageAspectFill(Gdiplus::Graphics& graphics, Gdiplus::Image& image,
                         const Gdiplus::RectF& destination,
                         const Gdiplus::ImageAttributes* attributes = nullptr) {
  const float img_w = static_cast<float>(image.GetWidth());
  const float img_h = static_cast<float>(image.GetHeight());
  if (img_w <= 0.0f || img_h <= 0.0f || destination.Width <= 0.0f ||
      destination.Height <= 0.0f) {
    return;
  }
  const float dest_aspect = destination.Width / destination.Height;
  const float img_aspect = img_w / img_h;
  float src_x = 0.0f;
  float src_y = 0.0f;
  float src_w = img_w;
  float src_h = img_h;
  if (img_aspect > dest_aspect) {
    src_w = img_h * dest_aspect;
    src_x = (img_w - src_w) * 0.5f;
  } else if (img_aspect < dest_aspect) {
    src_h = img_w / dest_aspect;
    src_y = (img_h - src_h) * 0.5f;
  }
  graphics.DrawImage(&image, destination, src_x, src_y, src_w, src_h,
                     Gdiplus::UnitPixel, attributes);
}

HBITMAP CreateTopDown32Dib(int width, int height, void** bits) {
  BITMAPINFO bmi = {};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = width;
  bmi.bmiHeader.biHeight = -height;
  bmi.bmiHeader.biPlanes = 1;
  bmi.bmiHeader.biBitCount = 32;
  bmi.bmiHeader.biCompression = BI_RGB;
  return CreateDIBSection(nullptr, &bmi, DIB_RGB_COLORS, bits, nullptr, 0);
}

HWND EnsureDesktopLyricWindow(HWND owner) {
  g_lyric.owner = owner;
  if (g_lyric.window) return g_lyric.window;
  WNDCLASSW window_class = {};
  window_class.lpfnWndProc = DesktopLyricProc;
  window_class.hInstance = GetModuleHandle(nullptr);
  window_class.hCursor = LoadCursor(nullptr, IDC_SIZEALL);
  window_class.lpszClassName = kDesktopLyricClass;
  RegisterClassW(&window_class);
  EnsureGdiplusInitialized();
  const float scale = static_cast<float>(GetDpiForSystem()) / 96.0f;
  const int width = static_cast<int>(820 * scale);
  const int height = static_cast<int>(132 * scale);
  RECT work_area = {};
  SystemParametersInfoW(SPI_GETWORKAREA, 0, &work_area, 0);
  const int x = work_area.left + (work_area.right - work_area.left - width) / 2;
  const int y = work_area.bottom - height - static_cast<int>(54 * scale);
  g_lyric.window = CreateWindowExW(
      WS_EX_TOOLWINDOW | WS_EX_TOPMOST | WS_EX_LAYERED | WS_EX_NOACTIVATE,
      kDesktopLyricClass, L"QingTing Desktop Lyrics", WS_POPUP, x, y, width,
      height, nullptr,
      nullptr, GetModuleHandle(nullptr), nullptr);
  return g_lyric.window;
}
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  taskbar_button_created_message_ =
      RegisterWindowMessageW(L"TaskbarButtonCreated");
  SetupMediaChannel();
  RegisterGlobalMediaHotkeys();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (!IsWindowVisible(GetHandle())) {
      this->Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  DisposeWindowsMedia();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == taskbar_button_created_message_) {
    thumbar_added_ = false;
    SetupThumbar();
    if (iconic_thumbnail_enabled_) {
      BOOL value = TRUE;
      DwmSetWindowAttribute(hwnd, DWMWA_FORCE_ICONIC_REPRESENTATION, &value,
                            sizeof(value));
      DwmSetWindowAttribute(hwnd, DWMWA_HAS_ICONIC_BITMAP, &value,
                            sizeof(value));
      PushIconicThumbnail(hwnd);
    }
    return 0;
  }

  if (message == WM_DWMSENDICONICTHUMBNAIL) {
    const int max_width = HIWORD(lparam);
    const int max_height = LOWORD(lparam);
    const int side = std::min(max_width, max_height);
    if (side > 0) {
      last_thumbnail_side_ = side;
    }
    HBITMAP bitmap = CreateCoverThumbnailBitmap(max_width, max_height);
    if (bitmap) {
      DwmSetIconicThumbnail(hwnd, bitmap, 0);
      DeleteObject(bitmap);
    }
    return 0;
  }

  if (message == WM_DWMSENDICONICLIVEPREVIEWBITMAP) {
    SendLivePreviewBitmap(hwnd);
    return 0;
  }

  if (message == WM_SYSCOMMAND) {
    if ((wparam & 0xFFF0) == SC_MINIMIZE) {
      KillTimer(hwnd, kLivePreviewCacheTimer);
      CacheLivePreviewSnapshot(hwnd);
    }
  } else if (message == WM_TIMER && wparam == kLivePreviewCacheTimer) {
    KillTimer(hwnd, kLivePreviewCacheTimer);
    if (iconic_thumbnail_enabled_ && IsWindowVisible(hwnd) &&
        !IsIconic(hwnd) && GetForegroundWindow() != hwnd) {
      CacheLivePreviewSnapshot(hwnd);
    }
    return 0;
  } else if (message == WM_DISPLAYCHANGE ||
             (message == WM_POWERBROADCAST &&
              (wparam == PBT_APMRESUMEAUTOMATIC ||
               wparam == PBT_APMRESUMESUSPEND))) {
    KillTimer(hwnd, kLivePreviewCacheTimer);
    ClearLivePreviewSnapshot();
    if (flutter_controller_) {
      RECT rect = GetClientArea();
      HWND child = GetChildContent();
      if (child != nullptr) {
        MoveWindow(child, rect.left, rect.top, rect.right - rect.left,
                   rect.bottom - rect.top, TRUE);
      }
      flutter_controller_->ForceRedraw();
    }
  } else if (message == WM_SIZE) {
    if (wparam == SIZE_RESTORED || wparam == SIZE_MAXIMIZED) {
      KillTimer(hwnd, kLivePreviewCacheTimer);
      ClearLivePreviewSnapshot();
    }
  } else if (message == WM_ACTIVATE) {
    if (LOWORD(wparam) != WA_INACTIVE) {
      KillTimer(hwnd, kLivePreviewCacheTimer);
      ClearLivePreviewSnapshot();
      HWND child = GetChildContent();
      if (child != nullptr) {
        SetFocus(child);
        ImmAssociateContextEx(child, nullptr, IACE_DEFAULT);
      }
      ImmAssociateContextEx(hwnd, nullptr, IACE_DEFAULT);
      if (flutter_controller_) {
        flutter_controller_->ForceRedraw();
      }
    } else if (iconic_thumbnail_enabled_) {
      // Defer PrintWindow out of WM_ACTIVATE so screen lock, remote display
      // disconnects, or display switches cannot stall window deactivation.
      KillTimer(hwnd, kLivePreviewCacheTimer);
      SetTimer(hwnd, kLivePreviewCacheTimer, 150, nullptr);
    }
  } else if (message == WM_SETFOCUS) {
    HWND child = GetChildContent();
    if (child != nullptr) {
      SetFocus(child);
      ImmAssociateContextEx(child, nullptr, IACE_DEFAULT);
    }
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_HOTKEY:
      if (wparam == kHotkeyPlayPause || wparam == kHotkeyStop ||
          wparam == kHotkeyGlobalPlay) {
        SendMediaAction("togglePlay");
        return 0;
      }
      if (wparam == kHotkeyNextTrack || wparam == kHotkeyGlobalNext) {
        SendMediaAction("next");
        return 0;
      }
      if (wparam == kHotkeyPrevTrack || wparam == kHotkeyGlobalPrev) {
        SendMediaAction("previous");
        return 0;
      }
      break;
    case WM_APPCOMMAND: {
      const int cmd = GET_APPCOMMAND_LPARAM(lparam);
      switch (cmd) {
        case APPCOMMAND_MEDIA_PLAY_PAUSE:
        case APPCOMMAND_MEDIA_PLAY:
        case APPCOMMAND_MEDIA_PAUSE:
        case APPCOMMAND_MEDIA_STOP:
          SendMediaAction("togglePlay");
          return TRUE;
        case APPCOMMAND_MEDIA_NEXTTRACK:
          SendMediaAction("next");
          return TRUE;
        case APPCOMMAND_MEDIA_PREVIOUSTRACK:
          SendMediaAction("previous");
          return TRUE;
      }
      break;
    }
    case WM_COMMAND:
      if (LOWORD(wparam) == kPreviousButton) SendMediaAction("previous");
      if (LOWORD(wparam) == kPlayButton) SendMediaAction("togglePlay");
      if (LOWORD(wparam) == kNextButton) SendMediaAction("next");
      if (LOWORD(wparam) == kDesktopLyricsCloseButton)
        SendMediaAction("desktopLyricsClosed");
      if (LOWORD(wparam) == kDesktopLyricsLockChangedNotify)
        SendMediaActionWithValue("desktopLyricsLockChanged",
                                 flutter::EncodableValue(g_lyric.locked));
      if (LOWORD(wparam) == kDesktopLyricsFontSizeChangedNotify)
        SendMediaActionWithValue("desktopLyricsFontSizeChanged",
                                 flutter::EncodableValue(g_lyric.font_size));
      break;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}

void FlutterWindow::SetupMediaChannel() {
  media_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "qingting/windows_media",
      &flutter::StandardMethodCodec::GetInstance());
  media_channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        if (call.method_name() == "initialize") {
          SetupThumbar();
          result->Success();
          return;
        }
        if (call.method_name() == "updatePlayback") {
          std::string title;
          std::string artist;
          if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
            const auto it = args->find(flutter::EncodableValue("isPlaying"));
            if (it != args->end()) {
              is_playing_ = std::get<bool>(it->second);
              g_lyric.playing = is_playing_;
            }
            const auto title_it = args->find(flutter::EncodableValue("title"));
            if (title_it != args->end()) {
              if (const auto* value = std::get_if<std::string>(&title_it->second)) {
                title = *value;
              }
            }
            const auto artist_it = args->find(flutter::EncodableValue("artist"));
            if (artist_it != args->end()) {
              if (const auto* value = std::get_if<std::string>(&artist_it->second)) {
                artist = *value;
              }
            }
          }
          const std::wstring wide_title = Utf8ToWide(title);
          const std::wstring wide_artist = Utf8ToWide(artist);
          UpdateWindowTitle(wide_title, wide_artist);
          const bool has_song = !wide_title.empty();
          if (!has_song) {
            cover_bgra_.clear();
            cover_width_ = 0;
            cover_height_ = 0;
          }
          SetTaskbarThumbnailEnabled(has_song);
          UpdateThumbar();
          if (g_lyric.window) RenderDesktopLyricWindow(g_lyric.window);
          result->Success();
          return;
        }
        if (call.method_name() == "updateCover") {
          int width = 0;
          int height = 0;
          std::vector<uint8_t> rgba;
          if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
            if (const auto w_it = args->find(flutter::EncodableValue("width"));
                w_it != args->end()) {
              if (const auto* v = std::get_if<int32_t>(&w_it->second)) {
                width = *v;
              }
            }
            if (const auto h_it = args->find(flutter::EncodableValue("height"));
                h_it != args->end()) {
              if (const auto* v = std::get_if<int32_t>(&h_it->second)) {
                height = *v;
              }
            }
            if (const auto rgba_it = args->find(flutter::EncodableValue("rgba"));
                rgba_it != args->end()) {
              if (const auto* bytes =
                      std::get_if<std::vector<uint8_t>>(&rgba_it->second)) {
                rgba = *bytes;
              }
            }
          }
          const size_t expected =
              (width > 0 && height > 0)
                  ? static_cast<size_t>(width) * static_cast<size_t>(height) * 4
                  : 0;
          if (expected > 0 && rgba.size() == expected) {
            cover_bgra_.resize(expected);
            for (size_t i = 0; i < expected; i += 4) {
              cover_bgra_[i + 0] = rgba[i + 2];
              cover_bgra_[i + 1] = rgba[i + 1];
              cover_bgra_[i + 2] = rgba[i + 0];
              cover_bgra_[i + 3] = rgba[i + 3];
            }
            cover_width_ = width;
            cover_height_ = height;
          } else {
            cover_bgra_.clear();
            cover_width_ = 0;
            cover_height_ = 0;
          }
          if (iconic_thumbnail_enabled_ && GetHandle()) {
            PushIconicThumbnail(GetHandle());
          }
          result->Success();
          return;
        }
        if (call.method_name() == "showDesktopLyrics") {
          const bool visible = call.arguments() && std::get<bool>(*call.arguments());
          HWND lyric = EnsureDesktopLyricWindow(GetHandle());
          if (lyric) {
            ShowWindow(lyric, visible ? SW_SHOWNOACTIVATE : SW_HIDE);
            if (visible) {
              SetTimer(lyric, kDesktopLyricTimer, kDesktopLyricFrameMs, nullptr);
              RenderDesktopLyricWindow(lyric);
            } else {
              KillTimer(lyric, kDesktopLyricTimer);
            }
          }
          result->Success();
          return;
        }
        if (call.method_name() == "setDesktopLyricsLocked") {
          if (const auto* value = std::get_if<bool>(call.arguments()))
            g_lyric.locked = *value;
          if (g_lyric.window) RenderDesktopLyricWindow(g_lyric.window);
          result->Success();
          return;
        }
        if (call.method_name() == "setDesktopLyricsFontSize") {
          double value = g_lyric.font_size;
          if (const auto* number = std::get_if<double>(call.arguments()))
            value = *number;
          else if (const auto* integer = std::get_if<int32_t>(call.arguments()))
            value = static_cast<double>(*integer);
          g_lyric.font_size = std::clamp(value, kDesktopLyricMinFontSize,
                                         kDesktopLyricMaxFontSize);
          if (g_lyric.window) RenderDesktopLyricWindow(g_lyric.window);
          result->Success();
          return;
        }
        if (call.method_name() == "updateDesktopLyrics") {
          if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto string_value = [&](const char* key) {
              const auto it = args->find(flutter::EncodableValue(key));
              return it == args->end() ? std::string() : std::get<std::string>(it->second);
            };
            const std::wstring next_text = Utf8ToWide(string_value("text"));
            const bool line_changed = next_text != g_lyric.text;
            const double rendered_progress = RenderedLyricProgress();
            g_lyric.text = next_text;
            g_lyric.secondary = Utf8ToWide(string_value("secondary"));
            const auto progress = args->find(flutter::EncodableValue("progress"));
            if (progress != args->end()) {
              double next_progress = g_lyric.progress;
              if (const auto* progress_double =
                      std::get_if<double>(&progress->second)) {
                next_progress = *progress_double;
              } else if (const auto* progress_32 =
                             std::get_if<int32_t>(&progress->second)) {
                next_progress = static_cast<double>(*progress_32);
              } else if (const auto* progress_64 =
                             std::get_if<int64_t>(&progress->second)) {
                next_progress = static_cast<double>(*progress_64);
              }
              // The Flutter position stream updates less often than this
              // native window renders. Repeated method-channel updates can
              // therefore carry the same stale progress and pull a smooth
              // marquee backwards every frame. Keep the native monotonic
              // position for small same-line regressions; a real seek or a
              // new lyric line still replaces it immediately.
              if (!line_changed && g_lyric.playing &&
                  next_progress < rendered_progress &&
                  rendered_progress - next_progress < 0.15) {
                next_progress = rendered_progress;
              }
              const ULONGLONG now = GetTickCount64();
              // Use the velocity of the active timed word from Dart. Limit
              // extrapolation in RenderedLyricProgress so a delayed Flutter
              // update cannot run past the current word or a timing gap.
              const auto velocity_it =
                  args->find(flutter::EncodableValue("velocity"));
              double dart_velocity = 0.0;
              if (velocity_it != args->end()) {
                if (const auto* v =
                        std::get_if<double>(&velocity_it->second)) {
                  dart_velocity = *v;
                }
              }
              g_lyric.progress_velocity =
                  std::clamp(dart_velocity, 0.0, 12.0);
              g_lyric.progress = std::clamp(next_progress, 0.0, 1.0);
              g_lyric.progress_tick = now;
            }
            const auto dark = args->find(flutter::EncodableValue("dark"));
            if (dark != args->end()) {
              if (const auto* value = std::get_if<bool>(&dark->second)) {
                g_lyric.dark = *value;
              }
            }
            const auto accent = args->find(flutter::EncodableValue("accent"));
            if (accent != args->end()) {
              unsigned int value = 0;
              bool valid = false;
              if (const auto* accent_32 =
                      std::get_if<int32_t>(&accent->second)) {
                value = static_cast<unsigned int>(*accent_32);
                valid = true;
              } else if (const auto* accent_64 =
                             std::get_if<int64_t>(&accent->second)) {
                value = static_cast<unsigned int>(*accent_64);
                valid = true;
              }
              if (valid) {
                g_lyric.accent =
                    RGB((value >> 16) & 0xFF, (value >> 8) & 0xFF,
                        value & 0xFF);
              }
            }
          }
          if (g_lyric.window) RenderDesktopLyricWindow(g_lyric.window);
          result->Success();
          return;
        }
        if (call.method_name() == "setAccentColor") {
          unsigned int value = accent_argb_;
          bool valid = false;
          if (const auto* argb_32 = std::get_if<int32_t>(call.arguments())) {
            value = static_cast<unsigned int>(*argb_32);
            valid = true;
          } else if (const auto* argb_64 =
                         std::get_if<int64_t>(call.arguments())) {
            value = static_cast<unsigned int>(*argb_64);
            valid = true;
          }
          if (valid) {
            UpdateAccentColor(value);
          }
          result->Success();
          return;
        }
        if (call.method_name() == "dispose") {
          DisposeWindowsMedia();
          result->Success();
          return;
        }
        result->NotImplemented();
      });
}

void FlutterWindow::SetupThumbar() {
  if (!taskbar_) {
    if (FAILED(CoCreateInstance(CLSID_TaskbarList, nullptr, CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(&taskbar_)))) return;
    if (FAILED(taskbar_->HrInit())) return;
    previous_icon_ = CreateMediaIcon(0, accent_argb_);
    play_icon_ = CreateMediaIcon(1, accent_argb_);
    pause_icon_ = CreateMediaIcon(2, accent_argb_);
    next_icon_ = CreateMediaIcon(3, accent_argb_);
  }
  if (thumbar_added_) return;
  THUMBBUTTON buttons[3] = {};
  const UINT ids[3] = {kPreviousButton, kPlayButton, kNextButton};
  HICON icons[3] = {
      previous_icon_, is_playing_ ? pause_icon_ : play_icon_, next_icon_};
  const wchar_t* tips[3] = {
      L"上一首", is_playing_ ? L"暂停" : L"播放", L"下一首"};
  for (int i = 0; i < 3; ++i) {
    buttons[i].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    buttons[i].iId = ids[i];
    buttons[i].hIcon = icons[i];
    buttons[i].dwFlags = THBF_ENABLED;
    wcscpy_s(buttons[i].szTip, tips[i]);
  }
  thumbar_added_ =
      SUCCEEDED(taskbar_->ThumbBarAddButtons(GetHandle(), 3, buttons));
}

void FlutterWindow::UpdateThumbar() {
  if (!taskbar_ || !thumbar_added_) return;
  THUMBBUTTON button = {};
  button.dwMask = THB_ICON | THB_TOOLTIP;
  button.iId = kPlayButton;
  button.hIcon = is_playing_ ? pause_icon_ : play_icon_;
  wcscpy_s(button.szTip, is_playing_ ? L"暂停" : L"播放");
  taskbar_->ThumbBarUpdateButtons(GetHandle(), 1, &button);
}

void FlutterWindow::UpdateAccentColor(unsigned int argb) {
  const unsigned int next_argb = (argb & 0x00FFFFFFu) | 0xFF000000u;
  if (next_argb == accent_argb_) return;
  accent_argb_ = next_argb;

  if (taskbar_) {
    for (HICON icon : {previous_icon_, play_icon_, pause_icon_, next_icon_}) {
      if (icon) DestroyIcon(icon);
    }
    previous_icon_ = CreateMediaIcon(0, accent_argb_);
    play_icon_ = CreateMediaIcon(1, accent_argb_);
    pause_icon_ = CreateMediaIcon(2, accent_argb_);
    next_icon_ = CreateMediaIcon(3, accent_argb_);

    if (thumbar_added_) {
      THUMBBUTTON buttons[3] = {};
      const UINT ids[3] = {kPreviousButton, kPlayButton, kNextButton};
      HICON icons[3] = {
          previous_icon_, is_playing_ ? pause_icon_ : play_icon_, next_icon_};
      const wchar_t* tips[3] = {
          L"上一首", is_playing_ ? L"暂停" : L"播放", L"下一首"};
      for (int i = 0; i < 3; ++i) {
        buttons[i].dwMask = THB_ICON | THB_TOOLTIP;
        buttons[i].iId = ids[i];
        buttons[i].hIcon = icons[i];
        wcscpy_s(buttons[i].szTip, tips[i]);
      }
      taskbar_->ThumbBarUpdateButtons(GetHandle(), 3, buttons);
    }
  }

  if (iconic_thumbnail_enabled_ && cover_bgra_.empty() && GetHandle()) {
    PushIconicThumbnail(GetHandle());
  }
}

void FlutterWindow::UpdateWindowTitle(const std::wstring& title,
                                      const std::wstring& artist) {
  HWND hwnd = GetHandle();
  if (!hwnd) return;
  std::wstring next_title;
  if (!title.empty()) {
    next_title = artist.empty() ? title : (title + L" - " + artist);
  } else {
    next_title = L"晴听音乐";
  }
  if (next_title == window_title_) return;
  window_title_ = next_title;
  SetWindowTextW(hwnd, window_title_.c_str());
}

void FlutterWindow::SetTaskbarThumbnailEnabled(bool enabled) {
  HWND hwnd = GetHandle();
  if (!hwnd || iconic_thumbnail_enabled_ == enabled) return;
  BOOL value = enabled ? TRUE : FALSE;
  DwmSetWindowAttribute(hwnd, DWMWA_FORCE_ICONIC_REPRESENTATION, &value,
                        sizeof(value));
  DwmSetWindowAttribute(hwnd, DWMWA_HAS_ICONIC_BITMAP, &value, sizeof(value));
  iconic_thumbnail_enabled_ = enabled;
  if (enabled) {
    PushIconicThumbnail(hwnd);
  }
}

void FlutterWindow::PushIconicThumbnail(HWND hwnd) {
  if (!hwnd || !iconic_thumbnail_enabled_) return;
  int side = last_thumbnail_side_;
  if (side <= 0) {
    HDC hdc = GetDC(hwnd);
    int dpi = hdc ? GetDeviceCaps(hdc, LOGPIXELSX) : 96;
    if (hdc) ReleaseDC(hwnd, hdc);
    if (dpi <= 0) dpi = 96;
    side = MulDiv(120, dpi, 96);
    side = std::clamp(side, 96, 200);
  }
  HBITMAP bitmap = CreateCoverThumbnailBitmap(side, side);
  if (bitmap) {
    HRESULT hr = DwmSetIconicThumbnail(hwnd, bitmap, 0);
    DeleteObject(bitmap);
    if (SUCCEEDED(hr)) return;
  }
  if (side != 120) {
    HBITMAP fallback = CreateCoverThumbnailBitmap(120, 120);
    if (fallback) {
      HRESULT hr = DwmSetIconicThumbnail(hwnd, fallback, 0);
      DeleteObject(fallback);
      if (SUCCEEDED(hr)) return;
    }
  }
  DwmInvalidateIconicBitmaps(hwnd);
}

HBITMAP FlutterWindow::CreateCoverThumbnailBitmap(int max_width,
                                                  int max_height) {
  if (max_width <= 0 || max_height <= 0) return nullptr;
  EnsureGdiplusInitialized();

  const int side = std::min(max_width, max_height);
  const int width = side;
  const int height = side;
  void* bits = nullptr;
  HBITMAP bitmap = CreateTopDown32Dib(width, height, &bits);
  if (!bitmap || !bits) {
    if (bitmap) DeleteObject(bitmap);
    return nullptr;
  }

  Gdiplus::Bitmap target(width, height, width * 4, PixelFormat32bppPARGB,
                         static_cast<BYTE*>(bits));
  Gdiplus::Graphics graphics(&target);
  graphics.SetSmoothingMode(Gdiplus::SmoothingModeHighQuality);
  graphics.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
  graphics.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);

  const bool has_cover =
      !cover_bgra_.empty() && cover_width_ > 0 && cover_height_ > 0 &&
      cover_bgra_.size() ==
          static_cast<size_t>(cover_width_) * cover_height_ * 4;

  if (has_cover) {
    Gdiplus::SolidBrush base_brush(Gdiplus::Color(255, 17, 22, 31));
    graphics.FillRectangle(&base_brush, 0, 0, width, height);

    Gdiplus::Bitmap cover(cover_width_, cover_height_, cover_width_ * 4,
                          PixelFormat32bppARGB, cover_bgra_.data());
    DrawImageAspectFill(
        graphics, cover,
        Gdiplus::RectF(0.0f, 0.0f, static_cast<float>(width),
                       static_cast<float>(height)));

    Gdiplus::Pen border_pen(Gdiplus::Color(48, 255, 255, 255), 1.0f);
    graphics.DrawRectangle(&border_pen, 0.5f, 0.5f, width - 1.0f, height - 1.0f);
  } else {
    Gdiplus::LinearGradientBrush bg_gradient(
        Gdiplus::Point(0, 0), Gdiplus::Point(width, height),
        Gdiplus::Color(255, 20, 26, 38), Gdiplus::Color(255, 30, 41, 59));
    graphics.FillRectangle(&bg_gradient, 0, 0, width, height);

    Gdiplus::Pen border_pen(Gdiplus::Color(48, 255, 255, 255), 1.0f);
    graphics.DrawRectangle(&border_pen, 0.5f, 0.5f, width - 1.0f, height - 1.0f);

    const BYTE r = static_cast<BYTE>((accent_argb_ >> 16) & 0xFF);
    const BYTE g = static_cast<BYTE>((accent_argb_ >> 8) & 0xFF);
    const BYTE b = static_cast<BYTE>(accent_argb_ & 0xFF);
    Gdiplus::FontFamily icon_family(L"Segoe MDL2 Assets");
    Gdiplus::Font icon_font(&icon_family, static_cast<float>(side) * 0.42f,
                            Gdiplus::FontStyleRegular, Gdiplus::UnitPixel);
    Gdiplus::StringFormat center_format;
    center_format.SetAlignment(Gdiplus::StringAlignmentCenter);
    center_format.SetLineAlignment(Gdiplus::StringAlignmentCenter);
    Gdiplus::SolidBrush icon_brush(Gdiplus::Color(235, r, g, b));
    graphics.DrawString(
        L"\xE8D6", -1, &icon_font,
        Gdiplus::RectF(0.0f, 0.0f, static_cast<float>(width),
                       static_cast<float>(height)),
        &center_format, &icon_brush);
  }

  return bitmap;
}

namespace {
HBITMAP CaptureClientBitmap(HWND hwnd, void** out_bits, int& out_width,
                            int& out_height, POINT& out_offset) {
  if (!hwnd || !IsWindowVisible(hwnd) || IsIconic(hwnd)) return nullptr;
  RECT frame_rect = {};
  RECT client_rect = {};
  if (!GetClientRect(hwnd, &client_rect)) {
    return nullptr;
  }
  const int width = client_rect.right - client_rect.left;
  const int height = client_rect.bottom - client_rect.top;
  if (width <= 0 || height <= 0) return nullptr;

  POINT client_tl = {0, 0};
  ClientToScreen(hwnd, &client_tl);
  if (SUCCEEDED(DwmGetWindowAttribute(hwnd, DWMWA_EXTENDED_FRAME_BOUNDS,
                                      &frame_rect, sizeof(frame_rect)))) {
    out_offset = {std::max(0L, client_tl.x - frame_rect.left),
                  std::max(0L, client_tl.y - frame_rect.top)};
  } else {
    out_offset = {0, 0};
  }

  void* bits = nullptr;
  HBITMAP bitmap = CreateTopDown32Dib(width, height, &bits);
  if (!bitmap || !bits) {
    if (bitmap) DeleteObject(bitmap);
    return nullptr;
  }

  HDC screen = GetDC(hwnd);
  if (!screen) {
    DeleteObject(bitmap);
    return nullptr;
  }
  HDC mem_dc = CreateCompatibleDC(screen);
  if (!mem_dc) {
    ReleaseDC(hwnd, screen);
    DeleteObject(bitmap);
    return nullptr;
  }
  HGDIOBJ old = SelectObject(mem_dc, bitmap);
  const BOOL captured =
      PrintWindow(hwnd, mem_dc, PW_CLIENTONLY | PW_RENDERFULLCONTENT);
  SelectObject(mem_dc, old);
  DeleteDC(mem_dc);
  ReleaseDC(hwnd, screen);

  if (!captured) {
    DeleteObject(bitmap);
    return nullptr;
  }

  const size_t count = static_cast<size_t>(width) * static_cast<size_t>(height);
  auto* pixels = static_cast<uint32_t*>(bits);
  bool has_content = false;
  const size_t step = std::max<size_t>(1, count / 1024);
  for (size_t i = 0; i < count; i += step) {
    if ((pixels[i] & 0x00FFFFFFu) != 0) {
      has_content = true;
      break;
    }
  }
  if (!has_content) {
    DeleteObject(bitmap);
    return nullptr;
  }

  for (size_t i = 0; i < count; ++i) {
    pixels[i] |= 0xFF000000u;
  }
  if (out_bits) *out_bits = bits;
  out_width = width;
  out_height = height;
  return bitmap;
}

HBITMAP CreateScaledDibFromBits(const void* src_bits, int src_w, int src_h,
                                int dst_w, int dst_h) {
  if (!src_bits || src_w <= 0 || src_h <= 0 || dst_w <= 0 || dst_h <= 0) {
    return nullptr;
  }
  void* bits = nullptr;
  HBITMAP bitmap = CreateTopDown32Dib(dst_w, dst_h, &bits);
  if (!bitmap || !bits) {
    if (bitmap) DeleteObject(bitmap);
    return nullptr;
  }
  Gdiplus::Bitmap src(
      src_w, src_h, src_w * 4, PixelFormat32bppPARGB,
      const_cast<BYTE*>(static_cast<const BYTE*>(src_bits)));
  Gdiplus::Bitmap dst(dst_w, dst_h, dst_w * 4, PixelFormat32bppPARGB,
                      static_cast<BYTE*>(bits));
  Gdiplus::Graphics g(&dst);
  g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBilinear);
  g.DrawImage(&src, Gdiplus::RectF(0.0f, 0.0f, static_cast<float>(dst_w),
                                   static_cast<float>(dst_h)));
  return bitmap;
}
}  // namespace

void FlutterWindow::CacheLivePreviewSnapshot(HWND hwnd) {
  if (!iconic_thumbnail_enabled_) return;
  void* bits = nullptr;
  int width = 0;
  int height = 0;
  POINT offset = {0, 0};
  HBITMAP bitmap = CaptureClientBitmap(hwnd, &bits, width, height, offset);
  if (bitmap) {
    ClearLivePreviewSnapshot();
    cached_preview_bitmap_ = bitmap;
    cached_preview_bits_ = bits;
    cached_preview_width_ = width;
    cached_preview_height_ = height;
    cached_preview_offset_ = offset;
  }
}

void FlutterWindow::ClearLivePreviewSnapshot() {
  if (cached_preview_bitmap_) {
    DeleteObject(cached_preview_bitmap_);
    cached_preview_bitmap_ = nullptr;
  }
  cached_preview_bits_ = nullptr;
  cached_preview_width_ = 0;
  cached_preview_height_ = 0;
  cached_preview_offset_ = {0, 0};
}

void FlutterWindow::SendLivePreviewBitmap(HWND hwnd) {
  const bool use_cache =
      cached_preview_bitmap_ != nullptr &&
      (IsIconic(hwnd) || GetForegroundWindow() != hwnd);
  if (use_cache) {
    POINT cached_offset = cached_preview_offset_;
    const HRESULT hr = DwmSetIconicLivePreviewBitmap(
        hwnd, cached_preview_bitmap_, &cached_offset, 0);
    if (SUCCEEDED(hr)) {
      return;
    }

    if (cached_preview_bits_ != nullptr && cached_preview_width_ > 0 &&
        cached_preview_height_ > 0) {
      WINDOWPLACEMENT placement = {sizeof(placement)};
      if (GetWindowPlacement(hwnd, &placement)) {
        const int normal_w =
            (placement.rcNormalPosition.right -
             placement.rcNormalPosition.left) -
            16;
        const int normal_h =
            (placement.rcNormalPosition.bottom -
             placement.rcNormalPosition.top) -
            8;
        if (normal_w > 0 && normal_h > 0) {
          EnsureGdiplusInitialized();
          HBITMAP scaled = CreateScaledDibFromBits(
              cached_preview_bits_, cached_preview_width_,
              cached_preview_height_, normal_w, normal_h);
          if (scaled) {
            POINT zero_offset = {0, 0};
            DwmSetIconicLivePreviewBitmap(hwnd, scaled, &zero_offset, 0);
            DeleteObject(scaled);
            return;
          }
        }
      }
    }
  }

  int width = 0;
  int height = 0;
  POINT offset = {0, 0};
  HBITMAP live_bitmap =
      CaptureClientBitmap(hwnd, nullptr, width, height, offset);
  if (live_bitmap) {
    DwmSetIconicLivePreviewBitmap(hwnd, live_bitmap, &offset, 0);
    DeleteObject(live_bitmap);
  }
}

void FlutterWindow::RegisterGlobalMediaHotkeys() {
  if (hotkeys_registered_) return;
  HWND hwnd = GetHandle();
  if (!hwnd) return;
  // 1. Standard hardware multimedia keys (for keyboards with media keys, drivers, headphones)
  RegisterHotKey(hwnd, kHotkeyPlayPause, MOD_NOREPEAT, VK_MEDIA_PLAY_PAUSE);
  RegisterHotKey(hwnd, kHotkeyNextTrack, MOD_NOREPEAT, VK_MEDIA_NEXT_TRACK);
  RegisterHotKey(hwnd, kHotkeyPrevTrack, MOD_NOREPEAT, VK_MEDIA_PREV_TRACK);
  RegisterHotKey(hwnd, kHotkeyStop, MOD_NOREPEAT, VK_MEDIA_STOP);

  // 2. Universal global keyboard shortcuts: Ctrl + Alt + Arrow / Space (for standard keyboards)
  RegisterHotKey(hwnd, kHotkeyGlobalPlay, MOD_CONTROL | MOD_ALT | MOD_NOREPEAT,
                 VK_SPACE);
  RegisterHotKey(hwnd, kHotkeyGlobalNext, MOD_CONTROL | MOD_ALT | MOD_NOREPEAT,
                 VK_RIGHT);
  RegisterHotKey(hwnd, kHotkeyGlobalPrev, MOD_CONTROL | MOD_ALT | MOD_NOREPEAT,
                 VK_LEFT);

  hotkeys_registered_ = true;
}

void FlutterWindow::UnregisterGlobalMediaHotkeys() {
  if (!hotkeys_registered_) return;
  HWND hwnd = GetHandle();
  if (hwnd) {
    UnregisterHotKey(hwnd, kHotkeyPlayPause);
    UnregisterHotKey(hwnd, kHotkeyNextTrack);
    UnregisterHotKey(hwnd, kHotkeyPrevTrack);
    UnregisterHotKey(hwnd, kHotkeyStop);
    UnregisterHotKey(hwnd, kHotkeyGlobalPlay);
    UnregisterHotKey(hwnd, kHotkeyGlobalNext);
    UnregisterHotKey(hwnd, kHotkeyGlobalPrev);
  }
  hotkeys_registered_ = false;
}

void FlutterWindow::SendMediaAction(const char* action) {
  const ULONGLONG now = GetTickCount64();
  if (now - last_media_action_tick_ < 150) return;
  last_media_action_tick_ = now;
  if (media_channel_) media_channel_->InvokeMethod(action, nullptr);
}

void FlutterWindow::SendMediaActionWithValue(
    const char* action, const flutter::EncodableValue& value) {
  if (media_channel_)
    media_channel_->InvokeMethod(
        action, std::make_unique<flutter::EncodableValue>(value));
}

void FlutterWindow::DisposeWindowsMedia() {
  if (HWND hwnd = GetHandle()) {
    KillTimer(hwnd, kLivePreviewCacheTimer);
  }
  ClearLivePreviewSnapshot();
  UnregisterGlobalMediaHotkeys();
  if (g_lyric.window) {
    DestroyWindow(g_lyric.window);
    g_lyric.window = nullptr;
  }
  ReleaseLyricBuffer();
  if (g_lyric.gdiplus_token) {
    Gdiplus::GdiplusShutdown(g_lyric.gdiplus_token);
    g_lyric.gdiplus_token = 0;
  }
  g_lyric.owner = nullptr;
  if (taskbar_) { taskbar_->Release(); taskbar_ = nullptr; }
  thumbar_added_ = false;
  for (HICON icon : {previous_icon_, play_icon_, pause_icon_, next_icon_})
    if (icon) DestroyIcon(icon);
  previous_icon_ = play_icon_ = pause_icon_ = next_icon_ = nullptr;
  media_channel_.reset();
}
