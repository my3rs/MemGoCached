import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'line_reader.dart';
import 'models.dart';

/// 纯 Dart 实现的 Memcached 文本协议客户端。
class MemcachedClient {
  MemcachedClient({
    required this.host,
    required this.port,
    this.timeout = const Duration(seconds: 5),
  });

  static final RegExp _wsRegex = RegExp(r'\s+');
  static final RegExp _lineBreakRegex = RegExp(r'\r?\n');

  final String host;
  final int port;
  final Duration timeout;

  Socket? _socket;
  SocketByteReader? _reader;
  Future<void> _queue = Future<void>.value();

  String get addr => '$host:$port';

  /// 串行化同一 TCP 连接上的命令，避免并发读写串包。
  Future<T> _synchronized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        final result = await action();
        if (!completer.isCompleted) {
          completer.complete(result);
        }
      } catch (e, st) {
        if (!completer.isCompleted) {
          completer.completeError(e, st);
        }
      }
    });
    return completer.future;
  }

  /// 关闭底层 TCP 连接。
  Future<void> close() => _synchronized(_closeLocked);

  Future<void> _closeLocked() async {
    final reader = _reader;
    final socket = _socket;
    _reader = null;
    _socket = null;
    try {
      await reader?.cancel();
    } catch (_) {}
    try {
      await socket?.close();
    } catch (_) {}
    socket?.destroy();
  }

  Future<void> _ensureConnLocked() async {
    if (_socket != null && _reader != null) {
      return;
    }
    try {
      final socket = await Socket.connect(host, port, timeout: timeout);
      socket.setOption(SocketOption.tcpNoDelay, true);
      _socket = socket;
      _reader = SocketByteReader(socket);
    } catch (e) {
      throw SocketException('连接 $addr 失败: $e');
    }
  }

  Future<void> _writeBytesLocked(List<int> bytes) async {
    final socket = _socket;
    if (socket == null) {
      throw StateError('连接未建立');
    }
    try {
      socket.add(bytes);
      await socket.flush().timeout(timeout);
    } catch (e) {
      await _closeLocked();
      rethrow;
    }
  }

  Future<void> _writeTextLocked(String text) =>
      _writeBytesLocked(utf8.encode(text));

  Future<String> _readLineLocked() async {
    final reader = _reader;
    if (reader == null) {
      throw StateError('连接未建立');
    }
    try {
      return await reader.readLine(timeout);
    } catch (_) {
      await _closeLocked();
      rethrow;
    }
  }

  Future<Uint8List> _readExactLocked(int count) async {
    final reader = _reader;
    if (reader == null) {
      throw StateError('连接未建立');
    }
    try {
      return await reader.readExact(count, timeout);
    } catch (_) {
      await _closeLocked();
      rethrow;
    }
  }

  /// 测试连通性并返回服务端版本号与耗时。
  Future<({String version, Duration latency})> ping() async {
    final sw = Stopwatch()..start();
    final ver = await version();
    sw.stop();
    return (version: ver, latency: sw.elapsed);
  }

  /// 获取 Memcached 服务端版本号。
  Future<String> version() => _synchronized(() async {
        await _ensureConnLocked();
        await _writeTextLocked('version\r\n');
        final line = await _readLineLocked();
        return line.startsWith('VERSION ') ? line.substring(8) : line;
      });

  /// 清空当前实例的全部缓存数据。
  Future<String> flushAll() => _simpleCommand('flush_all');

  /// 获取指定 Key 的完整信息（包含 Flags、Size 与 CAS）。
  Future<MemcachedItem> gets(String rawKey) {
    final key = rawKey.trim();
    if (key.isEmpty) {
      return Future.error(ArgumentError('key 不能为空'));
    }
    return _synchronized(() async {
      await _ensureConnLocked();
      await _writeTextLocked('gets $key\r\n');

      var item = MemcachedItem(key: key, value: Uint8List(0));
      while (true) {
        final line = await _readLineLocked();
        if (line == 'END') break;
        if (_isErrorLine(line)) throw StateError(line);
        if (line.startsWith('VALUE ')) {
          final parts = line.split(_wsRegex);
          if (parts.length < 4) {
            throw FormatException('解析 VALUE 响应失败: $line');
          }
          final flags = int.tryParse(parts[2]) ?? 0;
          final size = int.tryParse(parts[3]) ?? 0;
          final cas = parts.length >= 5 ? (int.tryParse(parts[4]) ?? 0) : 0;
          final buf = await _readExactLocked(size + 2);
          item = MemcachedItem(
            key: parts[1],
            value: Uint8List.sublistView(buf, 0, size),
            flags: flags,
            cas: cas,
            size: size,
            exists: true,
          );
        }
      }
      return item;
    });
  }

  /// 执行写入类命令：set / add / replace / append / prepend。
  Future<String> store({
    required String op,
    required String key,
    required Uint8List value,
    int flags = 0,
    int exptime = 0,
  }) {
    final normalizedOp = op.trim().toLowerCase();
    const allowed = {'set', 'add', 'replace', 'append', 'prepend'};
    if (!allowed.contains(normalizedOp)) {
      return Future.error(ArgumentError('不支持的写入命令: $op'));
    }
    final trimmedKey = key.trim();
    if (trimmedKey.isEmpty) {
      return Future.error(ArgumentError('key 不能为空'));
    }

    return _synchronized(() async {
      final header =
          '$normalizedOp $trimmedKey $flags $exptime ${value.length}';
      await _ensureConnLocked();
      final builder = BytesBuilder(copy: false)
        ..add(utf8.encode('$header\r\n'))
        ..add(value)
        ..add(const [0x0d, 0x0a]);
      await _writeBytesLocked(builder.takeBytes());

      final line = await _readLineLocked();
      if (_isErrorLine(line)) throw StateError(line);
      return line;
    });
  }

  /// 删除指定 Key。
  Future<String> delete(String key) => _simpleCommand('delete ${key.trim()}');

  /// 管道化批量删除多个 Key（大幅降低远程高延迟下的 RTT 次数）。
  /// 返回每个 Key 对应的服务端响应（如 `DELETED` / `NOT_FOUND`）。
  Future<Map<String, String>> deleteBatch(List<String> rawKeys) async {
    final keys = rawKeys
        .map((k) => k.trim())
        .where((k) => k.isNotEmpty)
        .toList();
    if (keys.isEmpty) return const {};

    return _synchronized(() async {
      await _ensureConnLocked();
      final results = <String, String>{};
      const chunkSize = 100;

      for (var offset = 0; offset < keys.length; offset += chunkSize) {
        final end = (offset + chunkSize).clamp(0, keys.length);
        final batch = keys.sublist(offset, end);
        final sb = StringBuffer();
        for (final key in batch) {
          sb.write('delete $key\r\n');
        }
        await _writeTextLocked(sb.toString());
        for (final key in batch) {
          final line = await _readLineLocked();
          if (_isErrorLine(line)) {
            throw StateError(line);
          }
          results[key] = line;
        }
      }
      return results;
    });
  }

  /// 更新指定 Key 的过期时间（秒或 Unix 时间戳）。
  Future<String> touch(String key, int exptime) =>
      _simpleCommand('touch ${key.trim()} $exptime');

  /// 对整数类型的 Key 原子加 delta。
  Future<String> incr(String key, int delta) =>
      _simpleCommand('incr ${key.trim()} $delta');

  /// 对整数类型的 Key 原子减 delta。
  Future<String> decr(String key, int delta) =>
      _simpleCommand('decr ${key.trim()} $delta');

  Future<String> _simpleCommand(String cmd) => _synchronized(() async {
        await _ensureConnLocked();
        await _writeTextLocked('$cmd\r\n');
        final line = await _readLineLocked();
        if (_isErrorLine(line)) throw StateError(line);
        return line;
      });

  /// 获取当前实例中的 Key 列表。
  /// 优先使用 `lru_crawler metadump all`，并始终结合管道化 `stats cachedump` 补充合并去重，
  /// 解决部分 Memcached 1.5.x 版本 metadump 漏键及顺序波动导致刷新结果不完整/不一致的问题。
  Future<KeyListResult> listKeys({int limit = 2000}) async {
    final safeLimit = limit > 0 ? limit : 2000;
    try {
      final metaKeys = await _listKeysMetadump();
      final merged = <String, KeyMeta>{
        for (final k in metaKeys) k.key: k,
      };
      // 始终用管道化 cachedump 补充合并，保证结果完整且仅增加极少 RTT
      try {
        final dumpKeys = await _listKeysCachedump(safeLimit);
        for (final k in dumpKeys) {
          merged.putIfAbsent(k.key, () => k);
        }
      } catch (_) {
        // cachedump 失败时保留 metadump 结果
      }
      final list = merged.values.toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      final truncated =
          list.length > safeLimit ? list.sublist(0, safeLimit) : list;
      return KeyListResult(keys: truncated, mode: 'lru_crawler metadump all');
    } catch (metaErr) {
      try {
        final keys = await _listKeysCachedump(safeLimit);
        final deduped = <String, KeyMeta>{
          for (final k in keys) k.key: k,
        }.values.toList()
          ..sort((a, b) => a.key.compareTo(b.key));
        final truncated = deduped.length > safeLimit
            ? deduped.sublist(0, safeLimit)
            : deduped;
        return KeyListResult(keys: truncated, mode: 'stats cachedump (兼容模式)');
      } catch (fallbackErr) {
        throw StateError(
          'metadump 失败 ($metaErr)，降级 cachedump 也失败: $fallbackErr',
        );
      }
    }
  }

  /// 完整读取 metadump 响应（设置 20000 条安全保护上限防止超大实例 OOM）。
  Future<List<KeyMeta>> _listKeysMetadump() => _synchronized(() async {
        const hardCap = 20000;
        await _ensureConnLocked();
        await _writeTextLocked('lru_crawler metadump all\r\n');
        final result = <KeyMeta>[];
        while (true) {
          final line = await _readLineLocked();
          if (line == 'END') break;
          if (_isErrorLine(line)) throw StateError(line);
          if (result.length < hardCap) {
            final meta = parseMetadumpLine(line);
            if (meta != null) result.add(meta);
          }
        }
        return result;
      });

  /// 通过管道化（Pipelining）一次往返查询所有非空活跃 Slab 的 cachedump。
  Future<List<KeyMeta>> _listKeysCachedump(int limit) async {
    final itemsStats = await _readStatsMap('stats items');
    final slabItemCounts = <int, int>{};
    for (final entry in itemsStats.entries) {
      final parts = entry.key.split(':');
      if (parts.length == 3 && parts[0] == 'items') {
        final id = int.tryParse(parts[1]);
        if (id == null) continue;
        if (parts[2] == 'number') {
          slabItemCounts[id] = _parseInt(entry.value);
        } else {
          slabItemCounts.putIfAbsent(id, () => 0);
        }
      }
    }
    // 仅查询确实包含条目的活跃 Slab，跳过空 Slab
    final activeSlabIds = slabItemCounts.entries
        .where((e) => e.value > 0)
        .map((e) => e.key)
        .toList()
      ..sort();
    if (activeSlabIds.isEmpty) return const [];

    return _cachedumpSlabsPipelined(activeSlabIds, limit);
  }

  /// 一次性管道化发送所有活跃 Slab 的 `stats cachedump` 命令，将 N 次串行 RTT 合并为 1 次。
  Future<List<KeyMeta>> _cachedumpSlabsPipelined(
    List<int> slabIds,
    int limit,
  ) =>
      _synchronized(() async {
        await _ensureConnLocked();
        final sb = StringBuffer();
        for (final slabId in slabIds) {
          sb.write('stats cachedump $slabId $limit\r\n');
        }
        await _writeTextLocked(sb.toString());

        final result = <KeyMeta>[];
        for (final slabId in slabIds) {
          while (true) {
            final line = await _readLineLocked();
            if (line == 'END') break;
            if (_isErrorLine(line)) {
              // 若某个 slab 返回错误则终止该条响应的读取
              break;
            }
            if (line.startsWith('ITEM ')) {
              final meta = parseCachedumpLine(line, slabId);
              if (meta != null) result.add(meta);
            }
          }
        }
        return result;
      });

  /// 获取服务端运行统计。
  Future<ServerStats> stats() async {
    final raw = await _readStatsMap('stats');
    return ServerStats(
      version: raw['version'] ?? '',
      uptime: _parseInt(raw['uptime']),
      currConnections: _parseInt(raw['curr_connections']),
      currItems: _parseInt(raw['curr_items']),
      totalItems: _parseInt(raw['total_items']),
      bytes: _parseInt(raw['bytes']),
      limitMaxBytes: _parseInt(raw['limit_maxbytes']),
      cmdGet: _parseInt(raw['cmd_get']),
      cmdSet: _parseInt(raw['cmd_set']),
      getHits: _parseInt(raw['get_hits']),
      getMisses: _parseInt(raw['get_misses']),
      evictions: _parseInt(raw['evictions']),
      reclaimed: _parseInt(raw['reclaimed']),
      raw: raw,
    );
  }

  /// 获取并合并 `stats slabs` 与 `stats items`，按 Slab ID 升序返回。
  Future<List<SlabClass>> slabs() async {
    final slabRaw = await _readStatsMap('stats slabs');
    Map<String, String> itemRaw = const {};
    try {
      itemRaw = await _readStatsMap('stats items');
    } catch (_) {}

    final byId = <int, _MutableSlab>{};
    _MutableSlab getOrCreate(int id) =>
        byId.putIfAbsent(id, () => _MutableSlab(id));

    for (final entry in slabRaw.entries) {
      final colon = entry.key.indexOf(':');
      if (colon <= 0) continue;
      final id = int.tryParse(entry.key.substring(0, colon));
      if (id == null) continue;
      final field = entry.key.substring(colon + 1);
      final sc = getOrCreate(id);
      switch (field) {
        case 'chunk_size':
          sc.chunkSize = _parseInt(entry.value);
        case 'chunks_per_page':
          sc.chunksPerPage = _parseInt(entry.value);
        case 'total_pages':
          sc.totalPages = _parseInt(entry.value);
        case 'total_chunks':
          sc.totalChunks = _parseInt(entry.value);
        case 'used_chunks':
          sc.usedChunks = _parseInt(entry.value);
        case 'free_chunks':
          sc.freeChunks = _parseInt(entry.value);
        case 'mem_requested':
          sc.memRequested = _parseInt(entry.value);
      }
    }

    for (final entry in itemRaw.entries) {
      final parts = entry.key.split(':');
      if (parts.length != 3 || parts[0] != 'items') continue;
      final id = int.tryParse(parts[1]);
      if (id == null) continue;
      final sc = getOrCreate(id);
      switch (parts[2]) {
        case 'number':
          sc.itemsNumber = _parseInt(entry.value);
        case 'evicted':
          sc.evicted = _parseInt(entry.value);
      }
    }

    final result = byId.values.map((m) => m.toSlabClass()).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return result;
  }

  Future<Map<String, String>> _readStatsMap(String cmd) =>
      _synchronized(() async {
        await _ensureConnLocked();
        await _writeTextLocked('$cmd\r\n');
        final out = <String, String>{};
        while (true) {
          final line = await _readLineLocked();
          if (line == 'END') break;
          if (_isErrorLine(line)) throw StateError(line);
          if (line.startsWith('STAT ')) {
            final body = line.substring(5);
            final sep = body.indexOf(' ');
            if (sep > 0) {
              out[body.substring(0, sep)] = body.substring(sep + 1);
            }
          }
        }
        return out;
      });

  /// 执行用户输入的原始 Memcached 文本协议命令（供命令控制台使用）。
  Future<String> rawCommand(String raw) {
    final cmd = raw.trim();
    if (cmd.isEmpty) {
      return Future.error(ArgumentError('命令不能为空'));
    }
    return _synchronized(() async {
      await _ensureConnLocked();
      final normalized = cmd.replaceAll('\r\n', '\n').replaceAll('\n', '\r\n');
      await _writeTextLocked('$normalized\r\n');
      return _readRawResponseLocked(cmd);
    });
  }

  Future<String> _readRawResponseLocked(String cmd) async {
    final firstLine = cmd.split(_lineBreakRegex).first.trim();
    final fields = firstLine.split(_wsRegex);
    if (fields.isEmpty) return '';
    final verb = fields[0].toLowerCase();

    if (verb == 'get' || verb == 'gets') {
      return _readGetBlockLocked();
    }

    final isMultiLine = verb == 'stats' ||
        (verb == 'lru_crawler' &&
            fields.length >= 2 &&
            fields[1].toLowerCase() == 'metadump');
    if (isMultiLine) {
      final lines = <String>[];
      while (true) {
        final line = await _readLineLocked();
        lines.add(line);
        if (line == 'END' || _isErrorLine(line)) break;
      }
      return lines.join('\n');
    }

    return _readLineLocked();
  }

  Future<String> _readGetBlockLocked() async {
    final sb = StringBuffer();
    while (true) {
      final line = await _readLineLocked();
      sb.writeln(line);
      if (line == 'END' || _isErrorLine(line)) break;
      if (line.startsWith('VALUE ')) {
        final parts = line.split(_wsRegex);
        if (parts.length >= 4) {
          final size = int.tryParse(parts[3]);
          if (size != null && size >= 0) {
            final buf = await _readExactLocked(size + 2);
            sb.writeln(
              utf8.decode(
                Uint8List.sublistView(buf, 0, size),
                allowMalformed: true,
              ),
            );
          }
        }
      }
    }
    return sb.toString().trimRight();
  }

  /// 解析形如 `key=foo exp=-1 la=1700000000 cas=1 fetch=yes cls=1 size=64` 的行。
  static KeyMeta? parseMetadumpLine(String line) {
    var key = '';
    var exp = -1;
    var slabId = 0;
    var size = 0;
    for (final field in line.trim().split(_wsRegex)) {
      final eq = field.indexOf('=');
      if (eq <= 0) continue;
      final k = field.substring(0, eq);
      final v = field.substring(eq + 1);
      switch (k) {
        case 'key':
          try {
            key = Uri.decodeQueryComponent(v);
          } catch (_) {
            key = v;
          }
        case 'exp':
          exp = int.tryParse(v) ?? -1;
        case 'cls':
          slabId = int.tryParse(v) ?? 0;
        case 'size':
          size = int.tryParse(v) ?? 0;
      }
    }
    if (key.isEmpty) return null;
    return KeyMeta(key: key, exptime: exp, size: size, slabId: slabId);
  }

  /// 解析形如 `ITEM <key> [<size> b; <exptime> s]` 的行。
  static KeyMeta? parseCachedumpLine(String line, int slabId) {
    final rest = line.substring(5); // 去掉 "ITEM "
    final bracketIdx = rest.indexOf(' [');
    if (bracketIdx <= 0) return null;
    final key = rest.substring(0, bracketIdx).trim();
    if (key.isEmpty) return null;
    final metaPart = rest
        .substring(bracketIdx + 2)
        .replaceAll('[', '')
        .replaceAll(']', '')
        .trim();
    final parts = metaPart.split(';');
    var size = 0;
    var exp = 0;
    if (parts.isNotEmpty) {
      final sizeFields = parts[0].trim().split(_wsRegex);
      if (sizeFields.isNotEmpty) {
        size = int.tryParse(sizeFields[0]) ?? 0;
      }
    }
    if (parts.length >= 2) {
      final expFields = parts[1].trim().split(_wsRegex);
      if (expFields.isNotEmpty) {
        exp = int.tryParse(expFields[0]) ?? 0;
      }
    }
    return KeyMeta(key: key, size: size, exptime: exp, slabId: slabId);
  }

  static bool _isErrorLine(String line) {
    return line == 'ERROR' ||
        line.startsWith('CLIENT_ERROR') ||
        line.startsWith('SERVER_ERROR') ||
        line.startsWith('BUSY');
  }

  static int _parseInt(String? s) {
    if (s == null) return 0;
    return int.tryParse(s.trim()) ?? 0;
  }
}

class _MutableSlab {
  _MutableSlab(this.id);

  final int id;
  int chunkSize = 0;
  int chunksPerPage = 0;
  int totalPages = 0;
  int totalChunks = 0;
  int usedChunks = 0;
  int freeChunks = 0;
  int itemsNumber = 0;
  int evicted = 0;
  int memRequested = 0;

  SlabClass toSlabClass() => SlabClass(
        id: id,
        chunkSize: chunkSize,
        chunksPerPage: chunksPerPage,
        totalPages: totalPages,
        totalChunks: totalChunks,
        usedChunks: usedChunks,
        freeChunks: freeChunks,
        itemsNumber: itemsNumber,
        evicted: evicted,
        memRequested: memRequested,
      );
}
