import 'package:fluent_ui/fluent_ui.dart';

import '../../state/app_controller.dart';
import '../../theme/fluent_app_theme.dart';

/// 新建 / 写入 Key 弹窗（Fluent ContentDialog），支持 set / add / replace 写入对比教学。
class CreateKeyDialog extends StatefulWidget {
  const CreateKeyDialog({super.key, required this.controller});

  final AppController controller;

  @override
  State<CreateKeyDialog> createState() => _CreateKeyDialogState();
}

class _CreateKeyDialogState extends State<CreateKeyDialog> {
  String _op = 'set';
  final _keyCtrl = TextEditingController();
  final _flagsCtrl = TextEditingController(text: '0');
  final _ttlCtrl = TextEditingController(text: '0');
  final _valCtrl = TextEditingController();
  bool _submitting = false;

  static const _ops = [
    ('set', '覆盖写入'),
    ('add', '仅新增'),
    ('replace', '仅替换'),
  ];
  static const _opDescriptions = {
    'set': '覆盖写入（set）：无论键名是否存在都会写入。',
    'add': '仅新增（add）：仅当键名不存在时写入，若已存在则不覆盖。',
    'replace': '仅替换（replace）：仅当键名已存在时替换，不存在则忽略。',
  };

  @override
  void dispose() {
    _keyCtrl.dispose();
    _flagsCtrl.dispose();
    _ttlCtrl.dispose();
    _valCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final key = _keyCtrl.text.trim();
    if (key.isEmpty) return;
    setState(() => _submitting = true);
    final flags = int.tryParse(_flagsCtrl.text.trim()) ?? 0;
    final ttl = int.tryParse(_ttlCtrl.text.trim()) ?? 0;
    await widget.controller.storeKey(
      op: _op,
      key: key,
      valueText: _valCtrl.text,
      flags: flags,
      exptime: ttl,
    );
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ContentDialog(
      constraints: const BoxConstraints(maxWidth: 540),
      title: const Text('新建缓存数据'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: _ops
                .map(
                  (entry) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ToggleButton(
                      checked: _op == entry.$1,
                      onChanged: (_) => setState(() => _op = entry.$1),
                      child: Text(entry.$2),
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 8),
          Text(
            _opDescriptions[_op] ?? '',
            style: const TextStyle(
              fontSize: 12,
              color: FluentAppTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          InfoLabel(
            label: '缓存键名（不可包含空格或控制字符）',
            child: TextBox(
              controller: _keyCtrl,
              autofocus: true,
              style: FluentAppTheme.monoStyle(),
              placeholder: '例如：user:1001 或 counter:visits',
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: InfoLabel(
                  label: '标记位（默认 0）',
                  child: TextBox(
                    controller: _flagsCtrl,
                    keyboardType: TextInputType.number,
                    style: FluentAppTheme.monoStyle(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InfoLabel(
                  label: '过期时间（秒，0 为永不过期）',
                  child: TextBox(
                    controller: _ttlCtrl,
                    keyboardType: TextInputType.number,
                    style: FluentAppTheme.monoStyle(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          InfoLabel(
            label: '缓存内容（支持普通文本或 JSON）',
            child: TextBox(
              controller: _valCtrl,
              maxLines: 5,
              style: FluentAppTheme.monoStyle(),
            ),
          ),
        ],
      ),
      actions: [
        Button(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: const Text('确认写入'),
        ),
      ],
    );
  }
}
