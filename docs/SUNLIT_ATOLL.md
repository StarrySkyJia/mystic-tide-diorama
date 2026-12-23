# 晴夏环礁 · SUNLIT ATOLL / PIXEL DIORAMA

第五座独立微缩景观，入口为 `scenes/atoll.tscn`，运行时脚本为 `scripts/atoll_diorama.gd`。它是原生 **640 × 360** 视口下可环绕、可缩放的纯观景立体插画，不生成船体、碰撞体或驾驶逻辑。主界面右上角第五个按钮、以及其余四座场景的按钮栏均可直接进入。

## 画面与造型

- **主岛**：分层收分的米色/冷紫灰石灰岩主峰，顶部覆盖一片饱满下垂的大苔帽草甸；岩面以低面数不规则切面、暖阳与冷天光分色，不靠全屏颗粒或后处理伪造像素。
- **前景与礁石**：三块层叠前景礁石、右侧礁柱与翼状扶壁、左后肩岩、左侧台地、左侧花园矮丘、海中独立小礁；每块岩体顶上有独立形状的苔帽、珊瑚/白花点和矮生植物。
- **两株棕榈**：左后方一株较矮、右后方一株较高，树干由分节锥台构成，叶片为低面数羽状双面体；树下有青绿与柠檬绿灌木、花园花点。
- **潮门式海蚀洞**：主峰正面底部有真实贯通的拱洞，可透见后方水面；洞内不是贴图假阴影，而是着色器独立识别的受庇护蓝绿内湖。
- **剖面基座**：低面数浅盘形沙质剖面，侧壁由暖砂、奶白、玉色到水蓝的多层切面环带，像一块从热带泻湖切出的立体标本。
- **水**：`shaders/atoll_sea.gdshader` 在真实几何水面（484 三角）上实时计算：深青外海→孔雀蓝→亮青绿→浅水水色阶梯、沿岸白沫与浅水过渡、局部碎光与缓慢移动的高光像素；像素格 `pixel_cells=15`，碎光量 `sparkle_amount=0.32`。洞内改用较暗的宝石蓝绿四阶闪色并关闭白沫线，与洞口外亮色浪圈形成层次。
- **海风**：共 31 个棕榈叶/矮生叶节点以各自种植点为轴心摆动；主棕榈幅度 `1.9°`，林下植物 `2.6°`。使用整数倍频谐波（2/3/5/7 次），周期严格 `LOOP_SECONDS=6.0 s`，在循环点位置、朝向完全回归。水面与叶片共用同一时钟。

造型方向参考图保存在 `docs/reference/atoll_reference.png`；最终全部几何与贴图均为本项目离线程序化原创制作，没有把参考图或任何截图当作运行时贴图。按任务约束，**参考图中的海鸥、螃蟹、海龟、海星、鱼均不建模、不绘制、不借用贴图**：本场景只有石灰岩、苔帽、棕榈/灌木/花瓣、椰果、海水与剖面基座，也没有船或触手。

## 资产与可复现管线

| 项目 | 结果 |
| --- | --- |
| 可编辑源文件 | `source/sunlit_atoll_pixel.blend` |
| 运行时导出 | `assets/sunlit_atoll/atoll_pixel.glb`（576,512 字节） |
| 顶点 / 三角 | 5,170 顶点 / **7,642 三角**（预算 12,000，占 63.7%） |
| 网格实例 | 68 个命名部件，运行时一次遍历直接选择材质 |
| 材质 | 10 个 `StandardMaterial3D`（6 张限色最近邻贴图 + 花瓣白/珊瑚粉/金色花心/椰果 4 个纯色强调材质，运行时字典 `materials` 共 10 项）+ 独立 `ShaderMaterial` 海面 |
| 调色板 | 统一 64 色热带岩、苔、棕榈、沙层与花瓣色系，无随机抖动像素噪点 |
| 贴图 | `atoll_limestone.png` 128²、`atoll_moss.png` 128²、`atoll_basin.png` 128²、`atoll_palm_leaf.png` 64×128、`atoll_teal_blade.png` 64×128、`atoll_palm_trunk.png` 64×128 |

### 部件清单与面数核算

| 组 | 网格数 | 三角数 |
| --- | ---: | ---: |
| 主峰与拱洞 `massif` | 6 | 1,660 |
| 前景礁石 `foreground` | 3 | 476 |
| 独立海礁 `sea_stack` | 2 | 294 |
| 潮池边卵石 `reef_pebble` | 4 | 320 |
| 苔帽与草甸 `moss_cap` | 10 | 1,340 |
| 花瓣/花心/椰果 `blossoms` | 3 | 784 |
| 左棕榈 `palm_left` | 12 | 536 |
| 右棕榈 `palm_right` | 14 | 620 |
| 林下灌木 `understorey` | 12 | 336 |
| 剖面基座 `plinth` | 1 | 792 |
| 水面 `water` | 1 | 484 |
| **合计** | **68** | **7,642** |

导出统计：5,170 顶点 / 7,642 三角；开放边界 1,914 条、非流形边 1,914 条，全部来自有意保持开放的双面叶片、花瓣薄片和无底水面。除这些开放装饰表面外，封闭实体没有非流形问题；生成器对岩石/苔帽/树干/椰果/基座逐个检查边界边与非流形边，有任何问题即构建失败。

### 完整海面与无动物的可审计证据

审计不再把 `full_surface` 写死为常量，而是在每次 Blender 构建结束时直接遍历 `TideSurface` 的 bmesh 计算并断言（任一条件不满足即非零退出，不会写出带错误报告的 GLB）：

- **单一连通面**：`objects=["TideSurface"]`，`components=1`；整片水面是一个对象、一个网格、一张连续极坐标圆盘。
- **无孔洞**：`vertices=265`、`edges=528`、`polygon_faces=264`（44 个中心三角 + 220 个环带四边形，三角化后 `triangles=484`），欧拉示性数 `V-E+F=265-528+264=1`；可定向单连通且 χ=1 只能是亏格 0、零孔洞的圆盘，`holes=0`。
- **唯一外缘**：`boundary_edges=44`、`boundary_loops=1`、`boundary_is_closed_rings=true`，44 条边界都只是最外圈与基座口相接的展示边缘；内部非流形边 `0`、退化面 `0`。
- **真正水平**：所有顶点高度均为 `level=0.592`，`planar=true`、`max_planar_error=1e-08`；四个方向的岸石仅与水面相交，不会把网格切成碎片。基座顶口半径轴段约 `4.8114`、对角约 `5.7618`，水面最外圈达到基座边缘。
- **运行时双保险**：`scripts/atoll_smoke_test.gd` 在 Godot 中检查水面只含 1 个 surface、恰好 484 三角且 AABB 的 Y 厚度小于 `0.0001`；着色器再在同一个连续面上绘制整片浅滩/外海、白沫和内湖。
- **零动物**：审计 `fauna.animals_included=[]`，列出参考图中被排除的海鸥/螃蟹/海龟/海星/鱼；生成器按名称禁止 bird/gull/crab/turtle/starfish/fish/dolphin/whale/animal，Godot smoke 另遍历全部 68 个网格节点，禁止上述及 seagull/boat/ship/tentacle。场景造型和贴图生成脚本均不创建动物几何或动物纹理。

机器可读审计同时写入 `tools_out/sunlit_atoll_audit.json`（工作缓存）与受版本管理的 [`docs/sunlit_atoll_audit.json`](sunlit_atoll_audit.json)；两份内容逐字节相同，报告含完整 `water`、`fauna`、`budget`、`parts`、`group_totals` 与本次 `export` 文件指纹。

### 生成与导入

```powershell
$py = 'C:\Users\Administrator\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe'
$blender = 'D:\software\Blender\blender.exe'
$godot = 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'

& $py 'tools\generate_atoll_textures.py'
& $blender -b -t 8 --python-exit-code 1 --python 'tools\build_sunlit_atoll.py'
& $godot --headless --path . --editor --import --quit
```

`tools/build_sunlit_atoll.py` 用 Blender bmesh 从参数化轮廓逐部件建低模：每个岩体由分段轮廓、噪声扰动、切面着色与苔帽厚度构成；棕榈由弯曲分节锥台和羽叶生成，花瓣与椰果是低面数强调色。脚本同时导出 GLB、保存 Blend、并输出 `tools_out/sunlit_atoll_audit.json` 与 `docs/sunlit_atoll_audit.json`。花瓣旋转相位已改用显式带种子的独立 RNG，不再消耗全局随机流。`tools/generate_atoll_textures.py` 生成六张 64 色调色板内的像素图案贴图，并写 `tools_out/sunlit_atoll_textures.json`。GLB 中同时嵌入贴图；Godot 导入时可能抽出 `atoll_pixel_atoll_*.png` 缓存副本，运行时绑定的是 `assets/sunlit_atoll/atoll_*.png` 源贴图。

## 运行时实现

- `scripts/atoll_diorama.gd`：环境、透视相机、材质与 GLB 挂载、海风、HUD、输入与共享按钮栏。
  - **构图**：背景 `#061426`；透视相机 FOV `27°`，基础机位 `CAMERA_STAGE=(0.16, 22.4, 11.25)`、目标 `CAMERA_TARGET_STAGE=(-0.22, 0.0, 0.43)`，环境 `#8ab9e6` 环境光 `0.40`，暖日落方向主光 `#ffe8c4` 能量 `0.80` 带单级正交阴影，冷天光补光 `#86c9ea` 能量 `0.20`。该基础帧在 640×360 中给顶部标题/按钮栏和底部操作提示留出空间，不会裁切基座。
  - **相机**：`Q / ←` 与 `E / →` 控制目标水平偏航，上限 `±24°`，平滑系数 `1 - exp(-9·dt)`；滚轮每格 FOV `±1.25°`，范围 `22°..34°`，平滑系数 `1 - exp(-11·dt)`。相机只绕目标旋转，不移动或改变模型/物理世界；本场景无驾驶物理。
  - **材质**：六张源贴图均 `TEXTURE_FILTER_NEAREST`、重复采样、非金属高粗糙；叶片双面；金色花心微自发光且不投影。海面 `material_override=sea_material`，`cast_shadow=OFF`。
  - **HUD**：左上 `晴夏环礁 / SUNLIT ATOLL / PIXEL DIORAMA` 标题牌与金色日边线；左下 `Q / E 环绕视角 · 滚轮缩放`。HUD 不拦截鼠标事件，按钮仍由共享切换栏处理。
  - **预览冻结**：`capture_mode=true` 时停止实时 `_process` 摆动，预览捕获以 `_animate_at(i / 72 * 6.0)` 采样完美周期，不建按钮栏以得到纯海报。
- `scripts/scene_switcher.gd`：`DESTINATIONS` 追加 `{"id":"atoll","label":"晴夏环礁","button":"AtollButton"}`；五按钮栏在当前 640px 视口宽 `258px`、起始 `x=370`，与左上标题不重叠；当前项禁用高亮，转场期间全锁定。
- `scripts/scene_travel.gd`：`SCENES` 追加 `"atoll": "res://scenes/atoll.tscn"`。它是独立观景目的地，不需要岛屿/圣堂的驾船抵达泊位，也没有传送门往返入口。
- `scenes/atoll.tscn` / `scenes/atoll_preview.tscn`：游戏场景与无损预览场景。

## 预览

| 产物 | 规格 |
| --- | --- |
| `render/atoll_preview.gif` | 原生 640×360，72 帧，共享调色板无抖动，约 12.5 fps（GIF 时基 80 ms），无限循环，2,381,814 字节；72 帧像素哈希互不相同 |
| `render/atoll_native.png` | 640×360 原生无损静帧（第 36 帧） |
| `render/atoll_preview.png` | 1280×720 最近邻 2× 放大海报 |
| `render/atoll_frames/frame_000.png … frame_071.png` | 72 张中间无损帧（渲染产物） |
| `render/scene_switch_ui/atoll.png` | 真实运行并通过鼠标点击切换进入后的带按钮栏/HUD 截图（共享 UI 回归产物） |

```powershell
& $godot --path . res://scenes/atoll_preview.tscn -- --frames=72
& $py 'tools\export_atoll_preview.py'
```

`tools/export_atoll_preview.py` 取中间帧的限色量化结果作为全片共享调色板，逐帧 `quantize(..., dither=NONE)`，因此水面/高光/叶片摆动时不发生调色板闪烁；并写出海报与原生静帧。

## 验证

```powershell
# 新增专项 smoke（快速，无窗口）
& $godot --headless --path . --script 'res://scripts/atoll_smoke_test.gd'
# 真实窗口 + OpenGL：鼠标点击五场景一趟并保存画面
& $godot --path . --audio-driver Dummy --rendering-method gl_compatibility --script 'res://scripts/scene_switch_ui_smoke_test.gd'
```

本次交付实际结果：

- `atoll_smoke_test.gd`：exit 0，`ATOLL_SMOKE_TEST_OK meshes=68 triangles=7642 fronds=31 max_sway=0.043072 materials=10 destinations=5 orbit_clamp=true wheel_zoom=true loop_seamless=true`。检查了 GLB 计数、全部贴图/最近邻过滤、水面单 surface/484 三角/水平面、着色器挂载与轮廓/碎光/洞内内湖代码、68 节点无动物/船/触手名称、HUD 文案、第五按钮互斥状态、`SceneTravel` 注册、31 叶摆动与周期闭合、时钟冻结/恢复、Q/E 与箭头输入映射、实际相机位置变化与对称偏航限位、滚轮 FOV 步进/限位/缓动、基座与 HUD 所需的相机距离。
- 更新后的 `scene_switch_ui_smoke_test.gd`：真实窗口 OpenGL 运行 exit 0，`SCENE_SWITCH_UI_SMOKE_OK route=island→church→exterior→temple→atoll→island clicks=5 selected_states=true transition_lock=true`；发送实际鼠标移动/按下/释放事件依次点击五个目的地，确认每次只出现一个禁用选中项、转场期间五按钮锁定、到站遮罩消失。生成或刷新 `render/scene_switch_ui/{island,church,exterior,temple,atoll}.png`；目检 `atoll.png` 为带五按钮栏与 HUD 的完整构图，标题/按钮不压主体，岛体上下留白、无裁切。
- 回归：`chapel_smoke_test.gd`、`church_exterior_smoke_test.gd`、`undersea_temple_smoke_test.gd`、`island_smoke_test.gd`、`ocean_smoke_test.gd`、`p0_regression_test.gd`、`travel_smoke_test.gd` 均 exit 0。旧 `shop_smoke_test.gd` 仍依赖已从项目移除的“药水店”，在本次改动前就与当前无店铺版本不一致（期望 ≥500 网格而当前 36），不属于五场景/晴夏环礁回归范围。
- GIF 导出后用 Pillow 逐帧检查：72 帧、640×360、`loop=0`、`duration=80 ms`、72 个唯一帧哈希；相邻帧以及 0/36、60/0、71/0 均有实际像素差，确认风与水面动画进入成片且无静态重复帧。
- 最终海报与真实窗口截图经人工目检：基座蓝绿剖面环、洞口蓝绿内湖、明亮浪圈、花瓣/苔帽分面、两株棕榈轮廓清晰；顶部按钮与底部提示均不遮主体。

## 维护提示

- 修改造型优先改 `tools/build_sunlit_atoll.py` 的分组/轮廓参数重建 GLB，不要手改导入缓存或抽出的 `atoll_pixel_atoll_*.png`。
- 修改 `atoll_diorama.gd` 的相机常量后必须重跑 `scene_switch_ui_smoke_test.gd`（窗口模式）目检 `render/scene_switch_ui/atoll.png`；仅看 `atoll_preview.tscn` 的纯海报会漏掉共享按钮栏叠层对构图的影响。
- GIF 由 72 张帧生成，重渲前确保场景输出覆盖全部帧；若更改帧数，同步 `tools/export_atoll_preview.py` 的帧数断言与文档。
- Blender 布尔切出主峰拱洞后，不同次构建的 `Cliff_CrownMain_mesh` 可能得到等价但顺序略异的三角化，GLB/Blend 的字节哈希会随之变化；审计 `export` 记录当次真实指纹，回归以稳定的网格/三角/顶点预算、水面拓扑断言和 Godot smoke 为准，不用跨次构建的 GLB 哈希作为门槛。改动资产后重新导入并重渲预览/GIF，保证 bin 与图一致。
