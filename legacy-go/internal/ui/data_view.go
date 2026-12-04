package ui

import (
	"bytes"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"strconv"
	"strings"
	"time"

	myui "github.com/egoist/mygo/ui"

	"memgocached/internal/memcached"
)

func (a *App) refreshKeys() {
	if !a.connected || a.client == nil {
		return
	}
	client := a.client
	a.loadingKeys = true
	go func() {
		keys, mode, err := client.ListKeys(500)
		a.updateUI(func() {
			a.loadingKeys = false
			if err != nil {
				a.setStatus("获取 Key 列表失败: "+err.Error(), true)
				return
			}
			a.keys = keys
			a.keysMode = mode
			a.syncSelectedRow()
			a.setStatus(fmt.Sprintf("已加载 %d 个 Key", len(keys)), false)
		})
	}()
}

func (a *App) filteredKeys() []memcached.KeyMeta {
	filter := strings.ToLower(strings.TrimSpace(a.keyFilter))
	if filter == "" {
		return a.keys
	}
	out := make([]memcached.KeyMeta, 0, len(a.keys))
	for _, k := range a.keys {
		if strings.Contains(strings.ToLower(k.Key), filter) {
			out = append(out, k)
		}
	}
	return out
}

func (a *App) syncSelectedRow() {
	filtered := a.filteredKeys()
	a.keySelectedRow = -1
	for i, k := range filtered {
		if k.Key == a.selectedKey {
			a.keySelectedRow = i
			return
		}
	}
}

func (a *App) selectKey(key string) {
	if !a.connected || a.client == nil {
		return
	}
	client := a.client
	a.selectedKey = key
	a.syncSelectedRow()
	go func() {
		item, err := client.Gets(key)
		a.updateUI(func() {
			if err != nil {
				a.setStatus("读取 Key 失败: "+err.Error(), true)
				return
			}
			a.selectedItem = item
			a.editorValue = string(item.Value)
			a.editorFlags = strconv.FormatUint(uint64(item.Flags), 10)
			if !item.Exists {
				a.setStatus(fmt.Sprintf("Key %q 不存在或已过期", key), true)
			}
		})
	}()
}

func (a *App) renderDataView(c *myui.Context) {
	t := c.Theme()
	if !a.connected {
		a.renderEmptyConnectState(c, "未连接到 Memcached", "点击工具栏中的“连接”按钮，或在左侧边栏选择连接实例。")
		return
	}

	myui.Split(c.Key("data-main-split"), &a.keyPaneWidth,
		func() { a.renderKeyListPane(c) },
		func() { a.renderKVEditorPane(c) },
	).SplitReset(320).Fill()

	// flush_all 二次确认弹窗
	myui.Modal(c, &a.flushConfirm, func() {
		myui.Column(c).Width(350).Gap(12).Children(func() {
			myui.Text(c, "确认清空全部缓存 (flush_all)？").FontSize(14).Bold().TextColor(t.Danger)
			myui.Text(c, "该操作会立即使当前 Memcached 实例中的所有 Key 失效。").FontSize(12).TextColor(t.TextMuted)
			myui.Row(c).Gap(8).Justify(myui.End).Children(func() {
				if myui.Button(c, "取消").Clicked() {
					a.flushConfirm = false
				}
				if myui.PrimaryButton(c, "确认清空").Clicked() {
					a.flushConfirm = false
					a.execFlushAll()
				}
			})
		})
	})
}

func (a *App) renderEmptyConnectState(c *myui.Context, title, desc string) {
	t := c.Theme()
	myui.Column(c).Fill().Center().Gap(8).Children(func() {
		myui.Icon(c, iconDatabase).FontSize(32).TextColor(t.TextMuted)
		myui.Text(c, title).FontSize(15).Bold()
		myui.Text(c, desc).FontSize(12).TextColor(t.TextMuted)
		myui.Row(c).Margin(6, 0, 0, 0).Gap(8).Children(func() {
			if myui.PrimaryButton(c, "连接当前实例").Clicked() {
				a.ConnectActive()
			}
			if myui.Button(c, "管理连接...").Clicked() {
				a.openConnManager()
			}
		})
	})
}

func (a *App) renderKeyListPane(c *myui.Context) {
	t := c.Theme()
	now := time.Now()
	filtered := a.filteredKeys()

	myui.Column(c).Fill().Background(t.Background).Children(func() {
		if len(filtered) == 0 {
			myui.Column(c).Fill().Center().Padding(16).Gap(6).Children(func() {
				myui.Text(c, "暂无 Key").FontSize(13).Bold().TextColor(t.TextMuted)
				myui.Text(c, "点击工具栏“新建 Key”写入数据").FontSize(11).TextColor(t.TextMuted)
			})
			return
		}

		a.keyTableState.Selected = &a.keySelectedRow
		cols := []myui.TableColumn{
			{Title: "Key"},
			{Title: "大小", Width: 64, Align: myui.End},
			{Title: "TTL", Width: 72, Align: myui.End},
		}
		prevRow := a.keySelectedRow
		myui.Table(c.Key("key-list-table"), &a.keyTableState, cols, len(filtered), func(row, col int) {
			meta := filtered[row]
			switch col {
			case 0:
				myui.Text(c, meta.Key).FontSize(12).SingleLine()
			case 1:
				myui.Text(c, fmt.Sprintf("%d B", meta.Size)).FontSize(11).TextColor(t.TextMuted).SingleLine()
			case 2:
				myui.Text(c, meta.TTLText(now)).FontSize(11).TextColor(t.TextMuted).SingleLine()
			}
		}).Fill()

		if a.keySelectedRow != prevRow && a.keySelectedRow >= 0 && a.keySelectedRow < len(filtered) {
			a.selectKey(filtered[a.keySelectedRow].Key)
		}
	})
}

func (a *App) renderKVEditorPane(c *myui.Context) {
	t := c.Theme()

	if a.selectedKey == "" || !a.selectedItem.Exists {
		myui.Column(c).Fill().Center().Padding(24).Gap(6).Children(func() {
			myui.Text(c, "未选择 Key").FontSize(14).Bold().TextColor(t.TextMuted)
			myui.Text(c, "在左侧列表中选择一条记录查看或编辑内容").FontSize(12).TextColor(t.TextMuted)
		})
		return
	}

	myui.Column(c).Fill().Background(t.Background).Children(func() {
		// 顶部紧贴属性头栏（无卡片外框）
		myui.Row(c).Padding(6, 10).Gap(10).Background(t.Surface).Children(func() {
			myui.Text(c, a.selectedItem.Key).FontSize(13).Bold().SingleLine()
			myui.Text(c, fmt.Sprintf("%d B  ·  Flags %d  ·  CAS %d",
				a.selectedItem.Size, a.selectedItem.Flags, a.selectedItem.CAS)).
				FontSize(11).TextColor(t.TextMuted).SingleLine()
			myui.Spacer(c)
			myui.Segmented(c, &a.valueFormatIdx, "文本", "JSON", "Hex").Label("格式")
			myui.Toolbar(c, func() {
				if myui.Button(c, "").Tooltip("重新读取").Label("重载").Children(func() {
					myui.Icon(c, iconRefresh)
				}).Clicked() {
					a.selectKey(a.selectedKey)
				}
				if myui.Button(c, "").Tooltip("删除 Key").Label("删除").Children(func() {
					myui.Icon(c, iconTrash).TextColor(t.Danger)
				}).Clicked() {
					a.execDelete(a.selectedKey)
				}
			}).Label("记录操作")
		})
		myui.Divider(c)

		// 中间平铺编辑/查看区
		myui.Column(c).Grow(1).Padding(8, 10).Children(func() {
			if a.valueFormatIdx == 0 {
				myui.TextArea(c.Key("kv-editor-text"), &a.editorValue).Grow(1)
			} else {
				mode := "json"
				if a.valueFormatIdx == 2 {
					mode = "hex"
				}
				preview := formatValuePreview(a.selectedItem.Value, mode)
				myui.TextArea(c.Key("kv-preview-"+mode), &preview).Grow(1).ReadOnly(true)
			}
		})
		myui.Divider(c)

		// 底部紧贴原生操作栏
		myui.Row(c).Padding(6, 10).Gap(8).Background(t.Surface).Children(func() {
			myui.Text(c, "Flags:").FontSize(11).TextColor(t.TextMuted)
			myui.TextInput(c, &a.editorFlags).Width(56)

			myui.Text(c, "TTL(s):").FontSize(11).TextColor(t.TextMuted)
			myui.TextInput(c, &a.editorTTL).Width(68)

			if myui.PrimaryButton(c, "保存 (set)").Clicked() {
				a.execSaveSelected()
			}
			if myui.Button(c, "续期 (touch)").Clicked() {
				a.execTouch()
			}

			myui.Spacer(c)

			myui.Text(c, "步长:").FontSize(11).TextColor(t.TextMuted)
			myui.TextInput(c, &a.deltaInput).Width(50)
			if myui.Button(c, "incr").Clicked() {
				a.execCounter("incr")
			}
			if myui.Button(c, "decr").Clicked() {
				a.execCounter("decr")
			}
		})
	})
}

func (a *App) openCreateKeyModal() {
	a.createOp = "set"
	a.createKey = ""
	a.createValue = ""
	a.createFlags = "0"
	a.createTTL = "300"
	a.createModalOpen = true
}

func (a *App) renderCreateKeyModal(c *myui.Context) {
	t := c.Theme()
	myui.Modal(c, &a.createModalOpen, func() {
		myui.Column(c).Width(460).Gap(10).Children(func() {
			myui.Text(c, "新建 / 写入 Key").FontSize(14).Bold()
			myui.Divider(c)

			myui.Row(c).Gap(8).Children(func() {
				myui.Column(c).Width(100).Gap(4).Children(func() {
					myui.Text(c, "命令").FontSize(11).TextColor(t.TextMuted)
					myui.Select(c, &a.createOp, []string{"set", "add", "replace"})
				})
				myui.Column(c).Grow(1).Gap(4).Children(func() {
					myui.Text(c, "Key").FontSize(11).TextColor(t.TextMuted)
					myui.TextInput(c, &a.createKey).AutoFocus().Placeholder("例如：student:1001")
				})
			})

			myui.Row(c).Gap(8).Children(func() {
				myui.Column(c).Grow(1).Gap(4).Children(func() {
					myui.Text(c, "Flags").FontSize(11).TextColor(t.TextMuted)
					myui.TextInput(c, &a.createFlags).Placeholder("0")
				})
				myui.Column(c).Grow(1).Gap(4).Children(func() {
					myui.Text(c, "TTL（秒，0 表示永不过期）").FontSize(11).TextColor(t.TextMuted)
					myui.TextInput(c, &a.createTTL).Placeholder("300")
				})
			})

			myui.Column(c).Gap(4).Children(func() {
				myui.Text(c, "Value").FontSize(11).TextColor(t.TextMuted)
				myui.TextArea(c, &a.createValue).Height(130).Placeholder("输入字符串、数字或 JSON...")
			})

			myui.Text(c, "add 仅在 Key 不存在时成功；replace 仅在 Key 存在时成功；set 总是覆盖写入。").
				FontSize(11).TextColor(t.TextMuted)

			myui.Row(c).Gap(8).Justify(myui.End).Children(func() {
				if myui.Button(c, "取消").Clicked() {
					a.createModalOpen = false
				}
				if myui.PrimaryButton(c, "写入").Clicked() {
					a.execCreateStore()
				}
			})
		})
	})
}

func (a *App) execCreateStore() {
	if !a.connected || a.client == nil {
		return
	}
	key := strings.TrimSpace(a.createKey)
	if key == "" {
		a.setStatus("Key 不能为空", true)
		return
	}
	flags, _ := strconv.ParseUint(strings.TrimSpace(a.createFlags), 10, 32)
	ttl, _ := strconv.ParseInt(strings.TrimSpace(a.createTTL), 10, 64)
	op := a.createOp
	val := []byte(a.createValue)
	client := a.client
	a.createModalOpen = false

	go func() {
		resp, err := client.Store(op, key, val, uint32(flags), ttl)
		a.updateUI(func() {
			if err != nil {
				a.setStatus("写入失败: "+err.Error(), true)
				return
			}
			a.setStatus(fmt.Sprintf("%s %s -> %s", op, key, resp), resp != "STORED")
			a.refreshKeys()
			if resp == "STORED" {
				a.selectKey(key)
			}
		})
	}()
}

func (a *App) execSaveSelected() {
	if !a.connected || a.client == nil || a.selectedKey == "" {
		return
	}
	flags, _ := strconv.ParseUint(strings.TrimSpace(a.editorFlags), 10, 32)
	ttl, _ := strconv.ParseInt(strings.TrimSpace(a.editorTTL), 10, 64)
	key := a.selectedKey
	val := []byte(a.editorValue)
	client := a.client

	go func() {
		resp, err := client.Store("set", key, val, uint32(flags), ttl)
		a.updateUI(func() {
			if err != nil {
				a.setStatus("保存失败: "+err.Error(), true)
				return
			}
			a.setStatus(fmt.Sprintf("set %s -> %s", key, resp), resp != "STORED")
			a.refreshKeys()
			a.selectKey(key)
		})
	}()
}

func (a *App) execDelete(key string) {
	if !a.connected || a.client == nil || key == "" {
		return
	}
	client := a.client
	go func() {
		resp, err := client.Delete(key)
		a.updateUI(func() {
			if err != nil {
				a.setStatus("删除失败: "+err.Error(), true)
				return
			}
			a.setStatus(fmt.Sprintf("delete %s -> %s", key, resp), false)
			a.selectedKey = ""
			a.selectedItem = memcached.Item{}
			a.keySelectedRow = -1
			a.refreshKeys()
		})
	}()
}

func (a *App) execTouch() {
	if !a.connected || a.client == nil || a.selectedKey == "" {
		return
	}
	ttl, _ := strconv.ParseInt(strings.TrimSpace(a.editorTTL), 10, 64)
	key := a.selectedKey
	client := a.client
	go func() {
		resp, err := client.Touch(key, ttl)
		a.updateUI(func() {
			if err != nil {
				a.setStatus("touch 失败: "+err.Error(), true)
				return
			}
			a.setStatus(fmt.Sprintf("touch %s %d -> %s", key, ttl, resp), false)
			a.refreshKeys()
		})
	}()
}

func (a *App) execCounter(op string) {
	if !a.connected || a.client == nil || a.selectedKey == "" {
		return
	}
	delta, err := strconv.ParseUint(strings.TrimSpace(a.deltaInput), 10, 64)
	if err != nil || delta == 0 {
		delta = 1
	}
	key := a.selectedKey
	client := a.client
	go func() {
		var resp string
		var callErr error
		if op == "incr" {
			resp, callErr = client.Incr(key, delta)
		} else {
			resp, callErr = client.Decr(key, delta)
		}
		a.updateUI(func() {
			if callErr != nil {
				a.setStatus(op+" 失败: "+callErr.Error(), true)
				return
			}
			a.setStatus(fmt.Sprintf("%s %s %d -> %s", op, key, delta, resp), false)
			a.selectKey(key)
		})
	}()
}

func (a *App) execFlushAll() {
	if !a.connected || a.client == nil {
		return
	}
	client := a.client
	go func() {
		resp, err := client.FlushAll()
		a.updateUI(func() {
			if err != nil {
				a.setStatus("flush_all 失败: "+err.Error(), true)
				return
			}
			a.setStatus("flush_all -> "+resp, false)
			a.selectedKey = ""
			a.selectedItem = memcached.Item{}
			a.keySelectedRow = -1
			a.refreshKeys()
			a.refreshSlabs()
		})
	}()
}

// formatValuePreview 按用户选择的格式渲染 Value 内容。
func formatValuePreview(raw []byte, mode string) string {
	switch mode {
	case "hex":
		return hex.Dump(raw)
	case "json":
		var buf bytes.Buffer
		if err := json.Indent(&buf, raw, "", "  "); err == nil {
			return buf.String()
		}
		return "[非合法 JSON，回退文本显示]\n" + string(raw)
	default:
		return string(raw)
	}
}
