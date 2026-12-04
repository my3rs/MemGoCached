import 'package:fluent_ui/fluent_ui.dart';

import '../../core/config/connection_store.dart';
import '../../state/app_controller.dart';
import '../../theme/fluent_app_theme.dart';

/// 连接管理弹窗（Fluent ContentDialog）：精简为新增、编辑、删除与保存并连接。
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
        return ContentDialog(
          constraints: const BoxConstraints(maxWidth: 680, maxHeight: 440),
          title: Row(
            children: [
              const Text('管理连接'),
              const Spacer(),
              Button(
                onPressed: _startNew,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(FluentIcons.add, size: 13),
                    SizedBox(width: 6),
                    Text('新增连接'),
                  ],
                ),
              ),
            ],
          ),
          content: SizedBox(
            height: 250,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 左侧连接列表
                SizedBox(
                  width: 240,
                  child: ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (context, index) {
                      final item = list[index];
                      final selected = item.id == _editingId;
                      final isActive = item.id == activeId;
                      return ListTile.selectable(
                        selected: selected,
                        selectionMode: ListTileSelectionMode.single,
                        onSelectionChange: (_) => _loadIntoForm(item),
                        title: Text(
                          isActive ? '${item.name}（当前）' : item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          item.addr,
                          style: const TextStyle(
                            fontSize: 12,
                            color: FluentAppTheme.textSecondary,
                          ),
                        ),
                        trailing: list.length > 1
                            ? IconButton(
                                icon: const Icon(FluentIcons.delete, size: 14),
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
                      );
                    },
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: Divider(direction: Axis.vertical),
                ),
                // 右侧编辑表单
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _editingId == null ? '新增连接' : '编辑连接',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 16),
                      InfoLabel(
                        label: '连接名称',
                        child: TextBox(controller: _nameCtrl),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: InfoLabel(
                              label: '服务器地址',
                              child: TextBox(controller: _hostCtrl),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 1,
                            child: InfoLabel(
                              label: '端口',
                              child: TextBox(
                                controller: _portCtrl,
                                keyboardType: TextInputType.number,
                              ),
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
            Button(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: _saveAndConnect,
              child: const Text('保存并连接'),
            ),
          ],
        );
      },
    );
  }
}
