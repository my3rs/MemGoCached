import 'dart:async';
import 'dart:convert';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';

import '../../core/memcached/models.dart';
import '../../core/openstack/openstack_key_classifier.dart';
import '../../state/app_controller.dart';
import '../../theme/fluent_app_theme.dart';
import '../dialogs/create_key_dialog.dart';
import '../widgets/json_highlight.dart';
import '../widgets/meta_badge.dart';
import '../widgets/smooth_widgets.dart';

enum _KeySourceFilter {
  all('全部'),
  openstack('OpenStack'),
  custom('自定义');

  const _KeySourceFilter(this.label);

  final String label;
}

/// 数据管理 (KV) 视图：局部刷新、分类与过滤缓存、异步 JSON 解码、骨架屏与平滑动效。
class DataView extends StatefulWidget {
  const DataView({super.key, required this.controller});

  final AppController controller;

  @override
  State<DataView> createState() => _DataViewState();
}

class _DataViewState extends State<DataView> {
  final _searchCtrl = TextEditingController();
  final _valueCtrl = TextEditingController();
  final _jsonCtrl = JsonHighlightController();
  final _flagsCtrl = TextEditingController(text: '0');
  final _ttlCtrl = TextEditingController(text: '0');
  final _deltaCtrl = TextEditingController(text: '1');
  final _contextMenuCtrl = FlyoutController();

  // 搜索防抖与筛选结果缓存
  Timer? _searchDebounce;
  String _searchText = '';
  String _appliedFilter = '';
  _KeySourceFilter _sourceFilter = _KeySourceFilter.all;
  int _cachedKeysRevision = -1;
  String _cachedFilterSig = '';
  List<KeyMeta> _cachedFilteredKeys = const [];
  final Map<String, OpenStackKeyInfo?> _osInfoCache = {};

  // 详情异步解码与慢加载骨架屏控制
  String? _boundKey;
  int _boundCas = -1;
  bool _canFormatJson = false;
  bool _decodingValue = false;
  int _decodeSeq = 0;
  String _lastRawText = '';
  String _lastFormattedJson = '';
  String? _jsonErrorMsg;
  Timer? _skeletonDelayTimer;
  bool _showDetailSkeleton = false;

  // 保存成功微交互反馈
  bool _justSaved = false;
  Timer? _savedFeedbackTimer;

  @override
  void initState() {
    super.initState();
    widget.controller.dataListenable.addListener(_onControllerDataChanged);
    _syncDetailState();
  }

  @override
  void didUpdateWidget(covariant DataView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.dataListenable.removeListener(
        _onControllerDataChanged,
      );
      widget.controller.dataListenable.addListener(_onControllerDataChanged);
      _cachedKeysRevision = -1;
      _syncDetailState();
    }
  }

  @override
  void dispose() {
    widget.controller.dataListenable.removeListener(_onControllerDataChanged);
    _searchDebounce?.cancel();
    _skeletonDelayTimer?.cancel();
    _savedFeedbackTimer?.cancel();
    _searchCtrl.dispose();
    _valueCtrl.dispose();
    _jsonCtrl.dispose();
    _flagsCtrl.dispose();
    _ttlCtrl.dispose();
    _deltaCtrl.dispose();
    _contextMenuCtrl.dispose();
    super.dispose();
  }

  void _onControllerDataChanged() {
    if (!mounted) return;
    _syncDetailState();
    setState(() {});
  }

  /// 响应 controller 的 loadingItem / selectedItem 变化，避免在 build() 中执行重计算与副作用。
  void _syncDetailState() {
    final ctrl = widget.controller;

    // 远程慢请求超过 90ms 才展示详情骨架屏，本地毫秒级响应零闪烁
    if (ctrl.loadingItem) {
      if (!_showDetailSkeleton && _skeletonDelayTimer == null) {
        _skeletonDelayTimer = Timer(const Duration(milliseconds: 90), () {
          _skeletonDelayTimer = null;
          if (mounted && widget.controller.loadingItem) {
            setState(() => _showDetailSkeleton = true);
          }
        });
      }
      return;
    }

    _skeletonDelayTimer?.cancel();
    _skeletonDelayTimer = null;
    if (_showDetailSkeleton) {
      _showDetailSkeleton = false;
    }

    final item = ctrl.selectedItem;
    if (item == null || !item.exists) {
      if (_boundKey != null || _decodingValue) {
        _decodeSeq++;
        _boundKey = null;
        _boundCas = -1;
        _canFormatJson = false;
        _decodingValue = false;
        _lastRawText = '';
        _lastFormattedJson = '';
        _valueCtrl.clear();
        _jsonCtrl.clear();
        _flagsCtrl.text = '0';
        _ttlCtrl.text = '0';
        _jsonErrorMsg = null;
      }
      return;
    }

    if (_boundKey == item.key && _boundCas == item.cas) {
      return;
    }

    _boundKey = item.key;
    _boundCas = item.cas;
    _flagsCtrl.text = '${item.flags}';
    _ttlCtrl.text = '0';
    _jsonErrorMsg = null;
    _decodeSelectedItem(item);
  }

  Future<void> _decodeSelectedItem(MemcachedItem item) async {
    final seq = ++_decodeSeq;
    // 大于 12KB 时标记解析中，小文本同步毫秒级完成
    final isLarge = item.value.length >= 12 * 1024;
    if (isLarge && mounted) {
      setState(() => _decodingValue = true);
    }

    final decoded = await JsonHighlighter.decodeAndFormatBytes(item.value);
    if (!mounted || seq != _decodeSeq) return;

    _lastRawText = decoded.rawText;
    _lastFormattedJson = decoded.formattedJson;
    _valueCtrl.text = decoded.rawText;
    _jsonCtrl.text = decoded.formattedJson;
    _canFormatJson = decoded.isJson;
    _decodingValue = false;
    setState(() {});
  }

  /// 带缓存的 Key 列表过滤与 OpenStack 分类查找，消除每次 build 的全量正则匹配。
  List<KeyMeta> _resolveFilteredKeys(AppController ctrl) {
    if (_cachedKeysRevision != ctrl.keysRevision) {
      _cachedKeysRevision = ctrl.keysRevision;
      _osInfoCache.clear();
      for (final k in ctrl.keys) {
        _osInfoCache[k.key] = OpenStackKeyClassifier.classify(k.key);
      }
      _cachedFilterSig = '';
    }

    final q = _appliedFilter.trim().toLowerCase();
    final sig = '${ctrl.keysRevision}|$q|${_sourceFilter.index}';
    if (_cachedFilterSig == sig) {
      return _cachedFilteredKeys;
    }

    _cachedFilterSig = sig;
    if (q.isEmpty && _sourceFilter == _KeySourceFilter.all) {
      _cachedFilteredKeys = ctrl.keys;
      return _cachedFilteredKeys;
    }

    _cachedFilteredKeys = ctrl.keys.where((k) {
      if (q.isNotEmpty && !k.key.toLowerCase().contains(q)) {
        return false;
      }
      if (_sourceFilter == _KeySourceFilter.all) return true;
      final isOpenStack = _osInfoCache[k.key] != null;
      return _sourceFilter == _KeySourceFilter.openstack
          ? isOpenStack
          : !isOpenStack;
    }).toList();
    return _cachedFilteredKeys;
  }

  void _onSearchChanged(String value) {
    _searchText = value;
    _searchDebounce?.cancel();
    if (value.isEmpty) {
      setState(() => _appliedFilter = '');
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 120), () {
      if (!mounted) return;
      setState(() => _appliedFilter = _searchText);
    });
  }

  Future<void> _switchFormat(
    ValuePreviewFormat next,
    ValuePreviewFormat current,
  ) async {
    if (next == current) return;
    if (next == ValuePreviewFormat.json) {
      final raw = _valueCtrl.text;
      final formatted = await JsonHighlighter.formatJsonStringAsync(raw);
      if (!mounted) return;
      _lastRawText = raw;
      _lastFormattedJson = formatted;
      _jsonCtrl.text = formatted;
      _jsonErrorMsg = null;
    } else {
      final currentJson = _jsonCtrl.text;
      if (currentJson == _lastFormattedJson) {
        // 未修改过内容时，完整还原为原始纯文本
        _valueCtrl.text = _lastRawText;
      } else {
        // 已编辑过 JSON 时，压缩为紧凑纯文本；若语法不合法则保留原文避免丢内容
        try {
          _valueCtrl.text = jsonEncode(jsonDecode(currentJson));
        } catch (_) {
          _valueCtrl.text = currentJson;
        }
      }
      _jsonErrorMsg = null;
    }
    widget.controller.setValueFormat(next);
  }

  Future<void> _saveCurrentValue(
    AppController ctrl,
    MemcachedItem item,
    ValuePreviewFormat effectiveFormat,
  ) async {
    final flags = int.tryParse(_flagsCtrl.text.trim()) ?? 0;
    final ttl = int.tryParse(_ttlCtrl.text.trim()) ?? 0;

    String? resp;
    if (effectiveFormat == ValuePreviewFormat.json) {
      final content = _jsonCtrl.text;
      try {
        jsonDecode(content);
      } catch (e) {
        setState(() => _jsonErrorMsg = 'JSON 格式有误，请检查后再保存：$e');
        return;
      }
      setState(() => _jsonErrorMsg = null);
      _valueCtrl.text = content;
      resp = await ctrl.storeKey(
        op: 'set',
        key: item.key,
        valueText: content,
        flags: flags,
        exptime: ttl,
      );
    } else {
      resp = await ctrl.storeKey(
        op: 'set',
        key: item.key,
        valueText: _valueCtrl.text,
        flags: flags,
        exptime: ttl,
      );
    }

    if (resp == 'STORED' && mounted) {
      _savedFeedbackTimer?.cancel();
      setState(() => _justSaved = true);
      _savedFeedbackTimer = Timer(const Duration(milliseconds: 1200), () {
        if (mounted) {
          setState(() => _justSaved = false);
        }
      });
    }
  }

  Future<void> _confirmFlushAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => ContentDialog(
        title: const Text('确认清空全部缓存？'),
        content: const Text(
          '此操作将向服务端发送清空指令（flush_all），当前实例中的所有缓存数据都会立即失效。',
        ),
        actions: [
          Button(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: ButtonStyle(
              backgroundColor:
                  WidgetStatePropertyAll(FluentAppTheme.statusError),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认清空'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.controller.flushAll();
    }
  }

  Future<void> _confirmBatchDelete(Iterable<String> targetKeys) async {
    final list = targetKeys.toList();
    if (list.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => ContentDialog(
        title: Text('确认删除选中的 ${list.length} 条缓存？'),
        content: Text(
          list.length <= 5
              ? '即将删除：\n${list.join('\n')}'
              : '即将删除 ${list.length} 条缓存（包含 ${list.take(3).join('、')} 等），删除后不可恢复。',
        ),
        actions: [
          Button(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: ButtonStyle(
              backgroundColor:
                  WidgetStatePropertyAll(FluentAppTheme.statusError),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.controller.deleteKeys(list);
    }
  }

  void _showKeyContextMenu(KeyMeta meta, Offset globalPosition) {
    final ctrl = widget.controller;
    final isChecked = ctrl.checkedKeys.contains(meta.key);
    final checkedCount = ctrl.checkedKeys.length;

    _contextMenuCtrl.showFlyout<void>(
      position: globalPosition,
      builder: (ctx) => MenuFlyout(
        items: [
          MenuFlyoutItem(
            leading: const Icon(FluentIcons.open_file, size: 14),
            text: const Text('查看内容'),
            onPressed: () {
              Flyout.of(ctx).close();
              ctrl.selectKey(meta.key);
            },
          ),
          MenuFlyoutItem(
            leading: const Icon(FluentIcons.copy, size: 14),
            text: const Text('复制键名'),
            onPressed: () {
              Flyout.of(ctx).close();
              Clipboard.setData(ClipboardData(text: meta.key));
            },
          ),
          MenuFlyoutItem(
            leading: const Icon(FluentIcons.refresh, size: 14),
            text: const Text('重新读取'),
            onPressed: () {
              Flyout.of(ctx).close();
              ctrl.selectKey(meta.key);
            },
          ),
          const MenuFlyoutSeparator(),
          MenuFlyoutItem(
            leading: Icon(
              isChecked ? FluentIcons.checkbox_composite : FluentIcons.checkbox,
              size: 14,
            ),
            text: Text(isChecked ? '取消勾选此项' : '多选并勾选此项'),
            onPressed: () {
              Flyout.of(ctx).close();
              if (!ctrl.multiSelectMode) {
                ctrl.toggleMultiSelectMode(true);
              }
              ctrl.toggleKeyChecked(meta.key);
            },
          ),
          if (checkedCount > 0)
            MenuFlyoutItem(
              leading: const Icon(
                FluentIcons.delete,
                size: 14,
                color: FluentAppTheme.statusError,
              ),
              text: Text(
                '批量删除已选 ($checkedCount 项)',
                style: const TextStyle(color: FluentAppTheme.statusError),
              ),
              onPressed: () {
                Flyout.of(ctx).close();
                _confirmBatchDelete(ctrl.checkedKeys);
              },
            ),
          MenuFlyoutItem(
            leading: const Icon(
              FluentIcons.delete,
              size: 14,
              color: FluentAppTheme.statusError,
            ),
            text: const Text(
              '删除此缓存项',
              style: TextStyle(color: FluentAppTheme.statusError),
            ),
            onPressed: () {
              Flyout.of(ctx).close();
              ctrl.deleteKey(meta.key);
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;

    if (!ctrl.connected) {
      return _EmptyStateView(
        icon: FluentIcons.plug_disconnected,
        title: '尚未连接到 Memcached',
        subtitle: '点击顶部“连接”按钮接入本机或远程实例后，即可浏览和管理缓存键值。',
        action: FilledButton(
          onPressed: ctrl.connecting ? null : ctrl.connectActive,
          child: Text('连接 ${ctrl.activeConnection.name}'),
        ),
      );
    }

    final filtered = _resolveFilteredKeys(ctrl);
    final now = DateTime.now();
    final allFilteredSelected = ctrl.multiSelectMode &&
        filtered.isNotEmpty &&
        filtered.every((k) => ctrl.checkedKeys.contains(k.key));

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 左侧：Key 列表面板（极浅灰次级表面）
        Container(
          width: 320,
          color: FluentAppTheme.surfaceSecondary,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Text(
                          '缓存列表 (${filtered.length})',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: FluentAppTheme.textPrimary,
                          ),
                        ),
                        const Spacer(),
                        Tooltip(
                          message: ctrl.multiSelectMode ? '退出多选模式' : '多选批量操作',
                          child: ctrl.multiSelectMode
                              ? FilledButton(
                                  style: const ButtonStyle(
                                    padding:
                                        WidgetStatePropertyAll(EdgeInsets.zero),
                                  ),
                                  onPressed: () =>
                                      ctrl.toggleMultiSelectMode(false),
                                  child: const SizedBox(
                                    width: 30,
                                    height: 30,
                                    child: Center(
                                      child: Icon(
                                        FluentIcons.multi_select,
                                        size: 14,
                                      ),
                                    ),
                                  ),
                                )
                              : Button(
                                  style: const ButtonStyle(
                                    padding:
                                        WidgetStatePropertyAll(EdgeInsets.zero),
                                  ),
                                  onPressed: () =>
                                      ctrl.toggleMultiSelectMode(true),
                                  child: const SizedBox(
                                    width: 30,
                                    height: 30,
                                    child: Center(
                                      child: Icon(
                                        FluentIcons.multi_select,
                                        size: 14,
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                        const SizedBox(width: 6),
                        Tooltip(
                          message: '刷新缓存列表',
                          child: Button(
                            style: const ButtonStyle(
                              padding: WidgetStatePropertyAll(EdgeInsets.zero),
                            ),
                            onPressed:
                                ctrl.loadingKeys ? null : ctrl.refreshKeys,
                            child: SizedBox(
                              width: 30,
                              height: 30,
                              child: Center(
                                child: ctrl.loadingKeys
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: ProgressRing(strokeWidth: 2),
                                      )
                                    : const Icon(FluentIcons.refresh, size: 14),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        FilledButton(
                          style: const ButtonStyle(
                            padding: WidgetStatePropertyAll(
                              EdgeInsets.symmetric(horizontal: 10),
                            ),
                          ),
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (_) => CreateKeyDialog(controller: ctrl),
                          ),
                          child: const SizedBox(
                            height: 30,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(FluentIcons.add, size: 13),
                                SizedBox(width: 5),
                                Text('新建'),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextBox(
                      controller: _searchCtrl,
                      onChanged: _onSearchChanged,
                      placeholder: '搜索缓存键名...',
                      prefix: const Padding(
                        padding: EdgeInsets.only(left: 10),
                        child: Icon(
                          FluentIcons.search,
                          size: 13,
                          color: FluentAppTheme.textSecondary,
                        ),
                      ),
                      suffix: _searchText.isNotEmpty
                          ? IconButton(
                              icon: const Icon(FluentIcons.clear, size: 11),
                              onPressed: () {
                                _searchCtrl.clear();
                                _onSearchChanged('');
                              },
                            )
                          : null,
                    ),
                    const SizedBox(height: 8),
                    // 快捷来源筛选：全部 / OpenStack / 自定义
                    Row(
                      children: _KeySourceFilter.values
                          .map(
                            (f) => Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ToggleButton(
                                checked: _sourceFilter == f,
                                onChanged: (_) =>
                                    setState(() => _sourceFilter = f),
                                child: Text(
                                  f.label,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ),
              ),
              // 多选/常规操作条平滑切换，避免布局跳动
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: ctrl.multiSelectMode
                      ? Padding(
                          key: const ValueKey('toolbar_multi'),
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                          child: Row(
                            children: [
                              HyperlinkButton(
                                onPressed: () {
                                  if (allFilteredSelected) {
                                    ctrl.clearCheckedKeys();
                                  } else {
                                    ctrl.selectKeys(filtered.map((k) => k.key));
                                  }
                                },
                                style: const ButtonStyle(
                                  padding: WidgetStatePropertyAll(
                                    EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 2,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  allFilteredSelected ? '取消全选' : '全选',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '已选 ${ctrl.checkedKeys.length} 项',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: FluentAppTheme.textSecondary,
                                ),
                              ),
                              const Spacer(),
                              Button(
                                style: ButtonStyle(
                                  foregroundColor: WidgetStatePropertyAll(
                                    ctrl.checkedKeys.isEmpty
                                        ? FluentAppTheme.textSecondary
                                        : FluentAppTheme.statusError,
                                  ),
                                  padding: const WidgetStatePropertyAll(
                                    EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                  ),
                                ),
                                onPressed: ctrl.checkedKeys.isEmpty
                                    ? null
                                    : () => _confirmBatchDelete(
                                        ctrl.checkedKeys,
                                      ),
                                child: const Text(
                                  '批量删除',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        )
                      : Padding(
                          key: const ValueKey('toolbar_normal'),
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                          child: Row(
                            children: [
                              Text(
                                '右键可快捷操作',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: FluentAppTheme.textSecondary
                                      .withValues(alpha: 0.8),
                                ),
                              ),
                              const Spacer(),
                              HyperlinkButton(
                                onPressed: _confirmFlushAll,
                                style: ButtonStyle(
                                  foregroundColor: WidgetStatePropertyAll(
                                    FluentAppTheme.statusError,
                                  ),
                                  padding: const WidgetStatePropertyAll(
                                    EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                  ),
                                ),
                                child: const Text(
                                  '清空全部',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ),
              const Divider(),
              Expanded(
                child: FlyoutTarget(
                  controller: _contextMenuCtrl,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: ctrl.loadingKeys && ctrl.keys.isEmpty
                        ? const KeyListSkeleton(key: ValueKey('list_skeleton'))
                        : filtered.isEmpty
                            ? Center(
                                key: const ValueKey('list_empty'),
                                child: Text(
                                  ctrl.keys.isEmpty
                                      ? '当前实例暂无缓存数据'
                                      : '没有匹配的缓存项',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: FluentAppTheme.textSecondary,
                                  ),
                                ),
                              )
                            : ListView.builder(
                                key: const ValueKey('list_content'),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 6,
                                ),
                                itemCount: filtered.length,
                                itemBuilder: (context, index) {
                                  final meta = filtered[index];
                                  final osInfo = _osInfoCache[meta.key];
                                  final selected = ctrl.multiSelectMode
                                      ? ctrl.checkedKeys.contains(meta.key)
                                      : meta.key == ctrl.selectedKey;
                                  return RepaintBoundary(
                                    child: GestureDetector(
                                      onSecondaryTapUp: (details) =>
                                          _showKeyContextMenu(
                                        meta,
                                        details.globalPosition,
                                      ),
                                      child: ListTile.selectable(
                                        selected: selected,
                                        selectionMode: ctrl.multiSelectMode
                                            ? ListTileSelectionMode.multiple
                                            : ListTileSelectionMode.single,
                                        onSelectionChange: (_) {
                                          if (ctrl.multiSelectMode) {
                                            ctrl.toggleKeyChecked(meta.key);
                                          } else {
                                            ctrl.selectKey(meta.key);
                                          }
                                        },
                                        title: Text(
                                          meta.key,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: FluentAppTheme.monoStyle(
                                            fontSize: 13,
                                            fontWeight: selected
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                          ),
                                        ),
                                        subtitle: Padding(
                                          padding:
                                              const EdgeInsets.only(top: 4),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              if (osInfo != null) ...[
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 6,
                                                    vertical: 1.5,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: FluentAppTheme
                                                        .textPrimary
                                                        .withValues(
                                                      alpha: 0.08,
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                      3,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    osInfo.badgeText,
                                                    style: const TextStyle(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: FluentAppTheme
                                                          .textPrimary,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(height: 4),
                                              ],
                                              Row(
                                                children: [
                                                  Text(
                                                    '${meta.size} 字节 · 分区 #${meta.slabId}',
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                      color: FluentAppTheme
                                                          .textSecondary,
                                                    ),
                                                  ),
                                                  const Spacer(),
                                                  Text(
                                                    meta.ttlText(now),
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                      color: FluentAppTheme
                                                          .textSecondary,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(direction: Axis.vertical),
        // 右侧：Key 详情与编辑工作区（纯白表面 + 平滑切换与骨架屏承接）
        Expanded(
          child: ColoredBox(
            color: FluentAppTheme.surfacePrimary,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              transitionBuilder: buildSmoothTransition,
              child: _buildRightPane(context, ctrl),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRightPane(BuildContext context, AppController ctrl) {
    if (_showDetailSkeleton || _decodingValue) {
      return DetailPaneSkeleton(
        key: const ValueKey('detail_skeleton'),
        keyName: ctrl.selectedKey,
      );
    }
    final item = ctrl.selectedItem;
    if (item == null || !item.exists) {
      return const _EmptyStateView(
        key: ValueKey('detail_empty'),
        icon: FluentIcons.open_file,
        title: '选择左侧缓存项查看详情',
        subtitle: '支持纯文本与 JSON 格式化查看，以及修改内容、调整过期时间和数值增减。',
      );
    }
    return KeyedSubtree(
      key: ValueKey('detail_${item.key}'),
      child: _buildDetailPane(context, ctrl, item),
    );
  }

  Widget _buildDetailPane(
    BuildContext context,
    AppController ctrl,
    MemcachedItem item,
  ) {
    final canFormatJson = _canFormatJson;
    final osInfo =
        _osInfoCache[item.key] ?? OpenStackKeyClassifier.classify(item.key);
    final effectiveFormat =
        (!canFormatJson && ctrl.valueFormat == ValuePreviewFormat.json)
            ? ValuePreviewFormat.text
            : ctrl.valueFormat;
    final isJsonMode = effectiveFormat == ValuePreviewFormat.json;
    final availableFormats = ValuePreviewFormat.values
        .where((f) => canFormatJson || f != ValuePreviewFormat.json)
        .toList();

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 顶部 Key 标题与操作按钮
          Row(
            children: [
              Expanded(
                child: SelectableText(
                  item.key,
                  style: FluentAppTheme.monoStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Tooltip(
                message: '重新读取',
                child: Button(
                  style: const ButtonStyle(
                    padding: WidgetStatePropertyAll(EdgeInsets.zero),
                  ),
                  onPressed: () => ctrl.selectKey(item.key),
                  child: const SizedBox(
                    width: 30,
                    height: 30,
                    child: Center(
                      child: Icon(FluentIcons.refresh, size: 14),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Button(
                style: ButtonStyle(
                  padding: const WidgetStatePropertyAll(
                    EdgeInsets.symmetric(horizontal: 12),
                  ),
                  foregroundColor:
                      WidgetStatePropertyAll(FluentAppTheme.statusError),
                ),
                onPressed: () => ctrl.deleteKey(item.key),
                child: const SizedBox(
                  height: 30,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(FluentIcons.delete, size: 14),
                      SizedBox(width: 6),
                      Text('删除'),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (osInfo != null)
                MetaBadge(
                  icon: FluentIcons.cloud,
                  label: osInfo.badgeText,
                ),
              MetaBadge(label: '大小：${item.size} 字节', mono: true),
              MetaBadge(label: '标记位：${item.flags}', mono: true),
              MetaBadge(label: '版本号：${item.cas}', mono: true),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topLeft,
            child: osInfo != null
                ? SizedBox(
                    width: double.infinity,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: InfoBar(
                        severity: InfoBarSeverity.info,
                        isLong: true,
                        title: Text('OpenStack 缓存说明（${osInfo.badgeText}）'),
                        content: Text(
                          '${osInfo.description}\n课堂提示：${osInfo.teachingTip}',
                        ),
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
          const SizedBox(height: 14),
          // 视图切换（仅合法 JSON 显示纯文本/JSON 格式化切换）+ 保存
          Row(
            children: [
              if (canFormatJson)
                ...availableFormats.map(
                  (f) => Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ToggleButton(
                      checked: effectiveFormat == f,
                      onChanged: (_) => _switchFormat(f, effectiveFormat),
                      child: Text(f.label),
                    ),
                  ),
                )
              else
                const Text(
                  '缓存内容',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: FluentAppTheme.textSecondary,
                  ),
                ),
              const Spacer(),
              if (isJsonMode) ...[
                Button(
                  onPressed: () async {
                    try {
                      jsonDecode(_jsonCtrl.text);
                      final formatted =
                          await JsonHighlighter.formatJsonStringAsync(
                        _jsonCtrl.text,
                      );
                      if (!mounted) return;
                      _jsonCtrl.text = formatted;
                      setState(() => _jsonErrorMsg = null);
                    } catch (e) {
                      setState(() => _jsonErrorMsg = '无法格式化，JSON 语法有误：$e');
                    }
                  },
                  child: const Text('整理缩进'),
                ),
                const SizedBox(width: 8),
              ],
              FilledButton(
                onPressed: () =>
                    _saveCurrentValue(ctrl, item, effectiveFormat),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: _justSaved
                      ? const Row(
                          key: ValueKey('btn_saved'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(FluentIcons.check_mark, size: 14),
                            SizedBox(width: 6),
                            Text('已保存'),
                          ],
                        )
                      : const Row(
                          key: ValueKey('btn_save'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(FluentIcons.save, size: 14),
                            SizedBox(width: 6),
                            Text('保存修改'),
                          ],
                        ),
                ),
              ),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topLeft,
            child: (isJsonMode && _jsonErrorMsg != null)
                ? SizedBox(
                    width: double.infinity,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: InfoBar(
                        severity: InfoBarSeverity.error,
                        title: const Text('JSON 校验失败'),
                        content: Text(_jsonErrorMsg!),
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
          const SizedBox(height: 12),
          // Value 内容区（纯文本与 JSON 格式化均支持直接编辑）
          Expanded(
            child: isJsonMode
                ? TextBox(
                    controller: _jsonCtrl,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    style: FluentAppTheme.monoStyle(height: 1.55),
                    onChanged: (_) {
                      if (_jsonErrorMsg != null) {
                        setState(() => _jsonErrorMsg = null);
                      }
                    },
                    placeholder: '在此直接编辑 JSON 内容，点击右上角“保存修改”提交...',
                  )
                : TextBox(
                    controller: _valueCtrl,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    style: FluentAppTheme.monoStyle(height: 1.5),
                    placeholder: '在此编辑缓存内容，点击右上角“保存修改”提交...',
                  ),
          ),
          const SizedBox(height: 14),
          // 底部教学操作区：Flags / TTL / Touch / Incr / Decr
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: FluentAppTheme.surfaceSecondary,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: FluentAppTheme.borderSubtle),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                SizedBox(
                  width: 96,
                  child: InfoLabel(
                    label: '标记位',
                    child: TextBox(
                      controller: _flagsCtrl,
                      keyboardType: TextInputType.number,
                      style: FluentAppTheme.monoStyle(),
                    ),
                  ),
                ),
                SizedBox(
                  width: 120,
                  child: InfoLabel(
                    label: '过期时间 (秒)',
                    child: TextBox(
                      controller: _ttlCtrl,
                      keyboardType: TextInputType.number,
                      style: FluentAppTheme.monoStyle(),
                    ),
                  ),
                ),
                Button(
                  onPressed: () {
                    final ttl = int.tryParse(_ttlCtrl.text.trim()) ?? 0;
                    ctrl.touchKey(item.key, ttl);
                  },
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(FluentIcons.clock, size: 14),
                      SizedBox(width: 6),
                      Text('更新过期时间'),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 92,
                  child: InfoLabel(
                    label: '增减步长',
                    child: TextBox(
                      controller: _deltaCtrl,
                      keyboardType: TextInputType.number,
                      style: FluentAppTheme.monoStyle(),
                    ),
                  ),
                ),
                Button(
                  onPressed: () {
                    final delta = int.tryParse(_deltaCtrl.text.trim()) ?? 1;
                    ctrl.incrOrDecrKey(item.key, delta, isIncr: true);
                  },
                  child: const Text('数值加'),
                ),
                Button(
                  onPressed: () {
                    final delta = int.tryParse(_deltaCtrl.text.trim()) ?? 1;
                    ctrl.incrOrDecrKey(item.key, delta, isIncr: false);
                  },
                  child: const Text('数值减'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyStateView extends StatelessWidget {
  const _EmptyStateView({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: FluentAppTheme.textSecondary),
            const SizedBox(height: 14),
            Text(
              title,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: FluentAppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: FluentAppTheme.textSecondary,
                ),
              ),
            ),
            if (action != null) ...[
              const SizedBox(height: 16),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
