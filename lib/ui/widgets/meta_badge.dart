import 'package:fluent_ui/fluent_ui.dart';

import '../../theme/fluent_app_theme.dart';

/// 极简只读元信息徽章（Fluent 扁平灰底，用于展示版本/延迟/大小/Flags/CAS 等）。
class MetaBadge extends StatelessWidget {
  const MetaBadge({
    super.key,
    required this.label,
    this.icon,
    this.mono = false,
  });

  final String label;
  final IconData? icon;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: FluentAppTheme.surfaceShell,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: FluentAppTheme.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: FluentAppTheme.textSecondary),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: mono
                ? FluentAppTheme.monoStyle(
                    fontSize: 12,
                    color: FluentAppTheme.textSecondary,
                  )
                : const TextStyle(
                    fontSize: 12,
                    color: FluentAppTheme.textSecondary,
                  ),
          ),
        ],
      ),
    );
  }
}
