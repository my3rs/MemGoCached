package ui

import (
	"fmt"

	myui "github.com/egoist/mygo/ui"
	"github.com/egoist/mygo/ui/chart"
)

func (a *App) refreshSlabs() {
	if !a.connected || a.client == nil {
		return
	}
	client := a.client
	go func() {
		slabs, err := client.Slabs()
		a.updateUI(func() {
			if err != nil {
				a.setStatus("获取 Slab 信息失败: "+err.Error(), true)
				return
			}
			a.slabs = slabs
		})
	}()
}

func (a *App) renderSlabView(c *myui.Context) {
	t := c.Theme()
	if !a.connected {
		a.renderEmptyConnectState(c, "未连接到 Memcached", "连接后可查看各 Slab Class 的 Chunk 分布与驱逐情况。")
		return
	}

	if len(a.slabs) == 0 {
		myui.Column(c).Fill().Center().Gap(6).Children(func() {
			myui.Text(c, "暂无已分配的 Slab").FontSize(14).Bold().TextColor(t.TextMuted)
			myui.Text(c, "请先在“数据浏览”中写入数据，再点击工具栏“刷新”。").FontSize(12).TextColor(t.TextMuted)
		})
		return
	}

	// 上下可拖拽分栏：上方柱状图，下方紧贴边界的原生数据表
	myui.SplitVertical(c.Key("slab-main-split"), &a.slabChartH,
		func() { a.renderSlabBarChart(c) },
		func() { a.renderSlabTable(c) },
	).SplitReset(240).Fill()
}

func (a *App) renderSlabBarChart(c *myui.Context) {
	t := c.Theme()
	labels := make([]string, len(a.slabs))
	values := make([]float64, len(a.slabs))
	maxVal := 1.0
	for i, sc := range a.slabs {
		labels[i] = fmt.Sprintf("#%d (%dB)", sc.ID, sc.ChunkSize)
		values[i] = float64(sc.UsedChunks)
		if values[i] > maxVal {
			maxVal = values[i]
		}
	}

	x := chart.NewBand(labels...).Padding(0.32, 0.16)
	y := chart.NewLinear(0, maxVal*1.2).Nice(4)
	yTicks := y.Ticks(4)

	myui.Column(c).Fill().Padding(12, 16).Gap(8).Children(func() {
		myui.Row(c).Gap(10).Children(func() {
			myui.Text(c, "各 Slab Class 已使用 Chunk 数量分布").FontSize(12).Bold()
			myui.Spacer(c)
			myui.Text(c, "■ 正常").FontSize(11).TextColor(t.Accent)
			myui.Text(c, "■ 发生驱逐").FontSize(11).TextColor(t.Danger)
		})
		chart.Plot(c, chart.Axes{Left: yTicks, Bottom: x.Ticks()}, func(area myui.Element) {
			area.Draw(func(p *myui.Painter, r myui.Rect) {
				for _, tick := range yTicks {
					py := chart.Y(r, tick.At)
					p.Line(r.X, py, r.X+r.W, py, 1, t.Border)
				}
			})
			for i, sc := range a.slabs {
				barColor := t.Accent
				if sc.Evicted > 0 {
					barColor = t.Danger
				}
				tip := fmt.Sprintf("Slab #%d | Chunk=%dB | 已用=%d/%d (%.1f%%) | 驱逐=%d",
					sc.ID, sc.ChunkSize, sc.UsedChunks, sc.TotalChunks, sc.UsagePercent(), sc.Evicted)
				chart.Rect(c, x.Band(i), y.Span(0, float64(sc.UsedChunks))).
					Radius(3).Background(barColor).Tooltip(tip)
			}
		}).Grow(1).Gap(6)
	})
}

func (a *App) renderSlabTable(c *myui.Context) {
	t := c.Theme()
	cols := []myui.TableColumn{
		{Title: "Class ID", Width: 86},
		{Title: "Chunk 大小", Width: 105, Align: myui.End},
		{Title: "内存页数", Width: 86, Align: myui.End},
		{Title: "已用 / 总 Chunk", Width: 145, Align: myui.End},
		{Title: "空间利用率"},
		{Title: "驱逐次数", Width: 100, Align: myui.End},
	}

	myui.Table(c.Key("slab-detail-table"), &a.slabTableState, cols, len(a.slabs), func(row, col int) {
		sc := a.slabs[row]
		switch col {
		case 0:
			myui.Text(c, fmt.Sprintf("Slab #%d", sc.ID)).FontSize(12).Bold().SingleLine()
		case 1:
			myui.Text(c, fmt.Sprintf("%d B", sc.ChunkSize)).FontSize(12).SingleLine()
		case 2:
			myui.Text(c, fmt.Sprintf("%d 页", sc.TotalPages)).FontSize(12).TextColor(t.TextMuted).SingleLine()
		case 3:
			myui.Text(c, fmt.Sprintf("%d / %d", sc.UsedChunks, sc.TotalChunks)).FontSize(12).SingleLine()
		case 4:
			pct := sc.UsagePercent()
			myui.Row(c).Gap(8).Children(func() {
				myui.Meter(c, pct, 0, 100, &myui.MeterLevels{Warning: 80, Critical: 95}).Grow(1)
				myui.Text(c, fmt.Sprintf("%.1f%%", pct)).Width(44).FontSize(11).TextColor(t.TextMuted).SingleLine()
			})
		case 5:
			if sc.Evicted > 0 {
				myui.Text(c, fmt.Sprintf("%d 次", sc.Evicted)).FontSize(12).Bold().TextColor(t.Danger).SingleLine()
			} else {
				myui.Text(c, "0").FontSize(12).TextColor(t.TextMuted).SingleLine()
			}
		}
	}).Fill()
}
