# Pulse Paradox Chart Editor / 脉搏悖论 制谱工具

《脉搏悖论》（Pulse Paradox）的官方谱面编辑器。独立的 Godot 4.8 桌面应用，打包为 Windows `.exe`。

**Copyright © 2026 mzhzyx (GitHub: [mzhzyx](https://github.com/mzhzyx))**

- 联系：QQ 2807043960 · zyx7263@qq.com

## 它做什么

编辑器输出 `.ppz` 谱面包（本质是 ZIP），可以直接导入游戏。一个谱面包包含：

| 条目 | 内容 |
|---|---|
| `chart.json` | 判定线关键帧（`tracks`）、音符序列（`notes`）、演出事件（`events`）、曲目元信息 |
| `audio.ogg` | 该谱面使用的音频（可选；缺省时游戏回退到内置曲目） |
| `cover.png` | 封面图（可选） |

## 谱面模型

**音符（`notes`）**：`TAP` / `HOLD` / `SLIDE` / `FLICK`，四轨，字段含判定时刻（秒）、轨道号、持续时长。

**判定线形态（`tracks`）**：`STATIC` / `SHIFT` / `WAVE` / `CONVERGE` / `DIVERGE` / `SPIRAL` / `ZIGZAG` / `SPLIT` / `MERGE` / `MIRROR` —— 每个关键帧指定形态与目标位置/旋转/缩放，时间轴插值播放。

**演出事件（`events`）**：`FADE` / `BURST` / `VANISH` / `REVERSE` / `GRAVITY` / `FREEZE` / `PULSE` / `SCALE`。

**判定窗口**：PERFECT ±0.045s · GREAT ±0.090s · GOOD ±0.135s。

## 操作

1. 运行 `PulseParadoxChartEditor.exe`（与 `.pck` 放在同一目录）
2. 载入或新建谱面，在时间轴上放置音符 / 编辑判定线关键帧 / 添加演出事件
3. 试听音频并实时预览判定线运动
4. 导出 `.ppz`，在游戏主菜单「导入谱面」中选择该文件

## 工程结构

```
src/
  PPZ.gd           谱面包（.ppz）读写：JSON 结构 + ZIP 打包
  ZipUtil.gd       纯 GDScript ZIP 读 / 写实现
  ChartBuilder.gd  谱面数据模型与校验
  EditorCore.gd    编辑器核心状态与命令
  EditorUI.gd      界面布局与控件
  EditorView.gd    时间轴 / 轨道视图与绘制
  Editor.tscn      主场景
assets/
  theme.tres       编辑器主题（深色）
  icon.png         应用图标
```

## 构建

需要 Godot 4.8-stable（Windows 版）。

```bash
# 导出 Windows 桌面版
godot --headless --export-release "Windows Desktop" build/PulseParadoxChartEditor.exe
```

`export_presets.cfg` 已预置导出路径 `build/PulseParadoxChartEditor.exe`。

## 许可

代码采用 MIT 许可证，见 `LICENSE`。
