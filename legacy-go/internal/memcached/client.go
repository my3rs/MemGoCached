package memcached

import (
	"bufio"
	"errors"
	"fmt"
	"io"
	"net"
	"strings"
	"sync"
	"time"
)

// LogEntry 表示一次 Memcached 协议交互记录，供教学协议透视栏展示。
type LogEntry struct {
	Time     time.Time
	Command  string
	Response string
	Duration time.Duration
	Err      string
}

// Client 是纯 Go 实现的 Memcached 文本协议客户端。
type Client struct {
	addr    string
	timeout time.Duration
	onLog   func(LogEntry)
	dial    func() (net.Conn, error)

	mu   sync.Mutex
	conn net.Conn
	rw   *bufio.ReadWriter
}

// NewClient 创建一个 Memcached 客户端实例。
func NewClient(addr string, timeout time.Duration, onLog func(LogEntry)) *Client {
	if timeout <= 0 {
		timeout = 5 * time.Second
	}
	return &Client{
		addr:    addr,
		timeout: timeout,
		onLog:   onLog,
		dial: func() (net.Conn, error) {
			return net.DialTimeout("tcp", addr, timeout)
		},
	}
}

// NewClientWithDialer 创建自定义拨号器的客户端（便于无网络环境的内存单元测试）。
func NewClientWithDialer(addr string, timeout time.Duration, dial func() (net.Conn, error), onLog func(LogEntry)) *Client {
	if timeout <= 0 {
		timeout = 5 * time.Second
	}
	return &Client{
		addr:    addr,
		timeout: timeout,
		onLog:   onLog,
		dial:    dial,
	}
}

// Addr 返回服务端地址。
func (c *Client) Addr() string {
	return c.addr
}

// Close 关闭底层 TCP 连接。
func (c *Client) Close() error {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.closeLocked()
}

func (c *Client) closeLocked() error {
	if c.conn == nil {
		return nil
	}
	err := c.conn.Close()
	c.conn = nil
	c.rw = nil
	return err
}

func (c *Client) ensureConnLocked() error {
	if c.conn != nil {
		return nil
	}
	conn, err := c.dial()
	if err != nil {
		return fmt.Errorf("连接 %s 失败: %w", c.addr, err)
	}
	c.conn = conn
	c.rw = bufio.NewReadWriter(bufio.NewReader(conn), bufio.NewWriter(conn))
	return nil
}

func (c *Client) setDeadlineLocked() error {
	if c.conn == nil {
		return errors.New("连接未建立")
	}
	return c.conn.SetDeadline(time.Now().Add(c.timeout))
}

func (c *Client) emitLog(cmd, resp string, elapsed time.Duration, err error) {
	if c.onLog == nil {
		return
	}
	entry := LogEntry{
		Time:     time.Now(),
		Command:  cmd,
		Response: resp,
		Duration: elapsed,
	}
	if err != nil {
		entry.Err = err.Error()
	}
	c.onLog(entry)
}

func (c *Client) readLineLocked() (string, error) {
	line, err := c.rw.ReadString('\n')
	if err != nil {
		_ = c.closeLocked()
		return "", err
	}
	return strings.TrimRight(line, "\r\n"), nil
}

func (c *Client) writeLocked(raw string) error {
	if _, err := c.rw.WriteString(raw); err != nil {
		_ = c.closeLocked()
		return err
	}
	if err := c.rw.Flush(); err != nil {
		_ = c.closeLocked()
		return err
	}
	return nil
}

// Ping 测试连通性并返回服务端版本号与耗时。
func (c *Client) Ping() (string, time.Duration, error) {
	start := time.Now()
	ver, err := c.Version()
	return ver, time.Since(start), err
}

// Version 获取 Memcached 服务端版本号。
func (c *Client) Version() (string, error) {
	c.mu.Lock()
	defer c.mu.Unlock()

	start := time.Now()
	if err := c.ensureConnLocked(); err != nil {
		c.emitLog("version", "", time.Since(start), err)
		return "", err
	}
	_ = c.setDeadlineLocked()

	if err := c.writeLocked("version\r\n"); err != nil {
		c.emitLog("version", "", time.Since(start), err)
		return "", err
	}
	line, err := c.readLineLocked()
	if err != nil {
		c.emitLog("version", "", time.Since(start), err)
		return "", err
	}
	c.emitLog("version", line, time.Since(start), nil)
	return strings.TrimPrefix(line, "VERSION "), nil
}

// FlushAll 清空当前实例的全部缓存数据。
func (c *Client) FlushAll() (string, error) {
	c.mu.Lock()
	defer c.mu.Unlock()

	start := time.Now()
	if err := c.ensureConnLocked(); err != nil {
		c.emitLog("flush_all", "", time.Since(start), err)
		return "", err
	}
	_ = c.setDeadlineLocked()

	if err := c.writeLocked("flush_all\r\n"); err != nil {
		c.emitLog("flush_all", "", time.Since(start), err)
		return "", err
	}
	line, err := c.readLineLocked()
	c.emitLog("flush_all", line, time.Since(start), err)
	return line, err
}

// RawCommand 执行用户输入的原始 Memcached 文本协议命令（供命令控制台使用）。
// 支持常见的单行与多行响应命令（stats/get/gets/lru_crawler/version/delete/touch/incr/decr/flush_all 等）。
func (c *Client) RawCommand(raw string) (string, error) {
	cmd := strings.TrimSpace(raw)
	if cmd == "" {
		return "", errors.New("命令不能为空")
	}

	c.mu.Lock()
	defer c.mu.Unlock()

	start := time.Now()
	if err := c.ensureConnLocked(); err != nil {
		c.emitLog(cmd, "", time.Since(start), err)
		return "", err
	}
	_ = c.setDeadlineLocked()

	// 支持用户输入两行写命令（第一行头部 + 第二行数据），否则作为单行命令发送
	wire := cmd
	if !strings.HasSuffix(wire, "\r\n") {
		wire = strings.ReplaceAll(wire, "\r\n", "\n")
		wire = strings.ReplaceAll(wire, "\n", "\r\n") + "\r\n"
	}

	if err := c.writeLocked(wire); err != nil {
		c.emitLog(cmd, "", time.Since(start), err)
		return "", err
	}

	resp, err := c.readRawResponseLocked(cmd)
	c.emitLog(cmd, summarizeResp(resp), time.Since(start), err)
	return resp, err
}

func (c *Client) readRawResponseLocked(cmd string) (string, error) {
	fields := strings.Fields(cmd)
	if len(fields) == 0 {
		return "", nil
	}
	verb := strings.ToLower(fields[0])

	// get / gets 需要按 VALUE <key> <flags> <bytes> [cas] 读取数据块直到 END
	if verb == "get" || verb == "gets" {
		return c.readGetBlockLocked()
	}

	// stats 与 lru_crawler metadump 为多行响应，直到 END 或 ERROR
	isMultiLine := verb == "stats" || (verb == "lru_crawler" && len(fields) >= 2 && strings.ToLower(fields[1]) == "metadump")
	if isMultiLine {
		var lines []string
		for {
			line, err := c.readLineLocked()
			if err != nil {
				return strings.Join(lines, "\n"), err
			}
			lines = append(lines, line)
			if line == "END" || isErrorLine(line) {
				break
			}
		}
		return strings.Join(lines, "\n"), nil
	}

	// 其余命令默认读取单行响应
	return c.readLineLocked()
}

func (c *Client) readGetBlockLocked() (string, error) {
	var b strings.Builder
	for {
		line, err := c.readLineLocked()
		if err != nil {
			return b.String(), err
		}
		b.WriteString(line)
		b.WriteByte('\n')
		if line == "END" || isErrorLine(line) {
			break
		}
		if strings.HasPrefix(line, "VALUE ") {
			parts := strings.Fields(line)
			if len(parts) >= 4 {
				var size int
				if _, err := fmt.Sscanf(parts[3], "%d", &size); err == nil && size >= 0 {
					buf := make([]byte, size+2) // 包含末尾 \r\n
					if _, err := io.ReadFull(c.rw, buf); err != nil {
						_ = c.closeLocked()
						return b.String(), err
					}
					b.Write(buf[:size])
					b.WriteByte('\n')
				}
			}
		}
	}
	return strings.TrimRight(b.String(), "\n"), nil
}

func isErrorLine(line string) bool {
	return line == "ERROR" ||
		strings.HasPrefix(line, "CLIENT_ERROR") ||
		strings.HasPrefix(line, "SERVER_ERROR") ||
		strings.HasPrefix(line, "BUSY")
}

func summarizeResp(resp string) string {
	lines := strings.Split(resp, "\n")
	if len(lines) <= 2 {
		return strings.Join(lines, " | ")
	}
	return fmt.Sprintf("%s ... (共 %d 行)", lines[0], len(lines))
}
