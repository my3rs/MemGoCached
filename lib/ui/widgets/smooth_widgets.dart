import 'package:flutter/widgets.dart';
import 'package:metro_ui/metro_ui.dart';

import '../../theme/metro_app_theme.dart';

/// 柔和微光扫动骨架屏容器（用单控制器驱动，包裹 RepaintBoundary 隔离重绘）。
class ShimmerContainer extends StatefulWidget {
  const ShimmerContainer({super.key, required this.child});

  final Widget child;

  @override
  State<ShimmerContainer> createState() => _ShimmerContainerState();
}

class _ShimmerContainerState extends State<ShimmerContainer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, child) {
          final opacity = 0.35 + 0.50 * Curves.easeInOut.transform(_ctrl.value);
          return Opacity(opacity: opacity, child: child);
        },
        child: widget.child,
      ),
    );
  }
}

/// Metro 直角骨架屏占位条（0px 圆角）。
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
  });

  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      color: MetroAppTheme.surfaceElevated,
    );
  }
}

/// 左侧缓存列表首次加载骨架屏。
class KeyListSkeleton extends StatelessWidget {
  const KeyListSkeleton({super.key});

  static const _widths = [0.78, 0.62, 0.85, 0.55, 0.72, 0.68, 0.80];

  @override
  Widget build(BuildContext context) {
    return ShimmerContainer(
      child: ListView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        itemCount: _widths.length,
        itemBuilder: (context, index) {
          final factor = _widths[index];
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            color: MetroAppTheme.surfaceElevated.withValues(alpha: 0.45),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FractionallySizedBox(
                  widthFactor: factor,
                  child: const SkeletonBox(height: 14),
                ),
                const SizedBox(height: 8),
                const Row(
                  children: [
                    SkeletonBox(width: 96, height: 10),
                    Spacer(),
                    SkeletonBox(width: 48, height: 10),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 右侧详情区慢加载骨架屏（带 Windows 8 标志性五点 MetroProgressBar）。
class DetailPaneSkeleton extends StatelessWidget {
  const DetailPaneSkeleton({super.key, this.keyName});

  final String? keyName;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (keyName != null) ...[
            Text(
              keyName!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: MetroAppTheme.monoStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: MetroAppTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
          ],
          const MetroProgressBar(),
          const SizedBox(height: 18),
          Expanded(
            child: ShimmerContainer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    decoration: const BoxDecoration(
                      border: Border(
                        top: BorderSide(color: MetroAppTheme.borderSubtle),
                        bottom: BorderSide(color: MetroAppTheme.borderSubtle),
                      ),
                    ),
                    child: const Row(
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SkeletonBox(width: 48, height: 10),
                            SizedBox(height: 6),
                            SkeletonBox(width: 72, height: 20),
                          ],
                        ),
                        SizedBox(width: 32),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SkeletonBox(width: 64, height: 10),
                            SizedBox(height: 6),
                            SkeletonBox(width: 40, height: 20),
                          ],
                        ),
                        SizedBox(width: 32),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SkeletonBox(width: 64, height: 10),
                            SizedBox(height: 6),
                            SkeletonBox(width: 56, height: 20),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Expanded(
                    child: SkeletonBox(
                      width: double.infinity,
                      height: double.infinity,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const SkeletonBox(width: double.infinity, height: 64),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 连接状态方块呼吸指示灯（Windows 8 Metro 直角方块风格）。
class PulseStatusDot extends StatefulWidget {
  const PulseStatusDot({
    super.key,
    required this.connected,
    required this.connecting,
  });

  final bool connected;
  final bool connecting;

  @override
  State<PulseStatusDot> createState() => _PulseStatusDotState();
}

class _PulseStatusDotState extends State<PulseStatusDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    if (widget.connecting) {
      _pulseCtrl.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant PulseStatusDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.connecting && !_pulseCtrl.isAnimating) {
      _pulseCtrl.repeat(reverse: true);
    } else if (!widget.connecting && _pulseCtrl.isAnimating) {
      _pulseCtrl.stop();
      _pulseCtrl.value = 0;
    }
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final baseColor = widget.connecting
        ? MetroAppTheme.primary
        : widget.connected
            ? MetroAppTheme.statusOnline
            : MetroAppTheme.textMuted;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _pulseCtrl,
        builder: (context, _) {
          final t = widget.connecting
              ? Curves.easeInOut.transform(_pulseCtrl.value)
              : 0.0;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            width: 10,
            height: 10,
            color: baseColor.withValues(
              alpha: widget.connecting ? (0.35 + 0.65 * t) : 1.0,
            ),
          );
        },
      ),
    );
  }
}

/// 监控指标数字平滑滚动插值（启用等宽数字防止横向跳动）。
class AnimatedMetricValue extends StatelessWidget {
  const AnimatedMetricValue({
    super.key,
    required this.value,
    required this.formatter,
    required this.style,
    this.duration = const Duration(milliseconds: 280),
  });

  final double value;
  final String Function(double v) formatter;
  final TextStyle style;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, animatedValue, _) {
        return Text(
          formatter(animatedValue),
          style: style.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        );
      },
    );
  }
}

/// Windows 8 Metro 横向滑入过渡（经典 WinJS 入场曲线与位移）。
Widget buildSmoothTransition(Widget child, Animation<double> animation) {
  final curved = CurvedAnimation(
    parent: animation,
    curve: const Cubic(0.1, 0.9, 0.2, 1.0),
    reverseCurve: Curves.easeInCubic,
  );
  return FadeTransition(
    opacity: curved,
    child: SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0.02, 0),
        end: Offset.zero,
      ).animate(curved),
      child: child,
    ),
  );
}
