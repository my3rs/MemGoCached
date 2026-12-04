package ui

import (
	"fmt"
	"strings"

	myui "github.com/egoist/mygo/ui"
)

func (a *App) renderCLIView(c *myui.Context) {
	if !a.connected {
		a.renderEmptyConnectState(c, "未连接到 Memcached", "连接后可在此发送原始文本协议命令，无需额外安装 telnet。")
		return
	}

	myui.Split(c.Key("cli-main-split"), &a.cliHistWidth,
		func() { a.renderCLITerminalPane(c) },
		func() { a.renderCLIHistoryPane(c) },
	).SplitSecond().SplitReset(230).Fill()
}

func (a *App) renderCLITerminalPane(c *myui.Context) {
	t := c.Theme()

	myui.Column(c).Fill().Background(t.Background).Children(func() {
		// 顶部原生快捷命令条（无框 Toolbar）
		myui.Row(c).Padding(4, 10).Background(t.Surface).Children(func() {
			myui.Toolbar(c, func() {
				presets := []string{
					"version",
					"stats",
					"stats slabs",
					"stats items",
					"stats settings",
					"lru_crawler metadump all",
				}
				for _, cmd := range presets {
					if myui.Button(c, cmd).Clicked() {
						a.cliInput = cmd
						a.execCLI(cmd)
					}
				}
				myui.Spacer(c)
				if myui.Button(c, "清屏").Clicked() {
					a.cliOutput = ""
				}
			}).Label("快捷命令").Grow(1)
		})
		myui.Divider(c)

		// 中间平铺响应区
		myui.Column(c).Grow(1).Padding(8, 10).Children(func() {
			out := a.cliOutput
			if out == "" {
				out = "在下方输入 Memcached 文本协议命令（如 get student:1001、stats、version）按回车执行..."
			}
			myui.TextArea(c.Key("cli-output"), &out).Grow(1).ReadOnly(true)
		})
		myui.Divider(c)

		// 底部紧贴命令行输入栏
		myui.Row(c).Padding(6, 10).Gap(8).Background(t.Surface).Children(func() {
			myui.Text(c, ">").FontSize(14).Bold().TextColor(t.Accent)
			if myui.TextInput(c, &a.cliInput).Placeholder("输入原始协议命令...").Grow(1).Submitted() {
				a.execCLI(a.cliInput)
			}
			if myui.PrimaryButton(c, "执行").Clicked() {
				a.execCLI(a.cliInput)
			}
		})
	})
}

func (a *App) renderCLIHistoryPane(c *myui.Context) {
	t := c.Theme()

	myui.Column(c).Fill().Background(t.Surface).Children(func() {
		myui.Row(c).Padding(7, 10).Children(func() {
			myui.Text(c, "历史命令").FontSize(11).Bold().TextColor(t.TextMuted)
			myui.Spacer(c)
			myui.Text(c, fmt.Sprint(len(a.cliHistory))).FontSize(11).TextColor(t.TextMuted)
		})
		myui.Divider(c)

		myui.Scroll(c.Key("cli-hist")).Grow(1).Padding(4).Children(func() {
			if len(a.cliHistory) == 0 {
				myui.Column(c).Padding(12).Center().Children(func() {
					myui.Text(c, "暂无历史").FontSize(11).TextColor(t.TextMuted)
				})
				return
			}
			myui.Column(c).Gap(2).Children(func() {
				for i := len(a.cliHistory) - 1; i >= 0; i-- {
					cmd := a.cliHistory[i]
					row := myui.Row(c.Key(fmt.Sprintf("hist-%d", i))).Padding(5, 8).Radius(4).Children(func() {
						myui.Text(c, cmd).FontSize(11).SingleLine().Grow(1)
					})
					if row.Clicked() {
						a.cliInput = cmd
					}
				}
			})
		})
	})
}

func (a *App) execCLI(raw string) {
	cmd := strings.TrimSpace(raw)
	if cmd == "" || !a.connected || a.client == nil {
		return
	}
	client := a.client
	a.cliHistory = append(a.cliHistory, cmd)
	if len(a.cliHistory) > 30 {
		a.cliHistory = a.cliHistory[len(a.cliHistory)-30:]
	}

	go func() {
		resp, err := client.RawCommand(cmd)
		a.updateUI(func() {
			var block string
			if err != nil {
				block = fmt.Sprintf("> %s\n[错误] %s\n\n", cmd, err.Error())
				a.setStatus("命令执行失败: "+err.Error(), true)
			} else {
				block = fmt.Sprintf("> %s\n%s\n\n", cmd, resp)
				a.setStatus("命令完成: "+cmd, false)
			}
			a.cliOutput = block + a.cliOutput
		})
	}()
}
