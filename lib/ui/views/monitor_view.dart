import 'package:fl_chart/fl_chart.dart';
import 'package:fluent_ui/fluent_ui.dart';

import '../../core/memcached/models.dart';
import '../../state/app_controller.dart';
import '../../theme/fluent_app_theme.dart';
import '../widgets/smooth_widgets.dart';

/// 实时监控视图：局部刷新 + 等宽数字平滑插值 + 视口推进折线图（RepaintBoundary 隔离重绘）。
class MonitorView extends StatelessWidget {
  const MonitorView({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.monitorListenable,
      builder: (context, _) {
        if (!controller.connected) {
          return const Center(
            child: Text(
              '请先连接 Memcached 实例以查看实时监控指标',
              style: TextStyle(
                fontSize: 14,
                color: FluentAppTheme.textSecondary,
              ),
            ),
          );
        }

        final stats = controller.stats ?? const ServerStats();
        final samples = controller.samples;

        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Text(
                    '实时性能监控',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: FluentAppTheme.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  ToggleSwitch(
                    checked: controller.autoRefresh,
                    onChanged: controller.setAutoRefresh,
                    content: const Text('每 2 秒自动采样'),
                  ),
                  const SizedBox(width: 12),
                  Button(
                    onPressed: controller.refreshStats,
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(FluentIcons.refresh, size: 14),
                        SizedBox(width: 6),
                        Text('立即采样'),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              // 扁平指标带：移除 IntrinsicHeight 避免二次 layout，数字启用平滑滚动与等宽特性
              Container(
                padding:
                    const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
                decoration: BoxDecoration(
                  color: FluentAppTheme.surfaceSecondary,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: FluentAppTheme.borderSubtle),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _MetricTile(
                        label: '缓存命中率',
                        numericValue: stats.hitRatio,
                        formatter: (v) => '${v.toStringAsFixed(1)}%',
                        sub: '命中 ${stats.getHits} / 未命中 ${stats.getMisses}',
                      ),
                    ),
                    const SizedBox(
                      height: 58,
                      child: Divider(direction: Axis.vertical),
                    ),
                    Expanded(
                      child: _MetricTile(
                        label: '内存使用',
                        numericValue: stats.memoryUsagePercent,
                        formatter: (v) => '${v.toStringAsFixed(1)}%',
                        sub:
                            '${_formatBytes(stats.bytes)} / ${_formatBytes(stats.limitMaxBytes)}',
                      ),
                    ),
                    const SizedBox(
                      height: 58,
                      child: Divider(direction: Axis.vertical),
                    ),
                    Expanded(
                      child: _MetricTile(
                        label: '当前缓存条目',
                        numericValue: stats.currItems.toDouble(),
                        formatter: (v) => '${v.round()}',
                        sub:
                            '累计 ${stats.totalItems} · 连接 ${stats.currConnections}',
                      ),
                    ),
                    const SizedBox(
                      height: 58,
                      child: Divider(direction: Axis.vertical),
                    ),
                    Expanded(
                      child: _MetricTile(
                        label: '内存淘汰次数',
                        numericValue: stats.evictions.toDouble(),
                        formatter: (v) => '${v.round()}',
                        sub:
                            '回收 ${stats.reclaimed} · 运行 ${_formatUptime(stats.uptime)}',
                        isAlert: stats.evictions > 0,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _ChartSection(
                      title: '实时读写速率（次/秒）',
                      legend: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _LegendDot(
                            color: FluentAppTheme.accentColor,
                            label: '读取/秒',
                          ),
                          const SizedBox(width: 14),
                          const _LegendDot(
                            color: FluentAppTheme.textSecondary,
                            label: '写入/秒',
                          ),
                        ],
                      ),
                      child: _buildQpsChart(samples),
                    ),
                  ),
                  const SizedBox(width: 28),
                  Expanded(
                    child: _ChartSection(
                      title: '缓存命中率趋势 (%)',
                      legend: _LegendDot(
                        color: FluentAppTheme.accentColor,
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
          style: TextStyle(color: FluentAppTheme.textSecondary),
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
          gridData: FlGridData(
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) => const FlLine(
              color: FluentAppTheme.borderSubtle,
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
                reservedSize: 40,
                getTitlesWidget: (v, _) => Text(
                  v.toStringAsFixed(0),
                  style: const TextStyle(
                    fontSize: 11,
                    color: FluentAppTheme.textSecondary,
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
              color: FluentAppTheme.accentColor,
              barWidth: 2.2,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                color: FluentAppTheme.accentColor.withValues(alpha: 0.12),
              ),
            ),
            LineChartBarData(
              spots: setSpots,
              isCurved: true,
              preventCurveOverShooting: true,
              color: FluentAppTheme.textSecondary,
              barWidth: 2,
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
          style: TextStyle(color: FluentAppTheme.textSecondary),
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
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: 25,
            getDrawingHorizontalLine: (_) => const FlLine(
              color: FluentAppTheme.borderSubtle,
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
                reservedSize: 40,
                getTitlesWidget: (v, _) => Text(
                  '${v.toInt()}%',
                  style: const TextStyle(
                    fontSize: 11,
                    color: FluentAppTheme.textSecondary,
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
              color: FluentAppTheme.accentColor,
              barWidth: 2.2,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                color: FluentAppTheme.accentColor.withValues(alpha: 0.12),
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

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.numericValue,
    required this.formatter,
    required this.sub,
    this.isAlert = false,
  });

  final String label;
  final double numericValue;
  final String Function(double) formatter;
  final String sub;
  final bool isAlert;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: FluentAppTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          AnimatedMetricValue(
            value: numericValue,
            formatter: formatter,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: isAlert
                  ? FluentAppTheme.statusError
                  : FluentAppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              color: FluentAppTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ChartSection extends StatelessWidget {
  const _ChartSection({
    required this.title,
    required this.legend,
    required this.child,
  });

  final String title;
  final Widget legend;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: FluentAppTheme.textPrimary,
              ),
            ),
            const Spacer(),
            legend,
          ],
        ),
        const SizedBox(height: 14),
        SizedBox(height: 250, child: child),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            color: FluentAppTheme.textSecondary,
          ),
        ),
      ],
    );
  }
}
