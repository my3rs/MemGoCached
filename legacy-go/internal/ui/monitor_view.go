package ui

import (
	"fmt"
	"time"

	myui "github.com/egoist/mygo/ui"
	"github.com/egoist/mygo/ui/chart"
)

func (a *App) startMonitorLoop() {
	a.stopMonitorLoop()
	stopCh := make(chan struct{})
	a.monitorStopCh = stopCh

	go func() {
		ticker := time.NewTicker(2 * time.Second)
		defer ticker.Stop()
		for {
			select {
			case <-stopCh:
				return
			case <-ticker.C:
				a.updateUI(func() {
					if a.connected && a.autoRefresh && a.activeView == ViewMonitor {
						a.refreshMonitorOnce()
					}
				})
			}
		}
	}()
}

func (a *App) stopMonitorLoop() {
	if a.monitorStopCh != nil {
		close(a.monitorStopCh)
		a.monitorStopCh = nil
	}
}

func (a *App) refreshMonitorOnce() {
	if !a.connected || a.client == nil {
		return
	}
	client := a.client
	go func() {
		st, err := client.Stats()
		now := time.Now()
		a.updateUI(func() {
			if err != nil {
				a.setStatus("获取监控统计失败: "+err.Error(), true)
				return
			}
			var getQPS, setQPS float64
			if a.hasStats {
				dt := now.Sub(a.prevStatsAt).Seconds()
				if dt > 0 {
					if st.CmdGet >= a.prevStats.CmdGet {
						getQPS = float64(st.CmdGet-a.prevStats.CmdGet) / dt
					}
					if st.CmdSet >= a.prevStats.CmdSet {
						setQPS = float64(st.CmdSet-a.prevStats.CmdSet) / dt
					}
				}
			}
			a.prevStats = st
			a.prevStatsAt = now
			a.stats = st
			a.hasStats = true

			a.samples = append(a.samples, StatSample{
				At:       now,
				GetQPS:   getQPS,
				SetQPS:   setQPS,
				HitRatio: st.HitRatio(),
			})
			if len(a.samples) > 60 {
				a.samples = a.samples[len(a.samples)-60:]
			}
		})
	}()
}

func (a *App) renderMonitorView(c *myui.Context) {
	if !a.connected {
		a.renderEmptyConnectState(c, "未连接到 Memcached", "连接后可实时监控命中率、内存占用与 QPS 趋势。")
		return
	}

	myui.Column(c).Fill().Children(func() {
		// 顶部紧贴边界的水平指标汇总带（系统资源监视器风格，无网页卡片）
		a.renderMetricStrip(c)
		myui.Divider(c)

		// 下方平铺两张实时折线图
		myui.Row(c).Grow(1).FillWidth().Children(func() {
			a.renderQPSChart(c)
			myui.Divider(c)
			a.renderHitRatioChart(c)
		})
	})
}

func (a *App) renderMetricStrip(c *myui.Context) {
	t := c.Theme()
	st := a.stats
	memPct := st.MemoryUsagePercent()

	myui.Row(c).Background(t.Surface).Children(func() {
		// 1. 命中率
		myui.Column(c).Grow(1).Padding(10, 14).Gap(4).Children(func() {
			myui.Row(c).Children(func() {
				myui.Text(c, "缓存命中率").FontSize(11).TextColor(t.TextMuted)
				myui.Spacer(c)
				myui.Text(c, fmt.Sprintf("%.1f%%", st.HitRatio())).FontSize(15).Bold().TextColor(t.Accent)
			})
			myui.Meter(c, st.HitRatio(), 0, 100, &myui.MeterLevels{
				Warning: 60, Critical: 30, NormalColor: t.Accent,
			}).Label("缓存命中率")
			myui.Text(c, fmt.Sprintf("Hits %d / Misses %d", st.GetHits, st.GetMisses)).FontSize(10).TextColor(t.TextMuted)
		})
		myui.Divider(c)

		// 2. 内存占用
		myui.Column(c).Grow(1).Padding(10, 14).Gap(4).Children(func() {
			myui.Row(c).Children(func() {
				myui.Text(c, "内存占用").FontSize(11).TextColor(t.TextMuted)
				myui.Spacer(c)
				myui.Text(c, fmt.Sprintf("%.2f MB", float64(st.Bytes)/(1024*1024))).FontSize(15).Bold()
			})
			myui.Meter(c, memPct, 0, 100, &myui.MeterLevels{Warning: 75, Critical: 90}).Label("内存占用")
			myui.Text(c, fmt.Sprintf("上限 %.0f MB (%.1f%%)", float64(st.LimitMaxBytes)/(1024*1024), memPct)).FontSize(10).TextColor(t.TextMuted)
		})
		myui.Divider(c)

		// 3. 条目与连接
		myui.Column(c).Grow(1).Padding(10, 14).Gap(4).Children(func() {
			myui.Row(c).Children(func() {
				myui.Text(c, "当前条目").FontSize(11).TextColor(t.TextMuted)
				myui.Spacer(c)
				myui.Text(c, fmt.Sprintf("%d", st.CurrItems)).FontSize(15).Bold()
			})
			myui.Text(c, fmt.Sprintf("累计 %d 条  ·  连接数 %d", st.TotalItems, st.CurrConnections)).FontSize(11).TextColor(t.TextMuted)
			myui.Text(c, fmt.Sprintf("运行时间 %ds", st.Uptime)).FontSize(10).TextColor(t.TextMuted)
		})
		myui.Divider(c)

		// 4. 驱逐与回收
		evictColor := t.Text
		if st.Evictions > 0 {
			evictColor = t.Danger
		}
		myui.Column(c).Grow(1).Padding(10, 14).Gap(4).Children(func() {
			myui.Row(c).Children(func() {
				myui.Text(c, "驱逐 (Evictions)").FontSize(11).TextColor(t.TextMuted)
				myui.Spacer(c)
				myui.Text(c, fmt.Sprintf("%d", st.Evictions)).FontSize(15).Bold().TextColor(evictColor)
			})
			myui.Text(c, fmt.Sprintf("过期回收 %d 次", st.Reclaimed)).FontSize(11).TextColor(t.TextMuted)
			myui.Text(c, fmt.Sprintf("GET %d  ·  SET %d", st.CmdGet, st.CmdSet)).FontSize(10).TextColor(t.TextMuted)
		})
	})
}

func (a *App) renderQPSChart(c *myui.Context) {
	t := c.Theme()
	myui.Column(c).Grow(1).FillHeight().Padding(14).Gap(10).Children(func() {
		myui.Row(c).Gap(10).Children(func() {
			myui.Text(c, "实时 QPS 趋势（每秒请求数）").FontSize(12).Bold()
			myui.Spacer(c)
			myui.Text(c, "● GET").FontSize(11).TextColor(t.Accent)
			myui.Text(c, "● SET").FontSize(11).TextColor(t.Success)
		})

		if len(a.samples) < 2 {
			myui.Column(c).Grow(1).Center().Children(func() {
				myui.Text(c, "等待第 2 次采样以绘制曲线...").FontSize(12).TextColor(t.TextMuted)
			})
			return
		}

		maxVal := 10.0
		for _, s := range a.samples {
			if s.GetQPS > maxVal {
				maxVal = s.GetQPS
			}
			if s.SetQPS > maxVal {
				maxVal = s.SetQPS
			}
		}

		yScale := chart.NewLinear(0, maxVal*1.15).Nice(4)
		yTicks := yScale.Ticks(4)
		xTicks := buildSampleTimeTicks(a.samples)

		xs := make([]float32, len(a.samples))
		getYs := make([]float32, len(a.samples))
		setYs := make([]float32, len(a.samples))
		denom := float32(len(a.samples) - 1)
		for i, s := range a.samples {
			xs[i] = float32(i) / denom
			getYs[i] = yScale.At(s.GetQPS)
			setYs[i] = yScale.At(s.SetQPS)
		}

		chart.Plot(c, chart.Axes{Left: yTicks, Bottom: xTicks}, func(area myui.Element) {
			area.Draw(func(p *myui.Painter, r myui.Rect) {
				for _, tick := range yTicks {
					y := chart.Y(r, tick.At)
					p.Line(r.X, y, r.X+r.W, y, 1, t.Border)
				}
				p.FillPath(chart.Area(r, xs, nil, getYs, chart.CurveMonotone), t.Accent.Alpha(0.12))
				p.StrokePath(chart.Line(r, xs, getYs, chart.CurveMonotone), 2, t.Accent)
				p.StrokePath(chart.Line(r, xs, setYs, chart.CurveMonotone), 2, t.Success)
			})
		}).Grow(1).Gap(6)
	})
}

func (a *App) renderHitRatioChart(c *myui.Context) {
	t := c.Theme()
	myui.Column(c).Grow(1).FillHeight().Padding(14).Gap(10).Children(func() {
		myui.Row(c).Gap(10).Children(func() {
			myui.Text(c, "缓存命中率趋势 (%)").FontSize(12).Bold()
			myui.Spacer(c)
			myui.Text(c, fmt.Sprintf("当前 %.1f%%", a.stats.HitRatio())).FontSize(11).TextColor(t.TextMuted)
		})

		if len(a.samples) < 2 {
			myui.Column(c).Grow(1).Center().Children(func() {
				myui.Text(c, "等待第 2 次采样以绘制曲线...").FontSize(12).TextColor(t.TextMuted)
			})
			return
		}

		yScale := chart.NewLinear(0, 100)
		yTicks := []chart.Tick{
			{At: 0, Value: 0, Label: "0%"},
			{At: 0.5, Value: 50, Label: "50%"},
			{At: 1, Value: 100, Label: "100%"},
		}
		xTicks := buildSampleTimeTicks(a.samples)

		xs := make([]float32, len(a.samples))
		ys := make([]float32, len(a.samples))
		denom := float32(len(a.samples) - 1)
		for i, s := range a.samples {
			xs[i] = float32(i) / denom
			ys[i] = yScale.At(s.HitRatio)
		}

		chart.Plot(c, chart.Axes{Left: yTicks, Bottom: xTicks}, func(area myui.Element) {
			area.Draw(func(p *myui.Painter, r myui.Rect) {
				for _, tick := range yTicks {
					y := chart.Y(r, tick.At)
					p.Line(r.X, y, r.X+r.W, y, 1, t.Border)
				}
				p.FillPath(chart.Area(r, xs, nil, ys, chart.CurveMonotone), t.Warning.Alpha(0.14))
				p.StrokePath(chart.Line(r, xs, ys, chart.CurveMonotone), 2, t.Warning)
			})
		}).Grow(1).Gap(6)
	})
}

func buildSampleTimeTicks(samples []StatSample) []chart.Tick {
	n := len(samples)
	if n == 0 {
		return nil
	}
	if n == 1 {
		return []chart.Tick{{At: 0, Label: samples[0].At.Format("15:04:05")}}
	}
	mid := n / 2
	return []chart.Tick{
		{At: 0, Label: samples[0].At.Format("15:04:05")},
		{At: 0.5, Label: samples[mid].At.Format("15:04:05")},
		{At: 1, Label: samples[n-1].At.Format("15:04:05")},
	}
}
