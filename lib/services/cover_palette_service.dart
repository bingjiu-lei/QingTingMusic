import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../utils/cover_image_url.dart';

class CoverPaletteService {
  CoverPaletteService._();

  static const int _maxCachedCovers = 6;
  static final Map<String, Future<Color?>> _cache = {};
  static final Map<String, Color> _resolvedColors = {};
  static final Map<String, Future<Uint8List?>> _byteInFlight = {};
  static final LinkedHashMap<String, Uint8List> _byteCache =
      LinkedHashMap<String, Uint8List>();

  static Color? cachedColor(String url) => _resolvedColors[url.trim()];

  static Future<Uint8List?> _loadBytes(String cleanUrl) {
    final cached = _byteCache.remove(cleanUrl);
    if (cached != null) {
      _byteCache[cleanUrl] = cached;
      return Future.value(cached);
    }
    return _byteInFlight.putIfAbsent(cleanUrl, () async {
      try {
        final thumbUrl = CoverImageUrl.resolve(
          cleanUrl,
          tier: CoverImageTier.thumbnail,
        );
        Uint8List? bytes = await _fetchBytes(thumbUrl);
        if ((bytes == null || bytes.isEmpty) && thumbUrl != cleanUrl) {
          bytes = await _fetchBytes(cleanUrl);
        }
        if (bytes == null || bytes.isEmpty) return null;
        _byteCache[cleanUrl] = bytes;
        while (_byteCache.length > _maxCachedCovers) {
          _byteCache.remove(_byteCache.keys.first);
        }
        return bytes;
      } catch (_) {
        return null;
      } finally {
        _byteInFlight.remove(cleanUrl);
      }
    });
  }

  static Future<Uint8List?> _fetchBytes(String url) async {
    try {
      final data = await NetworkAssetBundle(
        Uri.parse(url),
      ).load(url).timeout(const Duration(seconds: 8));
      final bytes = data.buffer.asUint8List();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  static Future<({Uint8List rgba, int width, int height})?> decodeRgbaThumbnail(
    String url, {
    int targetShort = 200,
  }) async {
    final clean = url.trim();
    if (clean.isEmpty) return null;
    final bytes = await _loadBytes(clean);
    if (bytes == null || bytes.isEmpty) return null;

    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final srcW = descriptor.width;
      final srcH = descriptor.height;
      if (srcW <= 0 || srcH <= 0) return null;
      final scale = srcW <= srcH ? targetShort / srcW : targetShort / srcH;
      final outW = (srcW * scale).round().clamp(1, 360);
      final outH = (srcH * scale).round().clamp(1, 360);
      codec = await descriptor.instantiateCodec(
        targetWidth: outW,
        targetHeight: outH,
      );
      final frame = await codec.getNextFrame();
      image = frame.image;
      final pixels = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (pixels == null) return null;
      return (
        rgba: pixels.buffer.asUint8List(),
        width: image.width,
        height: image.height,
      );
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  static Future<Color?> colorFor(String url) {
    final clean = url.trim();
    if (clean.isEmpty) return Future.value(null);
    final cached = _resolvedColors[clean];
    if (cached != null) return Future.value(cached);
    return _cache.putIfAbsent(clean, () async {
      final color = await _extract(clean);
      if (color != null) {
        _resolvedColors[clean] = color;
      }
      return color;
    });
  }

  static Future<Color?> _extract(String url) async {
    try {
      final bytes = await _loadBytes(url);
      if (bytes == null || bytes.isEmpty) return null;
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      final codec = await descriptor.instantiateCodec(
        targetWidth: 24,
        targetHeight: 24,
      );
      final frame = await codec.getNextFrame();
      final pixels = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      frame.image.dispose();
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
      return pixels == null
          ? null
          : _weightedColor(pixels.buffer.asUint8List());
    } catch (_) {
      return null;
    }
  }

  static Color? _weightedColor(Uint8List rgba) {
    var red = 0.0;
    var green = 0.0;
    var blue = 0.0;
    var total = 0.0;
    for (var index = 0; index + 3 < rgba.length; index += 4) {
      if (rgba[index + 3] < 180) continue;
      final r = rgba[index] / 255;
      final g = rgba[index + 1] / 255;
      final b = rgba[index + 2] / 255;
      final maximum = [r, g, b].reduce((a, b) => a > b ? a : b);
      final minimum = [r, g, b].reduce((a, b) => a < b ? a : b);
      final brightness = (maximum + minimum) / 2;
      if (brightness < 0.08 || brightness > 0.94) continue;
      final saturation = maximum == 0 ? 0 : (maximum - minimum) / maximum;
      final weight = 0.28 + saturation * 1.9;
      red += r * weight;
      green += g * weight;
      blue += b * weight;
      total += weight;
    }
    if (total == 0) return null;
    final hsv = HSVColor.fromColor(
      Color.fromARGB(
        255,
        (red / total * 255).round(),
        (green / total * 255).round(),
        (blue / total * 255).round(),
      ),
    );
    return hsv
        .withSaturation(hsv.saturation.clamp(0.34, 0.72))
        .withValue(hsv.value.clamp(0.48, 0.82))
        .toColor();
  }
}
