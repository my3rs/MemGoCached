# MemGoCached

基于 **Flutter + Windows 8 Metro UI (`metro_ui`)** 纯 Dart 实现的 **Memcached 桌面缓存诊断与教学管理工具**。

零外部后端进程依赖，直接通过 Dart TCP Socket 与 Memcached 文本协议通信，支持 **macOS / Windows** 跨平台原生桌面运行。

## 核心特性

- **多实例连接管理**：本地持久化多组 Memcached 连接配置，支持快速切换。
- **数据管理 (KV)**：优先 `lru_crawler metadump all`（旧版自动降级 `stats items` + `stats cachedump`），支持 JSON 自动格式化与高亮、定时刷新、批量删除，以及 `set / add / replace / incr / decr / touch / delete / flush_all`。
- **OpenStack 缓存键识别**：内置本地规则识别 Horizon、Keystone、Nova、Neutron、Swift 等组件缓存键，支持分类筛选并附带通俗中文说明与实验提示。
- **实时监控**：展示命中率、内存占用、缓存条目与淘汰数，提供实时 GET/SET QPS 与命中率趋势折线图（支持 2 秒自动采样）。
- **Slab 内存剖析**：按 Slab Class 展示已用 Chunk 柱状图与驱逐统计，支持卡片与明细表双视图切换。
- **内置命令行 (CLI)**：直连 Memcached 文本协议，内置常用快捷命令与历史记录，无需额外安装 `telnet`。

## 目录结构

```text
lib/
├── core/
│   ├── config/          # 连接配置模型与本地持久化 (connection_store.dart)
│   ├── memcached/       # 纯 Dart Memcached 文本协议客户端与数据模型
│   └── openstack/       # OpenStack 缓存键本地规则分类器与教学文案
├── state/               # 应用全局状态控制器 (app_controller.dart)
├── theme/               # Windows 8 Metro 亮色主题与滚动行为定义
└── ui/
    ├── dialogs/         # 连接管理、新建/写入键值等 Metro 弹窗
    ├── views/           # 四大模块视图 (Data / Monitor / Slab / CLI)
    ├── widgets/         # 品牌 Logo、JSON 高亮、徽章与过渡动效组件
    └── home_shell.dart  # 主壳层（顶栏 + Pivot 导航 + 状态条）
docs/
└── DESIGN_GUIDELINES.md # Windows 8 Metro UI 设计规范
test/                    # 协议解析、OpenStack 键分类与 Widget 测试
```

## 本地运行

环境要求：Flutter `stable`（Dart SDK `^3.13.7`）。

```bash
flutter pub get

# macOS
flutter run -d macos

# Windows
flutter run -d windows
```

## 运行测试与代码检查

```bash
flutter analyze
flutter test
```

## 桌面端打包与发布

### 本地打包

- **macOS**：
  ```bash
  flutter build macos --release
  ```
- **Windows**（需在 Windows 环境执行）：
  ```bash
  flutter build windows --release
  ```

### GitHub Actions 自动构建（Windows x64）

仓库已配置 [.github/workflows/build-windows.yml](.github/workflows/build-windows.yml)：

- 推送至 `main` 分支、提交 Pull Request 或手动触发 `workflow_dispatch` 时，自动在 `windows-latest` 上完成代码分析、单元测试与 Release 构建，并打包附带 MSVC 运行时 DLL 的免安装便携包 `MemGoCached-windows-x64.zip`（上传为 Workflow Artifact，保留 30 天）。
- 推送 `v*` 标签（如 `v0.0.1`）时，自动创建 GitHub Release 并附带 `MemGoCached-windows-x64.zip` 与自动生成的 Release Notes。

## 相关文档

- [Windows 8 Metro 设计规范](docs/DESIGN_GUIDELINES.md)
