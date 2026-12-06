import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:metro_ui/metro_ui.dart';

import '../../core/memcached/models.dart';
import '../../state/app_controller.dart';
import '../../theme/metro_app_theme.dart';
import '../widgets/smooth_widgets.dart';

/// 实时监控视图：Windows 8 Live Tile 彩色动态磁贴墙 + 扁平直角折线图卡片。
class MonitorView extends StatelessWidget {
  const MonitorView({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.monitorListenable,
      builder: (context, _) {
        if (!controller.connected) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 72,
                  height: 72,
                  color: MetroAppTheme.primary,
                  child: const Icon(
                    Icons.show_chart_sharp,
                    size: 38,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  '请先连接 Memcached 实例以查看实时监控指标',
                  style: TextStyle(
                    fontSize: 15,
                    color: MetroAppTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 16),
                MetroButton.accent(
                  style: MetroAppTheme.compactButtonStyle(
                    backgroundColor: MetroAppTheme.primary,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: controller.connecting
                      ? null
                      : controller.connectActive,
                  child: Text('连接 ${controller.activeConnection.name}'),
                ),
              ],
            ),
          );
        }

        final stats = controller.stats ?? const ServerStats();
        final samples = controller.samples;
        final hitColor = stats.hitRatio >= 70
            ? MetroAppTheme.statusOnline
            : MetroAppTheme.statusWarning;
        final evictColor = stats.evictions > 0
            ? MetroAppTheme.statusError
            : MetroAppTheme.slate;

        return SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 极简控制行（页面标题已在顶部 Pivot 呈现）
              Row(
                children: [
                  Text(
                    '累计读取 ${stats.cmdGet} · 累计写入 ${stats.cmdSet} · 活跃连接 ${stats.currConnections}',
                    style: const TextStyle(
                      fontSize: 13,
                      color: MetroAppTheme.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  MetroToggleSwitch(
                    value: controller.autoRefresh,
                    onChanged: controller.setAutoRefresh,
                    label: const Text(
                      '每 2 秒自动采样',
                      style: TextStyle(
                        fontSize: 13,
                        color: MetroAppTheme.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  MetroButton.accent(
                    style: MetroAppTheme.compactButtonStyle(
                      backgroundColor: MetroAppTheme.primary,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: controller.refreshStats,
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.refresh_sharp, size: 15),
                        SizedBox(width: 6),
                        Text('立即采样'),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // 4 张核心大号 Metro KPI 磁贴（视觉重心唯一）
              Row(
                children: [
                  Expanded(
                    child: _HitRatioLiveTile(
                      stats: stats,
                      backgroundColor: hitColor,
                      onPressed: controller.refreshStats,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _MemoryUsageTile(
                      stats: stats,
                      onPressed: controller.refreshStats,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _KpiMetricTile(
                      title: '当前缓存条目',
                      icon: Icons.layers_sharp,
                      backgroundColor: MetroAppTheme.secondary,
                      numericValue: stats.currItems.toDouble(),
                      formatter: (v) => '${v.round()}',
                      sub:
                          '累计 ${stats.totalItems} · 连接 ${stats.currConnections}',
                      onPressed: controller.refreshStats,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _KpiMetricTile(
                      title: '内存淘汰次数',
                      icon: stats.evictions > 0
                          ? Icons.warning_amber_sharp
                          : Icons.verified_user_sharp,
                      backgroundColor: evictColor,
                      numericValue: stats.evictions.toDouble(),
                      formatter: (v) => '${v.round()}',
                      sub:
                          '回收 ${stats.reclaimed} · 运行 ${_formatUptime(stats.uptime)}',
                      onPressed: controller.refreshStats,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),

              // 下方：双列极简扁平图表区（无冗余装饰条）
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _MetroChartCard(
                      title: '实时读写速率（次/秒）',
                      legend: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _LegendSquare(
                            color: MetroAppTheme.primary,
                            label: '读取/秒',
                          ),
                          SizedBox(width: 14),
                          _LegendSquare(
                            color: MetroAppTheme.secondary,
                            label: '写入/秒',
                          ),
                        ],
                      ),
                      child: _buildQpsChart(samples),
                    ),
                  ),
                  const SizedBox(width: 20),
                  Expanded(
                    child: _MetroChartCard(
                      title: '缓存命中率趋势 (%)',
                      legend: const _LegendSquare(
                        color: MetroAppTheme.statusOnline,
                        label: '命中率 %',
                      ),
                      child: _buildHitRatioChart(samples),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildQpsChart(List<StatSample> samples) {
    if (samples.length < 2) {
      return const Center(
        child: Text(
          '等待下一次采样点以绘制读写速率趋势...',
          style: TextStyle(color: MetroAppTheme.textSecondary),
        ),
      );
    }

    final getSpots = <FlSpot>[];
    final setSpots = <FlSpot>[];
    var maxY = 10.0;
    for (final s in samples) {
      final x = s.seq.toDouble();
      getSpots.add(FlSpot(x, s.getQps));
      setSpots.add(FlSpot(x, s.setQps));
      if (s.getQps > maxY) maxY = s.getQps;
      if (s.setQps > maxY) maxY = s.setQps;
    }

    return RepaintBoundary(
      child: LineChart(
        LineChartData(
          minX: samples.first.seq.toDouble(),
          maxX: samples.last.seq.toDouble(),
          minY: 0,
          maxY: maxY * 1.2,
          lineTouchData: LineTouchData(
            enabled: true,
            touchTooltipData: LineTouchTooltipData(
              tooltipBorderRadius: BorderRadius.zero,
              tooltipPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 7,
              ),
              tooltipMargin: 8,
              tooltipBorder: const BorderSide(
                color: MetroAppTheme.borderStrong,
                width: 2,
              ),
              getTooltipColor: (_) => MetroAppTheme.canvas,
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipItems: (touchedSpots) {
                return touchedSpots.map((spot) {
                  final isGet = spot.barIndex == 0;
                  return LineTooltipItem(
                    '${isGet ? '读取' : '写入'}：${spot.y.toStringAsFixed(1)}/s',
                    MetroAppTheme.monoStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: isGet
                          ? MetroAppTheme.primary
                          : MetroAppTheme.secondary,
                    ),
                    textAlign: TextAlign.left,
                  );
                }).toList();
              },
            ),
          ),
          gridData: FlGridData(
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) => const FlLine(
              color: MetroAppTheme.borderSubtle,
              strokeWidth: 1,
            ),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            bottomTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 42,
                getTitlesWidget: (v, _) => Text(
                  v.toStringAsFixed(0),
                  style: const TextStyle(
                    fontSize: 11,
                    color: MetroAppTheme.textSecondary,
                  ),
                ),
              ),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: getSpots,
              isCurved: true,
              preventCurveOverShooting: true,
              color: MetroAppTheme.primary,
              barWidth: 2.5,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                color: MetroAppTheme.primary.withValues(alpha: 0.14),
              ),
            ),
            LineChartBarData(
              spots: setSpots,
              isCurved: true,
              preventCurveOverShooting: true,
              color: MetroAppTheme.secondary,
              barWidth: 2.2,
              dashArray: [6, 4],
              dotData: const FlDotData(show: false),
            ),
          ],
        ),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  Widget _buildHitRatioChart(List<StatSample> samples) {
    if (samples.length < 2) {
      return const Center(
        child: Text(
          '等待下一次采样点以绘制命中率趋势...',
          style: TextStyle(color: MetroAppTheme.textSecondary),
        ),
      );
    }

    final spots = [
      for (final s in samples) FlSpot(s.seq.toDouble(), s.hitRatio),
    ];

    return RepaintBoundary(
      child: LineChart(
        LineChartData(
          minX: samples.first.seq.toDouble(),
          maxX: samples.last.seq.toDouble(),
          minY: 0,
          maxY: 100,
          lineTouchData: LineTouchData(
            enabled: true,
            touchTooltipData: LineTouchTooltipData(
              tooltipBorderRadius: BorderRadius.zero,
              tooltipPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 7,
              ),
              tooltipMargin: 8,
              tooltipBorder: const BorderSide(
                color: MetroAppTheme.borderStrong,
                width: 2,
              ),
              getTooltipColor: (_) => MetroAppTheme.canvas,
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipItems: (touchedSpots) {
                return touchedSpots.map((spot) {
                  final healthy = spot.y >= 70;
                  return LineTooltipItem(
                    '命中率：${spot.y.toStringAsFixed(1)}%',
                    MetroAppTheme.monoStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: healthy
                          ? MetroAppTheme.statusOnline
                          : MetroAppTheme.statusWarning,
                    ),
                    textAlign: TextAlign.left,
                  );
                }).toList();
              },
            ),
          ),
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: 25,
            getDrawingHorizontalLine: (_) => const FlLine(
              color: MetroAppTheme.borderSubtle,
              strokeWidth: 1,
            ),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            bottomTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                interval: 25,
                reservedSize: 42,
                getTitlesWidget: (v, _) => Text(
                  '${v.toInt()}%',
                  style: const TextStyle(
                    fontSize: 11,
                    color: MetroAppTheme.textSecondary,
                  ),
                ),
              ),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              preventCurveOverShooting: true,
              color: MetroAppTheme.statusOnline,
              barWidth: 2.5,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                color: MetroAppTheme.statusOnline.withValues(alpha: 0.14),
              ),
            ),
          ],
        ),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  static String _formatUptime(int seconds) {
    if (seconds < 60) return '${seconds}s';
    if (seconds < 3600) return '${seconds ~/ 60}m';
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    return '${h}h${m}m';
  }
}

/// 缓存命中率 Windows 8 动态磁贴（MetroLiveTile）：轮播大号百分比与命中/未命中明细。
class _HitRatioLiveTile extends StatelessWidget {
  const _HitRatioLiveTile({
    required this.stats,
    required this.backgroundColor,
    required this.onPressed,
  });

  final ServerStats stats;
  final Color backgroundColor;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return MetroLiveTile(
          width: constraints.maxWidth,
          height: 148,
          backgroundColor: backgroundColor,
          foregroundColor: Colors.white,
          title: '缓存命中率',
          subtitle: '命中 ${stats.getHits} / 未命中 ${stats.getMisses}',
          badge: const Icon(Icons.track_changes_sharp, size: 18),
          badgePosition: MetroTileBadgePosition.topEnd,
          interval: const Duration(seconds: 4),
          transition: MetroLiveTileTransition.slideUp,
          onPressed: onPressed,
          frames: [
            MetroLiveTileFrame(
              id: 'ratio',
              child: Align(
                alignment: Alignment.centerLeft,
                child: AnimatedMetricValue(
                  value: stats.hitRatio,
                  formatter: (v) => '${v.toStringAsFixed(1)}%',
                  style: const TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.w300,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            MetroLiveTileFrame(
              id: 'detail',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'HIT  ${stats.getHits}',
                    style: MetroAppTheme.monoStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'MISS ${stats.getMisses}',
                    style: MetroAppTheme.monoStyle(
                      fontSize: 15,
                      color: Colors.white.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 内存使用率磁贴（内置白色 MetroProgressBar）。
class _MemoryUsageTile extends StatelessWidget {
  const _MemoryUsageTile({
    required this.stats,
    required this.onPressed,
  });

  final ServerStats stats;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ratio = (stats.memoryUsagePercent / 100.0).clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        return MetroTile(
          width: constraints.maxWidth,
          height: 148,
          backgroundColor: MetroAppTheme.primary,
          foregroundColor: Colors.white,
          title: '内存使用',
          subtitle:
              '${MonitorView._formatBytes(stats.bytes)} / ${MonitorView._formatBytes(stats.limitMaxBytes)}',
          badge: const Icon(Icons.memory_sharp, size: 18),
          badgePosition: MetroTileBadgePosition.topEnd,
          onPressed: onPressed,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedMetricValue(
                value: stats.memoryUsagePercent,
                formatter: (v) => '${v.toStringAsFixed(1)}%',
                style: const TextStyle(
                  fontSize: 38,
                  fontWeight: FontWeight.w300,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              MetroProgressBar(
                value: ratio,
                color: Colors.white,
                backgroundColor: Colors.white.withValues(alpha: 0.25),
                height: 5,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 通用高饱和 KPI Metro 磁贴。
class _KpiMetricTile extends StatelessWidget {
  const _KpiMetricTile({
    required this.title,
    required this.icon,
    required this.backgroundColor,
    required this.numericValue,
    required this.formatter,
    required this.sub,
    required this.onPressed,
  });

  final String title;
  final IconData icon;
  final Color backgroundColor;
  final double numericValue;
  final String Function(double) formatter;
  final String sub;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return MetroTile(
          width: constraints.maxWidth,
          height: 148,
          backgroundColor: backgroundColor,
          foregroundColor: Colors.white,
          title: title,
          subtitle: sub,
          badge: Icon(icon, size: 18),
          badgePosition: MetroTileBadgePosition.topEnd,
          onPressed: onPressed,
          child: Align(
            alignment: Alignment.centerLeft,
            child: AnimatedMetricValue(
              value: numericValue,
              formatter: formatter,
              style: const TextStyle(
                fontSize: 40,
                fontWeight: FontWeight.w300,
                color: Colors.white,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 扁平极简图表容器。
class _MetroChartCard extends StatelessWidget {
  const _MetroChartCard({
    required this.title,
    required this.legend,
    required this.child,
  });

  final String title;
  final Widget legend;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: MetroAppTheme.surface,
        border: Border.all(color: MetroAppTheme.borderSubtle),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: MetroAppTheme.textPrimary,
                ),
              ),
              const Spacer(),
              legend,
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(height: 250, child: child),
        ],
      ),
    );
  }
}

class _LegendSquare extends StatelessWidget {
  const _LegendSquare({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, color: color),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            color: MetroAppTheme.textSecondary,
          ),
        ),
      ],
    );
  }
}
