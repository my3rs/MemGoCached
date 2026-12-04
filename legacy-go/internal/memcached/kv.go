package memcached

import (
	"errors"
	"fmt"
	"io"
	"net/url"
	"sort"
	"strconv"
	"strings"
	"time"
)

// Item 表示一条 Memcached 缓存记录。
type Item struct {
	Key    string
	Value  []byte
	Flags  uint32
	CAS    uint64
	Size   int
	Exists bool
}

// KeyMeta 表示键列表中的元数据（来自 metadump 或 cachedump）。
type KeyMeta struct {
	Key     string
	Exptime int64 // Unix 时间戳；-1 或 0 表示永不过期
	Size    int
	SlabID  int
}

// TTLText 返回人类可读的剩余过期时间描述。
func (k KeyMeta) TTLText(now time.Time) string {
	if k.Exptime <= 0 {
		return "永不过期"
	}
	rem := time.Until(time.Unix(k.Exptime, 0))
	if !now.IsZero() {
		rem = time.Unix(k.Exptime, 0).Sub(now)
	}
	if rem <= 0 {
		return "已过期"
	}
	if rem < time.Minute {
		return fmt.Sprintf("%ds", int(rem.Seconds()))
	}
	if rem < time.Hour {
		return fmt.Sprintf("%dm%ds", int(rem.Minutes()), int(rem.Seconds())%60)
	}
	return fmt.Sprintf("%dh%dm", int(rem.Hours()), int(rem.Minutes())%60)
}

// Gets 获取指定 Key 的完整信息（包含 Flags、Size 与 CAS）。
func (c *Client) Gets(key string) (Item, error) {
	key = strings.TrimSpace(key)
	if key == "" {
		return Item{}, errors.New("key 不能为空")
	}

	c.mu.Lock()
	defer c.mu.Unlock()

	cmd := "gets " + key
	start := time.Now()
	if err := c.ensureConnLocked(); err != nil {
		c.emitLog(cmd, "", time.Since(start), err)
		return Item{}, err
	}
	_ = c.setDeadlineLocked()

	if err := c.writeLocked(cmd + "\r\n"); err != nil {
		c.emitLog(cmd, "", time.Since(start), err)
		return Item{}, err
	}

	item := Item{Key: key}
	var respSummary string
	for {
		line, err := c.readLineLocked()
		if err != nil {
			c.emitLog(cmd, "", time.Since(start), err)
			return Item{}, err
		}
		if line == "END" {
			if !item.Exists {
				respSummary = "END (未命中)"
			}
			break
		}
		if isErrorLine(line) {
			err := errors.New(line)
			c.emitLog(cmd, line, time.Since(start), err)
			return Item{}, err
		}
		if strings.HasPrefix(line, "VALUE ") {
			parts := strings.Fields(line)
			if len(parts) < 4 {
				err := fmt.Errorf("解析 VALUE 响应失败: %s", line)
				c.emitLog(cmd, line, time.Since(start), err)
				return Item{}, err
			}
			flags, _ := strconv.ParseUint(parts[2], 10, 32)
			size, _ := strconv.Atoi(parts[3])
			var cas uint64
			if len(parts) >= 5 {
				cas, _ = strconv.ParseUint(parts[4], 10, 64)
			}
			buf := make([]byte, size+2)
			if _, err := io.ReadFull(c.rw, buf); err != nil {
				_ = c.closeLocked()
				c.emitLog(cmd, "", time.Since(start), err)
				return Item{}, err
			}
			item = Item{
				Key:    parts[1],
				Value:  buf[:size],
				Flags:  uint32(flags),
				CAS:    cas,
				Size:   size,
				Exists: true,
			}
			respSummary = fmt.Sprintf("VALUE %s flags=%d bytes=%d cas=%d", item.Key, item.Flags, item.Size, item.CAS)
		}
	}

	c.emitLog(cmd, respSummary, time.Since(start), nil)
	return item, nil
}

// Store 执行写入类命令：set / add / replace / append / prepend。
func (c *Client) Store(op, key string, value []byte, flags uint32, exptime int64) (string, error) {
	op = strings.ToLower(strings.TrimSpace(op))
	switch op {
	case "set", "add", "replace", "append", "prepend":
	default:
		return "", fmt.Errorf("不支持的写入命令: %s", op)
	}
	key = strings.TrimSpace(key)
	if key == "" {
		return "", errors.New("key 不能为空")
	}

	c.mu.Lock()
	defer c.mu.Unlock()

	header := fmt.Sprintf("%s %s %d %d %d", op, key, flags, exptime, len(value))
	start := time.Now()
	if err := c.ensureConnLocked(); err != nil {
		c.emitLog(header, "", time.Since(start), err)
		return "", err
	}
	_ = c.setDeadlineLocked()

	wire := header + "\r\n" + string(value) + "\r\n"
	if err := c.writeLocked(wire); err != nil {
		c.emitLog(header, "", time.Since(start), err)
		return "", err
	}
	line, err := c.readLineLocked()
	c.emitLog(header, line, time.Since(start), err)
	if err != nil {
		return "", err
	}
	if isErrorLine(line) {
		return line, errors.New(line)
	}
	return line, nil
}

// Delete 删除指定 Key。
func (c *Client) Delete(key string) (string, error) {
	return c.simpleCommand(fmt.Sprintf("delete %s", strings.TrimSpace(key)))
}

// Touch 更新指定 Key 的过期时间（秒或 Unix 时间戳）。
func (c *Client) Touch(key string, exptime int64) (string, error) {
	return c.simpleCommand(fmt.Sprintf("touch %s %d", strings.TrimSpace(key), exptime))
}

// Incr 对整数类型的 Key 原子加 delta。
func (c *Client) Incr(key string, delta uint64) (string, error) {
	return c.simpleCommand(fmt.Sprintf("incr %s %d", strings.TrimSpace(key), delta))
}

// Decr 对整数类型的 Key 原子减 delta。
func (c *Client) Decr(key string, delta uint64) (string, error) {
	return c.simpleCommand(fmt.Sprintf("decr %s %d", strings.TrimSpace(key), delta))
}

func (c *Client) simpleCommand(cmd string) (string, error) {
	c.mu.Lock()
	defer c.mu.Unlock()

	start := time.Now()
	if err := c.ensureConnLocked(); err != nil {
		c.emitLog(cmd, "", time.Since(start), err)
		return "", err
	}
	_ = c.setDeadlineLocked()

	if err := c.writeLocked(cmd + "\r\n"); err != nil {
		c.emitLog(cmd, "", time.Since(start), err)
		return "", err
	}
	line, err := c.readLineLocked()
	c.emitLog(cmd, line, time.Since(start), err)
	if err != nil {
		return "", err
	}
	if isErrorLine(line) {
		return line, errors.New(line)
	}
	return line, nil
}

// ListKeys 获取当前实例中的 Key 列表。
// 优先使用 Memcached 1.5+ 的 `lru_crawler metadump all`，不支持时自动降级为 `stats items` + `stats cachedump`。
func (c *Client) ListKeys(limit int) ([]KeyMeta, string, error) {
	if limit <= 0 {
		limit = 500
	}

	keys, err := c.listKeysMetadump(limit)
	if err == nil {
		sort.Slice(keys, func(i, j int) bool { return keys[i].Key < keys[j].Key })
		return keys, "lru_crawler metadump all", nil
	}

	// 降级到旧版协议：stats items + stats cachedump
	keys, fallbackErr := c.listKeysCachedump(limit)
	if fallbackErr != nil {
		return nil, "", fmt.Errorf("metadump 失败 (%v)，降级 cachedump 也失败: %w", err, fallbackErr)
	}
	sort.Slice(keys, func(i, j int) bool { return keys[i].Key < keys[j].Key })
	return keys, "stats cachedump (兼容模式)", nil
}

func (c *Client) listKeysMetadump(limit int) ([]KeyMeta, error) {
	c.mu.Lock()
	defer c.mu.Unlock()

	const cmd = "lru_crawler metadump all"
	start := time.Now()
	if err := c.ensureConnLocked(); err != nil {
		c.emitLog(cmd, "", time.Since(start), err)
		return nil, err
	}
	_ = c.setDeadlineLocked()

	if err := c.writeLocked(cmd + "\r\n"); err != nil {
		c.emitLog(cmd, "", time.Since(start), err)
		return nil, err
	}

	var result []KeyMeta
	for {
		line, err := c.readLineLocked()
		if err != nil {
			c.emitLog(cmd, "", time.Since(start), err)
			return nil, err
		}
		if line == "END" {
			break
		}
		if isErrorLine(line) {
			err := errors.New(line)
			c.emitLog(cmd, line, time.Since(start), err)
			return nil, err
		}
		if len(result) < limit {
			if meta, ok := parseMetadumpLine(line); ok {
				result = append(result, meta)
			}
		}
	}

	c.emitLog(cmd, fmt.Sprintf("返回 %d 个 Key", len(result)), time.Since(start), nil)
	return result, nil
}

// parseMetadumpLine 解析形如: key=foo exp=-1 la=1700000000 cas=1 fetch=yes cls=1 size=64
func parseMetadumpLine(line string) (KeyMeta, bool) {
	var meta KeyMeta
	for _, field := range strings.Fields(line) {
		k, v, ok := strings.Cut(field, "=")
		if !ok {
			continue
		}
		switch k {
		case "key":
			if unescaped, err := url.QueryUnescape(v); err == nil {
				meta.Key = unescaped
			} else {
				meta.Key = v
			}
		case "exp":
			meta.Exptime, _ = strconv.ParseInt(v, 10, 64)
		case "cls":
			meta.SlabID, _ = strconv.Atoi(v)
		case "size":
			meta.Size, _ = strconv.Atoi(v)
		}
	}
	return meta, meta.Key != ""
}

func (c *Client) listKeysCachedump(limit int) ([]KeyMeta, error) {
	itemsStats, err := c.readStatsMap("stats items")
	if err != nil {
		return nil, err
	}

	// 提取所有包含 item 的 slab class id
	slabSet := make(map[int]struct{})
	for k := range itemsStats {
		// 格式: items:<slab_id>:<field>
		parts := strings.Split(k, ":")
		if len(parts) == 3 && parts[0] == "items" {
			if id, err := strconv.Atoi(parts[1]); err == nil {
				slabSet[id] = struct{}{}
			}
		}
	}

	slabIDs := make([]int, 0, len(slabSet))
	for id := range slabSet {
		slabIDs = append(slabIDs, id)
	}
	sort.Ints(slabIDs)

	var result []KeyMeta
	for _, slabID := range slabIDs {
		if len(result) >= limit {
			break
		}
		remain := limit - len(result)
		chunk, err := c.cachedumpSlab(slabID, remain)
		if err != nil {
			continue
		}
		result = append(result, chunk...)
	}
	return result, nil
}

func (c *Client) cachedumpSlab(slabID, limit int) ([]KeyMeta, error) {
	c.mu.Lock()
	defer c.mu.Unlock()

	cmd := fmt.Sprintf("stats cachedump %d %d", slabID, limit)
	start := time.Now()
	if err := c.ensureConnLocked(); err != nil {
		c.emitLog(cmd, "", time.Since(start), err)
		return nil, err
	}
	_ = c.setDeadlineLocked()

	if err := c.writeLocked(cmd + "\r\n"); err != nil {
		c.emitLog(cmd, "", time.Since(start), err)
		return nil, err
	}

	var result []KeyMeta
	for {
		line, err := c.readLineLocked()
		if err != nil {
			c.emitLog(cmd, "", time.Since(start), err)
			return nil, err
		}
		if line == "END" {
			break
		}
		if isErrorLine(line) {
			err := errors.New(line)
			c.emitLog(cmd, line, time.Since(start), err)
			return nil, err
		}
		// 格式: ITEM <key> [<size> b; <exptime> s]
		if strings.HasPrefix(line, "ITEM ") {
			if meta, ok := parseCachedumpLine(line, slabID); ok {
				result = append(result, meta)
			}
		}
	}
	c.emitLog(cmd, fmt.Sprintf("Slab %d 返回 %d 个 Key", slabID, len(result)), time.Since(start), nil)
	return result, nil
}

func parseCachedumpLine(line string, slabID int) (KeyMeta, bool) {
	rest := strings.TrimPrefix(line, "ITEM ")
	bracketIdx := strings.Index(rest, " [")
	if bracketIdx <= 0 {
		return KeyMeta{}, false
	}
	key := strings.TrimSpace(rest[:bracketIdx])
	metaPart := strings.Trim(rest[bracketIdx+2:], "[] ")
	parts := strings.Split(metaPart, ";")
	var size int
	var exp int64
	if len(parts) >= 1 {
		sizeFields := strings.Fields(parts[0])
		if len(sizeFields) >= 1 {
			size, _ = strconv.Atoi(sizeFields[0])
		}
	}
	if len(parts) >= 2 {
		expFields := strings.Fields(parts[1])
		if len(expFields) >= 1 {
			exp, _ = strconv.ParseInt(expFields[0], 10, 64)
		}
	}
	return KeyMeta{
		Key:     key,
		Size:    size,
		Exptime: exp,
		SlabID:  slabID,
	}, key != ""
}
