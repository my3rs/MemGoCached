import 'package:fluent_ui/fluent_ui.dart';

import '../../theme/fluent_app_theme.dart';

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
          final opacity = 0.45 + 0.45 * Curves.easeInOut.transform(_ctrl.value);
          return Opacity(opacity: opacity, child: child);
        },
        child: widget.child,
      ),
    );
  }
}

/// 骨架屏占位条。
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.radius = 4,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: FluentAppTheme.borderSubtle,
        borderRadius: BorderRadius.circular(radius),
      ),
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
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        itemCount: _widths.length,
        itemBuilder: (context, index) {
          final factor = _widths[index];
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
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

/// 右侧详情区慢加载骨架屏（用于远程高延迟读取 Key 内容时的视觉承接）。
class DetailPaneSkeleton extends StatelessWidget {
  const DetailPaneSkeleton({super.key, this.keyName});

  final String? keyName;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (keyName != null) ...[
            Text(
              keyName!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: FluentAppTheme.monoStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: FluentAppTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(
            height: 2,
            child: ProgressBar(),
          ),
          const SizedBox(height: 16),
          const Expanded(
            child: ShimmerContainer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SkeletonBox(width: 92, height: 24),
                      SizedBox(width: 8),
                      SkeletonBox(width: 80, height: 24),
                      SizedBox(width: 8),
                      SkeletonBox(width: 96, height: 24),
                    ],
                  ),
                  SizedBox(height: 18),
                  Expanded(
                    child: SkeletonBox(
                      width: double.infinity,
                      height: double.infinity,
                      radius: 6,
                    ),
                  ),
                  SizedBox(height: 14),
                  SkeletonBox(width: double.infinity, height: 64, radius: 6),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 连接状态呼吸指示点：连接中柔和脉冲，在线/离线平滑变色。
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
      duration: const Duration(milliseconds: 850),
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
        ? FluentAppTheme.accentColor
        : widget.connected
            ? FluentAppTheme.statusOnline
            : FluentAppTheme.textSecondary.withValues(alpha: 0.45);

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _pulseCtrl,
        builder: (context, _) {
          final t = widget.connecting
              ? Curves.easeInOut.transform(_pulseCtrl.value)
              : 0.0;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: baseColor.withValues(alpha: widget.connecting ? (0.4 + 0.6 * t) : 1.0),
              shape: BoxShape.circle,
              boxShadow: widget.connecting
                  ? [
                      BoxShadow(
                        color: baseColor.withValues(alpha: 0.35 * t),
                        blurRadius: 6 * t,
                        spreadRadius: 2 * t,
                      ),
                    ]
                  : null,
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

/// 平滑入场过渡（用于页面切换、详情切换、空态切换）。
Widget buildSmoothTransition(Widget child, Animation<double> animation) {
  final curved = CurvedAnimation(
    parent: animation,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  return FadeTransition(
    opacity: curved,
    child: SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, 0.015),
        end: Offset.zero,
      ).animate(curved),
      child: child,
    ),
  );
}
