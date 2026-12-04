import 'dart:typed_data';

/// 一条 Memcached 缓存记录（包含二进制值与元数据）。
class MemcachedItem {
  const MemcachedItem({
    required this.key,
    required this.value,
    this.flags = 0,
    this.cas = 0,
    this.size = 0,
    this.exists = false,
  });

  final String key;
  final Uint8List value;
  final int flags;
  final int cas;
  final int size;
  final bool exists;
}

/// 键列表中的元数据（来自 metadump 或 cachedump）。
class KeyMeta {
  const KeyMeta({
    required this.key,
    this.exptime = -1,
    this.size = 0,
    this.slabId = 0,
  });

  final String key;
  final int exptime; // Unix 秒时间戳；-1 或 0 表示永不过期
  final int size;
  final int slabId;

  /// 返回人类可读的剩余过期时间。
  String ttlText([DateTime? now]) {
    if (exptime <= 0) {
      return '永不过期';
    }
    final current = now ?? DateTime.now();
    final target = DateTime.fromMillisecondsSinceEpoch(exptime * 1000);
    final rem = target.difference(current);
    if (rem <= Duration.zero) {
      return '已过期';
    }
    if (rem.inMinutes < 1) {
      return '${rem.inSeconds}s';
    }
    if (rem.inHours < 1) {
      return '${rem.inMinutes}m${rem.inSeconds % 60}s';
    }
    return '${rem.inHours}h${rem.inMinutes % 60}m';
  }
}

/// Key 列表查询结果（附带使用的协议模式）。
class KeyListResult {
  const KeyListResult({
    required this.keys,
    required this.mode,
  });

  final List<KeyMeta> keys;
  final String mode;
}

/// Memcached `stats` 核心运行指标。
class ServerStats {
  const ServerStats({
    this.version = '',
    this.uptime = 0,
    this.currConnections = 0,
    this.currItems = 0,
    this.totalItems = 0,
    this.bytes = 0,
    this.limitMaxBytes = 0,
    this.cmdGet = 0,
    this.cmdSet = 0,
    this.getHits = 0,
    this.getMisses = 0,
    this.evictions = 0,
    this.reclaimed = 0,
    this.raw = const {},
  });

  final String version;
  final int uptime;
  final int currConnections;
  final int currItems;
  final int totalItems;
  final int bytes;
  final int limitMaxBytes;
  final int cmdGet;
  final int cmdSet;
  final int getHits;
  final int getMisses;
  final int evictions;
  final int reclaimed;
  final Map<String, String> raw;

  /// 缓存命中率百分比（0~100）。
  double get hitRatio {
    final total = getHits + getMisses;
    if (total <= 0) return 0;
    return getHits * 100.0 / total;
  }

  /// 内存使用率百分比（0~100）。
  double get memoryUsagePercent {
    if (limitMaxBytes <= 0) return 0;
    return bytes * 100.0 / limitMaxBytes;
  }
}

/// 单个 Slab Class 的内存与驱逐统计。
class SlabClass {
  const SlabClass({
    required this.id,
    this.chunkSize = 0,
    this.chunksPerPage = 0,
    this.totalPages = 0,
    this.totalChunks = 0,
    this.usedChunks = 0,
    this.freeChunks = 0,
    this.itemsNumber = 0,
    this.evicted = 0,
    this.memRequested = 0,
  });

  final int id;
  final int chunkSize;
  final int chunksPerPage;
  final int totalPages;
  final int totalChunks;
  final int usedChunks;
  final int freeChunks;
  final int itemsNumber;
  final int evicted;
  final int memRequested;

  /// Chunk 利用率百分比（0~100）。
  double get usagePercent {
    if (totalChunks <= 0) return 0;
    return usedChunks * 100.0 / totalChunks;
  }
}

/// 监控折线图的时间采样点。
class StatSample {
  const StatSample({
    required this.seq,
    required this.at,
    required this.getQps,
    required this.setQps,
    required this.hitRatio,
  });

  /// 单调递增的采样序号（用于折线图平滑推进，避免满窗口后整体形变抖动）。
  final int seq;
  final DateTime at;
  final double getQps;
  final double setQps;
  final double hitRatio;
}
