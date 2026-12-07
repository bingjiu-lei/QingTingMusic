import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 液态玻璃面板。
///
/// [blur] 启用 BackdropFilter 模糊背景；
/// [showHighlight] 渲染顶部柔和微光高光；
/// [showBorder] 渲染 1px 半透明玻璃边框。
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.radius = AppRadius.xl,
    this.borderRadius,
    this.blur,
    this.tint,
    this.padding,
    this.shadows,
    this.showBorder = true,
    this.showHighlight = true,
  });

  final Widget child;
  final double radius;
  final BorderRadius? borderRadius;
  final double? blur;
  final Color? tint;
  final EdgeInsetsGeometry? padding;
  final List<BoxShadow>? shadows;
  final bool showBorder;
  final bool showHighlight;

  @override
  Widget build(BuildContext context) {
    final shape = borderRadius ?? BorderRadius.circular(radius);
    Widget core = padding == null
        ? child
        : Padding(padding: padding!, child: child);
    if (showHighlight) {
      core = DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              AppGlass.highlight,
              (AppColors.isDark ? AppColors.primary : Colors.white).withValues(
                alpha: 0,
              ),
            ],
            stops: const [0, 0.55],
          ),
        ),
        child: core,
      );
    }
    core = DecoratedBox(
      decoration: BoxDecoration(color: tint ?? AppGlass.surface),
      child: core,
    );
    if (blur != null) {
      core = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur!, sigmaY: blur!),
        child: core,
      );
    }
    core = ClipRRect(borderRadius: shape, child: core);
    return Container(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: shadows ?? AppShadows.soft,
        border: showBorder
            ? Border.all(color: AppGlass.border.withValues(alpha: 0.40))
            : null,
      ),
      child: core,
    );
  }
}

/// 轻量柔和胶囊分段标签。
/// 与侧边栏导航风格完全统一，平滑舒适，非侵入式。
class GlassTabBar extends StatelessWidget {
  const GlassTabBar({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onChanged,
    this.dense = false,
    this.onReselect,
  });

  final List<String> tabs;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final bool dense;
  final ValueChanged<int>? onReselect;

  @override
  Widget build(BuildContext context) {
    if (tabs.isEmpty) return const SizedBox.shrink();

    final tabRadius = BorderRadius.circular(AppRadius.lg);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < tabs.length; i++) ...[
            if (i > 0) SizedBox(width: dense ? 4 : 6),
            _GlassTabCell(
              label: tabs[i],
              dense: dense,
              selected: i == selectedIndex,
              pillRadius: tabRadius,
              onTap: i == selectedIndex
                  ? (onReselect != null ? () => onReselect!(i) : null)
                  : () => onChanged(i),
            ),
          ],
        ],
      ),
    );
  }
}

class _GlassTabCell extends StatefulWidget {
  const _GlassTabCell({
    required this.label,
    required this.dense,
    required this.selected,
    required this.pillRadius,
    required this.onTap,
  });

  final String label;
  final bool dense;
  final bool selected;
  final BorderRadius pillRadius;
  final VoidCallback? onTap;

  @override
  State<_GlassTabCell> createState() => _GlassTabCellState();
}

class _GlassTabCellState extends State<_GlassTabCell> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final isDark = AppColors.isDark;

    final backgroundColor = selected
        ? AppColors.primary.withValues(alpha: isDark ? 0.20 : 0.10)
        : _hovered
        ? AppColors.primary.withValues(alpha: isDark ? 0.08 : 0.05)
        : Colors.transparent;

    final borderColor = selected
        ? AppColors.primary.withValues(alpha: isDark ? 0.38 : 0.22)
        : _hovered
        ? AppColors.primary.withValues(alpha: isDark ? 0.14 : 0.10)
        : Colors.transparent;

    final boxShadow = selected
        ? [
            BoxShadow(
              color: AppColors.primary.withValues(alpha: isDark ? 0.16 : 0.08),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ]
        : null;

    final textColor = selected
        ? AppColors.primaryPressed
        : _hovered
        ? AppColors.text
        : AppColors.muted;

    return MouseRegion(
      cursor: widget.onTap == null
          ? MouseCursor.defer
          : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed
              ? 0.96
              : _hovered
              ? 1.02
              : 1.0,
          duration: AppMotion.fast,
          curve: AppMotion.curve,
          child: AnimatedContainer(
            duration: AppMotion.fast,
            curve: AppMotion.curve,
            padding: EdgeInsets.symmetric(
              horizontal: widget.dense ? 14 : 16,
              vertical: widget.dense ? 6 : 7.5,
            ),
            decoration: BoxDecoration(
              borderRadius: widget.pillRadius,
              color: backgroundColor,
              border: Border.all(color: borderColor, width: 1),
              boxShadow: boxShadow,
            ),
            child: AnimatedDefaultTextStyle(
              duration: AppMotion.fast,
              curve: AppMotion.curve,
              style: AppTypography.style(
                13.5,
                selected ? 700 : 600,
                color: textColor,
                letterSpacing: 0,
              ),
              child: Text(widget.label, maxLines: 1),
            ),
          ),
        ),
      ),
    );
  }
}

class SmoothViewSwitcher extends StatelessWidget {
  const SmoothViewSwitcher({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 180),
    this.reverseDuration = const Duration(milliseconds: 75),
    this.beginOffset = const Offset(0, 0.008),
    this.alignment = Alignment.topLeft,
  });

  final Widget child;
  final Duration duration;
  final Duration reverseDuration;
  final Offset beginOffset;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: duration,
      reverseDuration: reverseDuration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInQuad,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: alignment,
          fit: StackFit.expand,
          children: [
            ...previousChildren,
            if (currentChild != null) currentChild,
          ],
        );
      },
      transitionBuilder: (child, animation) {
        if (animation.status == AnimationStatus.reverse ||
            beginOffset == Offset.zero) {
          return FadeTransition(opacity: animation, child: child);
        }
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: beginOffset,
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// 内容区入场微过渡：外层页面原地淡切时，仅让主体列表/卡片区做轻微上下位移。
class SmoothContentEntrance extends StatefulWidget {
  const SmoothContentEntrance({
    super.key,
    required this.child,
    this.beginOffset = Offset.zero,
    this.duration = const Duration(milliseconds: 185),
  });

  final Widget child;
  final Offset beginOffset;
  final Duration duration;

  @override
  State<SmoothContentEntrance> createState() => _SmoothContentEntranceState();
}

class _SmoothContentEntranceState extends State<SmoothContentEntrance>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  CurvedAnimation? _animation;

  @override
  void initState() {
    super.initState();
    if (widget.beginOffset != Offset.zero) {
      final controller = AnimationController(
        vsync: this,
        duration: widget.duration,
      );
      _controller = controller;
      _animation = CurvedAnimation(
        parent: controller,
        curve: Curves.easeOutCubic,
      );
      controller.forward();
    }
  }

  @override
  void dispose() {
    _animation?.dispose();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animation = _animation;
    if (animation == null || widget.beginOffset == Offset.zero) {
      return widget.child;
    }
    return SlideTransition(
      position: Tween<Offset>(
        begin: widget.beginOffset,
        end: Offset.zero,
      ).animate(animation),
      child: widget.child,
    );
  }
}

/// 悬停上浮动效：进入平滑（90ms），离开利落回落（40ms），减少快速扫过时的拖影。
class HoverFloatBuilder extends StatefulWidget {
  const HoverFloatBuilder({
    super.key,
    required this.hovered,
    required this.builder,
    this.duration = const Duration(milliseconds: 90),
    this.reverseDuration = const Duration(milliseconds: 40),
    this.hoverOffsetY = -2.0,
    this.hoverScale = 1.0,
  });

  final bool hovered;
  final Widget Function(BuildContext context, double t) builder;
  final Duration duration;
  final Duration reverseDuration;
  final double hoverOffsetY;
  final double hoverScale;

  @override
  State<HoverFloatBuilder> createState() => _HoverFloatBuilderState();
}

class _HoverFloatBuilderState extends State<HoverFloatBuilder>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    reverseDuration: widget.reverseDuration,
    value: widget.hovered ? 1.0 : 0.0,
  );

  late final CurvedAnimation _animation = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInQuad,
  );

  @override
  void didUpdateWidget(covariant HoverFloatBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.hovered != oldWidget.hovered) {
      if (widget.hovered) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, _) {
        final t = _animation.value;
        Widget child = widget.builder(context, t);
        if (widget.hoverScale != 1.0 && t > 0) {
          child = Transform.scale(
            scale: 1.0 + (widget.hoverScale - 1.0) * t,
            child: child,
          );
        }
        if (widget.hoverOffsetY != 0.0 && t > 0) {
          child = Transform.translate(
            offset: Offset(0, widget.hoverOffsetY * t),
            child: child,
          );
        }
        return child;
      },
    );
  }
}
