package config

import (
	"path/filepath"
	"testing"
)

func TestStoreLoadSaveCRUD(t *testing.T) {
	path := filepath.Join(t.TempDir(), "connections.json")

	// 首次加载应返回默认本机连接
	store, err := Load(path)
	if err != nil {
		t.Fatalf("Load 失败: %v", err)
	}
	if len(store.Connections) != 1 {
		t.Fatalf("期望默认 1 条连接，实际 %d", len(store.Connections))
	}
	active, ok := store.Active()
	if !ok || active.Addr() != "127.0.0.1:11211" {
		t.Fatalf("默认连接异常: %+v", active)
	}

	// 新增连接并保存
	store.Upsert(Connection{
		ID:   "lab-1",
		Name: "机房服务器",
		Host: "192.168.1.10",
		Port: 11212,
		Tag:  "演示",
	})
	store.ActiveID = "lab-1"
	if err := store.Save(); err != nil {
		t.Fatalf("Save 失败: %v", err)
	}

	// 重新加载验证持久化
	reloaded, err := Load(path)
	if err != nil {
		t.Fatalf("重新 Load 失败: %v", err)
	}
	if len(reloaded.Connections) != 2 {
		t.Fatalf("期望 2 条连接，实际 %d", len(reloaded.Connections))
	}
	active, ok = reloaded.Active()
	if !ok || active.ID != "lab-1" || active.Addr() != "192.168.1.10:11212" {
		t.Fatalf("重新加载的当前连接异常: %+v", active)
	}

	// 删除连接后自动回退 ActiveID
	reloaded.Delete("lab-1")
	if len(reloaded.Connections) != 1 || reloaded.ActiveID != "local-default" {
		t.Fatalf("删除后状态异常: len=%d active=%s", len(reloaded.Connections), reloaded.ActiveID)
	}
}
