# 晨雾圣堂（场景 B）重建审计与交付报告

> 项目：`D:\AI\Project\godotGame` · 引擎：Godot 4.7.2 · DCC：Blender 5.3.0
> 对应任务：将 `mystic-sea` 的教堂遗址场景按 `PIXEL_SCENE_REBUILD_GUIDE.md` 重建为与「秘境之海」同水准的 45° 低模像素微缩场景，并接入可驾驶、可往返的传送门。

## 1. 交付结论

| 目标 | 结果 | 可核验产物 |
|---|---|---|
| 原始资产只读 | 通过。优化脚本只读取外部 `scene_b.glb`，全部写入都落在本项目目录 | 原始 `scene_b.glb` 大小 2,304,856 字节，SHA-256 `2176a1dffbe96b024e0c7b2a569ba67fb17730b70c84f034f5c8d050e25df8c1` |
| 资产审计 | 完成。机器可读 JSON + 本文人工可读审计 | `tools_out/church_source_audit.json`、本文第 2–3 节 |
| 可编辑 Blender 源文件 | 完成 | `source/church_ruins_pixel.blend`（851,913 字节） |
| 低模限色 GLB | 完成。19 个网格、8,807 三角面、19 张 64/96/128 像素限色贴图 | `assets/church_ruins_pixel.glb`（683,516 字节） |
| Godot 45° 像素场景 | 完成。「晨雾圣堂」可独立运行，也可由秘境之海驶入 | `scenes/church.tscn`、`scripts/church_diorama.gd`、6 个专属着色器 |
| WASD 驾船 / QE 环绕 / 真实碰撞 | 完成。真实按键驾驶、凸包船体、9 个导入网格生成的三角网格静态碰撞体 | `scripts/boat_controller.gd`、`scripts/orbit_camera.gd`、第 5–6 节 |
| 可用双向传送门与过渡动画 | 完成。海岛 → 圣堂 → 海岛往返回归通过 | `scripts/scene_travel.gd`、`shaders/pixel_travel.gdshader`、第 7 节 |
| 真实渲染、动态与交互验证 | 完成。Godot 实际渲染 72 帧 GIF 与静态图；三套自动回归通过 | `render/`、第 8–9 节 |
| 交付文档 | 完成。本文 + `README.md` + 指南 | 本报告 |

**最终效果（Godot 480×360 原生视口，2× 最近邻放大展示）：**

![晨雾圣堂最终渲染](../render/dawn_chapel_preview.png)

动态预览：[`render/dawn_chapel_preview.gif`](../render/dawn_chapel_preview.gif)（72 帧，480×360，5.76 秒循环）。

## 2. 原始资产基线审计

原始场景是 Tripo 风格的高密度写实材质资产，直接导入 Godot 会同时带来面数、材质与观感三层不匹配。基线在修改任何输出之前采集。

**原始资产诊断渲染（Blender，真实源模型）：**

![原始资产前 3/4 诊断图](../tools_out/before/source_front_3q.png)

其他基线证据：`tools_out/before/source_front.png`、`source_back_3q.png`、`source_top.png`（均为 900×900）、`parts_sheet.png`（1,500×1,304，20 个部件的接触表）以及 `tools_out/before/parts/` 中逐部件诊断图。

| 基线指标 | 数值 |
|---|---:|
| 场景对象 | 21 个（`ParentNode` 空节点 + 20 个 `MESH`） |
| 全部网格顶点 / 三角面 | 20,896 / 17,081 |
| 边界边 / 非流形边合计 | 18,865 / 18,865 |
| 退化面合计 | 8 |
| 每部件 PBR 图像 | 3 张（BaseColor、Metallic/Roughness、Normal），共 60 张 |
| 水面基座 `tripo_part_1` | 1,294 顶点 / 1,453 三角面，规则方形水板，边界边 909 |

### 2.1 基线问题定位

1. **顶点在 UV/法线接缝处被拆开**：每个面常带独立顶点，因此「边界边」数量异常高；直接 Decimate 会在裂缝处产生孔洞或破碎的三角面。
2. **面密度高但形态语言写实**：立面、树冠、水母伞盖的细碎曲面与圆滑明暗，不符合秘境之海的块面像素语言。
3. **贴图尺寸与材质通道冗余**：1024/512/256 等分辨率、三通道 PBR 贴图在 480×360 像素画布上既浪费，也会产生平滑渐变而非色阶。
4. **方形水板与有机水母朝向不适合直接驾驶**：`tripo_part_1` 是规则方板，需由程序化切面水座替代；原始水母伞盖朝上，需统一旋转成漂浮生物姿态。

### 2.2 范围决策

- **排除 `tripo_part_1` 方形水板**：不进入最终 GLB；改用运行时生成的三阶切面椭圆水座 + 量化水纹着色器，与秘境之海的水体做法一致。
- **保留其余 19 个部件**：立面、远近两棵树、天使雕像、五只水母、五丛海藻、三处藤蔓、两簇叶丛。保持各自独立节点和原始枢轴，便于运行时对水母、海藻做独立动画。
- **不做写实贴图烘焙**：只保留经限色、像素化后的 BaseColor；金属度/粗糙度/法线通道由统一像素材质参数取代。

## 3. 优化管线与参数

实现位置：`tools/optimize_church_ruins.py`（Blender 后台运行，确定性步骤）。输入根目录为外部只读 `D:\AI\Project\workSpace\mystic-sea\assets`，脚本从不向该目录写入。

### 3.1 几何清理与减面

1. 导入 `scene_b.glb`，逐对象审计顶点、三角面、边界边、非流形边、退化面，输出 `church_source_audit.json`。
2. **焊接**：`remove_doubles` 距离 `0.00008`，先合并被拆开的接缝顶点。
3. **清理**：`dissolve_degenerate` 距离 `0.000008`；按排序后的顶点索引对重复面去重；删除松散边与孤立顶点。
4. **受控补孔**：按部件设定孔洞环边数上限。`hole_limit = 0` 表示封闭所有边界环；`hole_limit = 12` 只补小环，保留大开口（立面背面、垂挂藤蔓的开放结构）。
5. **重新计算法线**并执行 Blender `mesh.validate`。
6. **减面**：按部件使用不同 Decimate Collapse 比例（0.48–0.86），`use_collapse_triangulate = True`；再次三角化、清理退化面、重算法线。
7. **着色**：`face.smooth = True`；相邻面夹角小于 `0.65 rad`（约 37°）的流形边设为平滑，保留立面棱线、叶片与藤蔓的必要硬边。
8. 写入 `.blend` 后重新打开，再导出 GLB，确保交付的 Blend 与 GLB 来自同一份清理结果。

### 3.2 材质与像素贴图

- 每个部件只保留一张 BaseColor 贴图；断开并移除 Normal / Roughness / Metallic / Emission / Alpha 等额外节点与图像。
- 材质统一：`roughness = 0.95`、`metallic = 0.0`，低镜面反射，贴合手绘石材质感。
- 贴图降采样后映射到脚本内固定的 **48 色统一调色板**（冷灰石材、深紫、珊瑚玫瑰、蜂蜜暖金、青蓝水色等；`len(PALETTE_HEX) == 48` 断言）。每个像素按加权 RGB 距离（权重 R3 / G4 / B2）取最近色。
- 再做 **3×3 邻域众数滤波**：若某邻域内已有至少 5 个像素使用另一同色，则替换孤立杂点，消除零散噪点但不产生随机抖动。
- 目标分辨率由源贴图最长边决定：源 ≥512 → 128，源 ≥256 → 96，其余 → 64。最终为 128×128 3 张、96×96 5 张、64×64 11 张。
- 导出设置：仅选中目标网格，glTF 二进制 GLB，Y-up，应用变换，不导出动画、相机、灯光、切线。

## 4. 逐部件结果表

下表为 `tools_out/church_optimization_report.json` 的逐部件数据。「焊接」列为焊接并三角化后的统计；「最终」为 Blender 内唯一顶点与三角面。边界/非流形列为最终拓扑，计数为 0 表示闭合流形。

| 部件 | 源对象 | 类别 | 减面比例 | 补孔上限 | 优化前 顶点/三角面 | 焊接后 顶点/三角面 | 最终 顶点/三角面 | 最终 边界/非流形 | 输出贴图 |
|---|---|---|---:|---:|---|---|---|---|---|
| GothicFacade | tripo_part_0 | 立面 | 0.58 | 12 | 5371 / 3583 | 1782 / 3614 | 1018 / 2093 | 80 / 146 | 128×128 |
| TreeNear | tripo_part_2 | 树 | 0.48 | 0 | 1701 / 1106 | 548 / 1117 | 257 / 536 | 16 / 31 | 128×128 |
| TreeFar | tripo_part_3 | 树 | 0.48 | 0 | 1748 / 1042 | 524 / 1045 | 246 / 499 | 25 / 38 | 128×128 |
| SeaweedA | tripo_part_4 | 海藻 | 0.52 | 0 | 842 / 570 | 294 / 586 | 153 / 304 | 0 / 1 | 96×96 |
| VineLeft | tripo_part_5 | 藤蔓 | 0.86 | 12 | 676 / 437 | 231 / 454 | 199 / 389 | 40 / 57 | 96×96 |
| AngelStatue | tripo_part_6 | 雕像 | 0.62 | 0 | 819 / 498 | 248 / 502 | 149 / 310 | 14 / 31 | 96×96 |
| JellyfishA | tripo_part_7 | 水母 | 0.48 | 0 | 585 / 636 | 320 / 636 | 154 / 304 | 0 / 0 | 96×96 |
| JellyfishB | tripo_part_8 | 水母 | 0.48 | 0 | 694 / 724 | 364 / 724 | 175 / 346 | 0 / 0 | 64×64 |
| JellyfishC | tripo_part_9 | 水母 | 0.48 | 0 | 646 / 686 | 345 / 686 | 166 / 328 | 0 / 0 | 64×64 |
| JellyfishD | tripo_part_10 | 水母 | 0.48 | 0 | 542 / 588 | 296 / 588 | 143 / 282 | 0 / 0 | 64×64 |
| JellyfishE | tripo_part_11 | 水母 | 0.48 | 0 | 548 / 648 | 326 / 648 | 157 / 310 | 0 / 0 | 64×64 |
| SeaweedB | tripo_part_12 | 海藻 | 0.52 | 0 | 590 / 650 | 333 / 662 | 174 / 344 | 0 / 0 | 96×96 |
| SeaweedC | tripo_part_13 | 海藻 | 0.52 | 0 | 625 / 654 | 338 / 672 | 176 / 348 | 0 / 0 | 64×64 |
| SeaweedD | tripo_part_14 | 海藻 | 0.52 | 0 | 566 / 654 | 337 / 670 | 176 / 347 | 2 / 3 | 64×64 |
| VineDrape | tripo_part_15 | 藤蔓 | 0.86 | 12 | 858 / 530 | 293 / 549 | 254 / 471 | 38 / 39 | 64×64 |
| SeaweedE | tripo_part_16 | 海藻 | 0.52 | 0 | 579 / 691 | 352 / 700 | 184 / 364 | 0 / 0 | 64×64 |
| VineRight | tripo_part_17 | 藤蔓 | 0.86 | 12 | 1135 / 645 | 351 / 645 | 305 / 554 | 63 / 66 | 64×64 |
| FoliageTuftA | tripo_part_18 | 叶丛 | 0.52 | 0 | 464 / 534 | 275 / 546 | 143 / 282 | 0 / 0 | 64×64 |
| FoliageTuftB | tripo_part_19 | 叶丛 | 0.52 | 0 | 613 / 752 | 384 / 764 | 200 / 396 | 0 / 0 | 64×64 |
| **合计（19 件）** | | | | | **19,602 / 15,628** | **7,941 / 15,808** | **4,429 / 8,807** | | **19 张** |

**整体变化（保留的 19 件，相对焊接前源统计）：**

- 唯一顶点：19,602 → 4,429，**减少 77.41%**。
- 三角面：15,628 → 8,807，**减少 43.65%**，保留约 56.35%。
- 焊接阶段三角面由 15,628 微升到 15,808，是多边形转三角面所致；随后 Decimate 才产生净下降。
- 另有被剔除的水板 1,294 顶点 / 1,453 三角面。若按原始 20 件全部网格计，最终保留的三角面约为原始 17,081 的 51.56%；顶点按同口径约为 21.19%（注意原始 glTF 顶点记录与 Blender 唯一顶点口径不同）。

### 4.1 拓扑与开放性说明

- 五只水母全部为 `0 / 0` 的闭合流形；SeaweedB/C/E、两簇叶丛同样完全闭合。SeaweedA 仅剩 0 边界边 / 1 非流形边，SeaweedD 剩 2 / 3，属于极小细节残余。
- **GothicFacade 有意不封底**：`hole_limit = 12` 保留大背面开口，80 条边界边、146 条非流形边来自开放立面、窗洞与台阶结构；强行封闭会破坏轮廓并浪费面数。它是渲染用薄壳与精确三角网格碰撞体，不参与布尔运算，因此不影响驾驶碰撞。
- **VineLeft / VineDrape / VineRight** 同样限制补孔上限，保留 40/57、38/39、63/66 的开放/非流形计数；藤蔓的薄片枝叶本身不是水密实体。
- TreeNear/TreeFar/AngelStatue 在减面后仍有少量开放边（16/31、25/38、14/31），是低面数树冠、枝干与雕像细节的边界残余。本项目**不声称最终资产为完全水密**；已通过 Blender `mesh.validate` 与 Godot 实际导入、渲染、碰撞测试确认可用。

## 5. 导出资产验证

对最终 `assets/church_ruins_pixel.glb` 做独立二进制解析（不复用 Blender 内存状态）：

| 检查项 | 结果 |
|---|---|
| 容器 | glTF 2.0 二进制，683,516 字节，generator `Khronos glTF Blender I/O v5.3.43` |
| 结构 | 1 scene、19 nodes、19 meshes、19 materials、19 textures、19 images、0 skins、0 animations、0 cameras |
| 每网格属性 | 单 primitive，`POSITION` / `NORMAL` / `TEXCOORD_0` |
| 三角面总数 | 8,807 |
| GLB 顶点记录总数 | 16,847（导出时因 UV/法线接缝拆分；Blender 内唯一顶点为 4,429，两者口径不同） |
| 材质 | 单一 BaseColor 贴图，roughness 0.95，metallic 0.0，无法线/金属粗糙度贴图；`KHR_materials_specular` 扩展 |
| 采样器 | `magFilter = 9728`（NEAREST），`minFilter = 9984`（NEAREST_MIPMAP_NEAREST） |
| 节点枢轴 | 保留原始平移，未烘焙旋转/缩放，运行时按统一尺度挂载 |
| 嵌入图像 | 19 张 RGB PNG，总计 66,158 字节；尺寸分布 64×64 ×11、96×96 ×5、128×128 ×3 |
| 限色验证 | 逐像素解码，全部颜色均为 48 色调色板的子集；实际使用 32 色；单图颜色数 5–20，无抖动噪点 |
| 文件指纹 | SHA-256 `d48058326e2b36a919412b2e48d0813ce70ff6fc52d9ce760e03ea29cd0d7d51` |

Blend 源文件 SHA-256：`fd673a1ef36de35e861d1e1cc133095dc6ce92f3d0e143ce4580c4bd0facfa37`。

## 6. Godot 场景实现

主脚本：`scripts/church_diorama.gd`（`@tool`，编辑器与运行时均可构建）。场景入口：`scenes/church.tscn`。

### 6.1 构图与导入

- 480×360 内部视口、最近邻整数放大；45° 正交相机 `DioramaCamera45`，位置 `(18.6, 18.2, 21.2)`、目标 `(0, 2.95, 0)`、正交尺寸 `16.3`，与秘境之海一致的等轴微缩观感。
- 遗址 GLB 以统一 `MODEL_SCALE = 11.0`、根位置 `(0, 4.34, 0)` 挂载到 `OptimizedChurchRuins`；材质运行时设为最近邻+mipmap、统一粗糙度与低镜面反射，保留像素化色块。
- 5 只水母重新着色为薄荷青/淡紫半透明感，旋转为伞盖朝上漂浮；它们保持独立节点，由 `_process` 驱动浮沉、张合与缓慢转向。

### 6.2 程序化像素布景（全部运行时生成）

| 元素 | 节点 | 实现与观感 |
|---|---|---|
| 切面水座 | `PixelSea` + `SeaBase` | 三层 28 边圆柱半径 10.15 / 10.72 / 10.75、高度 0.24 / 0.64 / 0.12，Z 向压扁至 0.80；深靛蓝渐变切面 |
| 破晓海面 | `PixelSea` | `shaders/dawn_sea.gdshader`：量化世界空间水纹、冷青短波光、稀疏暖色日出反光、从圣堂台阶延伸的块状玫瑰金窗影；只随时间台阶与周期波变化，无随机颗粒 |
| 玫瑰窗玻璃 | `RoseWindowGlass` | `shaders/rose_window.gdshader` 叠加在立面圆窗真实位置 `(-0.965, 5.919, 1.591)`，尺寸 1.96；外圈 12 瓣玫瑰/珊瑚/琥珀/紫红，内圈 8 瓣金橙/珊瑚，蜂蜜色花心，24 颗明暗交替窗沿光珠 |
| 窗光光晕 | `RoseWindowHalo` | `shaders/rose_window_halo.gdshader` 阶梯式加法光晕，把暖光铺到石框上；`RoseWindowGlow` 暖色 OmniLight3D 强化晨光 |
| 薄雾 | 6 片 mist banks | `shaders/morning_mist.gdshader`，暖金与冷青两组像素化雾带缓慢漂移 |
| 漂浮光尘 | 36 粒 motes | 玫瑰窗暖色光尘与潮汐门余烬两类粒子式精灵，缓慢起伏 |
| 潮汐归途 | `TideGatePortal` | `shaders/tide_gate.gdshader` 玫瑰金螺旋漩涡，位于圣堂右侧水面 `(6.55, 2.72, 2.35)`；带环状像素涟漪、环绕余烬与 `TideGateGlow` 粉色点光 |
| 海藻生态 | SeaweedA–E | `shaders/swaying_seaweed.gdshader` 以顶点相位从根部到叶尖摆动，幅度随高度增加 |
| 水母生态 | JellyfishA–E | 独立浮沉、张合、转向；`JellyBioluminescence` 青色点光 |

画面不使用全屏噪点、随机抖动或高成本后处理。三盏氛围灯分别为 `RoseWindowGlow`、`TideGateGlow`、`JellyBioluminescence`。

### 6.3 真实碰撞与驾驶

- **船体**：复用 `OptimizedMysticBoat` 与 `scripts/boat_controller.gd`（`CharacterBody3D`，层 2，掩码 1，floating）。由船体网格烘焙的 220 点凸包 `ConvexPolygonShape3D`，`safe_margin = 0.025`、`max_slides = 4`。最大速度 3.2、加速度 4.2、制动 5.5、转向 1.65 rad/s；倒车转向反向。
- **静态碰撞**：`_create_model_collisions()` 对 9 个实体部件调用 Godot `MeshInstance3D.create_trimesh_collision()`，生成 `StaticBody3D`，层 1、掩码 0：`GothicFacade`、`TreeNear`、`TreeFar`、`AngelStatue`、`SeaweedA`–`SeaweedE`。它们直接来自导入后的真实三角网格，不是包围盒或装饰性占位。
- **水面限位**：圣堂椭圆半径 `8.90 × 6.95`（`boat_controller.gd` 默认海岛为 `8.75 × 6.75`，圣堂在 `_configure_boat()` 中覆盖），船不会驶出水座。
- **泊位**：抵达泊位 `(4.70, 1.23, 5.15)`，位于东南侧无碰撞开阔水面；进入场景时船头朝向遗址。玩家可立即用 `W/A/S/D` 或方向键实际驶出。
- **相机**：`scripts/orbit_camera.gd`，`Q/E` 平滑环绕，只改变视角不改变物理世界或船的控制参考系。

### 6.4 碰撞实测（导入雕像网格）

`scripts/chapel_smoke_test.gd` 现在包含真实驾驶碰撞回归：把船置于 `(1.05, 1.23, 5.30)`、朝向 `-Z`，通过 `Input.action_press("boat_forward")` 持续按住前进 200 个物理帧，读取 `CharacterBody3D.get_slide_collision()`。

| 指标 | 实测 |
|---|---|
| 首次接触 | 第 50 物理帧 |
| 接触到的静态体 | `Collision_AngelStatue`（真实三角网格） |
| 产生滑移接触的帧数 | 150 / 200（首次接触后持续被阻挡） |
| 位移 | 1.530 m（明显小于无阻挡时可持续航行的距离） |
| 第 130 帧 → 第 200 帧位移 | 0.00001 m，位置已稳定平台 |
| 断言 | 接触对象正确、位移 >1.0 m、总位移 <2.5 m、按住前进时末段位移 <0.001 m；全部通过 |

开发期临时探针还验证了 `Collision_GothicFacade` 与 `Collision_SeaweedE` 均会实际阻挡船体；这些临时探针已删除，仅保留可重复运行的正式回归断言。注意 `boat_controller.gd` 的 `speed` 变量在顶住障碍时仍可能保持目标速度，因此测试以**真实位置的平台化**和滑移碰撞对象为准，而不是以速度变量归零为准。船体在持续推挤有机网格时高度有轻微上浮（浮力/滑移自然结果），不影响阻挡结论。

## 7. 双向传送门与过渡

- `scripts/scene_travel.gd` 为自动加载单例；`shaders/pixel_travel.gdshader` 提供共享的像素溶解过渡遮罩。
- 秘境之海：出生点向左驶向遗迹传送门，进入触发范围后右下角显示 `F  前往晨雾圣堂`；按 `F` 或 `Enter` 触发。
- 抵达晨雾圣堂：船出现在 `(4.70, 1.23, 5.15)` 泊位并应用朝遗址的朝向；提示在泊位保持隐藏。
- 晨雾圣堂：驶近 `TideGatePortal` 的触发半径 1.55，提示切换为返回秘境之海；按 `F`/`Enter` 后回到秘境之海外侧 `(6.0, 1.23, 0.2)`，船头朝向海岛。
- 端到端回归不使用传送 API 走捷径，而是真实按下 `W/A/D` 驾驶到两处触发区，再真实按 `F` 切换，断言过渡遮罩最终隐藏且抵达姿态/提示状态被正确消费。

## 8. 真实渲染证据

| 产物 | 规格 | 说明 |
|---|---|---|
| `render/dawn_chapel_native.png` | PNG 480×360 RGB，92,024 字节 | Godot 视口 `frame_post_draw` 无损抓帧 |
| `render/dawn_chapel_preview.png` | PNG 960×720 RGB，118,020 字节 | 原生帧精确 2× 最近邻放大（逐像素验证一致） |
| `render/dawn_chapel_preview.gif` | GIF 480×360，72 帧，循环 0，总时长 5.76 秒，2,313,094 字节 | 128 色共享调色板，无抖动；呈现水纹、水母、海藻、薄雾、光尘与潮汐门动画 |
| `tools_out/before/source_front*.png` 等 | PNG 900×900 | 优化前 Blender 诊断基线，供前后对照 |

抓帧脚本：`scripts/church_preview.gd`、`scenes/church_preview.tscn`；GIF 导出：`tools/export_church_preview.py`。预览使用真实 Godot 渲染，不是 Blender 离线合成图。

## 9. 回归验证记录

环境：Godot 4.7.2.stable.official.ed1daf0bf，Windows，headless 物理/脚本测试。以下为最终代码状态下的实际输出（退出码均为 0）。

### 9.1 秘境之海回归（确保新场景未破坏原场景）

```text
MYSTIC_SCENE_TEST_OK meshes=64 island=12 boat=2 static_colliders=12 boat_hull_collision=true boat_distance=0.441 collision_stop_z=1.595 island_stop_x=1.294 camera_orbit=true portal_aligned=true
```

覆盖：64 个网格、12 个海岛碰撞体、船体凸包、测试墙阻挡、真实海岛碰撞、前进、视觉浮动、Q/E 环绕、传送门对齐。

### 9.2 晨雾圣堂回归（结构 + 动态 + 真实碰撞）

```text
CHAPEL_SMOKE_TEST_OK ruins_meshes=19 static_colliders=9 jellies=5 mist_banks=6 motes=36 prompt_toggle=true bob=true orbit=true collision_static=["Collision_AngelStatue"] collision_hit_frames=150 collision_first_hit=50 collision_travel=1.530 collision_plateau=0.00001
```

覆盖：正交 45° 相机、19 个遗址网格、9 个真实静态碰撞体、船体凸包、玫瑰窗/光晕/潮汐门/海面着色器、三盏灯、5 只水母、6 片薄雾、36 粒光尘、泊位提示隐藏/进圈显示/离圈隐藏、船体视觉浮动而物理体保持水平、水母漂移动画、Q/E 相机实际位移 >1.0、以及上节真实雕像碰撞断言。

### 9.3 端到端双向传送

```text
TRAVEL_SMOKE_TEST_OK route=island→church→island input=F church_spawn=(4.7, 1.23, 5.15) island_spawn=(6.0, 1.23, 0.2) overlay_hidden=true arrivals_consumed=true
```

覆盖：仅用真实 `W/A/D` 驾船与 `F` 交互完成 海岛 → 圣堂 → 海岛；抵达泊位、过渡遮罩隐藏与抵达状态消费全部正确。

### 9.4 复现命令

```powershell
$godot = 'D:\software\Godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'
$root  = 'D:\AI\Project\godotGame'
& $godot --headless --path $root --script res://scripts/island_smoke_test.gd
& $godot --headless --path $root --script res://scripts/chapel_smoke_test.gd
& $godot --headless --path $root --script res://scripts/travel_smoke_test.gd
```

重新生成圣堂资产：

```powershell
& 'D:\software\Blender\blender.exe' -b --python 'D:\AI\Project\godotGame\tools\optimize_church_ruins.py'
& $godot --headless --path $root --editor --import --quit
```

重新渲染预览（需可用的图形渲染环境）：

```powershell
& $godot --path $root --resolution 480x360 res://scenes/church_preview.tscn
& 'C:\Users\Administrator\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe' 'D:\AI\Project\godotGame\tools\export_church_preview.py'
```

## 10. 已知边界与说明

- **未做性能基准结论**：本报告给出面数、贴图尺寸、材质数量等客观预算与功能回归结果，未在目标低端硬件上测量帧率或功耗，因此不声称具体性能倍数。
- **Godot 导入日志**：导入生成资源时控制台可能提示个别外部贴图 UID 回退到文本路径（`invalid UID ... using text path instead`）。这是导入缓存提示，场景加载、渲染与全部回归均正常，退出码为 0。
- **只读源资产**：优化脚本的输入位于工作区之外，脚本不含对源目录的写操作；项目内产物全部可重新生成。
- **未纳入范围**：药水店、店铺经营玩法与额外可探索场景不在本次目标内。

## 11. 交付文件索引

| 类别 | 路径 |
|---|---|
| 原始资产审计 JSON | `tools_out/church_source_audit.json` |
| 优化过程报告 JSON | `tools_out/church_optimization_report.json` |
| 基线诊断渲染 | `tools_out/before/` |
| 优化脚本 | `tools/optimize_church_ruins.py` |
| 可编辑源文件 | `source/church_ruins_pixel.blend` |
| 最终限色 GLB | `assets/church_ruins_pixel.glb` |
| 圣堂场景 / 主脚本 | `scenes/church.tscn`、`scripts/church_diorama.gd` |
| 圣堂着色器 | `shaders/dawn_sea.gdshader`、`rose_window.gdshader`、`rose_window_halo.gdshader`、`tide_gate.gdshader`、`morning_mist.gdshader`、`swaying_seaweed.gdshader` |
| 传送与过渡 | `scripts/scene_travel.gd`、`shaders/pixel_travel.gdshader` |
| 回归测试 | `scripts/island_smoke_test.gd`、`scripts/chapel_smoke_test.gd`、`scripts/travel_smoke_test.gd` |
| 预览抓帧与导出 | `scripts/church_preview.gd`、`scenes/church_preview.tscn`、`tools/export_church_preview.py` |
| 最终渲染 | `render/dawn_chapel_native.png`、`render/dawn_chapel_preview.png`、`render/dawn_chapel_preview.gif` |
| 使用说明 | `README.md`、本报告 |
