# MemGoCached 设计规范（Microsoft Windows 8 Modern UI / Metro）

本规范以微软 **Windows 8 / 8.1 Modern UI（Metro）** 官方设计哲学与 **WinJS 3.0.1 (`ui-light.css`)** 时代考据为蓝本，结合 `MemGoCached` 作为 **Memcached 桌面缓存诊断与教学工具** 的产品定位制定。

> **核心一句话**：**把彩色磁贴留给入口与动态仪表盘；把纯白、留白、清晰排版与单一强调色留给数据与内容。**

---

## 1. 设计哲学（Metro 五大原则落地）

| 微软原则 | 在 MemGoCached 中的具体要求 | 反例（禁止） |
| --- | --- | --- |
| **Content before Chrome**（内容优于装饰） | 缓存 Key、JSON/文本 Value、命中率曲线、Slab 分布和 CLI 输出是绝对主角；去掉不必要的卡片底色、装饰图标与多层嵌套边框。 | 在详情页顶部放一排高饱和实心彩块，把下方的 Value 正文压下去。 |
| **Pride in Craftsmanship**（工艺与排版） | 用**字号对比、字重对比（Light / Regular / Semibold）与严格对齐的网格留白**建立信息层级，而不是靠加盒子、加背景色。 | 所有字段字号接近，靠红蓝绿紫不同底色硬区分。 |
| **Authentically Digital**（纯粹数字化） | 严格 `0px` 直角、扁平纯色、无投影、无渐变、无玻璃拟态；所有控件边界清晰利落。 | 混入 Material 圆角卡片、阴影悬浮按钮。 |
| **Do More with Less**（克制与减法） | 同一屏只保留 1 个视觉焦点和 1 个主操作按钮；默认状态下色彩尽量归于黑白灰。 | 同一工具栏出现多个不同颜色的实心按钮。 |
| **Fast & Fluid**（轻快流畅） | 动效克制在 `150ms–220ms`（`easeOutCubic`），Pivot 切换使用轻量化横向微位移；按钮按压通过色阶/反色即时反馈。 | 慢速弹性动画、大面积缩放抖动。 |

---

## 2. 色彩系统与「单一强调色」纪律

对应代码定义：[metro_app_theme.dart](../lib/theme/metro_app_theme.dart)

### 2.1 中性画布体系（占界面面积 85% 以上）

| Token | 色值 | 用途 |
| --- | --- | --- |
| `canvas` | `#FFFFFF` | 主工作区纯白背景、详情区画布 |
| `surface` | `#F3F3F3` | 顶栏、侧栏列表底色、次级工具区、AppBar |
| `surfaceElevated` | `#EAEAEA` | 标准未选中按钮、次级标签底色 |
| `surfaceHover` | `#E0E0E0` | 列表行 / 按钮 Hover 态 |
| `codeSurface` | `#F8F9FA` | JSON / 原始值 / CLI 代码阅读表面 |
| `borderSubtle` | `#DCDCDC` | 1px 区域分隔线、表格线 |
| `borderStrong` | `#999999` | 输入框边框、弹窗 2px 边框 |
| `textPrimary` | `#111111` | 主标题、数值、正文 |
| `textSecondary` | `#555555` | 辅助说明、次级文本 |
| `textMuted` | `#767676` | 字段标签（Caption）、时间戳、禁用态 |

### 2.2 品牌强调色（严格遵循 Single Accent Color）

- **唯一主色**：`primary = #0072C6`（Windows 8 Metro Blue）
  - **允许使用**：当前选中 Pivot 下划线、列表选中指示条、当前聚焦操作（1 个主按钮）、关键业务归属高亮、单序列主图表。
  - **禁止使用**：将无关的只读元数据强行刷成主色底块。
- **辅助/衍生色使用边界（严禁作为多色装饰块并排）**：
  - `secondary (#008299)`：**仅限**双序列折线图/柱状图的第二数据系列（如 `GET` vs `SET`），或低透明度（`alpha: 0.06–0.08`）的教学提示条。
  - `primaryDeep (#094AB2)`：**仅限**主色的深色交互衍生态，不作为独立第三色与 `primary` 并列展示。
  - `slate (#4A5B6C)`：**仅限**中性深色磁贴（如监控大盘中无异常的普通 Live Tile），避免给无状态的普通指标上彩色。

### 2.3 语义状态色（仅表达真实状态，常态隐身）

| Token | 色值 | 严格触发条件 |
| --- | --- | --- |
| `statusOnline` | `#008A00` | 已连接指示点、保存成功瞬时反馈、命中率健康状态 |
| `statusWarning` | `#D24726` | 命中率偏低告警、内存接近上限提醒 |
| `statusError` | `#AC193D` | 真实发生 Evictions 淘汰、连接失败报错、破坏性删除确认 |

> **铁律**：当 `Evictions == 0` 或无异常时，**绝不**为了凑颜色给它上绿底或蓝底，应回落为中性色。

---

## 3. 字体与排版层级（对齐 WinJS 3.0.1）

桌面端正文采用系统无衬线字体（Windows: `Segoe UI`，macOS: 系统默认），代码与数值采用跨平台等宽字体（`SF Mono` / `Consolas` / `Menlo`）。

| 角色 | 字号 | 字重 | 颜色 | 典型场景 |
| --- | --- | --- | --- | --- |
| **Page / Start Hero** | `28–36px` | `w300` (Light) | `textPrimary` | 未连接开始页大标题、主视图标题 |
| **Pivot Tab** | `22px` | 选中 `w500` / 未选 `w300` | `textPrimary` / `textMuted` | 顶部四大模块切换（数据 / 监控 / Slab / CLI） |
| **Section Header** | `18–20px` | `w300`–`w400` | `textPrimary` | 区块小标题、弹窗标题 |
| **Metric Value（纯排版大数）** | `20–24px` | `w300`–`w600`（等宽） | `textPrimary` | 详情页与分析页的元数据数值 |
| **Body Strong / Button** | `13px` | `w600` | `textPrimary` | 按钮标签、列表选中项、表头 |
| **Body** | `13px` | `w400` | `textPrimary` | 正文、教学说明、表单内容 |
| **Caption / Field Label** | `11px` | `w400`–`w500` | `textMuted` | 元数据字段名（如 `数据大小`、`版本号 (CAS)`） |
| **Mono Data** | `12.5–13px` | `w400` | `textPrimary` | Key 名、JSON 内容、CLI 命令与输出 |

---

## 4. 核心边界：什么时候用 Tile（磁贴），什么时候用纯排版？

这是区分「原味微软 Metro」与「花哨彩块堆砌」的最关键规范：

### 4.1 允许使用实心磁贴（`MetroTile`）的场景
1. **Start 引导页（未连接空状态）**：如 `DataView` 中的 `_MetroStartEmptyState`，大面积留白 + 2 张核心动作入口磁贴（`连接实例` + `管理连接`），可点击、有明确跳转或触发动作。
2. **全局监控与汇总大盘（`MonitorView`、`SlabView` 顶部）的 KPI 磁贴**：用于展示全局运行与内存汇总指标（命中率、内存占用、缓存条目、淘汰数、活跃分区等）。
   - **跨页配色语义统一**：两页共用同一套视觉语义——核心容量/分区用 `primary`，常规次级指标与零淘汰用 `slate`，缓存条目用 `secondary`，仅在触发告警阈值或发生淘汰时切换为 `statusWarning` / `statusError`，避免不同色相的蓝并排打架。

### 4.2 禁止使用实心彩色卡片的场景（改为「纯排版元数据条」）
所有**单条数据详情页的只读属性**（如 `DataView` 的 Key 数据大小、Flags、CAS、OpenStack 归属）：
- **标准样式：Typographic Stat Strip（无底色纯排版元数据条）**
  - 背景：`canvas`（透明/纯白），**不加彩色底块，不加独立卡片外框**；
  - 结构：上排 `11px textMuted` 字段名 + 下排 `20px textPrimary` 等宽数值；
  - 分隔：项与项之间使用 `28–36px` 水平留白，或极淡的 `1px borderSubtle` 竖线；
  - 重点突出：仅对**具有业务语义的归属项**（如 `OpenStack 归属：Keystone · 认证令牌缓存`）使用 `primary` 主色文字，或在左侧加一条 `3px` 主色竖线点缀。

```text
数据大小          标记位 (Flags)      版本号 (CAS)        OpenStack 归属
4,947 B          0                   1406                │ Keystone · 认证令牌缓存
                                                         (仅此项使用 primary 主色强调)
```

---

## 5. 控件与交互规范

### 5.1 按钮分级（一屏一主色）
1. **主操作按钮（Primary Action）**：全区最多 **1 个**，使用 `primary` 实心底 + 白色文字（如 `保存修改`、`执行`、`连接`）。
2. **标准操作按钮（Standard Action）**：中性浅灰底 `surfaceElevated` + `textPrimary` 文字（参考 WinJS 3.0.1），Hover 提亮/微暗，Pressed 反色加深（如 `刷新`、`格式化`、`复制`）。
3. **危险操作按钮（Destructive Action）**：工具栏中常态使用中性浅灰底 + `statusError` 文字或 1px 红框，**避免在日常浏览界面直接摆一块高饱和大红块**；真正执行删除的确认弹窗中再使用 `statusError` 实心按钮。

### 5.2 提示条（Callout / Teaching Tip）
延续当前 `DataView` 中 OpenStack 提示条的优秀实践：
- 极淡底色（`primary` 或 `secondary` 的 `0.06–0.08` 透明度）+ 左侧 `3px` 实心竖条 + `textPrimary` 清晰正文；
- 无圆角、无多余外框。

### 5.3 输入框与表单（对齐 WinJS `MetroFieldSurface`）
- 高度 `32–34px`，`0px` 圆角，白底 + `1–2px` 边框；
- 默认边框 `borderSubtle`，Hover 加深，Focus 使用 `primary` 或 `textPrimary` 边框。

### 5.4 弹窗（Dialog）
- 纯白底 + `2px` 深色外框（无阴影、无圆角）；
- 标题采用 `20px w300`，底部按钮右对齐，主操作在左、取消在右（或遵循统一顺序）。

---

## 6. 四大模块页面规范

| 模块 | 微软对标范式 | 布局与用色要点 |
| --- | --- | --- |
| **主壳层 (`HomeShell`)** | Windows 8 App Header + Pivot | 48px 浅灰顶栏（连接切换与状态）+ 白底大号轻体 Pivot 导航（仅 3px 主色下划线）+ 底部极简状态条。 |
| **数据浏览 (`DataView`)** | Mail / Master-Detail 视图 | 左栏 `surface` 浅灰 Key 列表（选中项左侧 3px 主色条 + 极淡选中底）；右栏纯白详情页 = Key 标题 + **纯排版元数据条** + 淡色教学提示条 + 全宽代码编辑区。 |
| **实时监控 (`MonitorView`)** | Windows 8 Finance / Task Manager | 顶部收束配色的 Live Tiles（主色 + 深灰 + 异常态语义色）+ 下方白底细边框折线图（主曲线 `primary`，次曲线 `secondary`）。 |
| **Slab 剖析 (`SlabView`)** | Task Manager / Resource Monitor | 顶部保留与 `MonitorView` 配色语义一致的 KPI 汇总磁贴 + 下方浅灰细框图表、卡片墙与高密度明细表（正常无粗蓝条，仅发生淘汰标 `statusError`）。 |
| **命令行 (`CliView`)** | Windows Console / PowerShell 扁平化 | 极简命令输入栏 + 纯净 `codeSurface` 等宽输出区，仅命令提示符用 `primary`，报错用 `statusError`。 |

---

## 7. 当前代码库对齐状态

按上述规范核对现有实现，核心视图均已完成 Metro 化改造并保持一致：

1. **[data_view.dart](../lib/ui/views/data_view.dart)**：详情页元数据已采用白底纯排版元数据条（`_DetailStatItem`），仅对「OpenStack 归属」做 `primary` 主色强调，搭配淡色左竖条教学提示；删除按钮使用克制的 `surfaceElevated` 浅灰底 + `statusError` 红字。
2. **[slab_view.dart](../lib/ui/views/slab_view.dart)**：顶部 4 张汇总 KPI 磁贴与 `monitor_view.dart` 共用同一套配色语义（`primary` 活跃分区 / `slate` 已用块数 / `secondary` 缓存条目 / 零淘汰 `slate`、发生淘汰切 `statusError`），下方支持柱状图与磁贴卡片/明细表双视图切换。
3. **[monitor_view.dart](../lib/ui/views/monitor_view.dart)**：Live Tiles 按语义收束配色（命中率健康绿/偏低橙、内存占用、条目青绿、淘汰常态 `slate` / 异常 `statusError`），下方配白底细边框 `fl_chart` 折线图。
4. **[home_shell.dart](../lib/ui/home_shell.dart) & [cli_view.dart](../lib/ui/views/cli_view.dart)**：主壳层采用 48px 浅灰顶栏 + 大号轻体 Pivot 导航与 3px 主色下划线；CLI 采用扁平快捷命令条与 `codeSurface` 等宽输出区。
