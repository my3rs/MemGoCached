import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:metro_ui/metro_ui.dart';

import '../../core/memcached/models.dart';
import '../../state/app_controller.dart';
import '../../theme/metro_app_theme.dart';
import '../widgets/smooth_widgets.dart';

/// Slab 内存分布视图：Windows 8 彩色汇总磁贴 + 多彩柱状图 + Slab 磁贴卡片墙 / 明细表切换。
class SlabView extends StatefulWidget {
  const SlabView({super.key, required this.controller});

  final AppController controller;

  @override
  State<SlabView> createState() => _SlabViewState();
}

class _SlabViewState extends State<SlabView> {
  bool _showCardGrid = true;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;

    return ListenableBuilder(
      listenable: controller.slabsListenable,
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
                    Icons.view_quilt_sharp,
                    size: 38,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  '请先连接 Memcached 实例以查看内存分配情况',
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

        final slabs = controller.slabs;
        final totalUsedChunks =
            slabs.fold<int>(0, (sum, s) => sum + s.usedChunks);
        final totalItems = slabs.fold<int>(0, (sum, s) => sum + s.itemsNumber);
        final totalEvicted = slabs.fold<int>(0, (sum, s) => sum + s.evicted);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 顶部极简工具行（页面标题已在顶部 Pivot 呈现）
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 20, 28, 16),
              child: Row(
                children: [
                  Text(
                    '共 ${slabs.length} 个活跃内存分区',
                    style: const TextStyle(
                      fontSize: 13,
                      color: MetroAppTheme.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  MetroButton(
                    style: MetroAppTheme.compactButtonStyle(
                      backgroundColor: _showCardGrid
                          ? MetroAppTheme.primary
                          : MetroAppTheme.surfaceElevated,
                      foregroundColor: _showCardGrid
                          ? Colors.white
                          : MetroAppTheme.textPrimary,
                    ),
                    onPressed: () => setState(() => _showCardGrid = true),
                    child: const Text('磁贴卡片', style: TextStyle(fontSize: 12)),
                  ),
                  const SizedBox(width: 6),
                  MetroButton(
                    style: MetroAppTheme.compactButtonStyle(
                      backgroundColor: !_showCardGrid
                          ? MetroAppTheme.primary
                          : MetroAppTheme.surfaceElevated,
                      foregroundColor: !_showCardGrid
                          ? Colors.white
                          : MetroAppTheme.textPrimary,
                    ),
                    onPressed: () => setState(() => _showCardGrid = false),
                    child: const Text('明细表', style: TextStyle(fontSize: 12)),
                  ),
                  const SizedBox(width: 10),
                  MetroButton.accent(
                    style: MetroAppTheme.compactButtonStyle(
                      backgroundColor: MetroAppTheme.primary,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: controller.refreshSlabs,
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.refresh_sharp, size: 15),
                        SizedBox(width: 6),
                        Text('刷新数据'),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // 顶部汇总 KPI 磁贴条（与实时监控页统一配色语义：主色/中性灰/青绿条目/淘汰告警红）
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 0, 28, 16),
              child: Row(
                children: [
                  Expanded(
                    child: _SlabSummaryTile(
                      label: '活跃分区数',
                      numericValue: slabs.length,
                      color: MetroAppTheme.primary,
                      icon: Icons.view_quilt_sharp,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _SlabSummaryTile(
                      label: '已用块总数',
                      numericValue: totalUsedChunks,
                      color: MetroAppTheme.slate,
                      icon: Icons.widgets_sharp,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _SlabSummaryTile(
                      label: '分区缓存条目',
                      numericValue: totalItems,
                      color: MetroAppTheme.secondary,
                      icon: Icons.layers_sharp,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _SlabSummaryTile(
                      label: '累计淘汰次数',
                      numericValue: totalEvicted,
                      color: totalEvicted > 0
                          ? MetroAppTheme.statusError
                          : MetroAppTheme.slate,
                      icon: totalEvicted > 0
                          ? Icons.warning_amber_sharp
                          : Icons.verified_user_sharp,
                    ),
                  ),
                ],
              ),
            ),

            // 上方：极简扁平柱状图区
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 0, 28, 16),
              child: Container(
                decoration: BoxDecoration(
                  color: MetroAppTheme.surface,
                  border: Border.all(color: MetroAppTheme.borderSubtle),
                ),
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '各内存分区已用块数分布（淘汰分区标红）',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: MetroAppTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 170,
                      child: slabs.isEmpty
                          ? const Center(
                              child: Text(
                                '当前尚无活跃内存分区（写入一些缓存后即可观察内存分配过程）',
                                style: TextStyle(
                                  color: MetroAppTheme.textSecondary,
                                ),
                              ),
                            )
                          : _buildBarChart(slabs),
                    ),
                  ],
                ),
              ),
            ),

            // 下方：Slab 扁平卡片网格 或 明细表（带 WinJS 经典滑入过渡）
            Expanded(
              child: slabs.isEmpty
                  ? const Center(
                      child: Text(
                        '暂无内存分区明细数据',
                        style: TextStyle(color: MetroAppTheme.textSecondary),
                      ),
                    )
                  : AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      transitionBuilder: buildSmoothTransition,
                      child: KeyedSubtree(
                        key: ValueKey(_showCardGrid ? 'slab_grid' : 'slab_table'),
                        child: _showCardGrid
                            ? _buildSlabCardGrid(slabs)
                            : _buildSlabTable(slabs),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSlabCardGrid(List<SlabClass> slabs) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 24),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (var i = 0; i < slabs.length; i++)
            _SlabDetailTileCard(
              slab: slabs[i],
              accentColor: slabs[i].evicted > 0
                  ? MetroAppTheme.statusError
                  : MetroAppTheme.primary,
            ),
        ],
      ),
    );
  }

  Widget _buildSlabTable(List<SlabClass> slabs) {
    return Container(
      margin: const EdgeInsets.fromLTRB(28, 0, 28, 24),
      decoration: BoxDecoration(
        color: MetroAppTheme.canvas,
        border: Border.all(color: MetroAppTheme.borderSubtle),
      ),
      child: Column(
        children: [
          Container(
            decoration: const BoxDecoration(
              color: MetroAppTheme.surface,
              border: Border(
                bottom: BorderSide(color: MetroAppTheme.borderSubtle),
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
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
          Expanded(
            child: ListView.separated(
              itemCount: slabs.length,
              separatorBuilder: (_, _) =>
                  const Divider(height: 1, color: MetroAppTheme.borderSubtle),
              itemBuilder: (context, index) {
                final s = slabs[index];
                final evictedHighlight = s.evicted > 0;
                final usage = s.usagePercent.clamp(0.0, 100.0);
                final barColor = evictedHighlight
                    ? MetroAppTheme.statusError
                    : MetroAppTheme.primary;

                return RepaintBoundary(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 11,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 1,
                          child: Row(
                            children: [
                              Container(
                                width: 3,
                                height: 16,
                                color: evictedHighlight
                                    ? MetroAppTheme.statusError
                                    : Colors.transparent,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '#${s.id}',
                                style: MetroAppTheme.monoStyle(
                                  fontWeight: FontWeight.w700,
                                  color: evictedHighlight
                                      ? MetroAppTheme.statusError
                                      : MetroAppTheme.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(
                            '${s.chunkSize} 字节',
                            style: MetroAppTheme.monoStyle(),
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
                            style: MetroAppTheme.monoStyle(),
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: TweenAnimationBuilder<double>(
                            tween: Tween<double>(end: usage),
                            duration: const Duration(milliseconds: 260),
                            curve: Curves.easeOutCubic,
                            builder: (context, v, _) => Row(
                              children: [
                                SizedBox(
                                  width: 96,
                                  child: MetroProgressBar(
                                    value: (v / 100.0).clamp(0.0, 1.0),
                                    color: barColor,
                                    height: 6,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  '${v.toStringAsFixed(1)}%',
                                  style: MetroAppTheme.monoStyle(fontSize: 12),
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
                                  ? MetroAppTheme.statusError
                                  : MetroAppTheme.textPrimary,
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
          barTouchData: BarTouchData(
            enabled: true,
            touchTooltipData: BarTouchTooltipData(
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
              getTooltipItem: (group, groupIndex, rod, rodIndex) {
                final slab = slabs[group.x];
                final hasEviction = slab.evicted > 0;
                return BarTooltipItem(
                  'Slab #${slab.id} (${slab.chunkSize} B)\n',
                  MetroAppTheme.monoStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: hasEviction
                        ? MetroAppTheme.statusError
                        : MetroAppTheme.textPrimary,
                  ),
                  textAlign: TextAlign.left,
                  children: [
                    TextSpan(
                      text:
                          '已用块：${slab.usedChunks} / ${slab.totalChunks} (${slab.usagePercent.toStringAsFixed(1)}%)',
                      style: MetroAppTheme.monoStyle(
                        fontSize: 11.5,
                        color: MetroAppTheme.textSecondary,
                      ),
                    ),
                    if (hasEviction)
                      TextSpan(
                        text: '\n淘汰次数：${slab.evicted}',
                        style: MetroAppTheme.monoStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: MetroAppTheme.statusError,
                        ),
                      ),
                  ],
                );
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
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 40,
                getTitlesWidget: (v, _) => Text(
                  v.toInt().toString(),
                  style: const TextStyle(
                    fontSize: 11,
                    color: MetroAppTheme.textSecondary,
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
                        fontWeight: FontWeight.w600,
                        color: MetroAppTheme.textSecondary,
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
                    width: 24,
                    color: slabs[i].evicted > 0
                        ? MetroAppTheme.statusError
                        : MetroAppTheme.primary,
                    borderRadius: BorderRadius.zero,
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

/// 顶部汇总 KPI 磁贴（配色与实时监控页保持同一语义体系，支持数字平滑插值）。
class _SlabSummaryTile extends StatelessWidget {
  const _SlabSummaryTile({
    required this.label,
    required this.numericValue,
    required this.color,
    required this.icon,
  });

  final String label;
  final int numericValue;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      color: color,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.white.withValues(alpha: 0.88),
                  ),
                ),
                const SizedBox(height: 4),
                AnimatedMetricValue(
                  value: numericValue.toDouble(),
                  formatter: (v) => '${v.round()}',
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w300,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          Icon(icon, size: 30, color: Colors.white.withValues(alpha: 0.85)),
        ],
      ),
    );
  }
}

/// 单个 Slab 分区的扁平极简数据卡片（常态浅灰底 + 细边框，仅淘汰分区亮顶部红条）。
class _SlabDetailTileCard extends StatelessWidget {
  const _SlabDetailTileCard({
    required this.slab,
    required this.accentColor,
  });

  final SlabClass slab;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final usage = slab.usagePercent.clamp(0.0, 100.0);
    final hasEviction = slab.evicted > 0;

    return Container(
      width: 246,
      decoration: BoxDecoration(
        color: MetroAppTheme.surface,
        border: hasEviction
            ? const Border(
                top: BorderSide(color: MetroAppTheme.statusError, width: 3),
                left: BorderSide(color: MetroAppTheme.borderSubtle),
                right: BorderSide(color: MetroAppTheme.borderSubtle),
                bottom: BorderSide(color: MetroAppTheme.borderSubtle),
              )
            : Border.all(color: MetroAppTheme.borderSubtle),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Slab #${slab.id}',
                style: MetroAppTheme.monoStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: hasEviction
                      ? MetroAppTheme.statusError
                      : MetroAppTheme.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                '${slab.chunkSize} B',
                style: MetroAppTheme.monoStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: MetroAppTheme.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Text(
                '利用率',
                style: TextStyle(
                  fontSize: 11,
                  color: MetroAppTheme.textSecondary,
                ),
              ),
              const Spacer(),
              Text(
                '${usage.toStringAsFixed(1)}%',
                style: MetroAppTheme.monoStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: hasEviction
                      ? MetroAppTheme.statusError
                      : MetroAppTheme.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          MetroProgressBar(
            value: (usage / 100.0).clamp(0.0, 1.0),
            color: accentColor,
            backgroundColor: MetroAppTheme.surfaceElevated,
            height: 6,
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _TinyMetric(
                label: '块使用',
                value: '${slab.usedChunks}/${slab.totalChunks}',
              ),
              _TinyMetric(label: '页数', value: '${slab.totalPages}'),
              _TinyMetric(label: '条目', value: '${slab.itemsNumber}'),
              _TinyMetric(
                label: '淘汰',
                value: '${slab.evicted}',
                highlight: slab.evicted > 0,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TinyMetric extends StatelessWidget {
  const _TinyMetric({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 10, color: MetroAppTheme.textMuted),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: MetroAppTheme.monoStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: highlight
                ? MetroAppTheme.statusError
                : MetroAppTheme.textPrimary,
          ),
        ),
      ],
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
        color: MetroAppTheme.textSecondary,
      ),
    );
  }
}
