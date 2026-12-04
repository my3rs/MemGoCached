import 'package:fluent_ui/fluent_ui.dart';

import 'state/app_controller.dart';
import 'theme/fluent_app_theme.dart';
import 'ui/home_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MemGoCachedApp());
}

/// MemGoCached 根应用：Fluent UI 白黑灰专业日间桌面端。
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
    return FluentApp(
      title: 'MemGoCached',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.light,
      theme: FluentAppTheme.build(),
      builder: (context, child) {
        // 避免单色黑色 accentColor 导致文本选中时“黑底黑字”不可见
        return DefaultSelectionStyle(
          selectionColor: FluentAppTheme.selectionBg,
          cursorColor: FluentAppTheme.textPrimary,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: HomeShell(controller: _controller),
    );
  }
}
