package ui

import (
	"path/filepath"
	"testing"
	"time"

	myui "github.com/egoist/mygo/ui"

	"memgocached/internal/config"
	"memgocached/internal/memcached"
)

func TestAppViewsRenderAndNavigate(t *testing.T) {
	store, err := config.Load(filepath.Join(t.TempDir(), "conn.json"))
	if err != nil {
		t.Fatalf("加载配置失败: %v", err)
	}
	app := NewApp(store)

	// 注入模拟已连接数据，全面验证原生 Sidebar、Toolbar、4 个核心视图与协议抽屉
	now := time.Now()
	app.connected = true
	app.serverVersion = "1.6.22"
	app.keysMode = "lru_crawler metadump all"
	app.keys = []memcached.KeyMeta{
		{Key: "student:1001", Size: 28, Exptime: now.Add(5 * time.Minute).Unix(), SlabID: 1},
		{Key: "counter:views", Size: 3, Exptime: -1, SlabID: 1},
	}
	app.selectedKey = "student:1001"
	app.keySelectedRow = 0
	app.selectedItem = memcached.Item{
		Key:    "student:1001",
		Value:  []byte(`{"name":"张三","score":95}`),
		Flags:  0,
		CAS:    12,
		Size:   28,
		Exists: true,
	}
	app.editorValue = string(app.selectedItem.Value)
	app.stats = memcached.ServerStats{
		Version:         "1.6.22",
		Uptime:          1200,
		CurrConnections: 3,
		CurrItems:       2,
		TotalItems:      10,
		Bytes:           1024 * 512,
		LimitMaxBytes:   64 * 1024 * 1024,
		GetHits:         85,
		GetMisses:       15,
		Evictions:       0,
	}
	app.hasStats = true
	app.samples = []StatSample{
		{At: now.Add(-4 * time.Second), GetQPS: 12, SetQPS: 4, HitRatio: 80},
		{At: now.Add(-2 * time.Second), GetQPS: 18, SetQPS: 6, HitRatio: 84},
		{At: now, GetQPS: 15, SetQPS: 5, HitRatio: 85},
	}
	app.slabs = []memcached.SlabClass{
		{ID: 1, ChunkSize: 96, TotalPages: 1, TotalChunks: 10922, UsedChunks: 12, FreeChunks: 10910, Evicted: 0},
		{ID: 2, ChunkSize: 120, TotalPages: 1, TotalChunks: 8738, UsedChunks: 5, FreeChunks: 8733, Evicted: 1},
	}
	app.appendProtoLog(memcached.LogEntry{
		Time:     now,
		Command:  "gets student:1001",
		Response: "VALUE student:1001 flags=0 bytes=28 cas=12",
		Duration: 2 * time.Millisecond,
	})

	tt := myui.NewTester(app.View, 1180, 740)

	// 验证数据浏览视图（Edge-to-Edge Split + Table + Editor）
	if !tt.HasText("student:1001") {
		t.Fatalf("数据浏览视图未渲染 Key 列表")
	}

	// 通过 Toolbar 开关展开协议日志抽屉
	if err := tt.Click("协议日志 (1)"); err != nil {
		t.Fatalf("点击协议日志开关失败: %v", err)
	}
	if !app.protoLogOpen || !tt.HasText("gets student:1001") {
		t.Fatalf("协议日志抽屉未正确展开")
	}

	// 通过原生 Sidebar 切换到运行监控
	if err := tt.Click("运行监控"); err != nil {
		t.Fatalf("点击运行监控失败: %v", err)
	}
	if app.activeView != ViewMonitor || !tt.HasText("实时 QPS 趋势（每秒请求数）") {
		t.Fatalf("运行监控视图未正确渲染")
	}

	// 通过原生 Sidebar 切换到 Slab 内存
	if err := tt.Click("Slab 内存"); err != nil {
		t.Fatalf("点击 Slab 内存失败: %v", err)
	}
	if app.activeView != ViewSlabs || !tt.HasText("各 Slab Class 已使用 Chunk 数量分布") {
		t.Fatalf("Slab 视图未正确渲染")
	}

	// 通过原生 Sidebar 切换到命令控制台
	if err := tt.Click("命令控制台"); err != nil {
		t.Fatalf("点击命令控制台失败: %v", err)
	}
	if app.activeView != ViewCLI || !tt.HasText("历史命令") {
		t.Fatalf("命令控制台视图未正确渲染")
	}
}
