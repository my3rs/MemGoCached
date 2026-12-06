import 'package:flutter/material.dart';
import 'package:metro_ui/metro_ui.dart';

import '../../state/app_controller.dart';
import '../../theme/metro_app_theme.dart';

/// 内置文本协议命令控制台 (CLI)：Windows 8 亮色克制磁贴命令条 + 终端输出 + 历史侧栏。
class CliView extends StatefulWidget {
  const CliView({super.key, required this.controller});

  final AppController controller;

  @override
  State<CliView> createState() => _CliViewState();
}

class _CliViewState extends State<CliView> {
  final _cmdCtrl = TextEditingController();
  final _focusNode = FocusNode();

  String? _cachedOutput;
  List<String> _cachedLines = const [];

  static const _quickCommands = [
    ('查看版本', 'version'),
    ('运行统计', 'stats'),
    ('内存分区', 'stats slabs'),
    ('条目统计', 'stats items'),
    ('导出键列表', 'lru_crawler metadump all'),
  ];

  @override
  void dispose() {
    _cmdCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  List<String> _resolveLines(String output) {
    if (_cachedOutput != output) {
      _cachedOutput = output;
      _cachedLines = output.split('\n');
    }
    return _cachedLines;
  }

  Future<void> _execute([String? overrideCmd]) async {
    final cmd = (overrideCmd ?? _cmdCtrl.text).trim();
    if (cmd.isEmpty) return;
    if (overrideCmd != null) {
      _cmdCtrl.text = overrideCmd;
    }
    await widget.controller.runCliCommand(cmd);
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;

    return ListenableBuilder(
      listenable: ctrl.cliListenable,
      builder: (context, _) {
        final lines = _resolveLines(ctrl.cliOutput);
        final monoStyle = MetroAppTheme.monoStyle(
          fontSize: 13,
          height: 1.55,
          color: MetroAppTheme.textPrimary,
        );

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 左侧：命令输入与终端输出
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 常用快捷命令极简扁平按钮条
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _quickCommands.map((item) {
                        final enabled = ctrl.connected && !ctrl.runningCli;
                        return MetroTooltip(
                          message: item.$2,
                          child: MetroButton(
                            style: MetroAppTheme.compactButtonStyle(
                              backgroundColor: MetroAppTheme.surface,
                              foregroundColor: MetroAppTheme.textPrimary,
                            ),
                            onPressed:
                                enabled ? () => _execute(item.$2) : null,
                            child: Text(
                              item.$1,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: MetroTextField(
                            controller: _cmdCtrl,
                            focusNode: _focusNode,
                            enabled: ctrl.connected && !ctrl.runningCli,
                            style: MetroAppTheme.compactInputStyle(mono: true),
                            onSubmitted: (_) => _execute(),
                            placeholder:
                                '输入原始 Memcached 命令（如 stats、gets user:1、delete demo）...',
                            prefix: const Padding(
                              padding: EdgeInsets.only(right: 6),
                              child: Icon(
                                Icons.chevron_right_sharp,
                                size: 16,
                                color: MetroAppTheme.primary,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        MetroButton.accent(
                          style: MetroAppTheme.compactButtonStyle(
                            backgroundColor: MetroAppTheme.primary,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: ctrl.connected && !ctrl.runningCli
                              ? () => _execute()
                              : null,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (ctrl.runningCli)
                                const MetroProgressRing(
                                  size: 14,
                                  strokeWidth: 2,
                                  color: Colors.white,
                                )
                              else
                                const Icon(Icons.play_arrow_sharp, size: 15),
                              const SizedBox(width: 6),
                              const Text('执行'),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Expanded(
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: const BoxDecoration(
                          color: MetroAppTheme.codeSurface,
                        ),
                        child: SelectionArea(
                          child: ListView.builder(
                            itemCount: lines.length,
                            itemBuilder: (context, index) {
                              final line = lines[index];
                              final isPrompt = line.startsWith('> ');
                              final isError = line.startsWith('错误：');
                              return Text(
                                line,
                                style: monoStyle.copyWith(
                                  color: isPrompt
                                      ? MetroAppTheme.primary
                                      : isError
                                          ? MetroAppTheme.statusError
                                          : MetroAppTheme.textPrimary,
                                  fontWeight: isPrompt
                                      ? FontWeight.w700
                                      : FontWeight.w400,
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
            ),
            // 右侧：极简历史记录侧栏
            Container(
              width: 248,
              color: MetroAppTheme.surface,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
                    child: Text(
                      '命令历史 (${ctrl.cliHistory.length})',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: MetroAppTheme.textPrimary,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ctrl.cliHistory.isEmpty
                        ? const Center(
                            child: Text(
                              '暂无执行历史',
                              style: TextStyle(
                                fontSize: 13,
                                color: MetroAppTheme.textSecondary,
                              ),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(8),
                            itemCount: ctrl.cliHistory.length,
                            itemBuilder: (context, index) {
                              final cmd = ctrl.cliHistory[index];
                              return RepaintBoundary(
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: MetroListTile(
                                    title: Text(
                                      cmd,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: MetroAppTheme.monoStyle(
                                        fontSize: 12,
                                      ),
                                    ),
                                    trailing: const Icon(
                                      Icons.keyboard_return_sharp,
                                      size: 14,
                                      color: MetroAppTheme.textSecondary,
                                    ),
                                    onPressed: () {
                                      _cmdCtrl.text = cmd;
                                      _focusNode.requestFocus();
                                    },
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
