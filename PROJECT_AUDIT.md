# 项目现状体检报告与修改优化清单

> 体检时间：2026-12-23  
> 引擎环境：Godot 4.7.2，GL Compatibility（OpenGL 3.3），视口 640×360（窗口 1280×720），测试显卡 GTX 1650  
> 体检方式：**只读审计**。体检阶段未修改项目文件；所有临时探针都放在 `D:\Temp\godot_audit\` 下。后续实施记录见下一节，原始体检数据保留用于对照。

## P0 实施记录（2026-12-23）

Git 基线为 `4aea6a5 chore: baseline project snapshot before P0 fixes`；以下 4 项已完成首轮修复，后续修改只提交了对应源码、测试与文档，未纳入工作区里的其他未跟踪内容。

- **P0-1**：`scripts/orbit_camera.gd`、`scripts/boat_controller.gd` 标记 `@tool`，编辑器与 `-s` 都拿到真实脚本实例；海岛、圣堂相机已跟随船，外墙相机改为跟随 `ExteriorSailCat`。原生日志 `render/p0_logs/main_editor_run.log` 无 `follow_body`/placeholder/脚本错误。
- **P0-2**：GPU 波场与涟漪统一在未位移的世界 XZ 上求值（`MODEL_MATRIX * vec4(VERTEX.x, 0, VERTEX.z, 1)`），CPU/GPU 复用同一高度来源；实侧 `hull_center_local=(-0.037823,-0.000304)`、半长 `1.42111m`、半宽 `0.56684m`、船首/尾 `1.42141/1.42081m`。浮体采样改用实测船形，尾浪源移到船尾外沿；`MOTION_MODE_FLOATING` 锁回水平面，Y 只由船模浮力表现。`ocean_smoke_test` 报告 `world_anchor_error=0`、`resting_gap=-0.0084m`、`sailing_gap=0.0206m`。
- **P0-3**：删除雾与光柱的 `inverse_view`/`inverse_projection` 重建；脚本每帧传正交相机真实 `origin/right/up/forward/half extents/near/far`，shader 用 `distance_from_depth(raw)=mix(far,near,raw)` 并沿每条平行视线积分到首个不透明体或水面，高度雾与加性光柱共享同一相机/水体边界。密度、步数与消光可配置；默认 `fog_density=0.10, height_falloff=0.55, maximum_distance=62, maximum_opacity=0.72, sun_scatter=0.19`。最终实帧 `render/p0_final/exterior_yaw_090.png`、`exterior_yaw_270.png` 等四个方向稳定，无全亮/丢雾。
- **P0-4**：水体保持 PBR 受光与 `ALBEDO = color * light_gain`，降低噪声占比 `color_variation=0.08`、柔和水面法线并提高粗糙度到 `0.64`；自发光只保留 `body_emission=0.36`，反射 Fresnel 改为 `dot(NORMAL, VIEW)`，镜面强度 `0.85`、扰动 `0.014`。外墙去掉水面重复烘焙的 `atmosphere_strength=0.0`；水下遗迹在雾底之后、透明水面之前绘制（priority `9`），以暖石材提供真实可辨的水下轮廓；水面继续真实接收灯光、影子、镜台船帆倒影和下方遗迹。
- **验证边界**：新增 `scripts/p0_regression_test.gd`；主场景/圣堂/外墙/海底神庙、UI 切场景、双向传送、帧耗回归均通过。最终真实 OpenGL 120 Hz `WATER_FRAME_PACING average_ms=8.33 p95_ms=8.78 worst_ms=11.68 slow_frames=0/160 average_fps=120.0`。已知原有 `editor_preview_smoke_test.gd` 用 `--headless --editor -s` 启动时在 `_run:22 viewport geometry was not generated` 失败，这是无窗口模式下编辑器预览测试的限制，需在带窗口编辑器环境复验，不能算通过。审计中关于启动/切场景、CPU 泡沫、自动化断言等 P1/P2 项目仍是后续事项。

---

## 一句话结论

当前卡顿与画面问题**不是“机器跑不动”**（主场景稳态航行实测平均 **8.33 ms/帧 = 120 FPS**，P95 **8.33 ms**），而是 **4 组精确的实现错误叠加**：

1. **控制台报错**：`@tool` 场景脚本在编辑器里用 `set_script()` 挂了非 `@tool` 的相机脚本，产生 `ScriptInstancePlaceholder`，随后调用 `follow_body` 报错并中断场景构建。
2. **船与波纹/航迹偏移**：GPU 波浪与涟漪用了**局部坐标**，CPU 浮力与涟漪源用了**世界坐标**，两者相差一个随船跳动的网格偏移量（离岸越远偏得越离谱，实测偏 **7.2 m ~ 72.2 m**）；同时尾流/浮力采样点尺寸只有真实船体的一半左右，且存在三套不一致的高度来源。
3. **旋转丢雾/全亮、全屏死灰蓝**：雾 shader 的逆矩阵传反（传了 world→view 当 view→world），反向 Z 深度未转换，把 27 m 的建筑还原成 -3986 m；水面和海床不写深度，光柱把海面当“露天空气”做加法发光，再叠在封顶 91% 的灰雾上。
4. **水不透明、看不到水下建筑、倒影与阴影弱、纹理扭曲**：倒影 Fresnel 把 `NORMAL.z` 当视角余弦导致恒≈1；水体颜色大半放在自发光 `EMISSION`（不吃阴影）且自发光比例被脚本写死 0.65；深浅色 70% 来自慢速噪声云团而非真实水深；水下遗迹本身颜色与海水几乎同色，还被海床、雾、水面自发光、泡沫、加法光柱共五层覆盖（实测遗迹显示/隐藏画面平均差只有 **2.0/255**）。

---

## 实测关键数据

### 1. 启动、切场景与稳态帧耗（窗口化 `--no-vsync`，640×360）

| 场景切换 | 资源加载 | `_ready` 同步重建 | 首帧耗时（含着色器编译） | 节点数 / MeshInstance3D | Draw Calls | 三角形 primitives |
|---|---:|---:|---:|---:|---:|---:|
| 冷启动主场景 | 87.0 ms | **106.4 ms** | 第2帧 **141.0 ms**（前5帧 `26/141/17/0/2 ms`） | 97 / 36 | **165** | **260,094** |
| → 晨雾圣堂 `church.tscn` | 67.4 ms | **119.2 ms** | **139.7 ms** | 138 / 81 | **233** | 207k |
| → 遗迹外墙 `church_exterior.tscn` | 94.3 ms | 35.7 ms | **148.0 ms** | 183 / **143** | **257** | 211k |
| → 海底神庙 `undersea_temple.tscn` | 75.9 ms | 14.3 ms | **97.4 ms** | 76 / 53 | 87 | 56k |
| → 切回主场景（资源已缓存） | 0.6 ms | **47.3 ms** | **59.3 ms** | 97 / 36 | 165 | 260k |

主场景航行 120 帧稳态：**avg 8.33 ms、P95 8.33 ms、>25 ms 帧数 = 0**；`water._process` CPU 仅 **0.005 ms/帧**。

### 2. CPU 泡沫粒子开销

- 仅 **336** 个存活泡沫时，`foam._process` 平均 **1.249 ms/帧**；满编（464 尾迹 + 48 船壳 = 512）估算 **1.6 ~ 1.9 ms/帧**。
- 原因：`scripts/ocean_foam_trail.gd:134-157` 每帧扫描 464 个槽位，并在 `_place_foam`（205-217 行）对每个粒子执行动态字符串调用 `ocean.call("sample_height", ...)`（内部跑三角函数与 12 槽涟漪循环）+ `ocean.get("water_level")` + 2 次 MultiMesh 写入。

### 3. 船体真实尺寸 vs 硬编码采样尺寸

由船壳网格 `tripo_part_3` 世界 AABB 换算到 `boat_root` 局部空间实测（主场景与外墙一致）：

- **真实船壳尺寸**：宽约 **1.07 m**（半宽 **0.535 m**），长约 **2.82 m**（**半长 1.41 m**），船壳中心在 `boat_root` 上方约 **+0.27 ~ +0.33 m**，局部原点横向偏移约 **+0.08 m**。
- 碰撞凸包点集：`x∈[-0.62, 0.55]`、`y∈[-0.30, 1.05]`、`z∈[-1.44, 1.44]`（中心横向 `-0.035`，比视觉船壳横向偏 **~0.11 m**；顶部高出水面约 **1.16 m**）。
- 泡沫/波源/浮力写死尺寸：
  - 尾流起点 `boat - fwd * 0.47`（离真实船尾 `1.41 m` 还差 **0.94 m**，泡沫从船肚子底下冒出来）；
  - 船身泡沫椭圆 `keel = 0.765 m`（真实半长 `1.41 m`，短了 46%）；
  - 航行圆环波源 `current - forward * 0.48`（也在船体内部）；
  - 浮力四点 `±0.62 m / ±0.32 m`（俯仰/横摇响应被低估约一半）。

### 4. 船与波纹错位实测（`emit_ripple` 后比对 GPU 圆心与真实发射世界坐标）

| 船所在世界坐标 (x, z) | 网格中心 `snapped` | GPU 波高 vs CPU 波高误差 | GPU 涟漪圆环偏离真实点 |
|---|---|---|---:|
| (4.7, 5.15) | (4.875, 5.25) | 0.113 m | **7.164 m** |
| (20, -12) | 整格中心 | 0.154 m | **23.217 m** |
| (60, 40) | 整格中心 | 0.077 m | **72.18 m** |

### 5. 深度与矩阵实测（OpenGL Compatibility，正交相机 `size=16.5, near=0.05, far=4000`）

- `cam.get_camera_projection()` 标准投影中 `clip.z = -0.0005*view.z - 1.000025`（NDC z∈[-1,1]），但 `hint_depth_texture` 实际输出的是**反向深度**（远平面 = `0.0`，近处建筑 `raw_depth ≈ 0.99295`）。
- 把 `raw_depth` 直接代入 `inverse_projection * vec4(uv*2-1, raw_depth, 1)`（现有 shader 写法）：
  - `raw_depth = 0.99295`（实际 27~28 m 处建筑）还原为 `view.z = -3985.9 m` → 全部被 `maximum_distance=84` 截断成同一距离。
- 正确转换是 **`z_ndc = 1.0 - 2.0 * raw_depth`**（代入后 `view.z ≈ -28.25 m`，与实际吻合）。

### 6. 水下遗迹可见性像素级 A/B 测试

遗迹 ON vs OFF 的 640×360 全屏平均 RGB 差：

- 有雾 + 有水：**1.15 / 255**（差值 >15 的像素仅 0.9%）；
- 关雾（有水）：**2.0 / 255**；
- 关雾 + 隐藏水面：也仅 **2.92 / 255**。
- 证据截图：`D:\Temp\godot_audit\ruins_with.png` 与 `D:\Temp\godot_audit\ruins_without.png`（两张肉眼几乎一样）。

---

## P0 —— 直接修复用户能看到的 bug

### P0-1 控制台持续报错（编辑器每次打开 `main.tscn` 就刷）——已修复

**日志原文**
```text
SCRIPT ERROR: Invalid call function 'follow_body' (via call): Attempt to call a method on a placeholder instance.
   at: _build_models (res://scripts/mystic_island.gd:193)
```
同类错误：`res://scripts/church_diorama.gd:246`。

**根因链**
1. `scripts/mystic_island.gd` 与 `scripts/church_diorama.gd` 标了 `@tool`，会在编辑器中执行 `_ready`。
2. `_ready` 第 47-50 行（及 `church_diorama.gd` 同类代码）无条件 `free()` 全部子节点并现场重建全部几何体、材质、碰撞、UI 逻辑。
3. `_setup_camera` 里用 `camera.set_script(ORBIT_CAMERA_SCRIPT)` 挂载 `scripts/orbit_camera.gd`（**没有 `@tool`**）。在编辑器上下文里 `set_script()` 挂非 `@tool` 脚本会得到 `ScriptInstancePlaceholder`。
4. 第 193 行（教堂外墙类为 `church_diorama.gd:246`）无编辑器分支保护地执行 `camera.call("follow_body", boat_root)` → 报错并中断 `_build_models` 之后的 `_build_portal()`、`_build_sparkles()`、`_build_ui()`（`mystic_island.gd:72-74`），导致编辑器里场景缺传送门特效/UI，且每次重开场景都报错。
5. 注：`water` 是用 `WATER_SURFACE_SCRIPT.new()` 创建的，所以 `.new()` 出来的实例能调方法，唯独 `set_script()` 挂的相机变成占位符——这就是报错位置不对称的原因。

**怎么改**
- 方案 A（最小、推荐立即做）：
  - 把运行时逻辑绑定全部包进 `if not Engine.is_editor_hint():`：
    - `camera.call("follow_body", boat_root)`；
    - `_build_boat` 里 `boat_root.set_script(BOAT_CONTROLLER_SCRIPT)`、`water.call("register_interactor", boat_root)`；
    - `_unhandled_input` 里的船控/相机按键逻辑（编辑器里鼠标点击不应触发船的涟漪或相机控制，把水面点击涟漪也限制在 `not Engine.is_editor_hint()`）。
  - 或者给 `orbit_camera.gd` 加 `@tool`（其 `_ready`/`_process` 已有 `Engine.is_editor_hint()` 守卫，加 `@tool` 也安全）。
- 方案 B（根治编辑器预览污染与 `_ready` 重建开销）：
  - 把当前由 `@tool` 生成的静态建筑、岛屿、模型保存成 `.tscn` 的真实子节点（现在 `main.tscn` 等 4 个场景文件都是只有根节点的空壳）。
  - `_ready` 只在缺少生成组 `"generated_preview"` 时才构建，不要对场景自有节点做无差别 `free()`（否则以后保存进 `.tscn` 的节点会被每次删掉，且新建节点不设 `owner` 在编辑器里无法随场景保存）。

**验收标准**
- 用编辑器打开/重开 `main.tscn`、`church.tscn`、`church_exterior.tscn`、`undersea_temple.tscn`，`user://logs` 最新日志 0 条 `SCRIPT ERROR`，编辑器视口内模型、传送门材质、装饰完整。

---

### P0-2 船与下方轨迹/波纹偏移——已修复

这是 **3 个独立 bug 叠加**，必须一起改，只改其中一个都会继续偏。

#### 根因 A：GPU 波浪与涟漪用局部坐标，CPU 与世界位置用世界坐标

- `scripts/ocean_water.gd:311` `_follow_traveler` 每移动整数格（`SURFACE_CELL = 0.375 m`）就把子节点 `_surface_mesh.position` 设为 `Vector3(snapped.x, 0, snapped.y)`。
- `shaders/ocean_surface.gdshader:117` 写的是 `vec2 point = VERTEX.xz;`（网格**局部坐标**，不含 `_surface_mesh.position` 偏移），第 119 行用 `interaction_waves(point)` 与涟漪中心 `data.xy`（世界坐标，`ocean_water.gd:121` 存的是世界 x,z）相减。
- 于是：
  1. 涟漪圆心整体偏移一个 `snapped` 向量 → **离岸 72 m 时，涟漪圆环出现在离真实点击/船位 72 m 远的地方**；
  2. GPU 波面形状跟着局部原点平移，跨格瞬间整片海波浪跳变 0.375 m；而 CPU `sample_height`（`ocean_water.gd:132-134`）算的是世界坐标波高，船和泡沫不跟着跳 → 船忽而陷进水里忽而悬空，船下的波纹和泡沫错位。
  3. 第 127 行 `v_depth` 用 `world_pos.xz`（位移后的世界坐标）而波高用局部 `point`，同一顶点的两个量参考系也不一致。
  4. CPU `sample_height` 对基础浪乘了 `swell_strength`（`ocean_water.gd:129, 134`），GPU `base_waves` 没乘对应系数时也要对齐（否则静态振幅仍有固定倍差）。

**怎么改**
- 在 `ocean_surface.gdshader` 的 `vertex()` 第 117 行改为**未位移世界 XZ**：
  ```glsl
  vec3 world_rest = (MODEL_MATRIX * vec4(VERTEX.x, 0.0, VERTEX.z, 1.0)).xyz;
  vec2 point = world_rest.xz;
  ```
  之后 `swell = base_waves(point)`、`interaction = interaction_waves(point)` 全部使用世界坐标 `point`，`world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz` 放在位移后赋值。
- 核对 CPU `_base_displacement` 与 GPU `base_waves` 的波数、方向、频率、相位公式以及 `swell_strength` 系数完全一致（建议让 `_sync_wave_uniforms` 把同一组波浪参数 uniform 传给 GPU，或写一个共用常量表，杜绝两边公式各自漂移）。
- 注意 CPU 泡沫放在 `OceanWater`（`position=(0, water_level, 0)`）的子节点下：写 local position 时应统一用世界坐标转换（`to_local(...)` 或统一挂在世界原点的父节点下），不要依赖“父节点 x/z 恰好是 0”。

#### 根因 B：尾流、船身白沫、圆环波源、浮力点的硬编码尺寸严重偏小且错位

| 位置 | 当前硬编码值 | 实际应该相对船体的位置（按真实半长1.41m/半宽0.535m） |
|---|---|---|
| `scripts/ocean_foam_trail.gd:81` 尾流 `stern` | 船后 `0.47 m`（在船腹内！） | 船尾推进器处 `-half_length ≈ 1.35 m` 起 |
| `scripts/ocean_foam_trail.gd:88` 两侧唇边横向 | `0.185 m`（船体中轴线内） | 船尾两舷 `±beam*0.75 ≈ ±0.40 m` 向外展开 |
| `scripts/ocean_foam_trail.gd:179-180` 船壳泡沫椭圆 | `beam=0.535`、`keel=0.765` | `beam ≈ half_beam*1.05`、`keel ≈ half_length*1.02` |
| `scripts/ocean_water.gd:180` 航行圆环波源 | `current - forward * 0.48`（船腹） | 船首两侧破浪点或船尾后缘，且**连续移动点源**而不是在船腹每隔0.26m丢固定圆环 |
| `scripts/ocean_water.gd:154-160` `sample_hull` | `±0.62 m` 首尾、`±0.32 m` 左右 | 按真实 `half_length*0.75`、`half_beam*0.85` 采样 |

**怎么改**
- 在 `OceanWater.register_interactor(body)` 时计算一次船体包围尺寸（遍历船体视觉 `MeshInstance3D` 合并 `global_transform` 下的 AABB 得到 `half_length`、`half_beam`、`stern_local_z`、`bow_local_z`），缓存到 interactor 字典与泡沫脚本，不再散落硬编码 `0.47 / 0.48 / 0.765`。
- 船身周围的白沫应贴合**水线处的船壳轮廓**（而不是一个比船短一半的椭圆），船首破浪水花在船首前方两侧生成，两侧尾流唇边从船尾两舷引出，构成对称展开的 V 形。

#### 根因 C：三套高度源 + 碰撞体与视觉船壳偏位

- `boat_root`（物理 CharacterBody3D）Y 永远固定在 `1.23`（`mystic_island.gd:17` 等）；`boat_visual` 用弹簧阻尼追水面高度（`mystic_island.gd:89`）；`ocean_foam_trail.gd:209-211` 又自己算一次 `sample_height` 高度。
- `boat_controller.gd:44` 使用 `MOTION_MODE_FLOATING`（无重力）且 `_physics_process` 直接 `move_and_slide()` 不回写 Y：擦碰斜面石壁时物理体 Y 会被滑动推离 1.23 且不回落（此时视觉船壳弹簧还在 1.12 附近，碰撞盒却已上下偏移）。
- 碰撞盒中心横向 `-0.035` 与视觉船壳原点 `+0.08` 横向偏 **0.11 m**；碰撞盒是写死的点集，`boat_controller.gd:86` 的缩放因子在两个场景算出来都是 `1.0`（外墙船宽了 11% 也没适配）；碰撞盒顶部高出水面约 **1.16 m**（撞低矮礁石时船壳还没碰到先撞空气）。

**怎么改**
- **统一高度真源**：物理 `boat_root` 严格锁定在 `water_level` 平面内运动（移动向量 Y 分量置 0，或每物理帧 `position.y = water_level`），不让碰撞改变物理体 Y。
- 波浪浮力、纵摇（pitch）、横摇（roll）只作用在 `boat_visual` 上，并把吃水线设为明确的视觉船壳局部高度；尾流发射器、波源发射点、涟漪中心全部以 `boat_root`（XZ）+ 真实船体局部尺寸计算（或统一锚定 `boat_visual` 水线点），不再各自发明偏移量。
- 按真实网格横截面自动生成吃水线高度的 `ConvexPolygonShape3D`（例如取船壳 y 在 `[water_level - draft, water_level + 0.25]` 范围的顶点凸包，或直接用贴合船壳的胶囊/棱柱），横向居中与船壳对齐。

**验收标准（新增自动测试）**
- 船航行到 `(30, 25)`、`(-40, 50)` 等远离原点处，GPU 波高与 CPU `sample_height` 误差 `< 0.02 m`（同一公式双端求值或直接采样对比），发射的涟漪圆环屏幕投影与触发点屏幕距离 `< 3 px`。
- 静止与加速航行时，船尾两侧唇边泡沫起点与真实船尾距离误差 `< 0.15 m`；碰撞斜面擦碰 10 秒后 `boat_root.position.y` 变化 `= 0`。

---

### P0-3 外墙旋转丢雾/全亮 + 全屏死灰蓝——已修复

**根因 1：逆矩阵与深度全部用错（`scripts/exterior_fog.gd:130`、`shaders/exterior_height_fog.gdshader:37-55`）**
- 脚本传了 `camera.global_transform.affine_inverse()`（这是 **world→view** 矩阵）给 `inverse_view`，而 shader 第 40 行把它当 view→world 去乘世界方向。
- shader 第 51 行 `(inverse_view * vec4(0,0,0,1)).xyz` 算出来的“相机位置”是错的局部向量，且**随相机旋转不断变化**。
- 第 38 行把未转换的 `raw_depth`（反向深度）直接塞进 NDC（第 38 行 `vec4(uv*2-1, raw_depth, 1)`），导致几乎所有像素距离都是几千米，第 56 行 `min(surface_distance, 84)` 全部变成 **84 m**。
- 因为路径恒为 84 m，`start_density` 与 `direction` 只随错误的相机参数变化：旋转时某些角度密度塌缩（雾消失、露出原场景亮光 → “失去雾气/全亮”），某些角度密度封顶（`maximum_opacity = 0.91`，透过率被锁在最低 0.09），整屏被固定灰蓝 `fog_tint` 覆盖成“死灰蓝”。

**根因 2：水面与海床不写深度，光柱把水面当露天空气做全屏加法**

- 海床 `shaders/ocean_seabed.gdshader:4` 是 `unshaded, depth_draw_never`（透明队列 priority 0，不写深度）；水面 `ocean_surface.gdshader` 也不写深度。
- 因此 `hint_depth_texture` 里开阔水面与天空一样都是 `0.0`。
- `shaders/exterior_light_scatter.gdshader:63-66` 把 `sample_depth < 0.0015` 判定为 `open_air = 1.0`（露天空气），而光散射层是 `blend_add`、`depth_test_disabled`、`render_priority = 127`（画在水面 10 与泡沫 12 之后）→ 光柱无视岛屿/建筑阴影和水体遮挡，直接加亮整片水面和雾气，把 0.09 的透过率上限抬成亮灰白发白。
- 光散射同样用了错误的 `inverse_view` 与未转换深度；第 96 行 `sun_ray` 写死常量 `vec2(-1.281*aspect, -2.28)`，和动态 `sun_screen_uv` 方向不一致，旋转时光束走向和光帘错位。

**根因 3：三套雾各自为政、重复叠雾**

当前外墙场景从下到上有 **5 层颜色覆盖**：
1. 水下遗迹（不透明，写深度，但颜色与海水接近）；
2. 海床（priority 0，透明 pass，不写深度）；
3. 外墙高度雾（priority 8，`ALPHA=1.0` 自己采样 `screen_texture` 再输出；它读的屏幕颜色里**还没有水面和泡沫**）；
4. 水面（priority 10，自带 `ALPHA` + `body_emission` + 第 181-195 行另一套按常量 `atmosphere_camera` 计算的大气雾）；
5. 泡沫（priority 12）+ 加法光柱（priority 127）。

水上的雾和水面的雾互不共享光程和相机位置，水下遗迹被上层水面自发光 + 高度雾残色 + 光柱一起盖掉。

**怎么改（建议重做雾管线，不要继续在旧 shader 上调参）**
1. **正确的相机射线与深度还原**：
   - 最稳写法（正交相机完全不用手算矩阵）：脚本每帧传 `camera_pos = camera.global_position`、`cam_right = camera.global_transform.basis.x`、`cam_up = camera.global_transform.basis.y`、`cam_fwd = -camera.global_transform.basis.z`、`ortho_half_width = camera.size * 0.5 * viewport_aspect`、`ortho_half_height = camera.size * 0.5`（注意 Godot `camera.size` 在 `keep_aspect = KEEP_HEIGHT` 下代表高度，外墙脚本需确认其宽高语义，实测校验）。
   - 片元里：射线起点 `ro = camera_pos + (uv.x*2-1)*ortho_half_width*cam_right + (uv.y*2-1)*(-ortho_half_height)*cam_up`，方向 `rd = cam_fwd`（或统一透视/正交通用：读 `INV_PROJECTION_MATRIX` 配 `z_ndc = 1.0 - 2.0*raw_depth` 反投影后乘脚本传入的 `view_to_world = camera.global_transform`）。
   - **写自检**：在游戏启动或调试模式下，对屏幕中心像素比较 shader 还原的世界点与 `camera.project_ray_origin(center_uv)` + `camera.project_ray_normal(center_uv)*t` 的距离误差，误差 `> 0.05 m` 立即报错——以后矩阵改错立刻能发现，不会静默出错。
2. **处理水面不透明的深度缺失**：水上雾积分路径取 `min(物体距离, 相机射线与水面平面 y=water_level 的交点距离)`（相机在水上时），水下部分单独做短距离水下吸收雾，不要把整段 84 m 空气雾盖在水下物体上。
3. **合并与收敛雾层**：
   - 删掉水面 shader 里第 181-195 行独立的 `atmosphere_*` 雾（或者关掉屏幕高度雾对水面的重复作用，二选一），只保留**一套统一雾消光与散射参数**。
   - 把 `maximum_opacity` 从 `0.91` 降到 `0.45 ~ 0.65`，让远景柔化而不是一堵灰墙；把 `maximum_distance` 从 `84` 按正交视场（约 30 m 深）调到 `45` 左右。
4. **修正光散射遮挡与方向**：
   - 光柱积分必须受岛屿/建筑深度遮挡，并且**在水面处截断或大幅衰减**（水下不再叠加露天体积光幕，改成微弱的水下光柱或干脆不叠在水面上）；
   - `sun_ray` 由 `sun_screen_uv - screen_center` 每帧计算，与光帘条带共用同一方向；
   - 限制加色亮度上限，避免叠在水面上发白。
5. **验收标准（加自动旋转回归测试）**：外墙 0°/45°/…/315° 八个相机朝向各截一帧，要求：无全亮帧（整屏平均亮度变化 `< 8%`）、近处建筑对比度始终保留（中心区域标准差不低于阈值）、任意角度 `sun_ray` 与屏幕太阳方位一致。

---

### P0-4 水不像半透明水体、纹理扭曲、看不到水下建筑、倒影与影子弱——已修复

#### 1. 深浅色 70% 来自噪声云团 → “像扭曲贴图而不是水体”
- `shaders/ocean_surface.gdshader:161-166`：
  `optical_depth = mix(geometric_depth, field, color_variation)`，`color_variation` 默认 **0.70**。
  其中 `field` 是 `organic_field`（慢速 value noise 云团），`geometric_depth` 才是水深。
  同时 `alpha`（第 174 行）也混了 `field*0.18`，第 167/170-171 行还有 `0.94+0.12*field` 和 `geometry_sheen` 明暗调制 → 水面看起来是“深浅扭曲流动的贴图色块”，而不是“岸边浅、远处深、清澈见底”的水体。
- **改法**：
  - `color_variation` 降到 **0.08 ~ 0.15**（噪声只做微妙的深浅抖动，不能主导水体颜色）；
  - 水深 `v_depth` 逐像素由解析海底高度函数计算（不要在 fragment 用 4 顶点插值的 `v_depth`，见下）；
  - `alpha` 与水深直接挂钩（例如浅滩 alpha≈0.12~0.22 清澈见底，深水 alpha≈0.55~0.78），移除或大幅减弱 `field` 对 alpha 和亮度的调制。

#### 2. 自发光压过光照 → 阴影消失、水下看不见、倒影被冲淡
- `ocean_surface.gdshader:178, 209, 213-218`：
  - `ALBEDO = color * light_gain`（主场景被 `scripts/ocean_water.gd:214-218` 硬编码 `light_gain=0.57`），**阴影只衰减 ALBEDO 的直接光照部分**；
  - `EMISSION` 包含 `color * body_emission`（主场景脚本写死 `body_emission = 0.65`）+ 波浪肩部亮度 + 平面倒影，**自发光完全不受阴影影响** → 岛屿和建筑投在水面的阴影被 0.65 的自发光填平，几乎看不见。
  - 倒影加在 `EMISSION` 里，随 `ALPHA` 混合又被高不透明度冲淡。
- **怎么改**：
  - 降低 `body_emission`（主场景 `0.65 → 0.12~0.20`），把水体颜色主要放到 `ALBEDO`（`light_gain` 提到 `0.85~1.0`），让 DirectionalLight3D 的阴影真实压暗水面漫反射；
  - 收紧主光阴影范围：`directional_shadow_max_distance` 设为 **40 ~ 55 m**（默认 100 m 对小场景太粗，阴影边缘糊），检查阴影正交尺寸/模糊参数，保证建筑与船的投影清晰可见；
  - 删除 `ocean_water.gd:213-218` 对 shader uniform 的暗中硬编码覆写，把所有水体参数放到 `OceanWater` 的 `@export` 属性里统一管理（水色面板之外不再有两处不同真相）。

#### 3. 倒影 Fresnel 公式写错
- `ocean_surface.gdshader:208`：`float fresnel = 0.58 + 0.42 * pow(1.0 - clamp(NORMAL.z, 0.0, 1.0), 2.0);`
- 法线朝上时 `NORMAL.y ≈ 1`，`NORMAL.z` 只是坡度（≈0），所以 `fresnel` 几乎恒等于 **1.0**（常量 0.58~1.0）。
- **怎么改**：用标准视角点积 Schlick 公式：
  ```glsl
  float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
  float fresnel = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);
  ```
  正交俯视角度 `ndv` 偏低（视线与竖直方向夹角约 45°，`ndv≈0.7`，fresnel 很小，物理上掠射才强反射），因此正交俯视如果想让建筑倒影清晰可读，可以在 `fresnel` 外加一个受控的最低反射权重（如 `max(fresnel, 0.18)`），并基于 `ALBEDO` 与 `EMISSION` 合理分配，让倒影既清晰又不糊掉水下透视。

#### 4. 海床只有 4 个顶点 + 水下遗迹颜色与海水同色且位置被岛挡住
- `scripts/ocean_water.gd:277-278`：海床 `PlaneMesh` 是 **72×72 m** 但只有 **`subdivide_width=0, subdivide_depth=0`（4 个角顶点）**，`bed_height` 只在 4 个角算高度，跨 72 m 线性插值 → 岛屿四周的 `v_depth` 是一个巨大的四棱锥斜面，不是真实水深。
- `shaders/submerged_ruins.gdshader:7-8`：水下遗迹颜色是 `(0.075,0.26,0.33)` 和 `(0.14,0.40,0.46)`——**与海水青色几乎同色**；而且遗迹集中在小岛正下方，正交俯视时被岛体、海藻、强反光泡沫挡掉大半，只有右侧走廊露出一小条。
- **怎么改**：
  - 水深改为在 fragment 中直接调用轻量解析函数 `bed_height(world_pos.xz)`（去掉对 4 顶点插值 `v_depth` 的依赖，不需要加面数；或者给海床 `subdivide=64` 保证几何起伏也平顺）；
  - 给水下遗迹做水下光学设计：石材用偏暖的浅灰砂岩/苔金对比色（与青蓝水体形成互补对比），水下随深度做颜色吸收（红光衰减快）但保留轮廓明度差；在镜头默认朝向的水下前景区域布置几座明确可辨的拱门/石柱残迹，减少被岛体正下方遮挡；
  - 减少叠加在水上的高 alpha 泡沫面积（尤其静止时也常驻的细碎亮斑 `v_foam`），让水下区域干净透亮。
- **验收标准**：水下遗迹 ON/OFF 对比，非遮挡水域内平均像素差 **> 25/255**（当前仅 1.15/255），肉眼一眼能分辨水下石柱与拱门轮廓；建筑在向阳水面能投出清晰影子；浅水深水有自然连续深浅过渡而不是云团块。

---

## P1 —— 启动卡、切场景卡、运行性能优化

实测确认：**稳态并不慢（120 FPS 满帧）**，卡顿来自 **60~150 ms 的单帧尖峰** 和 **VSync 关闭下的帧节奏不稳**。

### 1. 消除切场景卡顿（收益最高）

**现状**
- `scripts/scene_travel.gd:59-66` 在过渡进度到 0.5 时**同步调用 `change_scene_to_file`**：同步 `load()` 目标场景（67~94 ms）+ 同步 `_ready` 现场重建（36~119 ms）+ 首帧着色器管线编译（59~148 ms）全部阻塞在同一帧。
- 过渡计时器按固定 1.15 秒推进，**不等待新场景首帧真正绘制完成**，导致像素溶解动画中途冻结，揭开遮罩后画面还在卡。
- 右上角场景切换按钮（`scripts/scene_switcher.gd:61-62`）调同一个 `request_travel`，走同一条同步路径。

**怎么改**
1. 提前用 `ResourceLoader.load_threaded_request(path)` **后台线程预加载**目标场景（甚至在玩家靠近传送门、或鼠标悬停右上角按钮时就开始预加载）。
2. 在过渡遮罩完全不透明（进度 0.5）时才执行实例化与换场景，切完调用 `RenderingServer.force_draw(false)` 或 `await RenderingServer.frame_post_draw` 连续 **2~3 帧**，让新场景的 shader/管线编译与首次阴影贴图绘制在遮罩后完成，再推进揭开动画。
3. 启动首帧的 **141 ms** 编译尖峰：做一个轻量启动加载层（或首帧黑场/淡入遮罩），在后台预热四个场景共用的水面、泡沫、传送门、雾 shader（用一个隐藏的离屏 SubViewport 把各材质预渲染一次），首次进入主场景时先渲染 2~3 帧再淡入。

### 2. 减少 `_ready` 重建与材质碎片化（静态场景烘焙 + 合并绘制）

- 四个正式场景的 `.tscn` 目前都是**只有根节点的空壳**，每次进入/重进都由脚本现场 `new()` 出几十个节点和 `StandardMaterial3D`（重进已缓存主场景仍要 **47 ms** `_ready`）。
- 外墙场景有 **143 个 `MeshInstance3D`**，大量 `_box` 逐块独立成节点、每块新建独立材质，导致 **257 次 draw calls**；主场景 **165 draw calls、26 万三角形**；主场景 36 个 MeshInstance3D 中 **35 个在投影阴影**。

**怎么改**
1. 把 `@tool` 生成好的静态部分**烘焙保存进 `.tscn`**（保留 `@tool` 按钮“重新生成场景”供美术编辑，但游戏运行时不再重建静态几何）。
2. 同材质同网格的小部件用 **`MultiMeshInstance3D`** 合并（碎石、珊瑚、海藻、柱子碎块、台阶砖），墙体/建筑可静态合批为少量 `ArrayMesh`；材质做成共享 `.tres` 资源缓存（按颜色键缓存 `_mat_cache`），杜绝每个 `_box` 新建 `StandardMaterial3D`。
3. 阴影与面数预算：
   - 小石子、海藻细枝、灰尘光点、水下小装饰一律 `cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF`；
   - 对 GLB 模型开启导入 LOD 或在 Blender 做减面版本（26 万三角形对 640×360 像素画风的微缩景观过高，目标每场景可见三角形 **6~8 万以内**、draw calls **≤ 60~80**）。
4. 相机 `far` 从默认 **4000 m** 改为 **120~180 m**（外墙正交 16.5 m 的场景根本不需要 4 千米远平面），既提升深度精度又剔除无效远物。

### 3. 把泡沫粒子搬到 GPU（CPU 从 ~1.6 ms 降到 < 0.1 ms）

- **现状**：`scripts/ocean_foam_trail.gd:134-217` 每帧在 GDScript 里给 336~512 个粒子逐个调字符串方法 `ocean.call("sample_height", ...)` 算高度并写 `MultiMesh`。
- **改法（GPU 驱动粒子）**：
  - CPU 只在**发射瞬间**写一次 `MultiMesh` 数据：把出生世界 XZ、出生时间、寿命、初速度/扩散速度、初始长宽、种子编码进 `transform` 与 `INSTANCE_CUSTOM`（或第二个自定义数据通道），过期粒子由环形游标自然覆盖，**不需要每帧遍历扫描全部槽位**。
  - 在 `shaders/ocean_foam.gdshader` 的 `vertex()` 中：用 `age = (ocean_time - spawn_time) / life` 算出当前位置 `spawn_pos + drift * drift_time(age)`、尺寸增长、透明度 `pow(1-age, k)`，并直接调用与水面共用的 `base_waves(point).x` 计算贴水高度（只算基础浪高度即可，不必在泡沫上叠加12组涟漪三角函数），实现与水面 0 误差贴合且不占 CPU。
  - 船壳泡沫改为少量跟随船体的参数化条带（在 vertex shader 里根据船体 uniform 位置/朝向/速度排布一圈参数化水线条，或直接改用 1~2 片贴合船壳的泡沫网格），不再每帧生成 48 个独立朝向 quad。

### 4. 帧节奏设置

- `project.godot` 当前 `vsync/vsync_mode=0`（关闭垂直同步）+ `run/max_fps=120`。
- 在 60Hz 显示器上关 VSync 会出现帧间隔抖动和画面撕裂，玩家体感就是“一卡一卡/不顺滑”。
- **改法**：默认改回 `vsync_mode=1`（开启 VSync）或提供自适应 VSync，去掉或调高 `max_fps`（60Hz 屏配合 VSync 即可稳 60）；如果为了低延迟保留关 VSync，至少在切场景后丢弃前几帧尖峰、用平滑帧间隔采样来验证。

---

## P2 —— 测试体系、代码结构与工程卫生

### 1. 测试断言盲区与失败测试（为什么“测试通过”用户还能看见大问题）

| 测试文件 | 当前问题 |
|---|---|
| `scripts/ocean_smoke_test.gd:27-35` | 大量用 `surface_code.contains("VERTEX.y = wave.x")` 等**字符串匹配 shader 源码**当测试，根本没验证 GPU 顶点输出与 CPU 高度一致；第 104-109 行测的是 CPU 函数 `sample_base_displacement`，所以局部/世界错位 100% 漏检 |
| `scripts/island_smoke_test.gd:37` | 硬编码断言 `subdivide_width == 191`，把网格细分密度当功能锁死，阻碍减面优化；第 77 行只测不碰斜面时 `boat.position.y` 不变 |
| `scripts/island_smoke_test.gd:185` vs `scripts/church_exterior_smoke_test.gd` | 主场景测了相机跟随，外墙只测 Q/E 改变相机位置和船移动 0.12 m，**没测外墙相机跟随船**（实测外墙船直行 4 秒相机纹丝不动，船漂到屏幕 `(107, 326)` 左下边缘，继续开就驶出屏幕） |
| `scripts/travel_smoke_test.gd` + `scripts/scene_travel.gd:19-24` | 只测 `island ↔ church`；`ARRIVALS` 字典也只配了 `island` 和 `church`，传送去外墙/海底神庙没有到达泊位与朝向配置 |
| `scripts/shop_smoke_test.gd` | **当前失败**：`Expected furnished large shop, found 36 meshes`——它还在测旧工坊家具，但 `main.tscn` 早已改成海岛 |
| `scripts/editor_preview_smoke_test.gd` | 因 `mystic_island.gd:193` 的占位脚本报错而失败；且用自定义 `SceneTree` 在 `--editor` 下直接挂根节点测试，退出时产生一堆编辑器模式的资源未释放告警（测试框架生命周期问题） |

**怎么改**
- 补三类真正的**数值/像素回归测试**（替代字符串匹配）：
  1. **GPU/CPU 与屏幕投影一致性**：远距离发射涟漪、航行后比对屏幕投影偏差、泡沫与船尾距离；相机/网格移动前后世界某点波高连续无跳变。
  2. **360° 旋转与遮挡视觉回归**：外墙 8 个相机 yaw 采样屏幕亮度、对比度、雾浓度；水下遗迹 ON/OFF 区域像素差；船只在水面投影区域 ON/OFF 阴影像素差；倒影区域有非零倒影贡献。
  3. **航行安全区测试**：外墙/圣堂持续航行 5 秒，船屏幕坐标始终在视口中心 40% 安全框内（外墙补上相机跟随：把 `camera` 的 `orbit_target` 软跟随 `boat_root` 的水平位置，或在 `church_exterior.gd:_process` 里像 `mystic_island.gd` 一样调用 `follow_body`）。
- 处理失败测试：`shop_smoke_test.gd` 若旧工坊场景仍需保留，改为显式加载 `shop_preview.tscn` 并更新与当前资产一致的断言；若已废弃则连同 `scripts/main.gd` 等旧工坊脚本一起归档或删除。`editor_preview_smoke_test.gd` 在测试结束前先 `root.remove_child(scene); scene.free()` 并 `await process_frame` 再 `quit()`。
- **注意**：若新建 `tests/` 目录放测试，**不要给 `tests/` 放 `.gdignore`**（`.gdignore` 会让 Godot 拒绝 `load/preload` 里面的 `.gd` 文件）；要在 `export_presets.cfg` 的导出排除规则里排除 `tests/*`。
- 给 `SceneTravel.ARRIVALS` 补齐 `exterior` 和 `temple` 的到达坐标与朝向（以及返程落点），传送测试覆盖四个场景的按钮与传送门路径。

### 2. 参数与代码职责混乱

- **多处覆盖导致调参失效**：`ocean_water.gd:199-218` `_sync_static_uniforms` 在非雾场景硬编码覆写 `roughness=0.41`、`body_emission=0.65`、`light_gain=0.57`、`reflection_strength=0.30`；外墙 `church_exterior.gd` 又另设一套；水色面板只改 `shallow_color/deep_color`。结果改 shader 默认值在主场景没反应，改面板也无法调透明度/自发光。
  - **改法**：为水面做一个 `WaterPreset`（自定义 `Resource`）或直接把所有可调项声明为 `OceanWater` 的 `@export` 属性，脚本与面板统一改这一层，shader uniform 默认值只做兜底；`ocean_water.gd` 不再按场景偷偷写死另一组常量。
- **动态字符串调用过多**：`body.get("speed")`、`ocean.call("sample_height", ...)`、`camera.call("follow_body", ...)` 既慢又掩盖类型错误（占位脚本错误就是因为全用 `.call` 延迟到运行时才暴露）。
  - **改法**：给船控制器、水面、相机定义 `class_name`（如 `BoatController`、`OceanWater`、`OrbitCamera`）并用强类型变量调用，让 GDScript 在编译期就能查出未定义方法。
- **目录混杂**：
  - `scripts/` 平铺 **34 个 `.gd`**，里面混着 4 个正式场景脚本、水面/雾/船逻辑、**10 个测试脚本**、以及一批不再被主流程使用的旧脚本（`main.gd`、`pixel_workshop.gd`、`isometric_workshop.gd`、`workshop_25d.gd`、`potion_shop.gd`、`shop_preview.gd`、各 `*_preview.gd` 等）。
  - `scenes/` 有 9 个 `.tscn`，正式运行只有 4 个（`main.tscn`、`church.tscn`、`church_exterior.tscn`、`undersea_temple.tscn`），其余是 `*_preview.tscn` 与旧 `shop_preview.tscn`。
  - **改法**：整理为 `scripts/core/`（travel, ui）、`scripts/water/`、`scripts/atmosphere/`、`scripts/boat/`、`scripts/dioramas/`、`tests/`；旧工坊与临时 preview 要么移入 `archive/`（加 `.gdignore`）要么删除（删前用 grep 确认无引用，`.import` 由编辑器重新扫描生成）。用 `class_name` 后移动文件 Godot 会自动更新引用，操作更稳。

### 3. 磁盘占用、版本控制与导出

实测体积与状态（2026-12-23）：

- **项目总体积 143.2 MB**：
  - `.godot` **50.4 MB**（其中 shader cache **31.9 MB**、imported **18.4 MB**；imported 中有 **146 个孤儿缓存文件**）；
  - `render` **65.1 MB**（预览截图与渲染帧）；
  - `source` **12.5 MB**（4 个 `.blend` 加 **4 个 `.blend1` 备份约 6.3 MB**，`.blend1` 可直接删）；
  - `tools_out` **8.0 MB**；`assets` **6.8 MB**（正式资产，其中 6 个 `.glb` 共 5.91 MB）。
- `render/.gdignore`、`source/.gdignore`、`tools_out/.gdignore` **都已存在**（这些目录不会再被 Godot 导入，做得好）；但 `render/` 下还残留 **275 个加 `.gdignore` 之前生成的旧 `.import` sidecar 文件**——可以直接删除（`assets/` 下的 86 个 `.import` 是正式资源导入配置，**必须保留**）。
- **没有 `.git` 版本库**：当前要动的水面与雾改动量很大，没有版本快照风险很高。
- **没有 `export_presets.cfg`**：无法直接打包导出独立游戏。

**怎么改**
1. 先建版本库（关闭编辑器或在编辑器外执行）：
   - `git init`，写 `.gitignore`：`.godot/`、`render/`、`tools_out/`、`*.blend1`、`.dsh-acl-recovery/`（注意**不要**忽略 `assets/` 里的 `.import`）；
   - 首次提交现有源码与 `assets/`，给后续大改水面/雾提供随时回滚的安全点。
2. 清理磁盘垃圾（关闭 Godot 编辑器后进行）：
   - 删除 `render/` 下 275 个 `.import` 残留、`source/` 下 4 个 `.blend1`；
   - 如需彻底清掉孤儿缓存与 31.9 MB shader cache，可删除整个 `.godot/` 目录让编辑器下次打开重建（首次重建导入需等几十秒）。
3. 新建 Windows Desktop 的 `export_presets.cfg`，排除 `render/*`、`source/*`、`tools_out/*`、`tests/*` 与归档目录，之后可以导出干净的独立可执行文件，测试真实无编辑器环境下的启动与帧耗。
4. 你本机有一个从昨天开到现在、累计 CPU 时间超过 20000 秒的 Godot 编辑器进程（PID 20800）一直开着 `main.tscn`，它每次重载都会触发 `@tool` 重建和占位脚本报错。改完 `@tool` 问题后建议重启一次编辑器，让缓存和场景状态干净。

---

## 推荐实施顺序（分 4 个阶段，每阶段都可独立验收）

### 第 1 步：止损与安全网（约 0.5 小时）
1. `git init` + `.gitignore` + 首次提交备份。
2. 修复编辑器 `follow_body` 占位报错（`mystic_island.gd:193`、`church_diorama.gd:246` 及同类 `set_script`/交互器绑定加编辑器守卫）。
3. 处理 `shop_smoke_test.gd` 与 `editor_preview_smoke_test.gd`，让所有保留测试在干净状态下可重复运行。

### 第 2 步：修船、浪、雾、水的正确性（核心体验，约 1 天）
1. 对齐 GPU/CPU 世界坐标波浪公式（修 `ocean_surface.gdshader:117` 与 `swell_strength` 一致性），统一物理 Y 平面与视觉浮力分层。
2. 用真实船体尺寸替换泡沫/尾流/波源/浮力硬编码偏移，修正碰撞凸包横向对齐与吃水线高度。
3. 重做外墙雾的射线/深度还原（反向 Z：`1.0 - 2.0*raw_depth` + 正确的 `view_to_world`）、水面交点截断、光柱水面截断与亮度上限；合并重复大气雾层。
4. 修水色深浅（`color_variation` 0.70→0.12）、逐像素水深、Fresnel（`dot(NORMAL, VIEW)`）、降低 `body_emission` 让阴影显现；给海床/水下遗迹做真实深度与色彩对比；修外墙相机跟随船。
5. 补齐第 2 步的自动数值/旋转/对比度回归测试。

### 第 3 步：性能与启动/切场景流畅度（约 0.5 ~ 1 天）
1. `SceneTravel` 改线程预加载 + 遮罩后等 `frame_post_draw` 再揭开 + 启动 shader 预热。
2. 泡沫粒子改 GPU 驱动（消除每帧 `1.6 ms` GDScript 循环与 `call` 开销）。
3. 静态几何烘焙进 `.tscn`、共享材质缓存、MultiMesh 合批、关小物件阴影、模型 LOD、收紧阴影距离和相机 `far`。
4. VSync 设置调整；在 640×360 与更高分辨率下复测启动/切场景尖峰与稳态 P95（目标：切场景揭开遮罩后无 >25 ms 慢帧，稳态 P95 < 10 ms，泡沫 CPU < 0.15 ms）。

### 第 4 步：工程整理与打包（约 0.5 天）
1. 目录归类（`water/`、`atmosphere/`、`boat/`、`tests/` 等），字符串 `.call` 改强类型 `class_name`；参数统一收口到 `@export` / `WaterPreset`。
2. 清理 `render/*.import` 残留、`.blend1` 与 `.godot` 孤儿缓存；补齐 `SceneTravel.ARRIVALS` 四场景泊位。
3. 配置 `export_presets.cfg` 并导出独立版本，在脱离编辑器的环境做最终验收。
