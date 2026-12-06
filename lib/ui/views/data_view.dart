import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:metro_ui/metro_ui.dart';

import '../../core/memcached/models.dart';
import '../../core/openstack/openstack_key_classifier.dart';
import '../../state/app_controller.dart';
import '../../theme/metro_app_theme.dart';
import '../dialogs/connection_manager_dialog.dart';
import '../dialogs/create_key_dialog.dart';
import '../widgets/json_highlight.dart';
import '../widgets/smooth_widgets.dart';

enum _KeySourceFilter {
  all('全部'),
  openstack('OpenStack'),
  custom('自定义');

  const _KeySourceFilter(this.label);

  final String label;
}

/// 数据管理 (KV) 视图：Windows 8 Modern UI 彩色磁贴卡片列表 + 彩色元数据磁贴详情工作区。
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
    super.dispose();
  }

  void _onControllerDataChanged() {
    if (!mounted) return;
    _syncDetailState();
    setState(() {});
  }

  void _syncDetailState() {
    final ctrl = widget.controller;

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
        _valueCtrl.text = _lastRawText;
      } else {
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
    final ok = await showMetroDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '取消清空',
      builder: (ctx) => MetroDialog(
        backgroundColor: MetroAppTheme.surface,
        borderColor: MetroColors.crimson,
        title: const Text('确认清空全部缓存？'),
        content: const Text(
          '此操作将向服务端发送清空指令（flush_all），当前实例中的所有缓存数据都会立即失效。',
        ),
        actions: [
          MetroButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          MetroButton.accent(
            style: MetroAppTheme.compactButtonStyle(
              backgroundColor: MetroColors.crimson,
              foregroundColor: Colors.white,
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
    final ok = await showMetroDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '取消删除',
      builder: (ctx) => MetroDialog(
        backgroundColor: MetroAppTheme.surface,
        borderColor: MetroColors.crimson,
        title: Text('确认删除选中的 ${list.length} 条缓存？'),
        content: Text(
          list.length <= 5
              ? '即将删除：\n${list.join('\n')}'
              : '即将删除 ${list.length} 条缓存（包含 ${list.take(3).join('、')} 等），删除后不可恢复。',
        ),
        actions: [
          MetroButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          MetroButton.accent(
            style: MetroAppTheme.compactButtonStyle(
              backgroundColor: MetroColors.crimson,
              foregroundColor: Colors.white,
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

  Future<void> _showKeyContextMenu(KeyMeta meta, Offset globalPosition) async {
    final ctrl = widget.controller;
    final isChecked = ctrl.checkedKeys.contains(meta.key);
    final checkedCount = ctrl.checkedKeys.length;

    final action = await showMenu<String>(
      context: context,
      color: MetroAppTheme.canvas,
      elevation: 0,
      shape: const Border.fromBorderSide(
        BorderSide(color: MetroAppTheme.borderStrong, width: 1),
      ),
      position: RelativeRect.fromLTRB(
        globalPosition.dx,
        globalPosition.dy,
        globalPosition.dx + 1,
        globalPosition.dy + 1,
      ),
      items: [
        const PopupMenuItem(
          value: 'copy',
          child: Row(
            children: [
              Icon(Icons.copy_sharp, size: 15),
              SizedBox(width: 10),
              Text('复制键名'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'reload',
          child: Row(
            children: [
              Icon(Icons.refresh_sharp, size: 15),
              SizedBox(width: 10),
              Text('重新读取'),
            ],
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'toggle_check',
          child: Row(
            children: [
              Icon(
                isChecked
                    ? Icons.check_box_sharp
                    : Icons.check_box_outline_blank_sharp,
                size: 15,
              ),
              const SizedBox(width: 10),
              Text(isChecked ? '取消勾选此项' : '多选并勾选此项'),
            ],
          ),
        ),
        if (checkedCount > 0)
          PopupMenuItem(
            value: 'batch_delete',
            child: Row(
              children: [
                const Icon(
                  Icons.delete_sweep_sharp,
                  size: 15,
                  color: MetroAppTheme.statusError,
                ),
                const SizedBox(width: 10),
                Text(
                  '批量删除已选 ($checkedCount 项)',
                  style: const TextStyle(color: MetroAppTheme.statusError),
                ),
              ],
            ),
          ),
        const PopupMenuItem(
          value: 'delete',
          child: Row(
            children: [
              Icon(
                Icons.delete_sharp,
                size: 15,
                color: MetroAppTheme.statusError,
              ),
              SizedBox(width: 10),
              Text(
                '删除此缓存项',
                style: TextStyle(color: MetroAppTheme.statusError),
              ),
            ],
          ),
        ),
      ],
    );

    if (!mounted || action == null) return;
    switch (action) {
      case 'reload':
        ctrl.selectKey(meta.key);
      case 'copy':
        Clipboard.setData(ClipboardData(text: meta.key));
      case 'toggle_check':
        if (!ctrl.multiSelectMode) {
          ctrl.toggleMultiSelectMode(true);
        }
        ctrl.toggleKeyChecked(meta.key);
      case 'batch_delete':
        _confirmBatchDelete(ctrl.checkedKeys);
      case 'delete':
        ctrl.deleteKey(meta.key);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;

    if (!ctrl.connected) {
      return _MetroStartEmptyState(controller: ctrl);
    }

    final filtered = _resolveFilteredKeys(ctrl);
    final now = DateTime.now();
    final allFilteredSelected = ctrl.multiSelectMode &&
        filtered.isNotEmpty &&
        filtered.every((k) => ctrl.checkedKeys.contains(k.key));

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 左侧：极简扁平 Key 列表面板（去冗余边框与色条）
        Container(
          width: 316,
          color: MetroAppTheme.surface,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Text(
                          '缓存键 (${filtered.length})',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: MetroAppTheme.textPrimary,
                          ),
                        ),
                        const Spacer(),
                        MetroTooltip(
                          message: ctrl.multiSelectMode ? '退出多选模式' : '多选批量操作',
                          child: MetroIconButton(
                            semanticLabel: '多选模式',
                            style: MetroAppTheme.compactButtonStyle(
                              backgroundColor: ctrl.multiSelectMode
                                  ? MetroAppTheme.primary
                                  : Colors.transparent,
                              foregroundColor: ctrl.multiSelectMode
                                  ? Colors.white
                                  : MetroAppTheme.textSecondary,
                            ).copyWith(
                              minimumSize: const Size.square(30),
                              padding: const EdgeInsets.all(5),
                            ),
                            icon: const Icon(Icons.checklist_sharp, size: 16),
                            onPressed: () => ctrl.toggleMultiSelectMode(),
                          ),
                        ),
                        const SizedBox(width: 4),
                        MetroTooltip(
                          message: '刷新缓存列表',
                          child: MetroIconButton(
                            semanticLabel: '刷新缓存列表',
                            style: const MetroButtonStyle(
                              minimumSize: Size.square(30),
                              padding: EdgeInsets.all(5),
                              backgroundColor:
                                  WidgetStatePropertyAll(Colors.transparent),
                              borderWidth: WidgetStatePropertyAll(0),
                            ),
                            icon: ctrl.loadingKeys
                                ? const MetroProgressRing(
                                    size: 14,
                                    strokeWidth: 2,
                                  )
                                : const Icon(Icons.refresh_sharp, size: 16),
                            onPressed:
                                ctrl.loadingKeys ? null : ctrl.refreshKeys,
                          ),
                        ),
                        const SizedBox(width: 6),
                        MetroButton.accent(
                          style: MetroAppTheme.compactButtonStyle(
                            backgroundColor: MetroAppTheme.primary,
                            foregroundColor: Colors.white,
                          ).copyWith(
                            minimumSize: const Size(0, 30),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                          ),
                          onPressed: () => showMetroDialog<void>(
                            context: context,
                            barrierDismissible: true,
                            barrierLabel: '关闭新建缓存弹窗',
                            builder: (_) => CreateKeyDialog(controller: ctrl),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.add_sharp, size: 14),
                              SizedBox(width: 4),
                              Text('新建', style: TextStyle(fontSize: 12)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    MetroTextField(
                      controller: _searchCtrl,
                      onChanged: _onSearchChanged,
                      placeholder: '搜索缓存键名...',
                      style: MetroAppTheme.compactInputStyle(),
                      prefix: const Padding(
                        padding: EdgeInsets.only(right: 6),
                        child: Icon(
                          Icons.search_sharp,
                          size: 15,
                          color: MetroAppTheme.textSecondary,
                        ),
                      ),
                      suffix: _searchText.isNotEmpty
                          ? GestureDetector(
                              onTap: () {
                                _searchCtrl.clear();
                                _onSearchChanged('');
                              },
                              child: const Icon(
                                Icons.close_sharp,
                                size: 14,
                                color: MetroAppTheme.textSecondary,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(height: 12),
                    // 极简文字筛选条（无厚重按钮框）
                    Row(
                      children: _KeySourceFilter.values.map((f) {
                        final active = _sourceFilter == f;
                        return Padding(
                          padding: const EdgeInsets.only(right: 16),
                          child: GestureDetector(
                            onTap: () => setState(() => _sourceFilter = f),
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    f.label,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: active
                                          ? FontWeight.w700
                                          : FontWeight.w400,
                                      color: active
                                          ? MetroAppTheme.primary
                                          : MetroAppTheme.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    height: 2,
                                    width: active ? 22 : 0,
                                    color: MetroAppTheme.primary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              // 多选/常规操作条
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: ctrl.multiSelectMode
                      ? Container(
                          key: const ValueKey('toolbar_multi'),
                          color: MetroAppTheme.primary.withValues(alpha: 0.10),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              GestureDetector(
                                onTap: () {
                                  if (allFilteredSelected) {
                                    ctrl.clearCheckedKeys();
                                  } else {
                                    ctrl.selectKeys(filtered.map((k) => k.key));
                                  }
                                },
                                child: Text(
                                  allFilteredSelected ? '取消全选' : '全选',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: MetroAppTheme.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                '已选 ${ctrl.checkedKeys.length} 项',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: MetroAppTheme.textPrimary,
                                ),
                              ),
                              const Spacer(),
                              MetroButton(
                                style: MetroAppTheme.compactButtonStyle(
                                  backgroundColor: ctrl.checkedKeys.isEmpty
                                      ? MetroAppTheme.surfaceElevated
                                      : MetroColors.crimson,
                                  foregroundColor: Colors.white,
                                ).copyWith(
                                  minimumSize: const Size(0, 26),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 3,
                                  ),
                                ),
                                onPressed: ctrl.checkedKeys.isEmpty
                                    ? null
                                    : () => _confirmBatchDelete(
                                          ctrl.checkedKeys,
                                        ),
                                child: const Text(
                                  '批量删除',
                                  style: TextStyle(fontSize: 11),
                                ),
                              ),
                            ],
                          ),
                        )
                      : Container(
                          key: const ValueKey('toolbar_normal'),
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                          child: Row(
                            children: [
                              const Text(
                                '右键卡片可快捷操作',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: MetroAppTheme.textMuted,
                                ),
                              ),
                              const Spacer(),
                              GestureDetector(
                                onTap: _confirmFlushAll,
                                child: const Text(
                                  '清空全部',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: MetroColors.red,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ),
              const Divider(height: 1, color: MetroAppTheme.borderSubtle),
              Expanded(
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
                                  color: MetroAppTheme.textSecondary,
                                ),
                              ),
                            )
                          : ListView.builder(
                              key: const ValueKey('list_content'),
                              padding: const EdgeInsets.all(8),
                              itemCount: filtered.length,
                              itemBuilder: (context, index) {
                                final meta = filtered[index];
                                final osInfo = _osInfoCache[meta.key];
                                final selected = ctrl.multiSelectMode
                                    ? ctrl.checkedKeys.contains(meta.key)
                                    : meta.key == ctrl.selectedKey;
                                final stripColor = osInfo != null
                                    ? MetroAppTheme.secondary
                                    : MetroAppTheme.primary;

                                return RepaintBoundary(
                                  child: Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
                                    child: GestureDetector(
                                      onSecondaryTapUp: (details) =>
                                          _showKeyContextMenu(
                                        meta,
                                        details.globalPosition,
                                      ),
                                      child: _MetroKeyCard(
                                        meta: meta,
                                        osInfo: osInfo,
                                        now: now,
                                        selected: selected,
                                        multiSelect: ctrl.multiSelectMode,
                                        stripColor: stripColor,
                                        onTap: () {
                                          if (ctrl.multiSelectMode) {
                                            ctrl.toggleKeyChecked(meta.key);
                                          } else {
                                            ctrl.selectKey(meta.key);
                                          }
                                        },
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                ),
              ),
            ],
          ),
        ),
        // 右侧：Key 详情与编辑工作区
        Expanded(
          child: ColoredBox(
            color: MetroAppTheme.canvas,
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
      return Center(
        key: const ValueKey('detail_empty'),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                color: MetroAppTheme.primary,
                child: const Icon(
                  Icons.description_sharp,
                  size: 36,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                '选择左侧缓存卡片查看详情',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w300,
                  color: MetroAppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                '支持纯文本与 JSON 语法高亮编辑、TTL 调整及数值增减教学操作。',
                style: TextStyle(
                  fontSize: 13,
                  color: MetroAppTheme.textSecondary,
                ),
              ),
            ],
          ),
        ),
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
    KeyMeta? keyMeta;
    for (final k in ctrl.keys) {
      if (k.key == item.key) {
        keyMeta = k;
        break;
      }
    }
    final effectiveFormat =
        (!canFormatJson && ctrl.valueFormat == ValuePreviewFormat.json)
            ? ValuePreviewFormat.text
            : ctrl.valueFormat;
    final isJsonMode = effectiveFormat == ValuePreviewFormat.json;
    final isNumericValue = item.value.isNotEmpty &&
        item.value.length <= 32 &&
        RegExp(r'^\d+$').hasMatch(String.fromCharCodes(item.value).trim());
    final availableFormats = ValuePreviewFormat.values
        .where((f) => canFormatJson || f != ValuePreviewFormat.json)
        .toList();

    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 顶部 Key 标题与操作按钮
          Row(
            children: [
              Expanded(
                child: SelectableText(
                  item.key,
                  style: MetroAppTheme.monoStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              MetroTooltip(
                message: '重新读取',
                child: MetroIconButton(
                  semanticLabel: '重新读取',
                  style: const MetroButtonStyle(
                    minimumSize: Size.square(34),
                    padding: EdgeInsets.all(6),
                  ),
                  icon: const Icon(Icons.refresh_sharp, size: 16),
                  onPressed: () => ctrl.selectKey(item.key),
                ),
              ),
              const SizedBox(width: 8),
              MetroButton(
                style: MetroAppTheme.compactButtonStyle(
                  backgroundColor: MetroAppTheme.surfaceElevated,
                  foregroundColor: MetroAppTheme.statusError,
                ),
                onPressed: () => ctrl.deleteKey(item.key),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.delete_sharp, size: 15),
                    SizedBox(width: 6),
                    Text('删除'),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Windows 8 纯排版元数据条（去彩块，靠字号层级与留白分区，仅业务归属用单一主色强调）
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: const BoxDecoration(
              border: Border(
                top: BorderSide(color: MetroAppTheme.borderSubtle),
                bottom: BorderSide(color: MetroAppTheme.borderSubtle),
              ),
            ),
            child: Wrap(
              spacing: 32,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _DetailStatItem(
                  label: '数据大小',
                  value: '${item.size} B',
                ),
                if (keyMeta != null && keyMeta.slabId > 0)
                  _DetailStatItem(
                    label: '内存分区 (Slab)',
                    value: '#${keyMeta.slabId}',
                  ),
                _DetailStatItem(
                  label: '标记位 (Flags)',
                  value: '${item.flags}',
                ),
                _DetailStatItem(
                  label: '版本号 (CAS)',
                  value: '${item.cas}',
                ),
                if (osInfo != null)
                  _DetailStatItem(
                    label: 'OpenStack 归属',
                    value: osInfo.badgeText,
                    accent: true,
                  ),
              ],
            ),
          ),
          // OpenStack 简明提示条（一句话说明 + 实验提示）
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topLeft,
            child: osInfo != null
                ? Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 10),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: MetroAppTheme.primary.withValues(alpha: 0.06),
                      border: const Border(
                        left: BorderSide(
                          color: MetroAppTheme.primary,
                          width: 3,
                        ),
                      ),
                    ),
                    child: Text(
                      '${osInfo.description}  试试看：${osInfo.teachingTip}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: MetroAppTheme.textPrimary,
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
          const SizedBox(height: 14),
          // 视图切换与保存工具栏
          Row(
            children: [
              if (canFormatJson)
                ...availableFormats.map((f) {
                  final active = effectiveFormat == f;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: MetroButton(
                      style: MetroAppTheme.compactButtonStyle(
                        backgroundColor: active
                            ? MetroAppTheme.primary
                            : MetroAppTheme.surfaceElevated,
                        foregroundColor:
                            active ? Colors.white : MetroAppTheme.textPrimary,
                      ),
                      onPressed: () => _switchFormat(f, effectiveFormat),
                      child: Text(
                        f.label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              active ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                  );
                })
              else
                const Text(
                  '缓存内容',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: MetroAppTheme.textSecondary,
                  ),
                ),
              const Spacer(),
              if (isJsonMode) ...[
                MetroButton(
                  style: MetroAppTheme.compactButtonStyle(),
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
                  child: const Text('整理缩进', style: TextStyle(fontSize: 12)),
                ),
                const SizedBox(width: 8),
              ],
              MetroButton.accent(
                style: MetroAppTheme.compactButtonStyle(
                  backgroundColor: _justSaved
                      ? MetroAppTheme.statusOnline
                      : MetroAppTheme.primary,
                  foregroundColor: Colors.white,
                ),
                onPressed: () =>
                    _saveCurrentValue(ctrl, item, effectiveFormat),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: _justSaved
                      ? const Row(
                          key: ValueKey('btn_saved'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.check_sharp, size: 15),
                            SizedBox(width: 6),
                            Text('已保存'),
                          ],
                        )
                      : const Row(
                          key: ValueKey('btn_save'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.save_sharp, size: 15),
                            SizedBox(width: 6),
                            Text('保存修改'),
                          ],
                        ),
                ),
              ),
            ],
          ),
          // JSON 校验错误提示条
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topLeft,
            child: (isJsonMode && _jsonErrorMsg != null)
                ? Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: MetroAppTheme.statusError.withValues(alpha: 0.08),
                      border: const Border(
                        left: BorderSide(
                          color: MetroAppTheme.statusError,
                          width: 3,
                        ),
                      ),
                    ),
                    child: Text(
                      'JSON 校验失败：$_jsonErrorMsg',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: MetroAppTheme.statusError,
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
          const SizedBox(height: 12),
          // Value 内容编辑区（深黑直角代码容器）
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: MetroAppTheme.codeSurface,
                border: Border.all(
                  color: isJsonMode
                      ? MetroAppTheme.primary.withValues(alpha: 0.55)
                      : MetroAppTheme.borderSubtle,
                  width: 1.5,
                ),
              ),
              padding: const EdgeInsets.all(14),
              child: isJsonMode
                  ? TextField(
                      controller: _jsonCtrl,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      style: MetroAppTheme.monoStyle(height: 1.55),
                      onChanged: (_) {
                        if (_jsonErrorMsg != null) {
                          setState(() => _jsonErrorMsg = null);
                        }
                      },
                      decoration: const InputDecoration.collapsed(
                        hintText: '在此直接编辑 JSON 内容，点击右上角“保存修改”提交...',
                        hintStyle: TextStyle(
                          color: MetroAppTheme.textMuted,
                          fontSize: 13,
                        ),
                      ),
                    )
                  : TextField(
                      controller: _valueCtrl,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      style: MetroAppTheme.monoStyle(height: 1.5),
                      decoration: const InputDecoration.collapsed(
                        hintText: '在此编辑缓存内容，点击右上角“保存修改”提交...',
                        hintStyle: TextStyle(
                          color: MetroAppTheme.textMuted,
                          fontSize: 13,
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 14),
          // 底部教学操作区：Flags / TTL / Touch / Incr / Decr
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: MetroAppTheme.surface,
              border: Border.all(color: MetroAppTheme.borderSubtle),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                SizedBox(
                  width: 96,
                  child: MetroTextField(
                    controller: _flagsCtrl,
                    label: const Text('标记位'),
                    keyboardType: TextInputType.number,
                    style: MetroAppTheme.compactInputStyle(mono: true),
                  ),
                ),
                SizedBox(
                  width: 120,
                  child: MetroTextField(
                    controller: _ttlCtrl,
                    label: const Text('过期时间 (秒)'),
                    keyboardType: TextInputType.number,
                    style: MetroAppTheme.compactInputStyle(mono: true),
                  ),
                ),
                MetroButton(
                  style: MetroAppTheme.compactButtonStyle(),
                  onPressed: () {
                    final ttl = int.tryParse(_ttlCtrl.text.trim()) ?? 0;
                    ctrl.touchKey(item.key, ttl);
                  },
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.schedule_sharp, size: 15),
                      SizedBox(width: 6),
                      Text('更新过期时间'),
                    ],
                  ),
                ),
                if (isNumericValue) ...[
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 92,
                    child: MetroTextField(
                      controller: _deltaCtrl,
                      label: const Text('增减步长'),
                      keyboardType: TextInputType.number,
                      style: MetroAppTheme.compactInputStyle(mono: true),
                    ),
                  ),
                  MetroButton(
                    style: MetroAppTheme.compactButtonStyle(),
                    onPressed: () {
                      final delta = int.tryParse(_deltaCtrl.text.trim()) ?? 1;
                      ctrl.incrOrDecrKey(item.key, delta, isIncr: true);
                    },
                    child: const Text('数值加 +'),
                  ),
                  MetroButton(
                    style: MetroAppTheme.compactButtonStyle(),
                    onPressed: () {
                      final delta = int.tryParse(_deltaCtrl.text.trim()) ?? 1;
                      ctrl.incrOrDecrKey(item.key, delta, isIncr: false);
                    },
                    child: const Text('数值减 -'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 左侧列表中的单个 Metro 扁平直角 Key 卡片（带高饱和左色条 + 选中高亮）。
class _MetroKeyCard extends StatefulWidget {
  const _MetroKeyCard({
    required this.meta,
    required this.osInfo,
    required this.now,
    required this.selected,
    required this.multiSelect,
    required this.stripColor,
    required this.onTap,
  });

  final KeyMeta meta;
  final OpenStackKeyInfo? osInfo;
  final DateTime now;
  final bool selected;
  final bool multiSelect;
  final Color stripColor;
  final VoidCallback onTap;

  @override
  State<_MetroKeyCard> createState() => _MetroKeyCardState();
}

class _MetroKeyCardState extends State<_MetroKeyCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.selected
        ? MetroAppTheme.primary
        : _hovered
            ? MetroAppTheme.surfaceHover
            : Colors.transparent;

    final primaryText =
        widget.selected ? Colors.white : MetroAppTheme.textPrimary;
    final secondaryText = widget.selected
        ? Colors.white.withValues(alpha: 0.85)
        : MetroAppTheme.textSecondary;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          color: bg,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.multiSelect) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 1, right: 8),
                  child: Icon(
                    widget.selected
                        ? Icons.check_box_sharp
                        : Icons.check_box_outline_blank_sharp,
                    size: 16,
                    color: primaryText,
                  ),
                ),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.meta.key,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MetroAppTheme.monoStyle(
                        fontSize: 13,
                        fontWeight:
                            widget.selected ? FontWeight.w700 : FontWeight.w600,
                        color: primaryText,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        if (widget.osInfo != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            color: widget.selected
                                ? Colors.black.withValues(alpha: 0.25)
                                : widget.stripColor,
                            child: Text(
                              widget.osInfo!.component,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        const Spacer(),
                        Text(
                          widget.meta.ttlText(widget.now),
                          style: TextStyle(fontSize: 11, color: secondaryText),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 详情区顶部的 Windows 8 纯排版元数据项（无彩底盒子，靠字号层级与留白分区）。
class _DetailStatItem extends StatelessWidget {
  const _DetailStatItem({
    required this.label,
    required this.value,
    this.accent = false,
  });

  final String label;
  final String value;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: MetroAppTheme.textMuted,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: accent
              ? const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: MetroAppTheme.primary,
                )
              : MetroAppTheme.monoStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: MetroAppTheme.textPrimary,
                ),
        ),
      ],
    );

    if (!accent) return content;

    return Container(
      padding: const EdgeInsets.only(left: 10),
      decoration: const BoxDecoration(
        border: Border(
          left: BorderSide(color: MetroAppTheme.primary, width: 3),
        ),
      ),
      child: content,
    );
  }
}

/// 未连接时的极简 Windows 8 开始页：大留白 + 2 张核心操作磁贴，无重复干扰。
class _MetroStartEmptyState extends StatelessWidget {
  const _MetroStartEmptyState({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final active = controller.activeConnection;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '尚未连接到 Memcached',
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w300,
                color: MetroAppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              '选择一个实例快速连接，开始浏览缓存数据与性能指标。',
              style: TextStyle(
                fontSize: 14,
                color: MetroAppTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 28),
            MetroTileGrid(
              tileExtent: 152,
              spacing: 12,
              children: [
                MetroTile(
                  size: MetroTileSize.wide,
                  backgroundColor: MetroAppTheme.primary,
                  title: '连接 ${active.name}',
                  subtitle: active.addr,
                  icon: const Icon(Icons.bolt_sharp, size: 48),
                  onPressed:
                      controller.connecting ? null : controller.connectActive,
                ),
                MetroTile(
                  size: MetroTileSize.square,
                  backgroundColor: MetroAppTheme.secondary,
                  title: '管理连接',
                  subtitle: '${controller.connections.length} 个实例',
                  icon: const Icon(Icons.settings_sharp, size: 40),
                  onPressed: () => showMetroDialog<void>(
                    context: context,
                    barrierDismissible: true,
                    barrierLabel: '关闭连接管理',
                    builder: (_) =>
                        ConnectionManagerDialog(controller: controller),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
