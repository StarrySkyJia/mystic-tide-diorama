# 海底神庙：scene_c 低模与 Godot 接入报告

## 范围

- 只读输入：`D:\AI\Project\workSpace\mystic-sea\assets\scene_c.glb`。
- 独立场景：`scenes/undersea_temple.tscn`，不覆盖海岛、圣堂或遗迹外墙。
- 保留海神雕像、三叉戟、祭坛、灯盏、植物、符文石和碎片，共 21 个网格。
- 第四场景是纯视觉微缩景观，不生成小船或驾驶碰撞体；通过右上角 UI 与其他场景切换。

## 优化结果

| 指标 | 原始 | 优化后 | 变化 |
|---|---:|---:|---:|
| 顶点 | 994,464 | 17,632 | -98.23% |
| 三角形 | 1,455,566 | 35,261 | -97.58% |
| 网格 | 21 | 21 | 全部保留 |
| 退化面 | 原始各部件存在 | 0 | 已清理 |

- GLB：`assets/undersea_temple/undersea_temple_pixel.glb`，1,878,264 字节；原始 GLB 为 48,940,480 字节。
- Blender：`source/undersea_temple_pixel.blend`，1,769,773 字节。
- 21 张 BaseColor 共 1,064,960 RGBA 字节；主雕像和祭坛为 256px，其余为 128/96/64px。
- 统一 64 色石材、青绿、金色、海草和深色水体系调色板。石材采用更严格的青色分类，避免蓝灰石面整体变成荧光青。
- 焊接 UV/法线接缝、移除重复面/退化面/松散顶点、按部件 Decimate、重算法线并保留必要硬边。
- 优化后仅 21 条边界边，主要来自植物/薄片的刻意开放结构；不使用反向壳描边，避免黑点。
- 机器可读数据：`tools_out/undersea_temple/optimization.json`；原始审计：`tools_out/scene_c/source_audit.json`。

## Godot 场景

- 原生 480×360 渲染，最近邻+mipmap，正交 45° 微缩构图。
- 独立三阶水座和 `shaders/undersea_water.gdshader`，使用稳定世界空间低频色块，没有全屏噪点。
- 中性石材主光、冷色补光、青色祭坛光、暖色灯盏光与 28 粒缓慢上浮的微粒。
- Q/E 环绕相机；右上角四个按钮由 `scripts/scene_switcher.gd` 共用，当前项高亮，转场时锁定。
- `scripts/scene_travel.gd` 注册 `temple` 目的地，像素溶解和往返锁定与其他场景一致。

## 重建与验证

```powershell
& 'D:\software\Blender\blender.exe' -b -t 8 --python-exit-code 1 --python 'D:\AI\Project\godotGame\tools\optimize_undersea_temple.py'
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --headless --path 'D:\AI\Project\godotGame' --editor --import --quit
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --path 'D:\AI\Project\godotGame' --audio-driver Dummy --rendering-method gl_compatibility --script 'res://scripts/undersea_temple_smoke_test.gd'
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --path 'D:\AI\Project\godotGame' --audio-driver Dummy --rendering-method gl_compatibility --script 'res://scripts/scene_switch_ui_smoke_test.gd'
```

通过结果：

```text
UNDERSEA_TEMPLE_SMOKE_OK meshes=21 triangles=35261 materials_complete=true textures<=256=true full_sea_level=2.02 orbit=true ui=4
SCENE_SWITCH_UI_SMOKE_OK route=island→church→exterior→temple→island clicks=4 selected_states=true transition_lock=true
MYSTIC_SCENE_TEST_OK meshes=64 island=12 boat=2 static_colliders=12 boat_hull_collision=true camera_orbit=true portal_aligned=true
CHAPEL_SMOKE_TEST_OK ruins_meshes=19 static_colliders=9 jellies=5 mist_banks=6 motes=36 prompt_toggle=true bob=true orbit=true
TRAVEL_SMOKE_TEST_OK route=island→church→island input=F overlay_hidden=true arrivals_consumed=true
```

## 预览

```powershell
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --path 'D:\AI\Project\godotGame' --audio-driver Dummy --rendering-method gl_compatibility --fixed-fps 12 'res://scenes/undersea_temple_preview.tscn'
& 'C:\Users\Administrator\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe' 'D:\AI\Project\godotGame\tools\package_undersea_temple.py'
```

- 72 张原生无损帧：`render/undersea_temple_frames/`。
- GIF：`render/undersea_temple_preview.gif`，640×360、72 帧、128 色、无抖动、约 83ms/帧（GIF 以 10ms 为单位记录为 80ms），6 秒潮汐与镜头漂移循环。
- PNG：`render/undersea_temple_preview.png`（1280×720 最近邻放大）与 `render/undersea_temple_native.png`（640×360）。
- 对比：`render/undersea_temple_comparison.png`（1280×398；原模型与全海面潮汐版并排）。
