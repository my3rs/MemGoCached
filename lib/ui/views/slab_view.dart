import 'package:fl_chart/fl_chart.dart';
import 'package:fluent_ui/fluent_ui.dart';

import '../../core/memcached/models.dart';
import '../../state/app_controller.dart';
import '../../theme/fluent_app_theme.dart';
import '../widgets/meta_badge.dart';

/// Slab 内存分布视图：局部刷新 + RepaintBoundary 柱状图 + 平滑利用率进度条。
class SlabView extends StatelessWidget {
  const SlabView({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.slabsListenable,
      builder: (context, _) {
        if (!controller.connected) {
          return const Center(
            child: Text(
              '请先连接 Memcached 实例以查看内存分配情况',
              style: TextStyle(
                fontSize: 14,
                color: FluentAppTheme.textSecondary,
              ),
            ),
          );
        }

        final slabs = controller.slabs;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 14),
              child: Row(
                children: [
                  const Text(
                    '内存分区分布与淘汰统计',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: FluentAppTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  MetaBadge(label: '活跃分区数：${slabs.length}'),
                  const Spacer(),
                  Button(
                    onPressed: controller.refreshSlabs,
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(FluentIcons.refresh, size: 14),
                        SizedBox(width: 6),
                        Text('刷新数据'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // 上方：已用 Chunk 柱状图
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '各内存分区已用块数分布',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: FluentAppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 190,
                    child: slabs.isEmpty
                        ? const Center(
                            child: Text(
                              '当前尚无活跃内存分区（写入一些缓存后即可观察内存分配过程）',
                              style: TextStyle(
                                color: FluentAppTheme.textSecondary,
                              ),
                            ),
                          )
                        : _buildBarChart(slabs),
                  ),
                ],
              ),
            ),
            const Divider(),
            // 下方：全宽扁平明细表
            Expanded(
              child: slabs.isEmpty
                  ? const Center(
                      child: Text(
                        '暂无内存分区明细数据',
                        style: TextStyle(color: FluentAppTheme.textSecondary),
                      ),
                    )
                  : Column(
                      children: [
                        Container(
                          color: FluentAppTheme.surfaceSecondary,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 10,
                          ),
                          child: const Row(
                            children: [
                              Expanded(flex: 1, child: _HeaderCell('分区编号')),
                              Expanded(flex: 2, child: _HeaderCell('单块大小')),
                              Expanded(flex: 1, child: _HeaderCell('分配页数')),
                              Expanded(flex: 2, child: _HeaderCell('已用 / 总块数')),
                              Expanded(flex: 3, child: _HeaderCell('空间利用率')),
                              Expanded(flex: 1, child: _HeaderCell('缓存条目')),
                              Expanded(flex: 1, child: _HeaderCell('淘汰次数')),
                            ],
                          ),
                        ),
                        const Divider(),
                        Expanded(
                          child: ListView.separated(
                            itemCount: slabs.length,
                            separatorBuilder: (_, _) => const Divider(),
                            itemBuilder: (context, index) {
                              final s = slabs[index];
                              final evictedHighlight = s.evicted > 0;
                              final usage = s.usagePercent.clamp(0.0, 100.0);
                              return RepaintBoundary(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24,
                                    vertical: 10,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        flex: 1,
                                        child: Text(
                                          '#${s.id}',
                                          style: FluentAppTheme.monoStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Text(
                                          '${s.chunkSize} 字节',
                                          style: FluentAppTheme.monoStyle(),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 1,
                                        child: Text('${s.totalPages}'),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Text(
                                          '${s.usedChunks} / ${s.totalChunks}',
                                          style: FluentAppTheme.monoStyle(),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 3,
                                        child: TweenAnimationBuilder<double>(
                                          tween: Tween<double>(end: usage),
                                          duration: const Duration(
                                            milliseconds: 260,
                                          ),
                                          curve: Curves.easeOutCubic,
                                          builder: (context, v, _) => Row(
                                            children: [
                                              SizedBox(
                                                width: 88,
                                                child: ProgressBar(value: v),
                                              ),
                                              const SizedBox(width: 8),
                                              Text(
                                                '${v.toStringAsFixed(1)}%',
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  fontFeatures: [
                                                    FontFeature.tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 1,
                                        child: Text('${s.itemsNumber}'),
                                      ),
                                      Expanded(
                                        flex: 1,
                                        child: Text(
                                          '${s.evicted}',
                                          style: TextStyle(
                                            color: evictedHighlight
                                                ? FluentAppTheme.statusError
                                                : FluentAppTheme.textPrimary,
                                            fontWeight: evictedHighlight
                                                ? FontWeight.w700
                                                : FontWeight.w400,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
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

  Widget _buildBarChart(List<SlabClass> slabs) {
    var maxY = 10.0;
    for (final s in slabs) {
      if (s.usedChunks > maxY) maxY = s.usedChunks.toDouble();
    }

    return RepaintBoundary(
      child: BarChart(
        BarChartData(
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
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 40,
                getTitlesWidget: (v, _) => Text(
                  v.toInt().toString(),
                  style: const TextStyle(
                    fontSize: 11,
                    color: FluentAppTheme.textSecondary,
                  ),
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                getTitlesWidget: (v, _) {
                  final idx = v.toInt();
                  if (idx < 0 || idx >= slabs.length) return const SizedBox();
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '#${slabs[idx].id}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: FluentAppTheme.textSecondary,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          barGroups: [
            for (var i = 0; i < slabs.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: slabs[i].usedChunks.toDouble(),
                    width: 20,
                    color: slabs[i].evicted > 0
                        ? FluentAppTheme.statusError
                        : FluentAppTheme.accentColor,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(3),
                    ),
                  ),
                ],
              ),
          ],
        ),
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      ),
    );
  }
}

class _HeaderCell extends StatelessWidget {
  const _HeaderCell(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: FluentAppTheme.textSecondary,
      ),
    );
  }
}
