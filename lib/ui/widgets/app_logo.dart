import 'package:flutter/widgets.dart';

/// MemGoCached 顶栏矢量 Logo（与 assets/logo.svg 及应用图标完全一致，去背景框）。
class AppLogo extends StatelessWidget {
  const AppLogo({
    super.key,
    this.size = 24,
  });

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _AppLogoPainter(),
      ),
    );
  }
}

class _AppLogoPainter extends CustomPainter {
  static const Color _inkDark = Color(0xFF18181B);
  static const Color _fluentBlue = Color(0xFF0078D4);

  @override
  void paint(Canvas canvas, Size size) {
    // 直接沿用 assets/logo.svg 中主体图形的精确几何（x: 58..198, y: 66..190 -> 140x140）
    final scale = size.width / 140.0;
    canvas.save();
    canvas.scale(scale, scale);

    final darkPaint = Paint()..color = _inkDark;
    final bluePaint = Paint()..color = _fluentBlue;

    // 1. 左侧竖柱与斜切折角
    final leftM = Path()
      ..moveTo(0, 132)
      ..lineTo(0, 8)
      ..lineTo(30, 8)
      ..lineTo(70, 64)
      ..lineTo(70, 104)
      ..lineTo(30, 48)
      ..lineTo(30, 132)
      ..close();
    canvas.drawPath(leftM, darkPaint);

    // 2. 右侧竖柱
    canvas.drawRect(const Rect.fromLTWH(110, 8, 30, 124), darkPaint);

    // 3. 右侧蓝色斜切楔形
    final rightWedge = Path()
      ..moveTo(110, 8)
      ..lineTo(80, 8)
      ..lineTo(70, 22)
      ..lineTo(70, 64)
      ..close();
    canvas.drawPath(rightWedge, bluePaint);

    // 4. 底部中央蓝色圆角方块点
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(60, 112, 20, 20),
        const Radius.circular(4),
      ),
      bluePaint,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
