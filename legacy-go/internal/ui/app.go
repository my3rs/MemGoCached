package ui

import (
	"fmt"
	"strings"
	"sync"
	"time"

	"github.com/egoist/mygo"
	myui "github.com/egoist/mygo/ui"

	"memgocached/internal/config"
	"memgocached/internal/memcached"
)

// 侧边栏视图 ID 常量。
const (
	ViewData    = "view:data"
	ViewMonitor = "view:monitor"
	ViewSlabs   = "view:slabs"
	ViewCLI     = "view:cli"
)

// ThemeMode 控制外观模式（默认跟随操作系统）。
type ThemeMode int

const (
	ThemeSystem ThemeMode = iota
	ThemeLight
	ThemeDark
)

// StatSample 表示监控折线图的一个时间采样点。
type StatSample struct {
	At       time.Time
	GetQPS   float64
	SetQPS   float64
	HitRatio float64
}

// App 保存整个桌面应用的运行时状态。
type App struct {
	win   *mygo.Window
	store *config.Store

	// 原生布局与外观状态
	themeMode      ThemeMode
	sidebarWidth   float32
	sidebarSel     string
	activeView     string
	secWorkOpen    bool
	secConnOpen    bool
	keyPaneWidth   float32
	slabChartH     float32
	cliHistWidth   float32
	protoLogOpen   bool
	protoLogHeight float32
	protoLogTable  myui.ListState

	// 连接状态
	client        *memcached.Client
	connected     bool
	connecting    bool
	serverVersion string
	latency       time.Duration
	statusMsg     string
	statusIsErr   bool

	// 连接管理弹窗状态
	connMgrOpen   bool
	connEditingID string
	connNameInput string
	connHostInput string
	connPortInput string
	connTagInput  string

	// 协议透视日志
	protoLogMu sync.Mutex
	protoLogs  []memcached.LogEntry

	// 数据管理视图状态
	keys           []memcached.KeyMeta
	keysMode       string
	keyFilter      string
	keyTableState  myui.ListState
	keySelectedRow int
	selectedKey    string
	selectedItem   memcached.Item
	valueFormatIdx int // 0=文本, 1=JSON, 2=Hex
	editorValue    string
	editorFlags    string
	editorTTL      string
	deltaInput     string
	flushConfirm   bool
	loadingKeys    bool

	// 新建 Key 弹窗状态
	createModalOpen bool
	createOp        string
	createKey       string
	createValue     string
	createFlags     string
	createTTL       string

	// 监控与 Slab 视图状态
	stats          memcached.ServerStats
	hasStats       bool
	prevStats      memcached.ServerStats
	prevStatsAt    time.Time
	samples        []StatSample
	slabs          []memcached.SlabClass
	slabTableState myui.ListState
	autoRefresh    bool
	monitorStopCh  chan struct{}

	// CLI 命令控制台状态
	cliInput   string
	cliHistory []string
	cliOutput  string
}

// NewApp 初始化应用状态。
func NewApp(store *config.Store) *App {
	return &App{
		store:          store,
		themeMode:      ThemeSystem,
		sidebarWidth:   215,
		sidebarSel:     ViewData,
		activeView:     ViewData,
		secWorkOpen:    true,
		secConnOpen:    true,
		keyPaneWidth:   320,
		slabChartH:     240,
		cliHistWidth:   230,
		protoLogOpen:   false,
		protoLogHeight: 180,
		keySelectedRow: -1,
		editorFlags:    "0",
		editorTTL:      "300",
		deltaInput:     "1",
		createOp:       "set",
		createFlags:    "0",
		createTTL:      "300",
		autoRefresh:    true,
		statusMsg:      "就绪",
	}
}

// AttachWindow 绑定 MyGo 窗口实例。
func (a *App) AttachWindow(win *mygo.Window) {
	a.win = win
}

// BuildMenu 构建操作系统原生菜单栏（macOS 顶部系统栏 / Windows 窗口菜单栏）。
func (a *App) BuildMenu() *mygo.Menu {
	return mygo.NewMenu([]*mygo.MenuItem{
		{
			Label: "文件",
			Submenu: []*mygo.MenuItem{
				{
					Label:       "新建 Key...",
					Accelerator: "CmdOrCtrl+N",
					Click: func(_ *mygo.MenuItem, _ *mygo.Window) {
						a.updateUI(func() {
							if a.connected {
								a.openCreateKeyModal()
							}
						})
					},
				},
				{
					Label:       "管理连接...",
					Accelerator: "CmdOrCtrl+Shift+N",
					Click: func(_ *mygo.MenuItem, _ *mygo.Window) {
						a.updateUI(func() { a.openConnManager() })
					},
				},
				mygo.Separator(),
				{
					Label: "连接当前实例",
					Click: func(_ *mygo.MenuItem, _ *mygo.Window) {
						a.updateUI(func() { a.ConnectActive() })
					},
				},
				{
					Label: "断开连接",
					Click: func(_ *mygo.MenuItem, _ *mygo.Window) {
						a.updateUI(func() { a.Disconnect() })
					},
				},
				mygo.Separator(),
				{Role: mygo.RoleQuit},
			},
		},
		{
			Label: "编辑",
			Submenu: []*mygo.MenuItem{
				{Role: mygo.RoleUndo},
				{Role: mygo.RoleRedo},
				mygo.Separator(),
				{Role: mygo.RoleCut},
				{Role: mygo.RoleCopy},
				{Role: mygo.RolePaste},
				{Role: mygo.RoleSelectAll},
			},
		},
		{
			Label: "视图",
			Submenu: []*mygo.MenuItem{
				{
					Label:       "数据浏览",
					Accelerator: "CmdOrCtrl+1",
					Click: func(_ *mygo.MenuItem, _ *mygo.Window) {
						a.updateUI(func() { a.switchView(ViewData) })
					},
				},
				{
					Label:       "运行监控",
					Accelerator: "CmdOrCtrl+2",
					Click: func(_ *mygo.MenuItem, _ *mygo.Window) {
						a.updateUI(func() { a.switchView(ViewMonitor) })
					},
				},
				{
					Label:       "Slab 内存",
					Accelerator: "CmdOrCtrl+3",
					Click: func(_ *mygo.MenuItem, _ *mygo.Window) {
						a.updateUI(func() { a.switchView(ViewSlabs) })
					},
				},
				{
					Label:       "命令控制台",
					Accelerator: "CmdOrCtrl+4",
					Click: func(_ *mygo.MenuItem, _ *mygo.Window) {
						a.updateUI(func() { a.switchView(ViewCLI) })
					},
				},
				mygo.Separator(),
				{
					Label:       "显示/隐藏协议日志",
					Accelerator: "CmdOrCtrl+L",
					Click: func(_ *mygo.MenuItem, _ *mygo.Window) {
						a.updateUI(func() { a.protoLogOpen = !a.protoLogOpen })
					},
				},
				mygo.Separator(),
				{
					Label: "外观",
					Submenu: []*mygo.MenuItem{
						{
							Label: "跟随系统",
							Click: func(_ *mygo.MenuItem, _ *mygo.Window) {
								a.updateUI(func() { a.themeMode = ThemeSystem })
							},
						},
						{
							Label: "浅色模式",
							Click: func(_ *mygo.MenuItem, _ *mygo.Window) {
								a.updateUI(func() { a.themeMode = ThemeLight })
							},
						},
						{
							Label: "深色模式",
							Click: func(_ *mygo.MenuItem, _ *mygo.Window) {
								a.updateUI(func() { a.themeMode = ThemeDark })
							},
						},
					},
				},
			},
		},
		{
			Label: "操作",
			Submenu: []*mygo.MenuItem{
				{
					Label:       "刷新当前视图",
					Accelerator: "CmdOrCtrl+R",
					Click: func(_ *mygo.MenuItem, _ *mygo.Window) {
						a.updateUI(func() { a.refreshCurrentView() })
					},
				},
				{
					Label: "清空全部缓存 (flush_all)...",
					Click: func(_ *mygo.MenuItem, _ *mygo.Window) {
						a.updateUI(func() {
							if a.connected {
								a.flushConfirm = true
							}
						})
					},
				},
			},
		},
	})
}

func (a *App) switchView(viewID string) {
	a.activeView = viewID
	a.sidebarSel = viewID
	if a.connected {
		switch viewID {
		case ViewMonitor:
			a.refreshMonitorOnce()
		case ViewSlabs:
			a.refreshSlabs()
		}
	}
}

func (a *App) refreshCurrentView() {
	if !a.connected {
		return
	}
	switch a.activeView {
	case ViewData:
		a.refreshKeys()
	case ViewMonitor:
		a.refreshMonitorOnce()
	case ViewSlabs:
		a.refreshSlabs()
	}
}

func (a *App) updateUI(fn func()) {
	if a.win != nil {
		a.win.Update(fn)
		return
	}
	fn()
}

func (a *App) appendProtoLog(entry memcached.LogEntry) {
	a.protoLogMu.Lock()
	a.protoLogs = append(a.protoLogs, entry)
	if len(a.protoLogs) > 100 {
		a.protoLogs = a.protoLogs[len(a.protoLogs)-100:]
	}
	a.protoLogMu.Unlock()
	if a.win != nil {
		a.win.Invalidate()
	}
}

func (a *App) getProtoLogs() []memcached.LogEntry {
	a.protoLogMu.Lock()
	defer a.protoLogMu.Unlock()
	out := make([]memcached.LogEntry, len(a.protoLogs))
	copy(out, a.protoLogs)
	return out
}

func (a *App) setStatus(msg string, isErr bool) {
	a.statusMsg = msg
	a.statusIsErr = isErr
}

// ConnectActive 连接到当前选中的 Memcached 实例。
func (a *App) ConnectActive() {
	conn, ok := a.store.Active()
	if !ok {
		a.setStatus("请先新增一个连接配置", true)
		return
	}

	a.stopMonitorLoop()
	if a.client != nil {
		_ = a.client.Close()
		a.client = nil
	}

	a.connecting = true
	a.connected = false
	a.setStatus("正在连接 "+conn.Addr()+" ...", false)

	timeout := time.Duration(conn.TimeoutSec) * time.Second
	client := memcached.NewClient(conn.Addr(), timeout, a.appendProtoLog)

	go func() {
		ver, latency, err := client.Ping()
		a.updateUI(func() {
			a.connecting = false
			if err != nil {
				_ = client.Close()
				a.connected = false
				a.setStatus("连接失败: "+err.Error(), true)
				return
			}
			a.client = client
			a.connected = true
			a.serverVersion = ver
			a.latency = latency
			a.samples = nil
			a.hasStats = false
			a.selectedKey = ""
			a.keySelectedRow = -1
			a.setStatus(fmt.Sprintf("已连接到 %s (Memcached %s，延迟 %dms)", conn.Addr(), ver, latency.Milliseconds()), false)
			a.refreshKeys()
			a.refreshMonitorOnce()
			a.refreshSlabs()
			a.startMonitorLoop()
		})
	}()
}

// Disconnect 断开当前连接。
func (a *App) Disconnect() {
	a.stopMonitorLoop()
	if a.client != nil {
		_ = a.client.Close()
		a.client = nil
	}
	a.connected = false
	a.serverVersion = ""
	a.keys = nil
	a.slabs = nil
	a.hasStats = false
	a.selectedKey = ""
	a.keySelectedRow = -1
	a.setStatus("已断开连接", false)
}

func (a *App) applyTheme(c *myui.Context) {
	switch a.themeMode {
	case ThemeLight:
		c.SetTheme(myui.LightTheme())
	case ThemeDark:
		c.SetTheme(myui.DarkTheme())
	default:
		// 跟随系统原生主题，不强制覆写颜色
	}
}

// View 是 MyGo Native UI 的主视图构建函数。
func (a *App) View(c *myui.Context) {
	a.applyTheme(c)
	t := c.Theme()

	myui.Column(c).Fill().Background(t.Background).Children(func() {
		// 主体区：左侧原生 Sidebar + 右侧主工作区（紧贴边界，无网页卡片）
		myui.Split(c.Key("root-sidebar-split"), &a.sidebarWidth,
			func() { a.renderNativeSidebar(c) },
			func() { a.renderMainArea(c) },
		).SplitReset(215).Grow(1)

		// 底部极简原生状态栏（24px）
		myui.Divider(c)
		a.renderStatusBar(c)
	})

	// 弹窗
	a.renderConnManagerModal(c)
	a.renderCreateKeyModal(c)
}

func (a *App) renderNativeSidebar(c *myui.Context) {
	t := c.Theme()

	myui.Column(c).Fill().Background(t.Surface).Children(func() {
		sel := a.sidebarSel
		sb := myui.Sidebar(c.Key("app-sidebar"), &sel, func() {
			myui.SidebarSection(c, "工作区", &a.secWorkOpen, func() {
				dataItem := myui.SidebarItem(c, ViewData, iconDatabase, "数据浏览")
				if a.connected {
					dataItem.Children(func() {
						myui.Badge(c, fmt.Sprint(len(a.keys)))
					})
				}
				myui.SidebarItem(c, ViewMonitor, iconActivity, "运行监控")
				myui.SidebarItem(c, ViewSlabs, iconLayers, "Slab 内存")
				myui.SidebarItem(c, ViewCLI, iconTerminal, "命令控制台")
			})

			myui.SidebarSection(c, "连接实例", &a.secConnOpen, func() {
				for _, conn := range a.store.Connections {
					id := "conn:" + conn.ID
					item := myui.SidebarItem(c, id, iconServer, conn.Name)
					if conn.ID == a.store.ActiveID {
						dotColor := t.TextMuted
						if a.connected {
							dotColor = t.Success
						}
						item.Children(func() {
							myui.Box(c).Size(7, 7).Radius(4).Background(dotColor)
						})
					}
				}
			})
		}).Grow(1)

		if sb.Changed() {
			if strings.HasPrefix(sel, "view:") {
				a.switchView(sel)
			} else if strings.HasPrefix(sel, "conn:") {
				connID := strings.TrimPrefix(sel, "conn:")
				if connID != a.store.ActiveID {
					a.store.ActiveID = connID
					_ = a.store.Save()
					a.Disconnect()
				}
				a.sidebarSel = a.activeView
			}
		}

		// 侧边栏底部原生迷你操作条（类似 Finder / TablePlus 左下角 + / ⚙）
		myui.Divider(c)
		myui.Row(c).Padding(4, 8).Gap(2).Children(func() {
			myui.Toolbar(c, func() {
				if myui.Button(c, "").Tooltip("新增或管理连接").Label("管理连接").Children(func() {
					myui.Icon(c, iconPlus)
				}).Clicked() {
					a.openConnManager()
				}
				if myui.Button(c, "").Tooltip("编辑连接配置").Label("连接设置").Children(func() {
					myui.Icon(c, iconSettings)
				}).Clicked() {
					a.openConnManager()
				}
			}).Label("连接操作")
			myui.Spacer(c)
			if active, ok := a.store.Active(); ok {
				myui.Text(c, active.Addr()).FontSize(10).TextColor(t.TextMuted).SingleLine()
			}
		})
	})
}

func (a *App) renderMainArea(c *myui.Context) {
	myui.Column(c).Fill().Children(func() {
		// 顶部原生无框工具栏（ui.Toolbar）
		a.renderNativeToolbar(c)
		myui.Divider(c)

		// 内容区（若展开协议日志抽屉，使用可拖拽垂直分栏）
		if a.protoLogOpen {
			myui.SplitVertical(c.Key("main-proto-split"), &a.protoLogHeight,
				func() { a.renderActiveView(c) },
				func() { a.renderProtoLogDrawer(c) },
			).SplitSecond().SplitReset(180).Grow(1)
		} else {
			a.renderActiveView(c)
		}
	})
}

func (a *App) renderNativeToolbar(c *myui.Context) {
	t := c.Theme()
	logs := a.getProtoLogs()

	myui.Row(c).Padding(4, 10).Gap(8).Background(t.Surface).Children(func() {
		myui.Toolbar(c, func() {
			// 连接 / 断开
			if a.connected {
				if myui.Button(c, "").Tooltip("断开当前连接").Children(func() {
					myui.Icon(c, iconPlug).TextColor(t.Success)
					myui.Text(c, "断开").SingleLine()
				}).Clicked() {
					a.Disconnect()
				}
			} else {
				lbl := "连接"
				if a.connecting {
					lbl = "连接中..."
				}
				if myui.Button(c, "").Disabled(a.connecting).Tooltip("连接到当前选中的 Memcached 实例").Children(func() {
					myui.Icon(c, iconPlug)
					myui.Text(c, lbl).SingleLine()
				}).Clicked() {
					a.ConnectActive()
				}
			}

			// 刷新
			if myui.Button(c, "").Disabled(!a.connected).Tooltip("刷新当前视图 (Ctrl+R)").Children(func() {
				myui.Icon(c, iconRefresh)
				myui.Text(c, "刷新").SingleLine()
			}).Clicked() {
				a.refreshCurrentView()
			}

			// 数据页专属快捷按钮
			if a.activeView == ViewData {
				if myui.Button(c, "").Disabled(!a.connected).Tooltip("新建 Key (Ctrl+N)").Children(func() {
					myui.Icon(c, iconPlus)
					myui.Text(c, "新建 Key").SingleLine()
				}).Clicked() {
					a.openCreateKeyModal()
				}
				if myui.Button(c, "").Disabled(!a.connected).Tooltip("清空全部缓存 (flush_all)").Children(func() {
					myui.Icon(c, iconTrash)
					myui.Text(c, "清空").SingleLine()
				}).Clicked() {
					a.flushConfirm = true
				}
			}

			myui.Spacer(c)

			// 监控页自动采样开关
			if a.activeView == ViewMonitor && a.connected {
				myui.Toggle(c, &a.autoRefresh, "自动采样 (2s)")
			}

			// 协议日志抽屉开关
			logLabel := "协议日志"
			if len(logs) > 0 {
				logLabel = fmt.Sprintf("协议日志 (%d)", len(logs))
			}
			myui.Toggle(c, &a.protoLogOpen, logLabel)
		}).Label("主工具栏").Grow(1)

		// 数据页搜索框紧贴工具栏右侧（类似 Finder 右上角搜索框）
		if a.activeView == ViewData && a.connected {
			if myui.SearchField(c, &a.keyFilter).Placeholder("过滤 Key...").Width(190).Changed() {
				a.syncSelectedRow()
			}
		}
	})
}

func (a *App) renderActiveView(c *myui.Context) {
	myui.Column(c).Grow(1).FillWidth().Children(func() {
		switch a.activeView {
		case ViewData:
			a.renderDataView(c)
		case ViewMonitor:
			a.renderMonitorView(c)
		case ViewSlabs:
			a.renderSlabView(c)
		case ViewCLI:
			a.renderCLIView(c)
		}
	})
}

func (a *App) renderProtoLogDrawer(c *myui.Context) {
	t := c.Theme()
	logs := a.getProtoLogs()

	myui.Column(c).Fill().Background(t.Background).Children(func() {
		myui.Row(c).Padding(4, 10).Gap(8).Background(t.Surface).Children(func() {
			myui.Text(c, "协议透视日志").FontSize(11).Bold()
			myui.Text(c, fmt.Sprintf("(%d 条)", len(logs))).FontSize(11).TextColor(t.TextMuted)
			myui.Spacer(c)
			myui.Toolbar(c, func() {
				if len(logs) > 0 {
					if myui.Button(c, "清空").Clicked() {
						a.protoLogMu.Lock()
						a.protoLogs = nil
						a.protoLogMu.Unlock()
					}
				}
				if myui.Button(c, "关闭").Clicked() {
					a.protoLogOpen = false
				}
			}).Label("协议日志操作")
		})
		myui.Divider(c)

		if len(logs) == 0 {
			myui.Column(c).Grow(1).Center().Children(func() {
				myui.Text(c, "暂无协议交互记录").FontSize(12).TextColor(t.TextMuted)
			})
			return
		}

		cols := []myui.TableColumn{
			{Title: "时间", Width: 74},
			{Title: "发送命令", Width: 280},
			{Title: "服务端响应"},
			{Title: "耗时", Width: 68, Align: myui.End},
		}
		myui.Table(c.Key("proto-log-table"), &a.protoLogTable, cols, len(logs), func(row, col int) {
			entry := logs[len(logs)-1-row]
			switch col {
			case 0:
				myui.Text(c, entry.Time.Format("15:04:05")).FontSize(11).TextColor(t.TextMuted).SingleLine()
			case 1:
				cmd := strings.ReplaceAll(entry.Command, "\n", " ↵ ")
				myui.Text(c, cmd).FontSize(11).SingleLine()
			case 2:
				if entry.Err != "" {
					myui.Text(c, "[错误] "+entry.Err).FontSize(11).TextColor(t.Danger).SingleLine()
				} else {
					myui.Text(c, entry.Response).FontSize(11).TextColor(t.TextMuted).SingleLine()
				}
			case 3:
				myui.Text(c, fmt.Sprintf("%dms", entry.Duration.Milliseconds())).FontSize(11).TextColor(t.TextMuted).SingleLine()
			}
		}).Grow(1)
	})
}

func (a *App) renderStatusBar(c *myui.Context) {
	t := c.Theme()
	statusColor := t.TextMuted
	if a.statusIsErr {
		statusColor = t.Danger
	}
	connText := "未连接"
	dotColor := t.TextMuted
	if a.connected {
		dotColor = t.Success
		if active, ok := a.store.Active(); ok {
			connText = fmt.Sprintf("%s (v%s)", active.Addr(), a.serverVersion)
		}
	}

	myui.Row(c).Height(24).Padding(0, 10).Gap(10).Background(t.Surface).Children(func() {
		myui.Row(c).Gap(5).Children(func() {
			myui.Box(c).Size(7, 7).Radius(4).Background(dotColor)
			myui.Text(c, connText).FontSize(11).TextColor(t.TextMuted).SingleLine()
		})
		myui.Divider(c)
		myui.Text(c, a.statusMsg).FontSize(11).TextColor(statusColor).SingleLine().Grow(1)
		if a.connected && a.keysMode != "" {
			myui.Text(c, a.keysMode).FontSize(10).TextColor(t.TextMuted).SingleLine()
		}
	})
}
