# Mystic Tide — 45° 像素立体场景：五座独立微缩景观

以 `D:\AI\Project\workSpace\mystic-sea` 的海岛、遗迹传送门、触手和小船为模型来源。当前版本包含三座可驾驶场景——**秘境之海**、**晨雾圣堂**、**遗迹外墙**——以及独立的**海底神庙**低模场景与原创的**晴夏环礁**低模像素观景场景。右上角 UI 可在五者之间直接切换，海岛与圣堂也保留小船传送门往返；不包含药水店或店铺交互。原生视口为 **640 × 360（16:9）**，默认以 1280 × 720 窗口显示。

跨场景复用时，阅读 [低模像素场景改造方法论与操作手册](PIXEL_SCENE_REBUILD_GUIDE.md)，其中包含参数表、验收清单和可交给其他模式执行的任务模板。

## 打开

使用 Godot 4.7.2 打开本目录，主场景为 `scenes/main.tscn`（秘境之海）。按 F5 运行；场景脚本带 `@tool`，编辑器视口也能生成预览。如果从旧场景切换，使用“场景 → 重新加载已保存的场景”。也可以直接运行 `scenes/church.tscn`、`scenes/church_exterior.tscn`、`scenes/undersea_temple.tscn` 或 `scenes/atoll.tscn`。

## 操作

- `W / S` 或 `↑ / ↓`：船前进、后退。
- `A / D` 或 `← / →`：船转向，倒车时转向方向会相应反转。
- `Q / E`：平滑环绕旋转场景视角，不改变物理世界和船的控制参考系。
- 鼠标滚轮：平滑放大、缩小场景；GUI 控件会优先处理自己的滚轮事件。
- 右下角 `水色` 面板：分别点击浅水、深水色块，实时调整表面、水层和船浪的颜色。
- 右上角 `秘境之海 / 晨雾圣堂 / 遗迹外墙 / 海底神庙 / 晴夏环礁`：鼠标点击直接切换；当前场景高亮，像素转场期间按钮锁定，避免重复进入。晴夏环礁为纯观景微缩（无小船驾驶），`Q / E` 或方向键 `← / →` 环绕，滚轮缩放，`WASD` 驾船仅适用于三个可驾驶场景。
- `F` 或 `Enter`：当小船驶入传送门的提示范围、屏幕右下角出现交互提示时，穿过传送门。
- 鼠标左键点击开阔水面：在点击位置生成一圈扩散、衰减的涟漪。
- 船体使用 32 点凸包碰撞，海岛的 12 个网格使用离线烘焙的低模凹面静态碰撞；船头朝向前进方向，船尾尾迹自然拖在后侧。海面在四个方向上都没有可驾驶边界，相机会柔和跟随小船，可驶往任意远的海域。

## 连续几何起伏、PBR 光照、层次水深与双道尾浪

- 参考《小猫与海》的船体浮沉、船边碎浪与拖尾表现，三个水面场景共用 `scripts/ocean_water.gd`、`shaders/ocean_surface.gdshader`、`shaders/ocean_seabed.gdshader`、`shaders/ocean_foam.gdshader` 以及 `scripts/ocean_contact_fx.gd`、`shaders/ocean_shore_foam.gdshader`、`shaders/ocean_spray.gdshader`。旧径向水盘、纹理位移、屏空间圆形高光、圆点泡沫和旧粒子尾流已删除，没有用静态水面或贴图替代真实海浪。
- 可驾驶域是无界解析波场，不依赖有限水盘。近景只维护一张 `72 × 72`、192×192 格的高密度波格，随船按整格 `0.375` 平移到最近世界格点；格点固定在世界空间，所以移动取景窗口时浪形不跳变，也没有可到达的接缝或边缘。
- CPU 与 GPU 共用多向弯曲行波公式，顶点着色器在未位移的世界 XZ 上真实改变 `VERTEX.y`，因此波格按整格跟随、涟漪与接触点落在同一世界坐标。片元着色器再把八组不同波长与方向的风纹斜率叠加到大浪法线上，驱动 `specular_schlick_ggx`、GGX 太阳高光、天空反射与菲涅耳，而不是在屏幕上画固定高光贴图。受光部分由 `ALBEDO = color * light_gain` 驱动，可接收主光与阴影；`roughness=0.22`、`glint_strength=2.4`、`sky_reflection_strength=0.82`，噪声只轻微调节透明度与明暗（`color_variation=0.04`），不再用云团状噪声或规则斜纹主导水色。
- 船体按实测轮廓（半长 `1.421m`、半宽 `0.567m`）在四个世界空间采样点取波高、法线和船首波，驱动浮力、俯仰与横摇；船首拱浪和扩散波同时进入 CPU 浮体采样与 GPU 顶点位移，浮体运动锁在水面高度平面，船模单独随浪上下。
- `scripts/ocean_foam_trail.gd` 与 `shaders/ocean_foam.gdshader` 生成左右尾舷的两条连续曲线：船每前进 `0.055m` 同帧各发一枚首尾衔接的细长水纹四边形，使用真实船速、船体宽度、横向漂移和世界浪高；每枚随年龄拉长、展宽、逐渐变细并淡出。此外每两枚在同一点向船尾中线补一小片极短的白沫，出生时细密发白，离开尾板后逐渐拉开成含青色薄晕的碎泡；它使用同一世界波面采样与独立颜色分支，不占用尾线配额、不生成圆点水花或分叉丝群。左右起点分别位于自身尾舷，横向漂移与起点使用同一舷侧符号，两条水纹向外后方展开而不会从对侧起步或交叉。着色器用世界空间噪声侵蚀出较实的白芯和半透明青蓝肩部，不使用旧粒子数组或整屏后处理。
- `scripts/ocean_contact_fx.gd` 让水与障碍物接触：对穿过水线的真实静态碰撞轮廓采样岸线泡沫，浪峰到达时白沫沿法线涌起并抛射水滴；航行船首左右两侧也按真实速度溅起水花，船尾中线与左右尾浪再少量复用同种白色飞沫颗粒，船体滑行碰撞会额外生成扩散涟漪和飞沫。泡沫池 `448`、水滴池 `224`，水滴受重力与阻力运动并落回同一波面，不使用照片贴图。
- `scripts/ocean_reflection.gd` 以低分辨率伴随平面反射真实渲染场景与船体到独立视口；主水面以 `reflection_strength=0.85`、`reflection_distortion=0.014` 叠加镜像，倒影随浪面法线扰动。水面与沙床是两层独立几何：表层透明度由实际水深与场变化决定，浅水 `clarity_shallow=0.19`、深水 `clarity_deep=0.62`，结合起伏沙床、噪声焦散可看到下方暖色遗迹与建筑基座。外墙关闭了水面里重复烘焙的固定相机雾，改由实际相机驱动的体外大气统一遮罩。右下角面板实时调色。
- 波浪是连续的，但点击与碰撞仍是局域响应：它们共用 12 槽波纹池，波包实际改变水面高度、法线和浮体状态，不会把整片海变成规则同心圆。

### 性能实测

- 岛体碰撞不依赖启动时给全部渲染三角形建 BVH；`assets/mystic_island_coarse_collision.res` 保存离线空间聚类后的低模凹面，船体采用 32 点烘焙凸包，粗壳仍能真实挡停船只并允许绕岛行驶。
- `scripts/water_performance_test.gd -- --no-vsync` 在这台机器的真实 OpenGL 渲染中、1280×720 输出窗口连续复测三组、每组取运行后的 160 帧：平均 `8.33 / 8.60 / 8.33 ms`，P95 `8.80 / 10.49 / 8.92 ms`，最慢 `17.20 / 14.48 / 10.79 ms`，每组 `0/160` 帧超过 `33.4 ms`，平均 `116.3–120.0 FPS`。项目将帧率上限设为 120，因此该结果证明没有持续掉帧或长卡顿，不等同于放开上限后的峰值。
- 加入接触水花后的 A/B 定位发现：最初每帧同步更新全部 448 个岸线站点，会把稳态平均拖到 `13.97 ms`、P95 `19.36 ms`；临时停用接触更新则为 `8.33 / 8.72 ms`。现在岸线更新分成 4 片轮流提交、每站只做一次波高采样，启动碰撞扫描按每帧 `1.8 ms` 预算摊到前几帧，稳态恢复到上表。首帧还包含引擎字体与管线初始化，不能用它代替稳态帧间隔。

## 晨雾圣堂（场景 B）

从秘境之海出生点向左侧传送门驶去，靠近后按 `F` 会播放共享像素溶解过渡（`scripts/scene_travel.gd` 自动加载），抵达后小船出现在圣堂东南侧的开阔水面，船头朝向遗址；在晨雾圣堂驶近玫瑰金色潮汐漩涡并按 `F`，会从秘境之海的传送门外侧重新出现，船头朝向海岛。

- **建筑与岛屿**：保留 `church_ruins_pixel.glb` 的哥特立面、两侧树木、天使雕像、五只水母与五丛海藻，最近邻采样与统一低饱和紫灰石材，暖色晨光从正面勾勒。
- **晨雾玫瑰窗**：在立面圆窗的真实位置叠加程序化花瓣玻璃（`shaders/rose_window.gdshader`）：12 瓣外圈玫瑰/珊瑚/琥珀/紫红、8 瓣内圈金橙/珊瑚、蜂蜜色花心与 24 颗明暗交替的窗沿光珠；背后的阶梯状加法光晕（`shaders/rose_window_halo.gdshader`）把暖光洒在石框上，`RoseWindowGlow` 点光与漂浮尘埃共同表现晨光。
- **破晓之海**：半透明连续水面以冷青表层、蓝绿透明体积和可透视的沙床地基形成层次，几何位移与风纹法线共同产生日出高光、倒影与阴影；随浪传播的明暗、程序化焦散、船体浮沉与两道清透尾浪实时响应。外墙和圣堂在共用大气雾时保留各自的水色与反射参数。
- **会呼吸的圣堂**：五只水母以薄荷青/淡紫半透明材质缓慢浮沉、张合并转向；海藻通过 `shaders/swaying_seaweed.gdshader` 从根部到叶尖摆动；暖色与冷青色像素薄雾、浪花短线和圣堂基座涟漪共同构成清晨潮汐。
- **潮汐归途**：玫瑰金螺旋漩涡 `TideGatePortal` 位于圣堂右侧水面，配合环状像素涟漪、环绕的余烬像素和粉色点光；小船可实际驾驶穿过触发范围，返回秘境之海。
- **共用驾船手感**：同一套 `boat_controller.gd` 凸包碰撞与 `orbit_camera.gd` 环绕相机；圣堂与主场景共用无界解析海面与跟随相机，不设椭圆或水盘边界；9 个实体部件生成静态碰撞，抵达泊位位于无碰撞的开阔水面。完全停船且无输入时跳过物理移动，避免无意义的 `move_and_slide`。

## 遗迹外墙（可驾驶的雾海场景）

第三场景不再只是静态模型研究：可用 `WASD` / 方向键驾驶同一艘像素帆船，前进、后退、转向、凸包碰撞、随世界波峰浮沉、俯仰、横摇、船边飞沫及两道尾浪全部生效。遗迹与台阶由小型圆柱浅滩碰撞保护，其余整片无界海面均可航行。底部提示同步显示驾船、`Q/E` 旋转和滚轮缩放。

- `scripts/exterior_fog.gd` 配合 `shaders/exterior_height_fog.gdshader`、`shaders/exterior_light_scatter.gdshader` 构成深度感知的连续雾。相机固定正交，脚本每帧传真实 `camera_origin/right/up/forward/half extents/near/far`；shader 把反向深度线性化为 `mix(far, near, raw_depth)`，从近平面沿平行射线解析积分高度密度，只算水面以上空气柱，RGB 分通道消光、暗部染色，上限 `maximum_opacity=0.72`，默认密度 `0.10`、落差 `0.55`、最大路径 `62m`。不使用拍照贴图或雾气平面片，旋转只改变真实射线而不再改坏相机矩阵。
- 暖金边光来自对深度缓冲的 12 次定向采样，受建筑遮挡形成放射状体积阴影；程序化微尘与缓慢漂移的光帘再将其分成柔和光柱。加性光柱与水雾使用同一相机与水体/不透明体终点，水下遗迹不会被当露天空气照亮；水面海床不写深度，因此大气也不会把海水误认作被遮挡的实体。旧的三片 Orthographic billboard 雾袋与错误逆矩阵重建已删除。
- **全海面潮汐水体**：`shaders/exterior_full_sea.gdshader` 与 `scripts/church_exterior.gd` 将原先只覆盖模型周围的局部浅水换成无界水体，整张 `640×360` 视口的底色都是连续海面。可见浪形不再由正弦叠浪绘制，而由 128×128 无缝随机噪波图 `assets/church_exterior/tide_noise_map.png` 控制：R/G/B 通道分别是独立播种的宽带、中频涌浪与细浪随机场，以不同方向与速度滚动采样，再与共享物理波面的高度轻微耦合，在 `pixel_cells = 9.0` 的像素网格上分成深青、靛蓝、湖蓝、浅青到白沫。贴图由 `tools/generate_exterior_tide_noise.py` 可重复生成；粒子浮力仍使用 `ocean_water.gd` 的共享波场。高光覆盖已经收低：`foam_amount` 默认 `0.32`、`sparkle_amount` 默认 `0.055`，只有浪场与细浪噪波同时越过高阈值才出现白沫，十字闪光改为更柔和的青白色且数量大幅减少。漂浮的浅深水色块仍由右下角色板实时驱动，转向、缩放和全图航行时不会露出旧水盘边界；飞溅与船尾白浪继续抬升对应位置的浪色，标题与底部键位提示的墨色底板则在亮浪上保持可读。
- **有体积的加深潮汐与真实半透明**：`shaders/exterior_tide_volume.gdshader`、`scripts/exterior_tide_volume.gd` 在原有无界着色海面之上围出一座有底的椭圆潮汐水体，不再用一张平面贴图伪造水深。共享水位由 `1.10` 抬到 `y = 1.72`，水体底面降到 `y = -1.68`，总厚度 `3.40`（约抬升 `0.62`、向下延伸 `1.68`）；范围以 `(-0.40, 0)` 为中心、长轴半径 `10`、短轴半径 `8.2`。顶面仍是像素阶梯的深青／湖蓝／浅青浪纹，沿用周围海面的噪波、调色板和物理涌浪高度，外缘用随角度起伏的亮色浪脊收口，不引入规则同心圆。水体启用真实 Alpha 混合：顶面基础不透明度 `0.52`、亮浪抬到最高 `0.88`；剖切侧壁的层色由水线亮缘的 `0.90` 降到中间海蓝阶的 `0.61`，深底为 `0.64–0.73`，仍能透出下方地基。从水线向下的 `7` 档青蓝阶梯、漂移的水下光带与倾斜明暗柱，把切面一直画到封闭的深靛底缘。渲染顺序改为无界海面（`10`）→水下金砂地基（`11`）→半透明潮汐体（`13`），因此地基是透过抬高水面和剖切水层**真实可见**，而非烘焙进海面颜色；船体浮力采样与高度雾的水面基准同步到新水位，相机跟随点的注视高度下调到 `y = 2.35`，在默认跟随船位时也能完整看到加深水体的底缘。顶面浪纹、侧壁层阶与漂移光带共用海面时间，右下角浅水／深水色板同时驱动原海面、潮汐体和船浪。

## 海底神庙（场景 C）

原始 `scene_c.glb` 的海神雕像、三叉戟、祭坛、灯盏、植物和碎石共 21 个部件全部保留。Blender 管线将 994,464 顶点 / 1,455,566 三角形优化为 17,632 顶点 / 35,261 三角形；主雕像与祭坛使用 256px 限色贴图，其余部件使用 128/96/64px 贴图，统一为 64 色深海石材、青绿、金色系。运行时使用原生 640×360 视口、轻微漂浮微粒和 Q/E 环绕相机，不生成小船或碰撞驾驶逻辑。

- **淹没神庙的全海面**：`shaders/undersea_full_sea.gdshader` 将原来的浅暗水盘换成一座闭合的潮汐水体，水面抬到 `y = 2.02`，横跨整个椭圆基座；海神肩部及以下、祭坛与底层殿宇全部浸在透光水色里，三叉戟只留叉头和一截短杆、王冠尖与高处灯塔露出水面。水面以环礁式深青→湖蓝→浅青阶梯水色、块状涌浪、稀疏白沫与十字碎光铺满，并用三叉戟入水处的起伏白沫环、王冠周围的青绿浅滩光晕和一圈连续的亮色浪缘标出水面位置。
- **通透水体与切面**：水面读取已绘制的场景，以冷色吸收罩住石像而非盖成不透明色块，因此仍能透过水色辨认沉没建筑；侧壁是一整段封闭的水柱剖面，从发亮水线、阶梯浪带和下潜焦散一路过渡到深靛底部。所有波纹、浮光和相机漂移以 6 秒无缝循环，截图/GIF 预览使用相同原生视口。

- `assets/undersea_temple/undersea_temple_pixel.glb`：独立低模 GLB。
- `source/undersea_temple_pixel.blend`：可编辑 Blender 源文件。
- `tools/optimize_undersea_temple.py`：可重复执行的减面、清面、限色和导出管线。
- `scenes/undersea_temple.tscn`、`scripts/undersea_temple.gd`、`shaders/undersea_full_sea.gdshader`：第四场景及独立灯光、全海面潮汐水体、动画与 UI。
- `scripts/undersea_temple_smoke_test.gd`：网格、贴图、三角形预算、全海面材质与水位、三叉戟出入水、相机与四按钮回归。

## 晴夏环礁（第五场景 · 低模像素观景）

原创热带泻湖立体插画，入口 `scenes/atoll.tscn`，无小船/碰撞驾驶，重点是可环绕观看的清晰轮廓、限色贴图与逐像素手绘感海面。**按约束不含任何动物**：参考图中的海鸥、螃蟹、海龟、海星与鱼均未建模或绘制，场景只有岩石、苔帽、棕榈/灌木/花瓣、水面与剖面基座。全池海水是同一张连续、水平、无孔洞的极坐标网格，岸石只与其相交而不分割水面。右上角第五个按钮 `晴夏环礁` 可直接进入；`Q / E` 或 `← / →` 对称环绕（±24°），滚轮在 `22°..34°` FOV 间平滑缩放。

- **造型**：层叠收分的主峰覆以饱满苔帽草甸，正面拱洞真实贯通；前后礁石、翼状扶壁、两株分节棕榈、林下灌木与珊瑚/白花点围绕水面布置；浅盘沙质剖面侧壁呈暖砂→奶白→玉色→水蓝切面层。全部由 `tools/build_sunlit_atoll.py` 在 Blender bmesh 中参数化生成，源文件 `source/sunlit_atoll_pixel.blend`。
- **预算与审计**：68 个命名网格实例、5,170 顶点、**7,642 三角**（约 12,000 预算的 63.7%）；6 张最近邻限色贴图（128²/64×128）+ 4 个纯色花瓣、花心、椰果材质。生成器实测水面为 1 个连通分量、265 顶点、484 三角、欧拉示性数 1、0 孔洞、唯一 44 边外缘；机器可读审计见 [docs/sunlit_atoll_audit.json](docs/sunlit_atoll_audit.json)（与 `tools_out/sunlit_atoll_audit.json` 同步），设计说明见 [docs/SUNLIT_ATOLL.md](docs/SUNLIT_ATOLL.md)。
- **海与风**：`shaders/atoll_sea.gdshader` 在真实几何水面上生成青绿→孔雀蓝→深青阶梯水色、白沫岸线、浅水过渡带与碎光高光；拱洞内独立检索为受庇护的深蓝绿四阶闪色内湖，不出现外海白沫。31 片棕榈叶/林下叶按整数倍频谐波摆动，6 秒无缝循环；海面与叶片共用同一周期时钟，无随机抖动或全屏后处理。
- **构图与 HUD**：基础透视机位为五按钮栏（右上）与操作提示（左下）预留空间，640×360 原生画面基座与最高叶尖均不裁切。左上暖金标题牌 `晴夏环礁 / SUNLIT ATOLL / PIXEL DIORAMA`，左下 `Q / E 环绕视角 · 滚轮缩放`。
- **预览**：`render/atoll_preview.gif`（72 帧、640×360、共享无抖动调色板、约 80 ms/帧、无限循环）、`render/atoll_preview.png`（1280×720 最近邻海报）、`render/atoll_native.png`（640×360 原生静帧）。中间帧位于 `render/atoll_frames/`，真实窗口切换截图位于 `render/scene_switch_ui/atoll.png`。
- **实现/验收细节**：见 [晴夏环礁设计、管线与测试报告](docs/SUNLIT_ATOLL.md)。

## 像素化管线

1. Blender 导入原始 `environment.glb` 和 `boat.glb`。
2. 先焊接 glTF 在 UV/法线接缝处拆开的重复顶点，再按部件 Decimate，从 674811 顶点降为 34333 顶点。
3. 清除重复面、退化面和松散顶点；封闭海岛的意外开放边界，保留船舱开口，重新计算法线并保留必要硬边。
4. 贴图降为 128/96/64 像素，映射到统一的 48 色调色板，并用邻域众数滤波去掉孤立杂点。
5. 导出独立 GLB，并保留可编辑的 Blender 源文件。
6. Godot 使用最近邻+mipmap、640×360（16:9）内部视口和整数倍放大，增加低面数切面水座、像素水纹、传送门和船体动画；小场景使用单级短距离阴影，不使用反向壳描边。
7. 传送门根据 `tripo_part_1` 的实际包围盒对齐：门洞位于 YZ 平面，核心绕 Y 旋转 90°，宽度和高度按门洞尺寸计算。

没有全屏噪点、随机颗粒或高成本后处理。

## 关键文件

- `tools/optimize_mystic_island.py`：Blender 减面、限色贴图、GLB/Blend 导出。
- `source/mystic_island_pixel.blend`：可继续编辑的 Blender 场景，该目录被 Godot 忽略。
- `assets/mystic_island_pixel.glb`：12 个海岛网格。
- `assets/mystic_boat_pixel.glb`：船体和帆 2 个网格。
- `scripts/mystic_island.gd`：45° 正交构图、模型、灯光和动画。
- `scripts/boat_controller.gd`：WASD/方向键船体控制、凸包碰撞与无限水域航行。
- `scripts/orbit_camera.gd`：Q/E 平滑环绕与滚轮缩放相机。
- `scripts/water_color_controls.gd`：三个水面场景共用的实时浅水/深色调色面板。
- `scripts/ocean_water.gd`、`shaders/ocean_surface.gdshader`、`shaders/ocean_seabed.gdshader`：无界解析波场、世界锚定波格、真实几何位移、八向风纹法线、PBR GGX 高光、天空与平面反射、浅深水混合、起伏沙床、12 槽交互波和四点浮力采样。
- `scripts/ocean_reflection.gd`：随船的低分辨率真实场景平面反射与坡度/菲涅耳调制。
- `scripts/ocean_foam_trail.gd`、`shaders/ocean_foam.gdshader`：左右尾舷各一条连续曲线尾浪、真实船速/漂移驱动、世界浪高跟随、白芯与半透明青肩的程序化侵蚀，以及贴着尾板中线渐散成碎泡的一小片白沫。
- `scripts/ocean_contact_fx.gd`、`shaders/ocean_shore_foam.gdshader`、`shaders/ocean_spray.gdshader`：静态碰撞轮廓的浪涌岸线沫、船首与滑行碰撞水花、有重力和落水检测的飞沫池；分帧扫描、分片更新。
- `shaders/pixel_portal.gdshader`：传送门色带与螺旋。
- `scripts/island_smoke_test.gd`：模型、船控制与真实碰撞、Q/E 相机、传送门和动画回归验证。
- `scripts/ocean_smoke_test.gd`：完整取景波格、GPU 顶点位移与真实材质、世界锚定重定位零误差、多点高度/法线动画、浪峰明暗、成对双道尾浪与船尾中线白沫配额/着色器分支断言、接触岸线/船首飞沫和独立交互高度验证。
- `scripts/p0_regression_test.gd`：验证编辑器相机/船脚本为 `@tool`、船体采样尺寸与尾浪位置、世界波场在跨格后不变、远距离涟漪保留世界圆心、雾与光柱显式相机参数在 8 个方位持续正确、海面→半透明潮汐体→水下地基的渲染顺序、加深水体的厚度与 Alpha，以及影子可调节的自发光/受光比例。
- `scripts/water_performance_test.gd`：真实渲染帧间隔、P95 与慢帧统计。
- `scripts/island_preview.gd`：无损 PNG 帧捕获。
- `tools/export_mystic_preview.py`：无抖动共享调色板 GIF 导出。
- `assets/church_ruins_pixel.glb`：晨雾圣堂遗址的减面限色模型（19 个网格，由 `tools/optimize_church_ruins.py` 生成）。
- `scenes/church.tscn`、`scripts/church_diorama.gd`：晨雾圣堂主场景与全部布景/动画/交互逻辑。
- `shaders/rose_window.gdshader`、`shaders/rose_window_halo.gdshader`、`shaders/tide_gate.gdshader`、`shaders/morning_mist.gdshader`、`shaders/swaying_seaweed.gdshader`：圣堂专属着色器；水面使用上述共用连续海浪。
- `scripts/scene_travel.gd`、`shaders/pixel_travel.gdshader`：双向传送门自动加载、抵达泊位交接与像素溶解过渡。
- `scripts/scene_switcher.gd`：五个场景共用的右上角点击切换栏、当前项高亮与转场锁定；`scripts/scene_travel.gd` 同步注册 `atoll` 入口，晴夏环礁为纯观景非驾驶目的地。
- `scripts/scene_switch_ui_smoke_test.gd`：真实 GUI 鼠标事件依次点击圣堂、外墙、神庙、晴夏环礁、海岛并验证目标场景、外墙船只与雾气实例、环礁 GLB/HUD 以及五按钮状态。
- `scenes/atoll.tscn`、`scripts/atoll_diorama.gd`、`shaders/atoll_sea.gdshader`：第五场景晴夏环礁的运行时环境、材质、海面、6 秒海风循环、Q/E+滚轮透视相机与 HUD；`scripts/atoll_smoke_test.gd` 为其专项功能回归。
- `tools/build_sunlit_atoll.py`、`tools/generate_atoll_textures.py`、`source/sunlit_atoll_pixel.blend`、`assets/sunlit_atoll/`：原创环礁的 Blender bmesh 参数化建模/导出、64 色贴图生成、可编辑源与运行时资产。
- `scripts/atoll_preview.gd`、`scenes/atoll_preview.tscn`、`tools/export_atoll_preview.py`：环礁无损帧捕获、固定周期采样、共享调色板无抖动 GIF 与海报导出；详细统计见 [docs/SUNLIT_ATOLL.md](docs/SUNLIT_ATOLL.md)。
- `scenes/church_exterior.tscn`、`scripts/church_exterior.gd`：独立可驾驶的遗迹外墙雾海场景；`scripts/church_exterior_smoke_test.gd` 验证模型统计、Q/E、WASD 驾驶、船体在新水位浸浮、雾气挂载、加深潮汐体的 `3.40` 厚度与半透明材质。
- `scripts/chapel_smoke_test.gd`：圣堂结构、动态元素、提示、Q/E 相机与真实雕像网格碰撞回归验证。
- `scripts/travel_smoke_test.gd`：真实按键驾驶 + 传送门往返端到端验证。
- `scripts/church_preview.gd`、`scenes/church_preview.tscn`、`tools/export_church_preview.py`：晨雾圣堂预览帧捕获与无抖动 GIF 导出。
- `docs/REBUILD_REPORT.md`：场景 B 的人工可读重建审计报告（基线统计、逐部件减面表、贴图/GLB 验证、实现说明与回归证据）；机器可读数据见 `tools_out/church_source_audit.json` 与 `tools_out/church_optimization_report.json`，优化前诊断图见 `tools_out/before/`。

## 重新生成资产

```powershell
& 'D:\software\Blender\blender.exe' -b --python 'D:\AI\Project\godotGame\tools\optimize_mystic_island.py'
& 'D:\software\Blender\blender.exe' -b -t 8 --python-exit-code 1 --python 'D:\AI\Project\godotGame\tools\optimize_undersea_temple.py'
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --headless --path 'D:\AI\Project\godotGame' --editor --import --quit
```

## 渲染预览

```powershell
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe' --path 'D:\AI\Project\godotGame' --audio-driver Dummy --fixed-fps 12 'res://scenes/island_preview.tscn'
& 'C:\Users\Administrator\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe' 'D:\AI\Project\godotGame\tools\export_mystic_preview.py'
```

输出：`render/mystic_island_preview.gif`、`render/mystic_island_preview.png` 和原生 480×360 的 `render/mystic_island_native.png`。

晨雾圣堂预览：

```powershell
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --path 'D:\AI\Project\godotGame' --resolution 480x360 'res://scenes/church_preview.tscn'
& 'C:\Users\Administrator\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe' 'D:\AI\Project\godotGame\tools\export_church_preview.py'
```

输出：`render/dawn_chapel_preview.gif`（72 帧，共享 128 色调色板、无抖动）、`render/dawn_chapel_preview.png`（960×720 最近邻放大）和原生 480×360 的 `render/dawn_chapel_native.png`。

海底神庙预览：

```powershell
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --path 'D:\AI\Project\godotGame' --audio-driver Dummy --rendering-method gl_compatibility --fixed-fps 12 'res://scenes/undersea_temple_preview.tscn'
& 'C:\Users\Administrator\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe' 'D:\AI\Project\godotGame\tools\package_undersea_temple.py'
```

输出：`render/undersea_temple_preview.gif`（640×360、72 帧、6 秒循环）、`render/undersea_temple_preview.png`（1280×720 最近邻放大）、`render/undersea_temple_native.png`（640×360）和 `render/undersea_temple_comparison.png`（1280×398）。完整优化数据与命令见 [海底神庙优化报告](docs/undersea_temple_optimization.md)。

晴夏环礁预览（720p 窗口中直接渲染 72 帧原生环路，再离线合成 GIF）：

```powershell
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --path 'D:\AI\Project\godotGame' 'res://scenes/atoll_preview.tscn' -- --frames=72
& 'C:\Users\Administrator\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe' 'D:\AI\Project\godotGame\tools\export_atoll_preview.py'
```

输出 `render/atoll_preview.gif`（640×360、72 帧、共享调色板、无抖动、80 ms/帧、无限循环）、`render/atoll_preview.png`（1280×720 最近邻放大）与 `render/atoll_native.png`。重新生成资产可依次运行 `tools/generate_atoll_textures.py`、`blender.exe -b -t 8 --python-exit-code 1 --python tools/build_sunlit_atoll.py`，再执行上面的 `--editor --import --quit` 导入；完整说明见 [晴夏环礁报告](docs/SUNLIT_ATOLL.md)。

## 验证

```powershell
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --headless --path 'D:\AI\Project\godotGame' --script 'res://scripts/island_smoke_test.gd'
```

验证覆盖：12 个海岛静态碰撞体、船体凸包、测试墙阻挡、真实海岛碰撞、船前进、16:9 原生视口、船体朝向、扩大后的开放水域边界、视觉浮动、Q/E 相机旋转、滚轮缩放、实时调色、三维船浪、点击波纹，以及传送门平面和高度。

水面专项回归（无需窗口）：

```powershell
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --headless --path 'D:\AI\Project\godotGame' --script 'res://scripts/ocean_smoke_test.gd'
```

该项检查波格连续性与世界锚定、GPU 顶点位移及 PBR/反射/浪峰光照、航行浮体、32 点凸包航行、点击波源、程序化沙床、左右成对且数量匹配的两条尾浪、364 个岸线接触站点、船首飞沫与冲击波纹。实际 OpenGL 运行则单独使用 `scripts/water_performance_test.gd` 采样，不只依赖无头环境的脚本断言。

晨雾圣堂与双向传送门：

```powershell
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --headless --path 'D:\AI\Project\godotGame' --script 'res://scripts/chapel_smoke_test.gd'
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --headless --path 'D:\AI\Project\godotGame' --script 'res://scripts/travel_smoke_test.gd'
```

验证覆盖：圣堂 19 个网格、9 个静态碰撞体、玫瑰窗/光晕/漩涡着色器、三盏氛围灯、5 只水母、6 片薄雾、36 粒尘埃与余烬、提示显隐、视觉浮动、船头朝向、扩大后的水域限位、Q/E 相机；以及持续按住 `W` 驾驶真实 `CharacterBody3D` 撞向导入的天使雕像网格，确认 `Collision_AngelStatue` 连续 53 个物理帧产生滑移接触，船体沿雕像侧面偏转而不是穿透（`collision_first_hit=50`、`collision_travel=8.563`）；以及仅用 `W/A/D` 从海岛出生点驶入传送门触发区、按 `F` 溶解切到圣堂并应用抵达泊位、再从圣堂泊位实际驾驶到潮汐漩涡、按 `F` 返回海岛并应用返程泊位，确认过渡遮罩与抵达姿态均被正确消费。

海底神庙、晴夏环礁与五场景 UI 点击回归：

```powershell
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --path 'D:\AI\Project\godotGame' --audio-driver Dummy --rendering-method gl_compatibility --script 'res://scripts/scene_switch_ui_smoke_test.gd'
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --path 'D:\AI\Project\godotGame' --audio-driver Dummy --rendering-method gl_compatibility --script 'res://scripts/undersea_temple_smoke_test.gd'
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --headless --path 'D:\AI\Project\godotGame' --script 'res://scripts/atoll_smoke_test.gd'
```

测试发送真实鼠标移动、按下和释放事件，完成 `秘境之海 → 晨雾圣堂 → 遗迹外墙 → 海底神庙 → 晴夏环礁 → 秘境之海`，并检查当前项高亮、转场锁定、遮罩退出、三座驾驶场景的小船控制器与雾气、神庙与环礁两座观景场景不生成小船。五个实际画面保存在 `render/scene_switch_ui/`，其中外墙最新画面为 `render/exterior_golden_mist.png`。神庙单独测试还检查 21 个网格、35,261 三角形、材质完整、贴图不超过 256px、Q/E 旋转和按钮状态；环礁专项测试检查 68 个网格/7,642 三角、10 项基础材质与海面着色器、单 surface 484 三角的水平完整水面、68 节点名称中无动物/船/触手、31 叶无缝摆动、5 个目的地按钮、Q/E 实际环绕限位及滚轮 FOV 缓动。
