import 'package:flutter/material.dart';
import 'package:metro_ui/metro_ui.dart';

import '../state/app_controller.dart';
import '../theme/metro_app_theme.dart';
import 'dialogs/connection_manager_dialog.dart';
import 'views/cli_view.dart';
import 'views/data_view.dart';
import 'views/monitor_view.dart';
import 'views/slab_view.dart';
import 'widgets/app_logo.dart';
import 'widgets/smooth_widgets.dart';

/// 主窗口壳层：经典 Windows 8 Modern UI 极简顶栏 + 大号排版式 Pivot 导航 + 留白工作区。
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.controller});

  final AppController controller;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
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

    return Scaffold(
      backgroundColor: MetroAppTheme.canvas,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. 极简顶部连接工具条
          Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 24),
            color: MetroAppTheme.surface,
            child: _TopBar(controller: controller),
          ),
          // 2. Windows 8 标志性大号排版式 Pivot 导航（去侧栏、去边框）
          ListenableBuilder(
            listenable: controller.navListenable,
            builder: (context, _) {
              final activeSection = controller.activeSection;
              _getOrCreateSection(activeSection);

              return Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _MetroPivotBar(
                      activeSection: activeSection,
                      onSelect: controller.setSection,
                    ),
                    Expanded(
                      child: _KeepAliveSectionViewport(
                        activeSection: activeSection,
                        mountedSections: _mountedSections,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          // 3. 底部简洁状态条
          _StatusBar(controller: controller),
        ],
      ),
    );
  }
}

/// Windows 8 经典排版式 Pivot 导航栏：大字轻体、高留白、仅以主色下划线标识当前页签。
class _MetroPivotBar extends StatelessWidget {
  const _MetroPivotBar({
    required this.activeSection,
    required this.onSelect,
  });

  final AppSection activeSection;
  final ValueChanged<AppSection> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
      decoration: const BoxDecoration(
        color: MetroAppTheme.canvas,
        border: Border(
          bottom: BorderSide(color: MetroAppTheme.borderSubtle),
        ),
      ),
      child: Row(
        children: [
          for (final section in AppSection.values) ...[
            _PivotTab(
              label: section.label,
              selected: section == activeSection,
              onTap: () => onSelect(section),
            ),
            const SizedBox(width: 28),
          ],
        ],
      ),
    );
  }
}

class _PivotTab extends StatefulWidget {
  const _PivotTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_PivotTab> createState() => _PivotTabState();
}

class _PivotTabState extends State<_PivotTab> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.selected
        ? MetroAppTheme.textPrimary
        : _hovered
            ? MetroAppTheme.textSecondary
            : MetroAppTheme.textMuted;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.label,
              style: TextStyle(
                fontSize: 22,
                fontWeight: widget.selected ? FontWeight.w500 : FontWeight.w300,
                color: color,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 10),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: 3,
              width: widget.selected ? 36 : 0,
              color: MetroAppTheme.primary,
            ),
          ],
        ),
      ),
    );
  }
}

/// 保持已访问视图存活，并在切换页签时播放 Windows 8 经典横向入场动效。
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
  late final CurvedAnimation _curved;
  late final Animation<double> _fadeAnim;
  Animation<Offset> _slideAnim = const AlwaysStoppedAnimation(Offset.zero);

  @override
  void initState() {
    super.initState();
    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
      value: 1.0,
    );
    _curved = CurvedAnimation(
      parent: _enterCtrl,
      curve: const Cubic(0.1, 0.9, 0.2, 1.0),
    );
    _fadeAnim = Tween<double>(begin: 0.88, end: 1.0).animate(_curved);
    _slideAnim = Tween<Offset>(
      begin: const Offset(0.025, 0),
      end: Offset.zero,
    ).animate(_curved);
  }

  @override
  void didUpdateWidget(covariant _KeepAliveSectionViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeSection != widget.activeSection) {
      final movingRight =
          widget.activeSection.index > oldWidget.activeSection.index;
      _slideAnim = Tween<Offset>(
        begin: Offset(movingRight ? 0.025 : -0.025, 0),
        end: Offset.zero,
      ).animate(_curved);
      _enterCtrl.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _curved.dispose();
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

/// 顶部连接工具条：精简干净，只保留核心连接切换与自动刷新。
class _TopBar extends StatelessWidget {
  const _TopBar({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.connectionListenable,
      builder: (context, _) {
        final active = controller.activeConnection;

        return Row(
          children: [
            const AppLogo(size: 22),
            const SizedBox(width: 8),
            const Text(
              'MemGoCached',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: MetroAppTheme.textPrimary,
              ),
            ),
            const SizedBox(width: 24),
            PulseStatusDot(
              connected: controller.connected,
              connecting: controller.connecting,
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 230,
              child: MetroComboBox<String>(
                value: active.id,
                style: const MetroComboBoxStyle(
                  minimumHeight: 30,
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                ),
                items: controller.connections
                    .map(
                      (c) => MetroComboBoxItem<String>(
                        value: c.id,
                        child: Text(
                          '${c.name} (${c.addr})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (id) {
                  if (id != null) {
                    controller.selectConnection(id, autoConnect: true);
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            controller.connected
                ? MetroButton(
                    style: MetroAppTheme.compactButtonStyle().copyWith(
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                    ),
                    onPressed: controller.disconnect,
                    child: const Text('断开', style: TextStyle(fontSize: 12)),
                  )
                : MetroButton.accent(
                    style: MetroAppTheme.compactButtonStyle(
                      backgroundColor: MetroAppTheme.primary,
                      foregroundColor: Colors.white,
                    ).copyWith(
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 4,
                      ),
                    ),
                    onPressed: controller.connecting
                        ? null
                        : controller.connectActive,
                    child: Text(
                      controller.connecting ? '连接中...' : '连接',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
            const SizedBox(width: 6),
            MetroTooltip(
              message: '管理连接',
              child: MetroIconButton(
                semanticLabel: '管理连接',
                style: const MetroButtonStyle(
                  minimumSize: Size.square(30),
                  padding: EdgeInsets.all(4),
                ),
                icon: const Icon(Icons.settings_sharp, size: 15),
                onPressed: () => showMetroDialog<void>(
                  context: context,
                  barrierDismissible: true,
                  barrierLabel: '关闭连接管理',
                  builder: (_) =>
                      ConnectionManagerDialog(controller: controller),
                ),
              ),
            ),
            const Spacer(),
            if (controller.connected && controller.serverVersion.isNotEmpty) ...[
              Text(
                'v${controller.serverVersion} · ${controller.latency.inMilliseconds}ms',
                style: MetroAppTheme.monoStyle(
                  fontSize: 12,
                  color: MetroAppTheme.textSecondary,
                ),
              ),
              const SizedBox(width: 14),
            ],
            _AutoRefreshControl(controller: controller),
          ],
        );
      },
    );
  }
}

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
          width: 136,
          child: MetroComboBox<int>(
            value: sec,
            style: MetroComboBoxStyle(
              minimumHeight: 30,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              backgroundColor: isActive
                  ? const WidgetStatePropertyAll(MetroAppTheme.canvas)
                  : null,
              borderColor: isActive
                  ? const WidgetStatePropertyAll(MetroAppTheme.primary)
                  : null,
            ),
            selectedItemBuilder: (context, item) => Text(
              _label(item.value),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isActive ? FontWeight.w600 : FontWeight.w400,
                color: isActive
                    ? MetroAppTheme.primary
                    : MetroAppTheme.textPrimary,
              ),
            ),
            items: _refreshIntervals
                .map(
                  (opt) => MetroComboBoxItem<int>(
                    value: opt.$1,
                    child: Text(opt.$2, style: const TextStyle(fontSize: 12)),
                  ),
                )
                .toList(),
            onChanged: (val) {
              if (val != null) {
                controller.setDataRefreshInterval(val);
              }
            },
          ),
        );
      },
    );
  }
}

/// 底部简洁纯色状态栏。
class _StatusBar extends StatelessWidget {
  const _StatusBar({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        controller.statusListenable,
        controller.connectionListenable,
      ]),
      builder: (context, _) {
        final barColor = controller.statusIsError
            ? MetroAppTheme.statusError
            : controller.connected
                ? MetroAppTheme.primary
                : MetroAppTheme.slate;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          color: barColor,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  controller.statusMessage,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Colors.white,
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
