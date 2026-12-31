import 'package:flutter_test/flutter_test.dart';
import 'package:qing_ting_music/utils/cover_image_url.dart';

void main() {
  group('CoverImageUrl.resolve', () {
    test('resolves KuGou stdmusic, softhead, and {size} templates', () {
      expect(
        CoverImageUrl.resolve(
          'http://imge.kugou.com/stdmusic/240/20230101/cover.jpg',
          tier: CoverImageTier.thumbnail,
        ),
        'http://imge.kugou.com/stdmusic/150/20230101/cover.jpg',
      );
      expect(
        CoverImageUrl.resolve(
          'http://imge.kugou.com/stdmusic/240/20230101/cover.jpg',
          tier: CoverImageTier.large,
        ),
        'http://imge.kugou.com/stdmusic/400/20230101/cover.jpg',
      );
      expect(
        CoverImageUrl.resolve(
          'https://singerimg.kugou.com/uploadpic/softhead/400/20230101/a.jpg',
          tier: CoverImageTier.thumbnail,
        ),
        'https://singerimg.kugou.com/uploadpic/softhead/150/20230101/a.jpg',
      );
      expect(
        CoverImageUrl.resolve(
          'https://imge.kugou.com/stdmusic/{size}/20230101/cover.jpg',
          tier: CoverImageTier.large,
        ),
        'https://imge.kugou.com/stdmusic/400/20230101/cover.jpg',
      );
      // Fixed /mvhdpic/400/ path must not be mutated.
      const mvUrl = 'https://imge.kugou.com/mvhdpic/400/20230101/mv.jpg';
      expect(
        CoverImageUrl.resolve(mvUrl, tier: CoverImageTier.thumbnail),
        mvUrl,
      );
    });

    test('resolves Bilibili hdslb bfs URLs without double-appending', () {
      const base = 'https://i0.hdslb.com/bfs/archive/abc123.jpg';
      expect(
        CoverImageUrl.resolve(base, tier: CoverImageTier.thumbnail),
        '$base@160w_160h_1c.webp',
      );
      expect(
        CoverImageUrl.resolve(base, tier: CoverImageTier.large),
        '$base@640w_640h_1c.webp',
      );

      const alreadySized =
          'https://i0.hdslb.com/bfs/archive/abc123.jpg@100w_100h.webp';
      expect(
        CoverImageUrl.resolve(alreadySized, tier: CoverImageTier.thumbnail),
        alreadySized,
      );

      const withQuery = 'https://i0.hdslb.com/bfs/archive/abc123.jpg?t=1';
      expect(
        CoverImageUrl.resolve(withQuery, tier: CoverImageTier.large),
        withQuery,
      );
    });

    test('resolves Netease music.126.net param query cleanly', () {
      const withParam = 'https://p1.music.126.net/abc/123.jpg?param=500y500';
      expect(
        CoverImageUrl.resolve(withParam, tier: CoverImageTier.thumbnail),
        'https://p1.music.126.net/abc/123.jpg?param=160y160',
      );
      expect(
        CoverImageUrl.resolve(withParam, tier: CoverImageTier.large),
        'https://p1.music.126.net/abc/123.jpg?param=500y500',
      );

      const noParam = 'https://p2.music.126.net/xyz/456.jpg';
      expect(
        CoverImageUrl.resolve(noParam, tier: CoverImageTier.thumbnail),
        'https://p2.music.126.net/xyz/456.jpg?param=160y160',
      );
    });

    test('passes unknown domains and empty URLs through unchanged', () {
      expect(CoverImageUrl.resolve('  ', tier: CoverImageTier.thumbnail), '');
      const other = 'https://cdn.example.com/cover.png?size=raw';
      expect(
        CoverImageUrl.resolve(other, tier: CoverImageTier.thumbnail),
        other,
      );
      expect(CoverImageUrl.resolve(other, tier: CoverImageTier.large), other);
    });
  });

  test('providerFor produces equal ImageProviders for identical tier', () {
    const url = 'https://imge.kugou.com/stdmusic/240/20230101/cover.jpg';
    final p1 = CoverImageUrl.providerFor(url, tier: CoverImageTier.large);
    final p2 = CoverImageUrl.providerFor(url, tier: CoverImageTier.large);
    final pThumb = CoverImageUrl.providerFor(
      url,
      tier: CoverImageTier.thumbnail,
    );

    expect(p1, equals(p2));
    expect(p1.hashCode, equals(p2.hashCode));
    expect(p1, isNot(equals(pThumb)));
  });
}
