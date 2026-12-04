import 'package:fluent_ui/fluent_ui.dart';

import '../state/app_controller.dart';
import '../theme/fluent_app_theme.dart';
import 'dialogs/connection_manager_dialog.dart';
import 'views/cli_view.dart';
import 'views/data_view.dart';
import 'views/monitor_view.dart';
import 'views/slab_view.dart';
import 'widgets/meta_badge.dart';
import 'widgets/smooth_widgets.dart';

/// 主窗口壳层：Fluent UI 固定展开 NavigationView + 局部刷新 + 视图状态保活与平滑切页。
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.controller});

  final AppController controller;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  // 懒加载并保活已访问过的页面，切回 Tab 零重建、不丢失搜索与滚动状态
  final Map<AppSection, Widget> _mountedSections = {};

  Widget _getOrCreateSection(AppSection section) {
    return _mountedSections.putIfAbsent(section, () {
      switch (section) {
        case AppSection.data:
          return DataView(controller: widget.controller);
        case AppSection.monitor:
          return MonitorView(controller: widget.controller);
        case AppSection.slabs:
          return SlabView(controller: widget.controller);
        case AppSection.cli:
          return CliView(controller: widget.controller);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;

    return Column(
      children: [
        Expanded(
          child: ListenableBuilder(
            listenable: controller.navListenable,
            builder: (context, _) {
              final activeSection = controller.activeSection;
              _getOrCreateSection(activeSection);

              return NavigationView(
                titleBar: Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  color: FluentAppTheme.surfaceShell,
                  child: _TopBar(controller: controller),
                ),
                pane: NavigationPane(
                  selected: activeSection.index,
                  onChanged: (idx) =>
                      controller.setSection(AppSection.values[idx]),
                  displayMode: PaneDisplayMode.expanded,
                  toggleable: false,
                  size: const NavigationPaneSize(openWidth: 196),
                  items: AppSection.values
                      .map(
                        (s) => PaneItem(
                          icon: Icon(s.icon, size: 16),
                          title: Text(s.label),
                          body: const SizedBox.shrink(),
                        ),
                      )
                      .toList(),
                ),
                paneBodyBuilder: (_, _) {
                  return Container(
                    decoration: const BoxDecoration(
                      color: FluentAppTheme.surfacePrimary,
                      border: Border(
                        top: BorderSide(color: FluentAppTheme.borderSubtle),
                        left: BorderSide(color: FluentAppTheme.borderSubtle),
                      ),
                    ),
                    child: _KeepAliveSectionViewport(
                      activeSection: activeSection,
                      mountedSections: _mountedSections,
                    ),
                  );
                },
              );
            },
          ),
        ),
        _StatusBar(controller: controller),
      ],
    );
  }
}

/// 保持已访问视图存活，并在切换 Tab 时播放轻量的 Fluent 入场动效（160ms 淡入 + 轻微上滑）。
class _KeepAliveSectionViewport extends StatefulWidget {
  const _KeepAliveSectionViewport({
    required this.activeSection,
    required this.mountedSections,
  });

  final AppSection activeSection;
  final Map<AppSection, Widget> mountedSections;

  @override
  State<_KeepAliveSectionViewport> createState() =>
      _KeepAliveSectionViewportState();
}

class _KeepAliveSectionViewportState extends State<_KeepAliveSectionViewport>
    with SingleTickerProviderStateMixin {
  late final AnimationController _enterCtrl;
  late final Animation<double> _fadeAnim;
  late final Animation<Offset> _slideAnim;

  @override
  void initState() {
    super.initState();
    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 160),
      value: 1.0,
    );
    final curved = CurvedAnimation(
      parent: _enterCtrl,
      curve: Curves.easeOutCubic,
    );
    _fadeAnim = Tween<double>(begin: 0.92, end: 1.0).animate(curved);
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, 0.012),
      end: Offset.zero,
    ).animate(curved);
  }

  @override
  void didUpdateWidget(covariant _KeepAliveSectionViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeSection != widget.activeSection) {
      _enterCtrl.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _enterCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fadeAnim,
      child: SlideTransition(
        position: _slideAnim,
        child: IndexedStack(
          index: widget.activeSection.index,
          children: AppSection.values
              .map(
                (s) => widget.mountedSections[s] ?? const SizedBox.shrink(),
              )
              .toList(),
        ),
      ),
    );
  }
}

/// 顶部栏：仅监听连接状态通道，避免高频监控或列表勾选触发顶栏重建。
class _TopBar extends StatelessWidget {
  const _TopBar({required this.controller});

  final AppController controller;

  static const double _controlHeight = 32;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.connectionListenable,
      builder: (context, _) {
        final active = controller.activeConnection;

        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const Icon(
              FluentIcons.server,
              size: 16,
              color: FluentAppTheme.textPrimary,
            ),
            const SizedBox(width: 8),
            const Text(
              'MemGoCached',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: FluentAppTheme.textPrimary,
              ),
            ),
            const SizedBox(width: 24),
            PulseStatusDot(
              connected: controller.connected,
              connecting: controller.connecting,
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: _controlHeight,
              child: DropDownButton(
                title: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: Text(
                    '${active.name} (${active.addr})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                items: controller.connections
                    .map(
                      (c) => MenuFlyoutItem(
                        leading: Icon(
                          c.id == active.id
                              ? FluentIcons.check_mark
                              : FluentIcons.server,
                          size: 13,
                        ),
                        text: Text('${c.name} (${c.addr})'),
                        onPressed: () =>
                            controller.selectConnection(c.id, autoConnect: true),
                      ),
                    )
                    .toList(),
              ),
            ),
            const SizedBox(width: 8),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: controller.connected
                  ? Button(
                      key: const ValueKey('btn_disconnect'),
                      style: const ButtonStyle(
                        padding: WidgetStatePropertyAll(
                          EdgeInsets.symmetric(horizontal: 12),
                        ),
                      ),
                      onPressed: controller.disconnect,
                      child: const SizedBox(
                        height: 30,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(FluentIcons.plug_disconnected, size: 13),
                            SizedBox(width: 6),
                            Text('断开'),
                          ],
                        ),
                      ),
                    )
                  : FilledButton(
                      key: ValueKey('btn_connect_${controller.connecting}'),
                      style: const ButtonStyle(
                        padding: WidgetStatePropertyAll(
                          EdgeInsets.symmetric(horizontal: 12),
                        ),
                      ),
                      onPressed:
                          controller.connecting ? null : controller.connectActive,
                      child: SizedBox(
                        height: 30,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (controller.connecting)
                              const SizedBox(
                                width: 13,
                                height: 13,
                                child: ProgressRing(strokeWidth: 2),
                              )
                            else
                              const Icon(FluentIcons.plug_connected, size: 13),
                            const SizedBox(width: 6),
                            Text(controller.connecting ? '连接中...' : '连接'),
                          ],
                        ),
                      ),
                    ),
            ),
            const SizedBox(width: 6),
            Tooltip(
              message: '管理连接',
              child: Button(
                style: const ButtonStyle(
                  padding: WidgetStatePropertyAll(EdgeInsets.zero),
                ),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) =>
                      ConnectionManagerDialog(controller: controller),
                ),
                child: const SizedBox(
                  width: 30,
                  height: 30,
                  child: Center(
                    child: Icon(FluentIcons.settings, size: 14),
                  ),
                ),
              ),
            ),
            const Spacer(),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              transitionBuilder: buildSmoothTransition,
              child: controller.connected && controller.serverVersion.isNotEmpty
                  ? MetaBadge(
                      key: ValueKey(
                        '${controller.serverVersion}_${controller.latency.inMilliseconds}',
                      ),
                      icon: FluentIcons.completed,
                      label:
                          '版本 ${controller.serverVersion} · 延迟 ${controller.latency.inMilliseconds}ms',
                      mono: true,
                    )
                  : const SizedBox.shrink(key: ValueKey('badge_empty')),
            ),
            const SizedBox(width: 8),
            _AutoRefreshControl(controller: controller),
          ],
        );
      },
    );
  }
}

/// 窗口顶部栏最右侧的自动刷新频率切换按钮（仅监听数据刷新间隔与连接状态）。
class _AutoRefreshControl extends StatelessWidget {
  const _AutoRefreshControl({required this.controller});

  final AppController controller;

  static const _refreshIntervals = [
    (0, '关闭自动刷新'),
    (3, '每 3 秒'),
    (5, '每 5 秒'),
    (10, '每 10 秒'),
    (30, '每 30 秒'),
  ];

  String _label(int sec) {
    if (sec <= 0) return '自动刷新：关';
    return '自动刷新：${sec}s';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        controller.connectionListenable,
        controller.dataListenable,
      ]),
      builder: (context, _) {
        final sec = controller.dataRefreshIntervalSec;
        final isActive = sec > 0;

        return SizedBox(
          height: _TopBar._controlHeight,
          child: DropDownButton(
            style: ButtonStyle(
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 10),
              ),
              foregroundColor: WidgetStatePropertyAll(
                isActive
                    ? FluentAppTheme.accentColor
                    : FluentAppTheme.textPrimary,
              ),
            ),
            leading: Icon(
              FluentIcons.sync,
              size: 13,
              color: isActive
                  ? FluentAppTheme.accentColor
                  : FluentAppTheme.textSecondary,
            ),
            title: Text(
              _label(sec),
              style: const TextStyle(fontSize: 12),
            ),
            items: _refreshIntervals
                .map(
                  (opt) => MenuFlyoutItem(
                    leading: Icon(
                      sec == opt.$1
                          ? FluentIcons.check_mark
                          : FluentIcons.clock,
                      size: 12,
                    ),
                    text: Text(opt.$2),
                    onPressed: () => controller.setDataRefreshInterval(opt.$1),
                  ),
                )
                .toList(),
          ),
        );
      },
    );
  }
}

/// 底部状态栏：仅监听状态文案通道，带轻量交叉淡入过渡。
class _StatusBar extends StatelessWidget {
  const _StatusBar({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.statusListenable,
      builder: (context, _) {
        return Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: const BoxDecoration(
            color: FluentAppTheme.surfaceShell,
            border: Border(
              top: BorderSide(color: FluentAppTheme.borderSubtle),
            ),
          ),
          child: Row(
            children: [
              Icon(
                controller.statusIsError
                    ? FluentIcons.error_badge
                    : FluentIcons.info,
                size: 13,
                color: controller.statusIsError
                    ? FluentAppTheme.statusError
                    : FluentAppTheme.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  layoutBuilder: (currentChild, previousChildren) => Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      ...previousChildren,
                      ?currentChild,
                    ],
                  ),
                  child: Text(
                    controller.statusMessage,
                    key: ValueKey(
                      '${controller.statusIsError}_${controller.statusMessage}',
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: controller.statusIsError
                          ? FluentAppTheme.statusError
                          : FluentAppTheme.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
