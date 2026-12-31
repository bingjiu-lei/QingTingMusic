import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/cover_image_url.dart';

Widget _fadeInCoverFrame(
  BuildContext context,
  Widget child,
  int? frame,
  bool wasSynchronouslyLoaded,
) {
  if (wasSynchronouslyLoaded) return child;
  return AnimatedOpacity(
    opacity: frame == null ? 0.0 : 1.0,
    duration: const Duration(milliseconds: 150),
    curve: Curves.easeOutCubic,
    child: child,
  );
}

class CoverThumbnail extends StatelessWidget {
  const CoverThumbnail({
    super.key,
    required this.imageUrl,
    required this.fallback,
    this.tier = CoverImageTier.thumbnail,
    this.fit = BoxFit.cover,
    this.filterQuality = FilterQuality.medium,
    this.placeholderColor,
  });

  final String? imageUrl;
  final Widget fallback;
  final CoverImageTier tier;
  final BoxFit fit;
  final FilterQuality filterQuality;
  final Color? placeholderColor;

  @override
  Widget build(BuildContext context) {
    final cleanUrl = imageUrl?.trim() ?? '';
    if (cleanUrl.isEmpty) return fallback;

    final resolvedUrl = CoverImageUrl.resolve(cleanUrl, tier: tier);
    final isDark = AppColors.isDark;
    final bgColor =
        placeholderColor ??
        AppColors.primary.withValues(alpha: isDark ? 0.10 : 0.06);

    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(decoration: BoxDecoration(color: bgColor)),
        Image(
          key: ValueKey('$resolvedUrl|${tier.name}'),
          image: CoverImageUrl.providerFor(cleanUrl, tier: tier),
          fit: fit,
          filterQuality: filterQuality,
          gaplessPlayback: true,
          frameBuilder: _fadeInCoverFrame,
          errorBuilder: (_, _, _) {
            if (resolvedUrl == cleanUrl) return fallback;
            return Image(
              image: CoverImageUrl.rawProviderFor(cleanUrl, tier: tier),
              fit: fit,
              filterQuality: filterQuality,
              gaplessPlayback: true,
              frameBuilder: _fadeInCoverFrame,
              errorBuilder: (_, _, _) => fallback,
            );
          },
        ),
      ],
    );
  }
}

class AlbumArt extends StatelessWidget {
  const AlbumArt({
    super.key,
    required this.size,
    this.emphasized = false,
    this.imageUrl,
    this.tier,
  });

  final double size;
  final bool emphasized;
  final String? imageUrl;
  final CoverImageTier? tier;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(
      size >= 50 ? AppRadius.lg : AppRadius.sm,
    );
    final isDark = AppColors.isDark;
    final cleanUrl = imageUrl?.trim() ?? '';
    final effectiveTier =
        tier ?? (size > 120 ? CoverImageTier.large : CoverImageTier.thumbnail);
    final placeholder = Image.asset(
      'assets/images/album_placeholder.webp',
      width: size,
      height: size,
      fit: BoxFit.cover,
      gaplessPlayback: true,
    );

    final Widget image;
    if (cleanUrl.isEmpty) {
      image = placeholder;
    } else {
      final resolvedUrl = CoverImageUrl.resolve(cleanUrl, tier: effectiveTier);
      final thumbnailUrl = CoverImageUrl.resolve(
        cleanUrl,
        tier: CoverImageTier.thumbnail,
      );
      image = Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: isDark ? 0.10 : 0.06),
            ),
          ),
          if (effectiveTier == CoverImageTier.large &&
              thumbnailUrl != resolvedUrl)
            Image(
              image: CoverImageUrl.providerFor(
                cleanUrl,
                tier: CoverImageTier.thumbnail,
              ),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          Image(
            key: ValueKey('$resolvedUrl|${effectiveTier.name}'),
            image: CoverImageUrl.providerFor(cleanUrl, tier: effectiveTier),
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            frameBuilder: _fadeInCoverFrame,
            errorBuilder: (_, _, _) {
              if (resolvedUrl == cleanUrl) return placeholder;
              return Image(
                image: CoverImageUrl.rawProviderFor(
                  cleanUrl,
                  tier: effectiveTier,
                ),
                width: size,
                height: size,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                frameBuilder: _fadeInCoverFrame,
                errorBuilder: (_, _, _) => placeholder,
              );
            },
          ),
        ],
      );
    }

    return AnimatedContainer(
      duration: AppMotion.normal,
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: emphasized
            ? Border.all(color: AppColors.primary.withValues(alpha: 0.34))
            : null,
        boxShadow: emphasized ? AppShadows.card : null,
      ),
      child: AnimatedSwitcher(
        duration: AppMotion.normal,
        switchInCurve: AppMotion.curve,
        switchOutCurve: Curves.easeInCubic,
        child: ClipRRect(
          key: ValueKey(
            cleanUrl.isEmpty
                ? 'placeholder'
                : '$cleanUrl|${effectiveTier.name}',
          ),
          borderRadius: radius,
          child: SizedBox(width: size, height: size, child: image),
        ),
      ),
    );
  }
}
