import 'package:flutter/material.dart';
import 'package:metro_ui/metro_ui.dart';

import '../../state/app_controller.dart';
import '../../theme/metro_app_theme.dart';

/// 新建 / 写入 Key 弹窗（Windows 8 MetroDialog），支持 set / add / replace 写入对比教学。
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
    return MetroDialog(
      maxWidth: 560,
      backgroundColor: MetroAppTheme.canvas,
      borderColor: MetroAppTheme.primary,
      title: Row(
        children: [
          Container(width: 5, height: 24, color: MetroAppTheme.primary),
          const SizedBox(width: 10),
          const Text(
            '新建缓存数据',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w300,
              color: MetroAppTheme.textPrimary,
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: _ops.map((entry) {
              final selected = _op == entry.$1;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: MetroButton(
                  style: MetroAppTheme.compactButtonStyle(
                    backgroundColor: selected
                        ? MetroAppTheme.primary
                        : MetroAppTheme.surfaceElevated,
                    foregroundColor:
                        selected ? Colors.white : MetroAppTheme.textPrimary,
                  ),
                  onPressed: () => setState(() => _op = entry.$1),
                  child: Text(
                    '${entry.$2} (${entry.$1})',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: MetroAppTheme.primary.withValues(alpha: 0.08),
              border: const Border(
                left: BorderSide(color: MetroAppTheme.primary, width: 4),
              ),
            ),
            child: Text(
              _opDescriptions[_op] ?? '',
              style: const TextStyle(
                fontSize: 12,
                color: MetroAppTheme.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 14),
          MetroTextField(
            controller: _keyCtrl,
            autofocus: true,
            label: const Text('缓存键名（不可包含空格或控制字符）'),
            placeholder: '例如：user:1001 或 counter:visits',
            style: MetroAppTheme.compactInputStyle(mono: true),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: MetroTextField(
                  controller: _flagsCtrl,
                  label: const Text('标记位（默认 0）'),
                  keyboardType: TextInputType.number,
                  style: MetroAppTheme.compactInputStyle(mono: true),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: MetroTextField(
                  controller: _ttlCtrl,
                  label: const Text('过期时间（秒，0 为永不过期）'),
                  keyboardType: TextInputType.number,
                  style: MetroAppTheme.compactInputStyle(mono: true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          MetroTextField(
            controller: _valCtrl,
            label: const Text('缓存内容（支持普通文本或 JSON）'),
            maxLines: 5,
            minLines: 4,
            placeholder: '输入文本或 JSON 内容...',
            style: MetroAppTheme.compactInputStyle(mono: true),
          ),
        ],
      ),
      actions: [
        MetroButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        MetroButton.accent(
          style: MetroAppTheme.compactButtonStyle(
            backgroundColor: MetroAppTheme.primary,
            foregroundColor: Colors.white,
          ),
          onPressed: _submitting ? null : _submit,
          child: const Text('确认写入'),
        ),
      ],
    );
  }
}
