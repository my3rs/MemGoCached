import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:memgocached/core/config/connection_store.dart';
import 'package:memgocached/core/memcached/client.dart';

/// 轻量级内存 Mock Memcached 服务端，用于全链路 TCP 协议测试。
class _MockMemcachedServer {
  _MockMemcachedServer({this.supportMetadump = true});

  final bool supportMetadump;
  late final ServerSocket _server;
  final Map<String, ({Uint8List value, int flags, int cas})> _data = {};
  int _nextCas = 1;

  int get port => _server.port;

  Future<void> start() async {
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen(_handleClient);
  }

  Future<void> close() async {
    await _server.close();
  }

  void _handleClient(Socket socket) {
    final buffer = <int>[];
    String? pendingOp;
    String? pendingKey;
    int pendingFlags = 0;
    int pendingBytes = 0;

    socket.listen((chunk) {
      buffer.addAll(chunk);
      while (true) {
        if (pendingOp != null) {
          if (buffer.length < pendingBytes + 2) return;
          final payload = Uint8List.fromList(buffer.sublist(0, pendingBytes));
          buffer.removeRange(0, pendingBytes + 2);
          final op = pendingOp!;
          final key = pendingKey!;
          pendingOp = null;
          pendingKey = null;

          final exists = _data.containsKey(key);
          if (op == 'add' && exists) {
            socket.write('NOT_STORED\r\n');
          } else if (op == 'replace' && !exists) {
            socket.write('NOT_STORED\r\n');
          } else {
            _data[key] = (value: payload, flags: pendingFlags, cas: _nextCas++);
            socket.write('STORED\r\n');
          }
          continue;
        }

        final nl = buffer.indexOf(0x0a);
        if (nl < 0) return;
        final rawLine = buffer.sublist(0, nl);
        buffer.removeRange(0, nl + 1);
        var end = rawLine.length;
        if (end > 0 && rawLine[end - 1] == 0x0d) end--;
        final line = utf8.decode(rawLine.sublist(0, end));
        final parts = line.split(RegExp(r'\s+'));
        if (parts.isEmpty) continue;

        final verb = parts[0].toLowerCase();
        if (verb == 'version') {
          socket.write('VERSION 1.6.28\r\n');
        } else if (verb == 'set' || verb == 'add' || verb == 'replace') {
          pendingOp = verb;
          pendingKey = parts[1];
          pendingFlags = int.parse(parts[2]);
          pendingBytes = int.parse(parts[4]);
        } else if (verb == 'gets' || verb == 'get') {
          final key = parts[1];
          final entry = _data[key];
          if (entry != null) {
            socket.write(
              'VALUE $key ${entry.flags} ${entry.value.length} ${entry.cas}\r\n',
            );
            socket.add(entry.value);
            socket.write('\r\n');
          }
          socket.write('END\r\n');
        } else if (verb == 'delete') {
          final removed = _data.remove(parts[1]) != null;
          socket.write(removed ? 'DELETED\r\n' : 'NOT_FOUND\r\n');
        } else if (verb == 'touch') {
          socket.write(_data.containsKey(parts[1]) ? 'TOUCHED\r\n' : 'NOT_FOUND\r\n');
        } else if (verb == 'incr' || verb == 'decr') {
          final key = parts[1];
          final delta = int.parse(parts[2]);
          final entry = _data[key];
          if (entry == null) {
            socket.write('NOT_FOUND\r\n');
          } else {
            final cur = int.parse(utf8.decode(entry.value));
            final next = verb == 'incr' ? cur + delta : (cur - delta).clamp(0, 1 << 62);
            final bytes = Uint8List.fromList(utf8.encode('$next'));
            _data[key] = (value: bytes, flags: entry.flags, cas: _nextCas++);
            socket.write('$next\r\n');
          }
        } else if (verb == 'flush_all') {
          _data.clear();
          socket.write('OK\r\n');
        } else if (line == 'lru_crawler metadump all') {
          if (!supportMetadump) {
            socket.write('ERROR\r\n');
          } else {
            for (final e in _data.entries) {
              socket.write(
                'key=${Uri.encodeQueryComponent(e.key)} exp=-1 la=1700000000 cas=${e.value.cas} fetch=yes cls=1 size=${e.value.value.length}\r\n',
              );
            }
            socket.write('END\r\n');
          }
        } else if (line == 'stats') {
          socket.write('STAT version 1.6.28\r\n');
          socket.write('STAT curr_items ${_data.length}\r\n');
          socket.write('STAT get_hits 80\r\n');
          socket.write('STAT get_misses 20\r\n');
          socket.write('STAT bytes 1024\r\n');
          socket.write('STAT limit_maxbytes 4096\r\n');
          socket.write('END\r\n');
        } else if (line == 'stats items') {
          socket.write('STAT items:1:number ${_data.length}\r\n');
          socket.write('STAT items:1:evicted 2\r\n');
          socket.write('END\r\n');
        } else if (line == 'stats slabs') {
          socket.write('STAT 1:chunk_size 96\r\n');
          socket.write('STAT 1:total_pages 1\r\n');
          socket.write('STAT 1:total_chunks 100\r\n');
          socket.write('STAT 1:used_chunks 25\r\n');
          socket.write('END\r\n');
        } else if (line.startsWith('stats cachedump ')) {
          for (final e in _data.entries) {
            socket.write('ITEM ${e.key} [${e.value.value.length} b; 0 s]\r\n');
          }
          socket.write('END\r\n');
        } else {
          socket.write('ERROR\r\n');
        }
      }
    });
  }
}

void main() {
  test('MemcachedClient 完整协议交互', () async {
    final server = _MockMemcachedServer(supportMetadump: true);
    await server.start();
    final client = MemcachedClient(
      host: '127.0.0.1',
      port: server.port,
    );

    try {
      final ping = await client.ping();
      expect(ping.version, '1.6.28');

      expect(
        await client.store(
          op: 'set',
          key: 'counter',
          value: Uint8List.fromList(utf8.encode('10')),
          flags: 7,
        ),
        'STORED',
      );
      expect(
        await client.store(
          op: 'add',
          key: 'counter',
          value: Uint8List.fromList(utf8.encode('99')),
        ),
        'NOT_STORED',
      );

      final item = await client.gets('counter');
      expect(item.exists, isTrue);
      expect(item.flags, 7);
      expect(utf8.decode(item.value), '10');

      expect(await client.incr('counter', 5), '15');
      expect(await client.decr('counter', 3), '12');
      expect(await client.touch('counter', 60), 'TOUCHED');

      final list = await client.listKeys();
      expect(list.mode, 'lru_crawler metadump all');
      expect(list.keys.map((e) => e.key), ['counter']);

      final st = await client.stats();
      expect(st.hitRatio, closeTo(80.0, 0.01));
      expect(st.memoryUsagePercent, closeTo(25.0, 0.01));

      final slabs = await client.slabs();
      expect(slabs.length, 1);
      expect(slabs.first.evicted, 2);
      expect(slabs.first.usagePercent, closeTo(25.0, 0.01));

      final raw = await client.rawCommand('version');
      expect(raw, 'VERSION 1.6.28');

      expect(await client.delete('counter'), 'DELETED');

      // 验证管道化批量删除
      for (var i = 0; i < 5; i++) {
        await client.store(
          op: 'set',
          key: 'batch:$i',
          value: Uint8List.fromList(utf8.encode('v$i')),
        );
      }
      final batchRes = await client.deleteBatch(
        ['batch:0', 'batch:1', 'batch:2', 'batch:missing'],
      );
      expect(batchRes['batch:0'], 'DELETED');
      expect(batchRes['batch:1'], 'DELETED');
      expect(batchRes['batch:2'], 'DELETED');
      expect(batchRes['batch:missing'], 'NOT_FOUND');

      expect(await client.flushAll(), 'OK');
    } finally {
      await client.close();
      await server.close();
    }
  });

  test('MemcachedClient 在旧版服务端自动降级到 stats cachedump', () async {
    final server = _MockMemcachedServer(supportMetadump: false);
    await server.start();
    final client = MemcachedClient(host: '127.0.0.1', port: server.port);

    try {
      await client.store(
        op: 'set',
        key: 'legacy:key',
        value: Uint8List.fromList(utf8.encode('hello')),
      );
      final list = await client.listKeys();
      expect(list.mode, contains('cachedump'));
      expect(list.keys.map((e) => e.key), ['legacy:key']);
    } finally {
      await client.close();
      await server.close();
    }
  });

  test('ConnectionStore 持久化与默认连接回退', () async {
    final tempDir = await Directory.systemTemp.createTemp('memgocached_test_');
    final filePath = '${tempDir.path}/connections.json';
    try {
      final store = await ConnectionStore.load(filePath);
      expect(store.connections.length, 1);
      expect(store.active.addr, '127.0.0.1:11211');

      store.upsert(
        const ConnectionConfig(
          id: 'lab-1',
          name: '机房测试节点',
          host: '192.168.1.10',
          port: 11212,
          tag: '机房',
        ),
      );
      store.activeId = 'lab-1';
      await store.save();

      final reloaded = await ConnectionStore.load(filePath);
      expect(reloaded.connections.length, 2);
      expect(reloaded.active.name, '机房测试节点');
      expect(reloaded.active.addr, '192.168.1.10:11212');
    } finally {
      await tempDir.delete(recursive: true);
    }
  });
}
