# MemGoCached

基于 **Flutter + Windows 8 Metro UI (`metro_ui`)** 纯 Dart 实现的 **Memcached 桌面缓存诊断与教学管理工具**。

零外部后端进程依赖，直接通过 Dart TCP Socket 与 Memcached 文本协议通信，支持 **macOS / Windows** 跨平台原生桌面运行。

## 核心特性

- **Windows 8 Modern UI (Metro) 亮色界面**：
  - 采用经典的 Windows 8 亮色扁平直角设计（`0px` 圆角、高留白、单一强调色 Metro Blue `#0072C6`），大号轻体 Pivot 顶部导航与极简连接状态栏，聚焦数据与教学内容本身。
  - 完整视觉与交互规范见 [docs/DESIGN_GUIDELINES.md](docs/DESIGN_GUIDELINES.md)。
- **多实例连接管理**：
  - 支持新增、编辑、切换与本地持久化多组 Memcached 连接配置（Host / Port / 超时时间 / 标签），并提供未连接状态下的快捷入口磁贴。
- **数据管理 (KV)**：
  - 优先通过 `lru_crawler metadump all` 枚举缓存键，旧版 Memcached 自动降级为 `stats items` + `stats cachedump`。
  - 支持纯文本 / JSON 自动识别与语法高亮格式化、纯排版元数据条（数据大小、Slab 分区、Flags、CAS）、定时自动刷新、多选与右键批量删除。
  - 完整支持 `set / add / replace` 写入对比以及 `incr / decr / touch / delete / flush_all` 等教学常用操作。
- **OpenStack 缓存键识别与教学提示**：
  - 内置纯本地规则识别器，自动识别 **Horizon、Keystone、oslo.cache、Swift、Nova、Neutron、Glance、Cinder、Heat、Placement** 等常见 OpenStack 组件的缓存键。
  - 支持按「全部 / OpenStack / 普通」筛选，并在详情页展示通俗直白的中文作用说明与课堂实验提示。
- **实时监控仪表盘**：
  - Windows 8 风格 Live Tile KPI 磁贴（命中率、内存占用、当前缓存条目、内存淘汰次数），非异常状态克制用色、异常时切换语义告警色。
  - 实时 GET / SET QPS 折线图与缓存命中率趋势图（基于 `fl_chart`），支持每 2 秒自动采样与手动立即采样。
- **Slab 内存分配剖析**：
  - 顶部汇总 KPI 磁贴 + 各 Slab Class 已用 Chunk 扁平柱状图 + **磁贴卡片墙 / 明细表**双视图切换，清晰展示 Chunk 大小、已用块数与驱逐（Evictions）统计。
- **内置命令控制台 (CLI)**：
  - 内置 Memcached 文本协议命令行与等宽输出终端，提供常用快捷命令（`version`、`stats`、`stats slabs`、`stats items`、`lru_crawler metadump all`）及命令历史侧栏，机房环境无需额外安装 `telnet`。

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
