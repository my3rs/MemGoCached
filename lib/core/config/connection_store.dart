import 'dart:convert';
import 'dart:io';

/// Memcached 连接配置。
class ConnectionConfig {
  const ConnectionConfig({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    this.timeoutSec = 5,
    this.tag = '',
  });

  final String id;
  final String name;
  final String host;
  final int port;
  final int timeoutSec;
  final String tag;

  /// 返回规范化后的 host。
  String get normalizedHost {
    final trimmed = host.trim();
    return trimmed.isEmpty ? '127.0.0.1' : trimmed;
  }

  /// 返回规范化后的端口。
  int get normalizedPort => port > 0 ? port : 11211;

  /// 返回 host:port 格式地址。
  String get addr => '$normalizedHost:$normalizedPort';

  /// 返回超时时间。
  Duration get timeout => Duration(seconds: timeoutSec > 0 ? timeoutSec : 5);

  ConnectionConfig copyWith({
    String? id,
    String? name,
    String? host,
    int? port,
    int? timeoutSec,
    String? tag,
  }) {
    return ConnectionConfig(
      id: id ?? this.id,
      name: name ?? this.name,
      host: host ?? this.host,
      port: port ?? this.port,
      timeoutSec: timeoutSec ?? this.timeoutSec,
      tag: tag ?? this.tag,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'port': port,
        'timeout_sec': timeoutSec,
        'tag': tag,
      };

  factory ConnectionConfig.fromJson(Map<String, dynamic> json) {
    return ConnectionConfig(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '未命名连接',
      host: (json['host'] as String?) ?? '127.0.0.1',
      port: (json['port'] as num?)?.toInt() ?? 11211,
      timeoutSec: (json['timeout_sec'] as num?)?.toInt() ?? 5,
      tag: (json['tag'] as String?) ?? '',
    );
  }
}

/// 本地连接配置的加载与持久化管理。
class ConnectionStore {
  ConnectionStore({
    required this.path,
    List<ConnectionConfig>? connections,
    this.activeId = '',
  }) : connections = List<ConnectionConfig>.from(connections ?? const []) {
    _ensureDefault();
  }

  final String path;
  final List<ConnectionConfig> connections;
  String activeId;

  /// 返回默认配置文件路径（跨平台兼容 macOS / Windows / Linux）。
  static String defaultPath() {
    final env = Platform.environment;
    if (Platform.isMacOS) {
      final home = env['HOME'];
      if (home != null && home.isNotEmpty) {
        return '$home/Library/Application Support/memgocached/connections.json';
      }
    } else if (Platform.isWindows) {
      final appData = env['APPDATA'];
      if (appData != null && appData.isNotEmpty) {
        return '$appData\\memgocached\\connections.json';
      }
    } else {
      final xdg = env['XDG_CONFIG_HOME'];
      if (xdg != null && xdg.isNotEmpty) {
        return '$xdg/memgocached/connections.json';
      }
      final home = env['HOME'];
      if (home != null && home.isNotEmpty) {
        return '$home/.config/memgocached/connections.json';
      }
    }
    return 'memgocached_connections.json';
  }

  /// 从指定路径加载配置；文件不存在时返回默认本机教学配置。
  static Future<ConnectionStore> load(String path) async {
    final file = File(path);
    if (!await file.exists()) {
      return ConnectionStore(path: path);
    }
    try {
      final content = await file.readAsString();
      final decoded = jsonDecode(content);
      if (decoded is! Map<String, dynamic>) {
        return ConnectionStore(path: path);
      }
      final rawList = decoded['connections'];
      final list = <ConnectionConfig>[];
      if (rawList is List) {
        for (final item in rawList) {
          if (item is Map<String, dynamic>) {
            list.add(ConnectionConfig.fromJson(item));
          }
        }
      }
      return ConnectionStore(
        path: path,
        connections: list,
        activeId: (decoded['active_id'] as String?) ?? '',
      );
    } catch (_) {
      return ConnectionStore(path: path);
    }
  }

  /// 持久化当前连接到磁盘。
  Future<void> save() async {
    final file = File(path);
    final dir = file.parent;
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final payload = const JsonEncoder.withIndent('  ').convert({
      'connections': connections.map((c) => c.toJson()).toList(),
      'active_id': activeId,
    });
    await file.writeAsString(payload);
  }

  /// 获取当前选中的连接。
  ConnectionConfig get active {
    for (final c in connections) {
      if (c.id == activeId) return c;
    }
    _ensureDefault();
    return connections.first;
  }

  /// 新增或更新连接配置。
  void upsert(ConnectionConfig config) {
    final normalized = config.copyWith(
      port: config.port > 0 ? config.port : 11211,
      timeoutSec: config.timeoutSec > 0 ? config.timeoutSec : 5,
    );
    final idx = connections.indexWhere((c) => c.id == normalized.id);
    if (idx >= 0) {
      connections[idx] = normalized;
    } else {
      connections.add(normalized);
      if (activeId.isEmpty) {
        activeId = normalized.id;
      }
    }
  }

  /// 删除指定 ID 的连接配置。
  void delete(String id) {
    connections.removeWhere((c) => c.id == id);
    if (activeId == id) {
      activeId = connections.isNotEmpty ? connections.first.id : '';
    }
    _ensureDefault();
  }

  void _ensureDefault() {
    if (connections.isEmpty) {
      connections.add(
        const ConnectionConfig(
          id: 'local-default',
          name: '本机 Memcached',
          host: '127.0.0.1',
          port: 11211,
          timeoutSec: 5,
          tag: '教学本机',
        ),
      );
    }
    if (activeId.isEmpty || !connections.any((c) => c.id == activeId)) {
      activeId = connections.first.id;
    }
  }
}
