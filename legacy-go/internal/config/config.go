package config

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

// Connection 表示一个 Memcached 连接配置。
type Connection struct {
	ID         string `json:"id"`
	Name       string `json:"name"`
	Host       string `json:"host"`
	Port       int    `json:"port"`
	TimeoutSec int    `json:"timeout_sec"`
	Tag        string `json:"tag"` // 如 "教学本机" / "测试" / "演示"
}

// Addr 返回 host:port 格式地址。
func (c Connection) Addr() string {
	host := strings.TrimSpace(c.Host)
	if host == "" {
		host = "127.0.0.1"
	}
	port := c.Port
	if port <= 0 {
		port = 11211
	}
	return fmt.Sprintf("%s:%d", host, port)
}

// Store 负责本地连接配置的加载与持久化。
type Store struct {
	path        string
	Connections []Connection `json:"connections"`
	ActiveID    string       `json:"active_id"`
}

// DefaultPath 返回默认配置文件路径。
// 优先放在用户配置目录下，若获取失败则回退到当前工作目录（便携模式）。
func DefaultPath() string {
	if dir, err := os.UserConfigDir(); err == nil && dir != "" {
		return filepath.Join(dir, "memgocached", "connections.json")
	}
	return "memgocached_connections.json"
}

// Load 从指定路径加载连接配置；若文件不存在则返回默认配置。
func Load(path string) (*Store, error) {
	s := &Store{path: path}
	data, err := os.ReadFile(path)
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			s.ensureDefault()
			return s, nil
		}
		return nil, fmt.Errorf("读取配置文件失败: %w", err)
	}

	if err := json.Unmarshal(data, s); err != nil {
		return nil, fmt.Errorf("解析配置文件失败: %w", err)
	}
	s.ensureDefault()
	return s, nil
}

// Save 将当前连接配置持久化到磁盘。
func (s *Store) Save() error {
	if s.path == "" {
		return errors.New("配置文件路径为空")
	}
	dir := filepath.Dir(s.path)
	if dir != "" && dir != "." {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return fmt.Errorf("创建配置目录失败: %w", err)
		}
	}
	data, err := json.MarshalIndent(s, "", "  ")
	if err != nil {
		return fmt.Errorf("序列化配置失败: %w", err)
	}
	if err := os.WriteFile(s.path, data, 0o644); err != nil {
		return fmt.Errorf("写入配置文件失败: %w", err)
	}
	return nil
}

// Upsert 新增或更新连接配置。
func (s *Store) Upsert(conn Connection) {
	if conn.TimeoutSec <= 0 {
		conn.TimeoutSec = 5
	}
	if conn.Port <= 0 {
		conn.Port = 11211
	}
	for i := range s.Connections {
		if s.Connections[i].ID == conn.ID {
			s.Connections[i] = conn
			return
		}
	}
	s.Connections = append(s.Connections, conn)
	if s.ActiveID == "" {
		s.ActiveID = conn.ID
	}
}

// Delete 删除指定 ID 的连接配置。
func (s *Store) Delete(id string) {
	filtered := make([]Connection, 0, len(s.Connections))
	for _, c := range s.Connections {
		if c.ID != id {
			filtered = append(filtered, c)
		}
	}
	s.Connections = filtered
	if s.ActiveID == id {
		if len(s.Connections) > 0 {
			s.ActiveID = s.Connections[0].ID
		} else {
			s.ActiveID = ""
		}
	}
}

// Active 返回当前选中的连接配置。
func (s *Store) Active() (Connection, bool) {
	for _, c := range s.Connections {
		if c.ID == s.ActiveID {
			return c, true
		}
	}
	if len(s.Connections) > 0 {
		return s.Connections[0], true
	}
	return Connection{}, false
}

func (s *Store) ensureDefault() {
	if len(s.Connections) == 0 {
		s.Connections = []Connection{
			{
				ID:         "local-default",
				Name:       "本机 Memcached",
				Host:       "127.0.0.1",
				Port:       11211,
				TimeoutSec: 5,
				Tag:        "教学本机",
			},
		}
	}
	if s.ActiveID == "" {
		s.ActiveID = s.Connections[0].ID
	}
}
