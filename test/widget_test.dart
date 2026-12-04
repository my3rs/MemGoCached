import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memgocached/main.dart';
import 'package:memgocached/state/app_controller.dart';

void main() {
  testWidgets('MemGoCached 主界面正常渲染导航与视图切换', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final controller = AppController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(MemGoCachedApp(controller: controller));

    expect(find.text('MemGoCached'), findsOneWidget);
    expect(find.text('自动刷新：关'), findsOneWidget);
    expect(find.text('数据管理'), findsOneWidget);
    expect(find.text('实时监控'), findsOneWidget);
    expect(find.text('内存分配'), findsOneWidget);
    expect(find.text('命令控制台'), findsOneWidget);

    // 切换到命令控制台视图
    await tester.tap(find.text('命令控制台'));
    await tester.pumpAndSettle();
    expect(find.text('查看版本'), findsOneWidget);
  });
}
