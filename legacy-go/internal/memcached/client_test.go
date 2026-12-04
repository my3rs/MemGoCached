package memcached

import (
	"bufio"
	"fmt"
	"io"
	"net"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"
)

type mockEntry struct {
	value []byte
	flags uint32
	cas   uint64
	exp   int64
}

type mockServer struct {
	mu              sync.Mutex
	items           map[string]mockEntry
	nextCAS         uint64
	disableMetadump bool
}

func startMockServer(t *testing.T, disableMetadump bool) *mockServer {
	t.Helper()
	return &mockServer{
		items:           make(map[string]mockEntry),
		nextCAS:         1,
		disableMetadump: disableMetadump,
	}
}

func (s *mockServer) dial() (net.Conn, error) {
	clientConn, serverConn := net.Pipe()
	go s.handleConn(serverConn)
	return clientConn, nil
}

func (s *mockServer) handleConn(conn net.Conn) {
	defer conn.Close()
	r := bufio.NewReader(conn)
	w := bufio.NewWriter(conn)

	for {
		line, err := r.ReadString('\n')
		if err != nil {
			return
		}
		line = strings.TrimRight(line, "\r\n")
		fields := strings.Fields(line)
		if len(fields) == 0 {
			continue
		}

		switch fields[0] {
		case "version":
			_, _ = w.WriteString("VERSION 1.6.22\r\n")
		case "flush_all":
			s.mu.Lock()
			s.items = make(map[string]mockEntry)
			s.mu.Unlock()
			_, _ = w.WriteString("OK\r\n")
		case "set", "add", "replace":
			key := fields[1]
			flags, _ := strconv.ParseUint(fields[2], 10, 32)
			exp, _ := strconv.ParseInt(fields[3], 10, 64)
			size, _ := strconv.Atoi(fields[4])
			buf := make([]byte, size+2)
			if _, err := io.ReadFull(r, buf); err != nil {
				return
			}
			s.mu.Lock()
			_, exists := s.items[key]
			switch {
			case fields[0] == "add" && exists:
				_, _ = w.WriteString("NOT_STORED\r\n")
			case fields[0] == "replace" && !exists:
				_, _ = w.WriteString("NOT_STORED\r\n")
			default:
				s.nextCAS++
				s.items[key] = mockEntry{
					value: append([]byte(nil), buf[:size]...),
					flags: uint32(flags),
					cas:   s.nextCAS,
					exp:   exp,
				}
				_, _ = w.WriteString("STORED\r\n")
			}
			s.mu.Unlock()
		case "gets", "get":
			s.mu.Lock()
			for _, k := range fields[1:] {
				if e, ok := s.items[k]; ok {
					if fields[0] == "gets" {
						_, _ = fmt.Fprintf(w, "VALUE %s %d %d %d\r\n", k, e.flags, len(e.value), e.cas)
					} else {
						_, _ = fmt.Fprintf(w, "VALUE %s %d %d\r\n", k, e.flags, len(e.value))
					}
					_, _ = w.Write(e.value)
					_, _ = w.WriteString("\r\n")
				}
			}
			s.mu.Unlock()
			_, _ = w.WriteString("END\r\n")
		case "delete":
			s.mu.Lock()
			if _, ok := s.items[fields[1]]; ok {
				delete(s.items, fields[1])
				_, _ = w.WriteString("DELETED\r\n")
			} else {
				_, _ = w.WriteString("NOT_FOUND\r\n")
			}
			s.mu.Unlock()
		case "touch":
			s.mu.Lock()
			if e, ok := s.items[fields[1]]; ok {
				exp, _ := strconv.ParseInt(fields[2], 10, 64)
				e.exp = exp
				s.items[fields[1]] = e
				_, _ = w.WriteString("TOUCHED\r\n")
			} else {
				_, _ = w.WriteString("NOT_FOUND\r\n")
			}
			s.mu.Unlock()
		case "incr", "decr":
			s.mu.Lock()
			e, ok := s.items[fields[1]]
			if !ok {
				_, _ = w.WriteString("NOT_FOUND\r\n")
			} else {
				cur, _ := strconv.ParseUint(string(e.value), 10, 64)
				delta, _ := strconv.ParseUint(fields[2], 10, 64)
				if fields[0] == "incr" {
					cur += delta
				} else if cur > delta {
					cur -= delta
				} else {
					cur = 0
				}
				e.value = []byte(strconv.FormatUint(cur, 10))
				s.items[fields[1]] = e
				_, _ = fmt.Fprintf(w, "%d\r\n", cur)
			}
			s.mu.Unlock()
		case "lru_crawler":
			if s.disableMetadump {
				_, _ = w.WriteString("ERROR\r\n")
			} else {
				s.mu.Lock()
				for k, e := range s.items {
					_, _ = fmt.Fprintf(w, "key=%s exp=%d la=1700000000 cas=%d fetch=yes cls=1 size=%d\r\n", k, e.exp, e.cas, len(e.value))
				}
				s.mu.Unlock()
				_, _ = w.WriteString("END\r\n")
			}
		case "stats":
			s.handleStats(w, fields)
		default:
			_, _ = w.WriteString("ERROR\r\n")
		}
		_ = w.Flush()
	}
}

func (s *mockServer) handleStats(w *bufio.Writer, fields []string) {
	if len(fields) == 1 {
		_, _ = w.WriteString("STAT version 1.6.22\r\n")
		_, _ = w.WriteString("STAT uptime 3600\r\n")
		_, _ = w.WriteString("STAT curr_connections 5\r\n")
		_, _ = w.WriteString("STAT curr_items 2\r\n")
		_, _ = w.WriteString("STAT bytes 512\r\n")
		_, _ = w.WriteString("STAT limit_maxbytes 67108864\r\n")
		_, _ = w.WriteString("STAT cmd_get 100\r\n")
		_, _ = w.WriteString("STAT cmd_set 20\r\n")
		_, _ = w.WriteString("STAT get_hits 80\r\n")
		_, _ = w.WriteString("STAT get_misses 20\r\n")
		_, _ = w.WriteString("STAT evictions 1\r\n")
		_, _ = w.WriteString("END\r\n")
		return
	}
	switch fields[1] {
	case "slabs":
		_, _ = w.WriteString("STAT 1:chunk_size 96\r\n")
		_, _ = w.WriteString("STAT 1:chunks_per_page 10922\r\n")
		_, _ = w.WriteString("STAT 1:total_pages 1\r\n")
		_, _ = w.WriteString("STAT 1:total_chunks 10922\r\n")
		_, _ = w.WriteString("STAT 1:used_chunks 10\r\n")
		_, _ = w.WriteString("STAT 1:free_chunks 10912\r\n")
		_, _ = w.WriteString("STAT 2:chunk_size 120\r\n")
		_, _ = w.WriteString("STAT 2:total_pages 1\r\n")
		_, _ = w.WriteString("STAT 2:total_chunks 8738\r\n")
		_, _ = w.WriteString("STAT 2:used_chunks 4\r\n")
		_, _ = w.WriteString("END\r\n")
	case "items":
		_, _ = w.WriteString("STAT items:1:number 10\r\n")
		_, _ = w.WriteString("STAT items:1:evicted 0\r\n")
		_, _ = w.WriteString("STAT items:2:number 4\r\n")
		_, _ = w.WriteString("STAT items:2:evicted 1\r\n")
		_, _ = w.WriteString("END\r\n")
	case "cachedump":
		s.mu.Lock()
		for k, e := range s.items {
			_, _ = fmt.Fprintf(w, "ITEM %s [%d b; %d s]\r\n", k, len(e.value), e.exp)
		}
		s.mu.Unlock()
		_, _ = w.WriteString("END\r\n")
	default:
		_, _ = w.WriteString("END\r\n")
	}
}

func TestClientKVAndStats(t *testing.T) {
	srv := startMockServer(t, false)
	var logs []LogEntry
	client := NewClientWithDialer("mock:11211", 2*time.Second, srv.dial, func(e LogEntry) {
		logs = append(logs, e)
	})
	defer client.Close()

	ver, _, err := client.Ping()
	if err != nil || ver != "1.6.22" {
		t.Fatalf("Ping 异常: ver=%q err=%v", ver, err)
	}

	// set / add / replace 测试
	if resp, err := client.Store("set", "user:1", []byte(`{"name":"Alice"}`), 1, 60); err != nil || resp != "STORED" {
		t.Fatalf("set 失败: resp=%q err=%v", resp, err)
	}
	if resp, err := client.Store("add", "user:1", []byte("dup"), 0, 60); err != nil || resp != "NOT_STORED" {
		t.Fatalf("重复 add 应返回 NOT_STORED: resp=%q err=%v", resp, err)
	}
	if resp, err := client.Store("replace", "user:1", []byte(`{"name":"Bob"}`), 2, 120); err != nil || resp != "STORED" {
		t.Fatalf("replace 失败: resp=%q err=%v", resp, err)
	}

	item, err := client.Gets("user:1")
	if err != nil || !item.Exists || string(item.Value) != `{"name":"Bob"}` || item.Flags != 2 {
		t.Fatalf("Gets 异常: %+v err=%v", item, err)
	}

	// incr / decr / touch 测试
	_, _ = client.Store("set", "counter", []byte("10"), 0, 0)
	if resp, err := client.Incr("counter", 5); err != nil || resp != "15" {
		t.Fatalf("Incr 异常: resp=%q err=%v", resp, err)
	}
	if resp, err := client.Decr("counter", 3); err != nil || resp != "12" {
		t.Fatalf("Decr 异常: resp=%q err=%v", resp, err)
	}
	if resp, err := client.Touch("counter", 300); err != nil || resp != "TOUCHED" {
		t.Fatalf("Touch 异常: resp=%q err=%v", resp, err)
	}

	// ListKeys (metadump) 测试
	keys, mode, err := client.ListKeys(100)
	if err != nil || len(keys) != 2 || mode != "lru_crawler metadump all" {
		t.Fatalf("ListKeys 异常: len=%d mode=%q err=%v", len(keys), mode, err)
	}

	// Stats 与 Slabs 测试
	st, err := client.Stats()
	if err != nil || st.HitRatio() != 80 || st.Evictions != 1 {
		t.Fatalf("Stats 异常: %+v err=%v", st, err)
	}
	slabs, err := client.Slabs()
	if err != nil || len(slabs) != 2 || slabs[0].ChunkSize != 96 || slabs[1].Evicted != 1 {
		t.Fatalf("Slabs 异常: %+v err=%v", slabs, err)
	}

	// RawCommand 与 Delete 测试
	rawResp, err := client.RawCommand("get counter")
	if err != nil || !strings.Contains(rawResp, "12") {
		t.Fatalf("RawCommand 异常: resp=%q err=%v", rawResp, err)
	}
	if resp, err := client.Delete("counter"); err != nil || resp != "DELETED" {
		t.Fatalf("Delete 异常: resp=%q err=%v", resp, err)
	}
	if len(logs) == 0 {
		t.Fatal("期望收集到协议日志")
	}
}

func TestListKeysFallbackCachedump(t *testing.T) {
	srv := startMockServer(t, true)
	client := NewClientWithDialer("mock:11211", 2*time.Second, srv.dial, nil)
	defer client.Close()

	_, _ = client.Store("set", "legacy:key", []byte("val"), 0, 0)
	keys, mode, err := client.ListKeys(50)
	if err != nil || len(keys) == 0 || !strings.Contains(mode, "cachedump") {
		t.Fatalf("降级 cachedump 异常: keys=%+v mode=%q err=%v", keys, mode, err)
	}
}
