import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fluent_ui/fluent_ui.dart';

import '../core/config/connection_store.dart';
import '../core/memcached/client.dart';
import '../core/memcached/models.dart';

/// 主侧边栏导航页签。
enum AppSection {
  data('数据管理', FluentIcons.database),
  monitor('实时监控', FluentIcons.line_chart),
  slabs('内存分配', FluentIcons.bar_chart_vertical),
  cli('命令控制台', FluentIcons.command_prompt);

  const AppSection(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// 缓存值预览格式。
enum ValuePreviewFormat {
  text('纯文本'),
  json('JSON 格式化');

  const ValuePreviewFormat(this.label);

  final String label;
}

/// 轻量级局部通知通道，避免单一 ChangeNotifier 触发整棵 Widget 树重建。
class _SignalNotifier extends ChangeNotifier {
  void emit() => notifyListeners();
}

/// 全局应用状态控制器（按模块拆分细粒度通知通道，支持乐观更新与防竞态加载）。
class AppController extends ChangeNotifier {
  AppController({ConnectionStore? store})
      : _store = store ?? ConnectionStore(path: ConnectionStore.defaultPath());

  ConnectionStore _store;
  MemcachedClient? _client;
  Timer? _monitorTimer;
  Timer? _dataRefreshTimer;

  // 细粒度刷新通道：各视图仅监听自己关心的状态片段
  final _SignalNotifier _navSignal = _SignalNotifier();
  final _SignalNotifier _connectionSignal = _SignalNotifier();
  final _SignalNotifier _statusSignal = _SignalNotifier();
  final _SignalNotifier _dataSignal = _SignalNotifier();
  final _SignalNotifier _monitorSignal = _SignalNotifier();
  final _SignalNotifier _slabsSignal = _SignalNotifier();
  final _SignalNotifier _cliSignal = _SignalNotifier();

  Listenable get navListenable => _navSignal;
  Listenable get connectionListenable => _connectionSignal;
  Listenable get statusListenable => _statusSignal;
  Listenable get dataListenable => _dataSignal;
  Listenable get monitorListenable => _monitorSignal;
  Listenable get slabsListenable => _slabsSignal;
  Listenable get cliListenable => _cliSignal;

  // 布局状态
  AppSection activeSection = AppSection.data;

  // 连接状态
  bool connected = false;
  bool connecting = false;
  String serverVersion = '';
  Duration latency = Duration.zero;
  String statusMessage = '未连接，请选择或新建 Memcached 实例';
  bool statusIsError = false;

  // 数据管理视图状态
  List<KeyMeta> keys = [];
  int keysRevision = 0; // 列表变更版本号，用于视图侧 O(1) 缓存命中判断
  String keysMode = '';
  String keyFilter = '';
  bool loadingKeys = false;
  bool loadingItem = false;
  int _itemLoadSeq = 0;
  String? selectedKey;
  MemcachedItem? selectedItem;
  ValuePreviewFormat valueFormat = ValuePreviewFormat.text;
  bool multiSelectMode = false;
  final Set<String> checkedKeys = {};
  int dataRefreshIntervalSec = 0; // 0 表示关闭自动刷新

  // 监控与 Slab 状态
  ServerStats? stats;
  ServerStats? _prevStats;
  DateTime? _prevStatsAt;
  int _sampleSeq = 0;
  final List<StatSample> samples = [];
  List<SlabClass> slabs = [];
  bool autoRefresh = true;

  // CLI 控制台状态
  final List<String> cliHistory = [];
  String cliOutput = '输入 Memcached 文本协议命令并回车（例如 stats、version、get mykey）';
  bool runningCli = false;

  List<ConnectionConfig> get connections => _store.connections;
  ConnectionConfig get activeConnection => _store.active;

  List<KeyMeta> get filteredKeys {
    final q = keyFilter.trim().toLowerCase();
    if (q.isEmpty) return keys;
    return keys.where((k) => k.key.toLowerCase().contains(q)).toList();
  }

  /// 初始化：加载持久化连接配置。
  Future<void> init() async {
    _store = await ConnectionStore.load(ConnectionStore.defaultPath());
    _connectionSignal.emit();
    notifyListeners();
  }

  @override
  void dispose() {
    _stopMonitorTimer();
    _stopDataRefreshTimer();
    _client?.close();
    _navSignal.dispose();
    _connectionSignal.dispose();
    _statusSignal.dispose();
    _dataSignal.dispose();
    _monitorSignal.dispose();
    _slabsSignal.dispose();
    _cliSignal.dispose();
    super.dispose();
  }

  // ---- 外观与导航控制 ----

  void setSection(AppSection section) {
    if (activeSection == section) return;
    activeSection = section;
    _navSignal.emit();
    if (connected) {
      if (section == AppSection.monitor) {
        refreshStats();
      } else if (section == AppSection.slabs) {
        refreshSlabs();
      }
    }
  }

  // ---- 连接管理 ----

  Future<void> saveConnection(ConnectionConfig config,
      {bool activate = false}) async {
    _store.upsert(config);
    if (activate) {
      _store.activeId = config.id;
    }
    await _store.save();
    _connectionSignal.emit();
  }

  Future<void> deleteConnection(String id) async {
    final wasActive = _store.activeId == id;
    _store.delete(id);
    await _store.save();
    if (wasActive && connected) {
      await disconnect();
    } else {
      _connectionSignal.emit();
    }
  }

  Future<void> selectConnection(String id, {bool autoConnect = false}) async {
    if (_store.activeId == id && connected) return;
    _store.activeId = id;
    await _store.save();
    await disconnect(silent: true);
    if (autoConnect) {
      await connectActive();
    } else {
      _connectionSignal.emit();
    }
  }

  /// 连接当前选中的 Memcached 实例。
  Future<void> connectActive() async {
    if (connecting) return;
    final conn = activeConnection;
    connecting = true;
    _setStatus('正在连接 ${conn.addr} ...');
    _connectionSignal.emit();
    _dataSignal.emit();

    await _client?.close();
    final client = MemcachedClient(
      host: conn.normalizedHost,
      port: conn.normalizedPort,
      timeout: conn.timeout,
    );

    try {
      final res = await client.ping();
      _client = client;
      connected = true;
      connecting = false;
      serverVersion = res.version;
      latency = res.latency;
      _prevStats = null;
      _prevStatsAt = null;
      _sampleSeq = 0;
      samples.clear();
      _setStatus(
        '已连接 ${conn.name} (${conn.addr}) · v$serverVersion · ${latency.inMilliseconds}ms',
      );
      _emitAllViews();

      _startMonitorTimer();
      _startDataRefreshTimer();
      // 仅按当前所在视图拉取数据，减少远程高延迟下的首屏阻塞
      switch (activeSection) {
        case AppSection.data:
          await refreshKeys();
        case AppSection.monitor:
          await refreshStats();
        case AppSection.slabs:
          await refreshSlabs();
        case AppSection.cli:
          break;
      }
    } catch (e) {
      await client.close();
      _client = null;
      connected = false;
      connecting = false;
      serverVersion = '';
      _setStatus('连接失败: $e', isError: true);
      _connectionSignal.emit();
      _dataSignal.emit();
    }
  }

  /// 断开当前连接。
  Future<void> disconnect({bool silent = false}) async {
    _stopMonitorTimer();
    _stopDataRefreshTimer();
    await _client?.close();
    _client = null;
    connected = false;
    connecting = false;
    serverVersion = '';
    keys = [];
    keysRevision++;
    loadingKeys = false;
    loadingItem = false;
    selectedKey = null;
    selectedItem = null;
    multiSelectMode = false;
    checkedKeys.clear();
    stats = null;
    slabs = [];
    _sampleSeq = 0;
    samples.clear();
    if (!silent) {
      _setStatus('已断开连接');
    }
    _emitAllViews();
  }

  // ---- 数据管理 (KV) ----

  void setKeyFilter(String value) {
    keyFilter = value;
    _dataSignal.emit();
  }

  void setValueFormat(ValuePreviewFormat format) {
    if (valueFormat == format) return;
    valueFormat = format;
    _dataSignal.emit();
  }

  /// 设置数据管理页面的自动刷新间隔（秒）；0 表示关闭。
  void setDataRefreshInterval(int seconds) {
    dataRefreshIntervalSec = seconds > 0 ? seconds : 0;
    if (dataRefreshIntervalSec > 0 && connected) {
      _startDataRefreshTimer();
    } else {
      _stopDataRefreshTimer();
    }
    _dataSignal.emit();
  }

  /// 切换列表多选模式；退出时自动清空已选项。
  void toggleMultiSelectMode([bool? enabled]) {
    final next = enabled ?? !multiSelectMode;
    if (multiSelectMode == next) return;
    multiSelectMode = next;
    if (!next) {
      checkedKeys.clear();
    }
    _dataSignal.emit();
  }

  /// 勾选或取消勾选单个缓存键。
  void toggleKeyChecked(String key) {
    if (checkedKeys.contains(key)) {
      checkedKeys.remove(key);
    } else {
      checkedKeys.add(key);
    }
    _dataSignal.emit();
  }

  /// 批量勾选指定的缓存键集合。
  void selectKeys(Iterable<String> targetKeys) {
    checkedKeys.addAll(targetKeys);
    _dataSignal.emit();
  }

  /// 清空已勾选的缓存键。
  void clearCheckedKeys() {
    if (checkedKeys.isEmpty) return;
    checkedKeys.clear();
    _dataSignal.emit();
  }

  Future<void> refreshKeys({bool silent = false}) async {
    final client = _client;
    if (client == null || !connected) return;
    if (!silent) {
      loadingKeys = true;
      _dataSignal.emit();
    }
    try {
      final res = await client.listKeys(limit: 2000);
      keys = res.keys;
      keysRevision++;
      keysMode = res.mode;
      // 若当前选中的 Key 已不存在，清空选中状态
      final validKeySet = keys.map((k) => k.key).toSet();
      checkedKeys.removeWhere((k) => !validKeySet.contains(k));
      if (selectedKey != null && !validKeySet.contains(selectedKey)) {
        selectedKey = null;
        selectedItem = null;
        loadingItem = false;
      }
      if (!silent) {
        _setStatus('已加载 ${keys.length} 条缓存（$keysMode）');
      }
    } catch (e) {
      if (!silent) {
        _setStatus('加载缓存列表失败：$e', isError: true);
      }
    } finally {
      loadingKeys = false;
      _dataSignal.emit();
    }
  }

  Future<void> selectKey(String key) async {
    final client = _client;
    if (client == null || !connected) return;
    final seq = ++_itemLoadSeq;
    selectedKey = key;
    loadingItem = true;
    _dataSignal.emit();
    try {
      final item = await client.gets(key);
      // 丢弃过期请求，防止快速切换 Key 时旧响应覆盖新选中项
      if (seq != _itemLoadSeq || selectedKey != key) return;
      selectedItem = item;
      loadingItem = false;
      if (item.exists) {
        _upsertLocalKeyMeta(
          KeyMeta(
            key: item.key,
            size: item.size,
            exptime: _existingExptime(item.key),
            slabId: _existingSlabId(item.key),
          ),
        );
      } else {
        _setStatus('缓存项 "$key" 已过期或不存在', isError: true);
      }
    } catch (e) {
      if (seq != _itemLoadSeq || selectedKey != key) return;
      loadingItem = false;
      _setStatus('读取缓存项 "$key" 失败：$e', isError: true);
    }
    _dataSignal.emit();
  }

  Future<String?> storeKey({
    required String op,
    required String key,
    required String valueText,
    int flags = 0,
    int exptime = 0,
  }) async {
    final client = _client;
    if (client == null || !connected) return null;
    try {
      final bytes = Uint8List.fromList(utf8.encode(valueText));
      final resp = await client.store(
        op: op,
        key: key,
        value: bytes,
        flags: flags,
        exptime: exptime,
      );
      _setStatus('写入 "$key" 完成（$resp）', isError: resp != 'STORED');
      if (resp == 'STORED') {
        final resolvedExp = _normalizeExptime(exptime);
        _upsertLocalKeyMeta(
          KeyMeta(
            key: key,
            size: bytes.length,
            exptime: resolvedExp,
            slabId: _existingSlabId(key),
          ),
        );
        await selectKey(key);
      } else {
        _dataSignal.emit();
      }
      return resp;
    } catch (e) {
      _setStatus('写入 "$key" 失败：$e', isError: true);
      return null;
    }
  }

  /// 乐观删除单个缓存键：先立即更新 UI，网络失败时自动回滚。
  Future<void> deleteKey(String key) async {
    final client = _client;
    if (client == null || !connected) return;

    final removedIdx = keys.indexWhere((k) => k.key == key);
    final removedMeta = removedIdx >= 0 ? keys[removedIdx] : null;
    final wasSelected = selectedKey == key;
    final prevItem = wasSelected ? selectedItem : null;
    final wasChecked = checkedKeys.remove(key);

    if (removedIdx >= 0) {
      keys.removeAt(removedIdx);
      keysRevision++;
    }
    if (wasSelected) {
      selectedKey = null;
      selectedItem = null;
      loadingItem = false;
    }
    _dataSignal.emit();

    try {
      final resp = await client.delete(key);
      _setStatus('删除 "$key" 完成（$resp）', isError: resp != 'DELETED');
      if (resp != 'DELETED' && resp != 'NOT_FOUND') {
        _restoreDeletedKey(removedMeta, wasSelected, prevItem, wasChecked);
      }
    } catch (e) {
      _restoreDeletedKey(removedMeta, wasSelected, prevItem, wasChecked);
      _setStatus('删除 "$key" 失败：$e', isError: true);
    }
  }

  void _restoreDeletedKey(
    KeyMeta? meta,
    bool wasSelected,
    MemcachedItem? prevItem,
    bool wasChecked,
  ) {
    if (meta != null) {
      _upsertLocalKeyMeta(meta);
    }
    if (wasChecked && meta != null) {
      checkedKeys.add(meta.key);
    }
    if (wasSelected && meta != null && selectedKey == null) {
      selectedKey = meta.key;
      selectedItem = prevItem;
    }
    _dataSignal.emit();
  }

  /// 批量删除多个缓存键：采用乐观 UI 更新 + 管道化批量网络删除（1 RTT）。
  Future<void> deleteKeys(Iterable<String> targetKeys) async {
    final client = _client;
    if (client == null || !connected) return;
    final list = targetKeys.toList();
    if (list.isEmpty) return;

    final targetSet = list.toSet();
    final backupMetas = <String, KeyMeta>{};
    for (final k in keys) {
      if (targetSet.contains(k.key)) {
        backupMetas[k.key] = k;
      }
    }

    // 乐观移除 UI，消除高延迟下的点击卡顿感
    keys.removeWhere((k) => targetSet.contains(k.key));
    keysRevision++;
    checkedKeys.removeAll(targetSet);
    if (selectedKey != null && targetSet.contains(selectedKey)) {
      selectedKey = null;
      selectedItem = null;
      loadingItem = false;
    }
    if (checkedKeys.isEmpty) {
      multiSelectMode = false;
    }
    _dataSignal.emit();

    try {
      final results = await client.deleteBatch(list);
      var deletedCount = 0;
      var failedCount = 0;
      for (final key in list) {
        final resp = results[key];
        if (resp == 'DELETED' || resp == 'NOT_FOUND') {
          if (resp == 'DELETED') deletedCount++;
        } else {
          failedCount++;
          final meta = backupMetas[key];
          if (meta != null) _upsertLocalKeyMeta(meta);
        }
      }
      if (failedCount > 0) {
        _dataSignal.emit();
      }
      _setStatus(
        failedCount == 0
            ? '已批量删除 $deletedCount 条缓存'
            : '批量删除完成：成功 $deletedCount 条，失败 $failedCount 条',
        isError: failedCount > 0,
      );
    } catch (e) {
      // 网络异常时完整回滚
      for (final meta in backupMetas.values) {
        _upsertLocalKeyMeta(meta);
      }
      _dataSignal.emit();
      _setStatus('批量删除失败：$e', isError: true);
    }
  }

  Future<void> touchKey(String key, int exptime) async {
    final client = _client;
    if (client == null || !connected) return;

    final idx = keys.indexWhere((k) => k.key == key);
    final oldMeta = idx >= 0 ? keys[idx] : null;
    if (oldMeta != null) {
      keys[idx] = KeyMeta(
        key: oldMeta.key,
        size: oldMeta.size,
        slabId: oldMeta.slabId,
        exptime: _normalizeExptime(exptime),
      );
      keysRevision++;
      _dataSignal.emit();
    }

    try {
      final resp = await client.touch(key, exptime);
      _setStatus('更新 "$key" 过期时间完成（$resp）', isError: resp != 'TOUCHED');
      if (resp != 'TOUCHED' && oldMeta != null) {
        _upsertLocalKeyMeta(oldMeta);
        _dataSignal.emit();
      }
    } catch (e) {
      if (oldMeta != null) {
        _upsertLocalKeyMeta(oldMeta);
        _dataSignal.emit();
      }
      _setStatus('更新过期时间失败：$e', isError: true);
    }
  }

  Future<void> incrOrDecrKey(String key, int delta, {required bool isIncr}) async {
    final client = _client;
    if (client == null || !connected) return;
    final opName = isIncr ? '数值加' : '数值减';
    try {
      final resp = isIncr
          ? await client.incr(key, delta)
          : await client.decr(key, delta);
      _setStatus('$opName "$key"（步长 $delta）结果：$resp');
      await selectKey(key);
    } catch (e) {
      _setStatus('$opName失败：$e', isError: true);
    }
  }

  Future<void> flushAll() async {
    final client = _client;
    if (client == null || !connected) return;
    try {
      final resp = await client.flushAll();
      _setStatus('已清空全部缓存（$resp）');
      keys = [];
      keysRevision++;
      selectedKey = null;
      selectedItem = null;
      loadingItem = false;
      checkedKeys.clear();
      multiSelectMode = false;
      _dataSignal.emit();
      await refreshKeys();
      await refreshStats();
      await refreshSlabs();
    } catch (e) {
      _setStatus('清空全部缓存失败：$e', isError: true);
    }
  }

  // ---- 监控与 Slab ----

  void setAutoRefresh(bool enabled) {
    if (autoRefresh == enabled) return;
    autoRefresh = enabled;
    if (enabled && connected) {
      _startMonitorTimer();
    } else {
      _stopMonitorTimer();
    }
    _monitorSignal.emit();
  }

  Future<void> refreshStats() async {
    final client = _client;
    if (client == null || !connected) return;
    try {
      final now = DateTime.now();
      final current = await client.stats();
      stats = current;

      if (_prevStats != null && _prevStatsAt != null) {
        final dt = now.difference(_prevStatsAt!).inMilliseconds / 1000.0;
        if (dt > 0.2) {
          final getQps =
              ((current.cmdGet - _prevStats!.cmdGet) / dt).clamp(0.0, 1e9);
          final setQps =
              ((current.cmdSet - _prevStats!.cmdSet) / dt).clamp(0.0, 1e9);
          samples.add(
            StatSample(
              seq: _sampleSeq++,
              at: now,
              getQps: getQps,
              setQps: setQps,
              hitRatio: current.hitRatio,
            ),
          );
          if (samples.length > 60) {
            samples.removeAt(0);
          }
        }
      } else {
        samples.add(
          StatSample(
            seq: _sampleSeq++,
            at: now,
            getQps: 0,
            setQps: 0,
            hitRatio: current.hitRatio,
          ),
        );
      }

      _prevStats = current;
      _prevStatsAt = now;
      _monitorSignal.emit();
    } catch (e) {
      _setStatus('获取监控统计失败: $e', isError: true);
    }
  }

  Future<void> refreshSlabs() async {
    final client = _client;
    if (client == null || !connected) return;
    try {
      slabs = await client.slabs();
      _slabsSignal.emit();
    } catch (e) {
      _setStatus('获取内存分配统计失败：$e', isError: true);
    }
  }

  // ---- 命令控制台 (CLI) ----

  Future<void> runCliCommand(String raw) async {
    final cmd = raw.trim();
    if (cmd.isEmpty) return;
    final client = _client;
    if (client == null || !connected) {
      cliOutput = '错误：请先连接 Memcached 实例';
      _cliSignal.emit();
      return;
    }

    runningCli = true;
    if (cliHistory.isEmpty || cliHistory.first != cmd) {
      cliHistory.insert(0, cmd);
      if (cliHistory.length > 50) {
        cliHistory.removeLast();
      }
    }
    _cliSignal.emit();

    try {
      final resp = await client.rawCommand(cmd);
      cliOutput = '> $cmd\n\n$resp';
      _setStatus('命令执行完成：$cmd');
    } catch (e) {
      cliOutput = '> $cmd\n\n错误：$e';
      _setStatus('命令执行失败：$e', isError: true);
    } finally {
      runningCli = false;
      _cliSignal.emit();
    }
  }

  // ---- 内部辅助 ----

  void _emitAllViews() {
    _connectionSignal.emit();
    _dataSignal.emit();
    _monitorSignal.emit();
    _slabsSignal.emit();
    _cliSignal.emit();
  }

  void _startMonitorTimer() {
    _stopMonitorTimer();
    if (!autoRefresh) return;
    _monitorTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!connected || !autoRefresh) return;
      if (activeSection == AppSection.monitor) {
        refreshStats();
      } else if (activeSection == AppSection.slabs) {
        refreshSlabs();
      }
    });
  }

  void _stopMonitorTimer() {
    _monitorTimer?.cancel();
    _monitorTimer = null;
  }

  void _startDataRefreshTimer() {
    _stopDataRefreshTimer();
    if (dataRefreshIntervalSec <= 0 || !connected) return;
    _dataRefreshTimer = Timer.periodic(
      Duration(seconds: dataRefreshIntervalSec),
      (_) {
        if (!connected ||
            dataRefreshIntervalSec <= 0 ||
            activeSection != AppSection.data ||
            loadingKeys) {
          return;
        }
        refreshKeys(silent: true);
      },
    );
  }

  void _stopDataRefreshTimer() {
    _dataRefreshTimer?.cancel();
    _dataRefreshTimer = null;
  }

  void _setStatus(String msg, {bool isError = false}) {
    if (statusMessage == msg && statusIsError == isError) return;
    statusMessage = msg;
    statusIsError = isError;
    _statusSignal.emit();
  }

  void _upsertLocalKeyMeta(KeyMeta meta) {
    final idx = keys.indexWhere((k) => k.key == meta.key);
    if (idx >= 0) {
      keys[idx] = meta;
    } else {
      keys.add(meta);
      keys.sort((a, b) => a.key.compareTo(b.key));
    }
    keysRevision++;
  }

  int _existingExptime(String key) {
    for (final k in keys) {
      if (k.key == key) return k.exptime;
    }
    return -1;
  }

  int _existingSlabId(String key) {
    for (final k in keys) {
      if (k.key == key) return k.slabId;
    }
    return 0;
  }

  /// 将 Memcached 相对秒数（<= 30 天）或绝对 Unix 时间戳统一转为 Unix 秒时间戳。
  int _normalizeExptime(int exptime) {
    if (exptime <= 0) return -1;
    const thirtyDays = 60 * 60 * 24 * 30;
    if (exptime <= thirtyDays) {
      return DateTime.now().millisecondsSinceEpoch ~/ 1000 + exptime;
    }
    return exptime;
  }
}
