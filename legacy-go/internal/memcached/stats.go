package memcached

import (
	"errors"
	"fmt"
	"sort"
	"strconv"
	"strings"
	"time"
)

// ServerStats 汇总 Memcached `stats` 的核心运行指标。
type ServerStats struct {
	Version         string
	Uptime          int64
	CurrConnections int64
	CurrItems       int64
	TotalItems      int64
	Bytes           int64
	LimitMaxBytes   int64
	CmdGet          int64
	CmdSet          int64
	GetHits         int64
	GetMisses       int64
	Evictions       int64
	Reclaimed       int64
	Raw             map[string]string
}

// HitRatio 返回缓存命中率百分比（0~100）。
func (s ServerStats) HitRatio() float64 {
	total := s.GetHits + s.GetMisses
	if total <= 0 {
		return 0
	}
	return float64(s.GetHits) * 100 / float64(total)
}

// MemoryUsagePercent 返回内存使用率百分比（0~100）。
func (s ServerStats) MemoryUsagePercent() float64 {
	if s.LimitMaxBytes <= 0 {
		return 0
	}
	return float64(s.Bytes) * 100 / float64(s.LimitMaxBytes)
}

// SlabClass 表示单个 Slab Class 的内存与驱逐统计。
type SlabClass struct {
	ID            int
	ChunkSize     int64
	ChunksPerPage int64
	TotalPages    int64
	TotalChunks   int64
	UsedChunks    int64
	FreeChunks    int64
	ItemsNumber   int64
	Evicted       int64
	MemRequested  int64
}

// UsagePercent 返回当前 Slab Class 的 Chunk 利用率百分比（0~100）。
func (s SlabClass) UsagePercent() float64 {
	if s.TotalChunks <= 0 {
		return 0
	}
	return float64(s.UsedChunks) * 100 / float64(s.TotalChunks)
}

// Stats 获取服务端运行统计。
func (c *Client) Stats() (ServerStats, error) {
	raw, err := c.readStatsMap("stats")
	if err != nil {
		return ServerStats{}, err
	}
	return ServerStats{
		Version:         raw["version"],
		Uptime:          parseInt64(raw["uptime"]),
		CurrConnections: parseInt64(raw["curr_connections"]),
		CurrItems:       parseInt64(raw["curr_items"]),
		TotalItems:      parseInt64(raw["total_items"]),
		Bytes:           parseInt64(raw["bytes"]),
		LimitMaxBytes:   parseInt64(raw["limit_maxbytes"]),
		CmdGet:          parseInt64(raw["cmd_get"]),
		CmdSet:          parseInt64(raw["cmd_set"]),
		GetHits:         parseInt64(raw["get_hits"]),
		GetMisses:       parseInt64(raw["get_misses"]),
		Evictions:       parseInt64(raw["evictions"]),
		Reclaimed:       parseInt64(raw["reclaimed"]),
		Raw:             raw,
	}, nil
}

// Slabs 获取并合并 `stats slabs` 与 `stats items`，按 Slab ID 升序返回。
func (c *Client) Slabs() ([]SlabClass, error) {
	slabRaw, err := c.readStatsMap("stats slabs")
	if err != nil {
		return nil, err
	}
	itemRaw, _ := c.readStatsMap("stats items")

	byID := make(map[int]*SlabClass)
	getOrCreate := func(id int) *SlabClass {
		sc, ok := byID[id]
		if !ok {
			sc = &SlabClass{ID: id}
			byID[id] = sc
		}
		return sc
	}

	// 解析 stats slabs，格式: <slab_id>:<field>
	for k, v := range slabRaw {
		idStr, field, ok := strings.Cut(k, ":")
		if !ok {
			continue
		}
		id, err := strconv.Atoi(idStr)
		if err != nil {
			continue
		}
		sc := getOrCreate(id)
		switch field {
		case "chunk_size":
			sc.ChunkSize = parseInt64(v)
		case "chunks_per_page":
			sc.ChunksPerPage = parseInt64(v)
		case "total_pages":
			sc.TotalPages = parseInt64(v)
		case "total_chunks":
			sc.TotalChunks = parseInt64(v)
		case "used_chunks":
			sc.UsedChunks = parseInt64(v)
		case "free_chunks":
			sc.FreeChunks = parseInt64(v)
		case "mem_requested":
			sc.MemRequested = parseInt64(v)
		}
	}

	// 合并 stats items，格式: items:<slab_id>:<field>
	for k, v := range itemRaw {
		parts := strings.Split(k, ":")
		if len(parts) != 3 || parts[0] != "items" {
			continue
		}
		id, err := strconv.Atoi(parts[1])
		if err != nil {
			continue
		}
		sc := getOrCreate(id)
		switch parts[2] {
		case "number":
			sc.ItemsNumber = parseInt64(v)
		case "evicted":
			sc.Evicted = parseInt64(v)
		}
	}

	result := make([]SlabClass, 0, len(byID))
	for _, sc := range byID {
		result = append(result, *sc)
	}
	sort.Slice(result, func(i, j int) bool { return result[i].ID < result[j].ID })
	return result, nil
}

func (c *Client) readStatsMap(cmd string) (map[string]string, error) {
	c.mu.Lock()
	defer c.mu.Unlock()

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

	out := make(map[string]string)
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
		if strings.HasPrefix(line, "STAT ") {
			parts := strings.SplitN(strings.TrimPrefix(line, "STAT "), " ", 2)
			if len(parts) == 2 {
				out[parts[0]] = parts[1]
			}
		}
	}
	c.emitLog(cmd, fmt.Sprintf("返回 %d 项统计", len(out)), time.Since(start), nil)
	return out, nil
}

func parseInt64(s string) int64 {
	v, _ := strconv.ParseInt(strings.TrimSpace(s), 10, 64)
	return v
}
