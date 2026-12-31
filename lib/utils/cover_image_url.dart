import 'package:flutter/material.dart';

enum CoverImageTier { thumbnail, large }

class CoverImageUrl {
  CoverImageUrl._();

  static const Map<String, String> headers = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
  };

  static const int thumbnailCacheWidth = 240;
  static const int largeCacheWidth = 720;

  static final RegExp _kugouStdMusicPattern = RegExp(
    r'/stdmusic/(?:\d+|\{size\})/',
  );
  static final RegExp _kugouSoftheadPattern = RegExp(
    r'/uploadpic/softhead/(?:\d+|\{size\})/',
  );

  static String resolve(String rawUrl, {required CoverImageTier tier}) {
    final clean = rawUrl.trim();
    if (clean.isEmpty) return '';

    final uri = Uri.tryParse(clean);
    if (uri == null || uri.host.isEmpty) return clean;

    final host = uri.host.toLowerCase();

    if (host.endsWith('kugou.com') || clean.contains('{size}')) {
      final target = tier == CoverImageTier.large ? '400' : '150';
      var next = clean
          .replaceAllMapped(_kugouStdMusicPattern, (_) => '/stdmusic/$target/')
          .replaceAllMapped(
            _kugouSoftheadPattern,
            (_) => '/uploadpic/softhead/$target/',
          );
      if (next.contains('{size}')) {
        next = next.replaceAll('{size}', target);
      }
      return next;
    }

    if (host.endsWith('hdslb.com')) {
      if (uri.path.contains('/bfs/') &&
          !uri.path.contains('@') &&
          !uri.hasQuery) {
        final suffix = tier == CoverImageTier.large
            ? '@640w_640h_1c.webp'
            : '@160w_160h_1c.webp';
        return '$clean$suffix';
      }
      return clean;
    }

    if (host.endsWith('music.126.net')) {
      final param = tier == CoverImageTier.large ? '500y500' : '160y160';
      return uri
          .replace(queryParameters: {...uri.queryParameters, 'param': param})
          .toString();
    }

    return clean;
  }

  static ImageProvider<Object> providerFor(
    String rawUrl, {
    required CoverImageTier tier,
  }) {
    final resolved = resolve(rawUrl, tier: tier);
    return ResizeImage(
      NetworkImage(resolved, headers: headers),
      width: _cacheWidthFor(tier),
    );
  }

  static ImageProvider<Object> rawProviderFor(
    String rawUrl, {
    required CoverImageTier tier,
  }) {
    return ResizeImage(
      NetworkImage(rawUrl.trim(), headers: headers),
      width: _cacheWidthFor(tier),
    );
  }

  static int _cacheWidthFor(CoverImageTier tier) {
    return tier == CoverImageTier.large ? largeCacheWidth : thumbnailCacheWidth;
  }
}
