# MemGoCached

基于 **Flutter + Fluent UI** 纯 Dart 全栈重构的 **Memcached 教学管理工具**（原 Go + MyGo 版本已归档至 `legacy-go/`）。

## 核心特性

- **Fluent UI 专业日间界面**：
  - 采用克制的白黑灰专业工具色调与原生 WinUI 3 `NavigationView` 扁平表面分区布局，聚焦数据与监控信息本身。
  - 原生跨平台桌面布局（macOS / Windows），零外部后端进程依赖。
- **面向教学设计**：
  - **数据管理 (KV)**：优先 `lru_crawler metadump all`（旧版自动降级 `stats items` + `stats cachedump`），支持纯文本 / JSON 自动识别格式化、定时自动刷新、多选与右键批量删除、`set / add / replace` 写入对比、`incr / decr / touch / delete / flush_all`。
  - **实时监控图表**：核心 KPI 卡片 + 实时 GET/SET QPS 折线图 + 缓存命中率趋势图（基于 `fl_chart`）。
  - **Slab 内存分布**：各 Slab Class 已用 Chunk 柱状图 + 驱逐统计明细表。
  - **命令控制台 (CLI)**：内置文本协议命令行 + 教学快捷命令芯片 + 历史记录（机房无需额外安装 `telnet`）。

## 本地运行

```bash
flutter pub get
flutter run -d macos
```

## 运行测试与代码检查

```bash
flutter analyze
flutter test
```

## 桌面端打包

- **macOS**：
  ```bash
  flutter build macos --release
  ```
- **Windows**（需在 Windows 环境或 GitHub Actions `windows-latest` 上执行）：
  ```bash
  flutter build windows --release
  ```
