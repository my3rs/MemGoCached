package ui

import (
	"fmt"
	"strconv"
	"strings"
	"time"

	myui "github.com/egoist/mygo/ui"

	"memgocached/internal/config"
)

func (a *App) openConnManager() {
	if active, ok := a.store.Active(); ok {
		a.loadConnForm(active, active.ID)
	} else {
		a.loadConnForm(config.Connection{Host: "127.0.0.1", Port: 11211, TimeoutSec: 5, Tag: "教学"}, "")
	}
	a.connMgrOpen = true
}

func (a *App) loadConnForm(conn config.Connection, editingID string) {
	a.connEditingID = editingID
	a.connNameInput = conn.Name
	a.connHostInput = conn.Host
	if conn.Port <= 0 {
		conn.Port = 11211
	}
	a.connPortInput = strconv.Itoa(conn.Port)
	a.connTagInput = conn.Tag
}

func (a *App) renderConnManagerModal(c *myui.Context) {
	t := c.Theme()

	myui.Modal(c, &a.connMgrOpen, func() {
		myui.Column(c).Width(640).Gap(12).Children(func() {
			myui.Row(c).Children(func() {
				myui.Icon(c, iconDatabase).TextColor(t.Accent)
				myui.Text(c, "连接配置管理").FontSize(15).Bold()
				myui.Spacer(c)
				if myui.Button(c, "").Children(func() {
					myui.Icon(c, iconPlus)
					myui.Text(c, "新建连接").SingleLine()
				}).Clicked() {
					a.loadConnForm(config.Connection{
						Name:       "新 Memcached 实例",
						Host:       "127.0.0.1",
						Port:       11211,
						TimeoutSec: 5,
						Tag:        "教学",
					}, "")
				}
			})

			myui.Divider(c)

			myui.Row(c).Height(270).Gap(14).Children(func() {
				// 左侧：已有连接列表
				myui.Column(c).Width(230).FillHeight().Background(t.Background).Radius(8).Padding(8).Gap(6).Children(func() {
					myui.Text(c, fmt.Sprintf("已保存 (%d)", len(a.store.Connections))).FontSize(11).Bold().TextColor(t.TextMuted)
					myui.Scroll(c.Key("conn-mgr-list")).Grow(1).Children(func() {
						myui.Column(c).Gap(4).Children(func() {
							for _, conn := range a.store.Connections {
								selected := conn.ID == a.connEditingID
								item := myui.Column(c.Key("mgr-c-"+conn.ID)).Padding(8, 10).Radius(6).Gap(2)
								if selected {
									item.Background(t.Accent)
								} else {
									item.Background(t.Surface).Border(1, t.Border)
								}
								item.Children(func() {
									n := myui.Text(c, conn.Name).FontSize(12).Bold().SingleLine()
									addr := myui.Text(c, conn.Addr()).FontSize(11).SingleLine()
									if selected {
										n.TextColor(t.AccentText)
										addr.TextColor(t.AccentText)
									} else {
										addr.TextColor(t.TextMuted)
									}
								})
								if item.Clicked() {
									a.loadConnForm(conn, conn.ID)
								}
							}
						})
					})
				})

				// 右侧：连接表单编辑区
				myui.Column(c).Grow(1).FillHeight().Gap(10).Children(func() {
					formTitle := "新增连接"
					if a.connEditingID != "" {
						formTitle = "编辑连接"
					}
					myui.Text(c, formTitle).FontSize(13).Bold()

					myui.Column(c).Gap(4).Children(func() {
						myui.Text(c, "连接名称").FontSize(11).TextColor(t.TextMuted)
						myui.TextInput(c, &a.connNameInput).Placeholder("例如：机房本机 Memcached")
					})

					myui.Row(c).Gap(8).Children(func() {
						myui.Column(c).Grow(1).Gap(4).Children(func() {
							myui.Text(c, "主机地址 (Host)").FontSize(11).TextColor(t.TextMuted)
							myui.TextInput(c, &a.connHostInput).Placeholder("127.0.0.1")
						})
						myui.Column(c).Width(95).Gap(4).Children(func() {
							myui.Text(c, "端口 (Port)").FontSize(11).TextColor(t.TextMuted)
							myui.TextInput(c, &a.connPortInput).Placeholder("11211")
						})
					})

					myui.Column(c).Gap(4).Children(func() {
						myui.Text(c, "环境标签（可选）").FontSize(11).TextColor(t.TextMuted)
						myui.TextInput(c, &a.connTagInput).Placeholder("例如：教学本机 / 演示服务器")
					})

					myui.Spacer(c)

					myui.Row(c).Gap(8).Children(func() {
						if a.connEditingID != "" && len(a.store.Connections) > 1 {
							if myui.Button(c, "").Children(func() {
								myui.Icon(c, iconTrash).TextColor(t.Danger)
								myui.Text(c, "删除").TextColor(t.Danger).SingleLine()
							}).Clicked() {
								wasActive := a.store.ActiveID == a.connEditingID
								a.store.Delete(a.connEditingID)
								_ = a.store.Save()
								if wasActive {
									a.Disconnect()
								}
								if next, ok := a.store.Active(); ok {
									a.loadConnForm(next, next.ID)
								}
							}
						}
						myui.Spacer(c)
						if myui.Button(c, "关闭").Clicked() {
							a.connMgrOpen = false
						}
						if myui.PrimaryButton(c, "保存并选中").Clicked() {
							a.saveConnFromModal()
						}
					})
				})
			})
		})
	})
}

func (a *App) saveConnFromModal() {
	host := strings.TrimSpace(a.connHostInput)
	if host == "" {
		host = "127.0.0.1"
	}
	port, err := strconv.Atoi(strings.TrimSpace(a.connPortInput))
	if err != nil || port <= 0 {
		port = 11211
	}
	name := strings.TrimSpace(a.connNameInput)
	if name == "" {
		name = fmt.Sprintf("%s:%d", host, port)
	}
	id := a.connEditingID
	if id == "" {
		id = fmt.Sprintf("conn-%d", time.Now().UnixNano())
	}

	a.store.Upsert(config.Connection{
		ID:         id,
		Name:       name,
		Host:       host,
		Port:       port,
		TimeoutSec: 5,
		Tag:        strings.TrimSpace(a.connTagInput),
	})
	a.store.ActiveID = id
	if err := a.store.Save(); err != nil {
		a.setStatus("保存配置失败: "+err.Error(), true)
	} else {
		a.setStatus("连接配置已保存: "+name, false)
	}
	a.connMgrOpen = false
}
