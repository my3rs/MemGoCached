import 'package:fluent_ui/fluent_ui.dart';

import '../../state/app_controller.dart';
import '../../theme/fluent_app_theme.dart';

/// 内置文本协议命令控制台 (CLI)：局部刷新 + 按行虚拟化输出渲染（防大输出排版卡顿）。
class CliView extends StatefulWidget {
  const CliView({super.key, required this.controller});

  final AppController controller;

  @override
  State<CliView> createState() => _CliViewState();
}

class _CliViewState extends State<CliView> {
  final _cmdCtrl = TextEditingController();
  final _focusNode = FocusNode();

  // 缓存按行切分结果，避免重复 split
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
        final monoStyle = FluentAppTheme.monoStyle(fontSize: 13, height: 1.55);

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 左侧：命令输入与终端输出（纯白主工作区）
            Expanded(
              child: ColoredBox(
                color: FluentAppTheme.surfacePrimary,
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            FluentIcons.command_prompt,
                            size: 18,
                            color: FluentAppTheme.textPrimary,
                          ),
                          SizedBox(width: 10),
                          Text(
                            '命令控制台',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: FluentAppTheme.textPrimary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      // 常用快捷命令按钮
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _quickCommands
                            .map(
                              (item) => Tooltip(
                                message: item.$2,
                                child: Button(
                                  onPressed: ctrl.connected && !ctrl.runningCli
                                      ? () => _execute(item.$2)
                                      : null,
                                  child: Text(
                                    item.$1,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: TextBox(
                              controller: _cmdCtrl,
                              focusNode: _focusNode,
                              enabled: ctrl.connected && !ctrl.runningCli,
                              style: FluentAppTheme.monoStyle(),
                              onSubmitted: (_) => _execute(),
                              placeholder:
                                  '输入原始 Memcached 命令（如 stats、gets user:1、delete demo）...',
                              prefix: const Padding(
                                padding: EdgeInsets.only(left: 10),
                                child: Icon(
                                  FluentIcons.chevron_right_small,
                                  size: 12,
                                  color: FluentAppTheme.textSecondary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: ctrl.connected && !ctrl.runningCli
                                ? () => _execute()
                                : null,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (ctrl.runningCli)
                                  const SizedBox(
                                    width: 13,
                                    height: 13,
                                    child: ProgressRing(strokeWidth: 2),
                                  )
                                else
                                  const Icon(FluentIcons.play, size: 13),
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
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: FluentAppTheme.surfaceShell,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: FluentAppTheme.borderSubtle,
                            ),
                          ),
                          // 按行虚拟化渲染 + SelectionArea，支持上万行输出流畅滚动与框选复制
                          child: SelectionArea(
                            child: ListView.builder(
                              itemCount: lines.length,
                              itemBuilder: (context, index) => Text(
                                lines[index],
                                style: monoStyle,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const Divider(direction: Axis.vertical),
            // 右侧：历史记录侧栏（极浅灰次级表面）
            Container(
              width: 260,
              color: FluentAppTheme.surfaceSecondary,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                    child: Text(
                      '命令历史 (${ctrl.cliHistory.length})',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: FluentAppTheme.textPrimary,
                      ),
                    ),
                  ),
                  const Divider(),
                  Expanded(
                    child: ctrl.cliHistory.isEmpty
                        ? const Center(
                            child: Text(
                              '暂无执行历史',
                              style: TextStyle(
                                fontSize: 13,
                                color: FluentAppTheme.textSecondary,
                              ),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(6),
                            itemCount: ctrl.cliHistory.length,
                            itemBuilder: (context, index) {
                              final cmd = ctrl.cliHistory[index];
                              return RepaintBoundary(
                                child: ListTile(
                                  title: Text(
                                    cmd,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: FluentAppTheme.monoStyle(
                                      fontSize: 12,
                                    ),
                                  ),
                                  trailing: const Icon(
                                    FluentIcons.return_key,
                                    size: 12,
                                    color: FluentAppTheme.textSecondary,
                                  ),
                                  onPressed: () {
                                    _cmdCtrl.text = cmd;
                                    _focusNode.requestFocus();
                                  },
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
