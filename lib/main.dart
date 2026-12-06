import 'package:flutter/material.dart';
import 'package:metro_ui/metro_ui.dart';

import 'state/app_controller.dart';
import 'theme/metro_app_theme.dart';
import 'ui/home_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MemGoCachedApp());
}

/// MemGoCached 根应用：Windows 8 时代 Modern UI (Metro) 大胆色彩磁贴桌面端。
class MemGoCachedApp extends StatefulWidget {
  const MemGoCachedApp({super.key, this.controller});

  final AppController? controller;

  @override
  State<MemGoCachedApp> createState() => _MemGoCachedAppState();
}

class _MemGoCachedAppState extends State<MemGoCachedApp> {
  late final AppController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? AppController();
    if (_ownsController) {
      _controller.init();
    }
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MemGoCached',
      debugShowCheckedModeBanner: false,
      theme: MetroAppTheme.buildMaterialTheme(),
      scrollBehavior: const MetroScrollBehavior(),
      builder: (context, child) {
        return MetroTheme(
          data: MetroAppTheme.buildMetroTheme(),
          child: DefaultSelectionStyle(
            selectionColor: MetroAppTheme.selectionBg,
            cursorColor: MetroAppTheme.textPrimary,
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
      home: HomeShell(controller: _controller),
    );
  }
}
