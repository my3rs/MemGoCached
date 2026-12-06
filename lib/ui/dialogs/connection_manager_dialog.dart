import 'package:flutter/material.dart';
import 'package:metro_ui/metro_ui.dart';

import '../../core/config/connection_store.dart';
import '../../state/app_controller.dart';
import '../../theme/metro_app_theme.dart';

/// 连接管理弹窗（Windows 8 MetroDialog）：新增、编辑、删除与保存并连接。
class ConnectionManagerDialog extends StatefulWidget {
  const ConnectionManagerDialog({super.key, required this.controller});

  final AppController controller;

  @override
  State<ConnectionManagerDialog> createState() =>
      _ConnectionManagerDialogState();
}

class _ConnectionManagerDialogState extends State<ConnectionManagerDialog> {
  String? _editingId;
  final _nameCtrl = TextEditingController();
  final _hostCtrl = TextEditingController(text: '127.0.0.1');
  final _portCtrl = TextEditingController(text: '11211');

  @override
  void initState() {
    super.initState();
    _loadIntoForm(widget.controller.activeConnection);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    super.dispose();
  }

  void _loadIntoForm(ConnectionConfig c) {
    setState(() {
      _editingId = c.id;
      _nameCtrl.text = c.name;
      _hostCtrl.text = c.host;
      _portCtrl.text = '${c.port}';
    });
  }

  void _startNew() {
    setState(() {
      _editingId = null;
      _nameCtrl.text = '新建连接';
      _hostCtrl.text = '127.0.0.1';
      _portCtrl.text = '11211';
    });
  }

  Future<void> _saveAndConnect() async {
    final id = _editingId ?? 'conn-${DateTime.now().millisecondsSinceEpoch}';
    final port = int.tryParse(_portCtrl.text.trim()) ?? 11211;
    final config = ConnectionConfig(
      id: id,
      name: _nameCtrl.text.trim().isEmpty ? '未命名实例' : _nameCtrl.text.trim(),
      host: _hostCtrl.text.trim().isEmpty ? '127.0.0.1' : _hostCtrl.text.trim(),
      port: port > 0 ? port : 11211,
    );
    await widget.controller.saveConnection(config, activate: true);
    if (mounted) Navigator.of(context).pop();
    await widget.controller.connectActive();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller.connectionListenable,
      builder: (context, _) {
        final list = widget.controller.connections;
        final activeId = widget.controller.activeConnection.id;

        return MetroDialog(
          maxWidth: 700,
          backgroundColor: MetroAppTheme.canvas,
          borderColor: MetroAppTheme.primary,
          title: Row(
            children: [
              Container(
                width: 5,
                height: 24,
                color: MetroAppTheme.primary,
              ),
              const SizedBox(width: 10),
              const Text(
                '管理连接',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w300,
                  color: MetroAppTheme.textPrimary,
                ),
              ),
              const Spacer(),
              MetroButton(
                style: MetroAppTheme.compactButtonStyle(),
                onPressed: _startNew,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_sharp, size: 15),
                    SizedBox(width: 6),
                    Text('新增连接'),
                  ],
                ),
              ),
            ],
          ),
          content: SizedBox(
            height: 270,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 左侧连接列表
                SizedBox(
                  width: 260,
                  child: Container(
                    color: MetroAppTheme.surface,
                    child: ListView.builder(
                      padding: const EdgeInsets.all(6),
                      itemCount: list.length,
                      itemBuilder: (context, index) {
                        final item = list[index];
                        final selected = item.id == _editingId;
                        final isActive = item.id == activeId;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: MetroListTile(
                            selected: selected,
                            onPressed: () => _loadIntoForm(item),
                            leading: Container(
                              width: 4,
                              height: 32,
                              color: isActive
                                  ? MetroAppTheme.statusOnline
                                  : MetroAppTheme.borderStrong,
                            ),
                            title: Text(
                              isActive ? '${item.name}（当前）' : item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              item.addr,
                              style: MetroAppTheme.monoStyle(
                                fontSize: 11,
                                color: selected
                                    ? Colors.white.withValues(alpha: 0.85)
                                    : MetroAppTheme.textSecondary,
                              ),
                            ),
                            trailing: list.length > 1
                                ? MetroIconButton(
                                    semanticLabel: '删除连接',
                                    style: const MetroButtonStyle(
                                      minimumSize: Size.square(28),
                                      padding: EdgeInsets.all(4),
                                    ),
                                    icon: const Icon(
                                      Icons.delete_outline_sharp,
                                      size: 15,
                                    ),
                                    onPressed: () async {
                                      await widget.controller
                                          .deleteConnection(item.id);
                                      if (mounted) {
                                        _loadIntoForm(
                                          widget.controller.activeConnection,
                                        );
                                      }
                                    },
                                  )
                                : null,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                // 右侧编辑表单
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        color: _editingId == null
                            ? MetroAppTheme.secondary
                            : MetroAppTheme.primary,
                        child: Text(
                          _editingId == null ? '新增连接配置' : '编辑连接配置',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      MetroTextField(
                        controller: _nameCtrl,
                        label: const Text('连接名称'),
                        placeholder: '例如：本机教学实例',
                        style: MetroAppTheme.compactInputStyle(),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: MetroTextField(
                              controller: _hostCtrl,
                              label: const Text('服务器地址'),
                              placeholder: '127.0.0.1',
                              style: MetroAppTheme.compactInputStyle(mono: true),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 1,
                            child: MetroTextField(
                              controller: _portCtrl,
                              label: const Text('端口'),
                              keyboardType: TextInputType.number,
                              style: MetroAppTheme.compactInputStyle(mono: true),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            MetroButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            MetroButton.accent(
              style: MetroAppTheme.compactButtonStyle(
                backgroundColor: MetroAppTheme.primary,
                foregroundColor: Colors.white,
              ),
              onPressed: _saveAndConnect,
              child: const Text('保存并连接'),
            ),
          ],
        );
      },
    );
  }
}
