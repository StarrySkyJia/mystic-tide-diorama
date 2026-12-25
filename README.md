# Mystic Tide — 45° 像素立体场景：七座独立微缩景观

以 `D:\AI\Project\workSpace\mystic-sea` 的海岛、遗迹传送门、触手和小船为模型来源。当前版本包含三座可驾驶场景——**秘境之海**、**晨雾圣堂**、**遗迹外墙**——以及独立的**海底神庙**低模场景、原创的**晴夏环礁**低模像素观景场景、搭载蓝调时刻光影模块的**圣诞村落**观景场景，和可自由环绕、划雪、堆叠礼物并播放原创圣诞配乐的**雪夜·炉火小栈**。右上角 UI 可在七者之间直接切换，海岛与圣堂也保留小船传送门往返；不包含药水店或店铺交互。默认像素视口为 **640 × 360（16:9）**，以 1280 × 720 窗口显示；可用全场景像素开关改为窗口原生分辨率。

跨场景复用时，阅读 [低模像素场景改造方法论与操作手册](PIXEL_SCENE_REBUILD_GUIDE.md)，其中包含参数表、验收清单和可交给其他模式执行的任务模板。

## 打开

使用 Godot 4.7.2 打开本目录，主场景为 `scenes/main.tscn`（秘境之海）。按 F5 运行；场景脚本带 `@tool`，编辑器视口也能生成预览。如果从旧场景切换，使用“场景 → 重新加载已保存的场景”。也可以直接运行 `scenes/church.tscn`、`scenes/church_exterior.tscn`、`scenes/undersea_temple.tscn`、`scenes/atoll.tscn` 或 `scenes/christmas_village.tscn`。

## 操作

- `W / S` 或 `↑ / ↓`：船前进、后退。
- `A / D` 或 `← / →`：船转向，倒车时转向方向会相应反转。
- `Q / E`：平滑环绕旋转场景视角，不改变物理世界和船的控制参考系。
- 鼠标滚轮：平滑放大、缩小场景；GUI 控件会优先处理自己的滚轮事件。
- 右下角 `水色` 面板：分别点击浅水、深水色块，实时调整表面、水层和船浪的颜色。
- 右上角 `秘境之海 / 晨雾圣堂 / 遗迹外墙 / 海底神庙 / 晴夏环礁 / 圣诞村落 / 雪夜小栈`：鼠标点击直接切换；当前场景高亮，像素转场期间按钮锁定，避免重复进入。晴夏环礁、圣诞村落与雪夜小栈为纯观景微缩（无小船驾驶），`WASD` 驾船仅适用于三个可驾驶场景。雪夜小栈支持左键在空白处拖拽进行不限圈数水平环绕和 12°–85° 俯仰、右键平移、滚轮缩放，`V` 复位视角，`空格` 暂停/恢复飘雪，`R` 复位道具；`B` 折叠天光台、`Tab` 折叠场景栏、`H` 隐藏/恢复界面。`Shift + 左键` 划过前景厚雪会划出凹陷小路，松手约 0.5 秒后雪面回弹填平；左键点住礼物可拿起，松开让它 Q 弹落下，整个完整地台均可放置（实体会自动避让）；点击雪人会让它跳起、压扁晃动；点击结雪树冠会微微弹性摇晃并抖落积雪。
- 右上角 `像素 开 / 像素 关` 或 `P`：切换全场景显示模式。开启时使用 640×360 内部视口、最近邻放大并关闭 MSAA；关闭时保持原有 UI 布局，以当前窗口的原生分辨率渲染 3D、启用 2× MSAA 和线性 CanvasItem 过滤。选择由自动加载的 `PixelMode` 持有，七座场景往返后仍保持；转场期间暂时锁定。关闭只移除低分辨率放大和几何硬边，不会把低模限色贴图替换成高清素材。
- `F` 或 `Enter`：当小船驶入传送门的提示范围、屏幕右下角出现交互提示时，穿过传送门。
- 鼠标左键点击开阔水面：在点击位置生成一圈扩散、衰减的涟漪。
- 船体使用 32 点凸包碰撞，海岛的 12 个网格使用离线烘焙的低模凹面静态碰撞；船头朝向前进方向，船尾尾迹自然拖在后侧。海面在四个方向上都没有可驾驶边界，相机会柔和跟随小船，可驶往任意远的海域。

## 连续几何起伏、PBR 光照、层次水深与双道尾浪

- 参考《小猫与海》的船体浮沉、船边碎浪与拖尾表现，三个水面场景共用 `scripts/ocean_water.gd`、`shaders/ocean_surface.gdshader`、`shaders/ocean_seabed.gdshader`、`shaders/ocean_foam.gdshader` 以及 `scripts/ocean_contact_fx.gd`、`shaders/ocean_shore_foam.gdshader`、`shaders/ocean_spray.gdshader`。旧径向水盘、纹理位移、屏空间圆形高光、圆点泡沫和旧粒子尾流已删除，没有用静态水面或贴图替代真实海浪。
- 可驾驶域是无界解析波场，不依赖有限水盘。近景只维护一张 `72 × 72`、192×192 格的高密度波格，随船按整格 `0.375` 平移到最近世界格点；格点固定在世界空间，所以移动取景窗口时浪形不跳变，也没有可到达的接缝或边缘。
- CPU 与 GPU 共用多向弯曲行波公式，顶点着色器在未位移的世界 XZ 上真实改变 `VERTEX.y`，因此波格按整格跟随、涟漪与接触点落在同一世界坐标。片元着色器再把八组不同波长与方向的风纹斜率叠加到大浪法线上，驱动 `specular_schlick_ggx`、GGX 太阳高光、天空反射与菲涅耳，而不是在屏幕上画固定高光贴图。受光部分由 `ALBEDO = color * light_gain` 驱动，可接收主光与阴影；`roughness=0.22`、`glint_strength=2.4`、`sky_reflection_strength=0.82`，噪声只轻微调节透明度与明暗（`color_variation=0.04`），不再用云团状噪声或规则斜纹主导水色。
- 船体按实测轮廓（半长 `1.421m`、半宽 `0.567m`）在四个世界空间采样点取波高、法线和船首波，驱动浮力、俯仰与横摇；船首拱浪和扩散波同时进入 CPU 浮体采样与 GPU 顶点位移，浮体运动锁在水面高度平面，船模单独随浪上下。
- `scripts/ocean_foam_trail.gd` 与 `shaders/ocean_foam.gdshader` 生成左右尾舷的两条连续曲线：船每前进 `0.055m` 同帧各发一枚首尾衔接的细长水纹四边形，使用真实船速、船体宽度、横向漂移和世界浪高；每枚随年龄拉长、展宽、逐渐变细并淡出。此外每两枚在同一点向船尾中线补一小片极短的白沫，出生时细密发白，离开尾板后逐渐拉开成含随主水色调制的薄晕的碎泡；它使用同一世界波面采样与独立颜色分支，不占用尾线配额、不生成圆点水花或分叉丝群。左右起点分别位于自身尾舷，横向漂移与起点使用同一舷侧符号，两条水纹向外后方展开而不会从对侧起步或交叉。着色器用世界空间噪声侵蚀出较实的白芯和半透明有色软肩，不使用旧粒子数组或整屏后处理；未指定场景色时默认色值与原来的青蓝／暖白保持一致。
- `scripts/ocean_contact_fx.gd` 让水与障碍物接触：对穿过水线的真实静态碰撞轮廓采样岸线泡沫，浪峰到达时白沫沿法线涌起并抛射水滴；航行船首左右两侧也按真实速度溅起水花，船尾中线与左右尾浪再少量复用同种白色飞沫颗粒，船体滑行碰撞会额外生成扩散涟漪和飞沫。泡沫池 `448`、水滴池 `224`，水滴受重力与阻力运动并落回同一波面，不使用照片贴图。
- `scripts/ocean_reflection.gd` 以低分辨率伴随平面反射真实渲染场景与船体到独立视口；主水面以 `reflection_strength=0.85`、`reflection_distortion=0.014` 叠加镜像，倒影随浪面法线扰动。水面与沙床是两层独立几何：表层透明度由实际水深与场变化决定，浅水 `clarity_shallow=0.19`、深水 `clarity_deep=0.62`，结合起伏沙床、噪声焦散可看到下方暖色遗迹与建筑基座。外墙关闭了水面里重复烘焙的固定相机雾，改由实际相机驱动的体外大气统一遮罩。右下角面板实时调色。
- 波浪是连续的，但点击与碰撞仍是局域响应：它们共用 12 槽波纹池，波包实际改变水面高度、法线和浮体状态，不会把整片海变成规则同心圆。

### 性能实测

- 岛体碰撞不依赖启动时给全部渲染三角形建 BVH；`assets/mystic_island_coarse_collision.res` 保存离线空间聚类后的低模凹面，船体采用 32 点烘焙凸包，粗壳仍能真实挡停船只并允许绕岛行驶。
- `scripts/water_performance_test.gd -- --no-vsync` 在这台机器的真实 OpenGL 渲染中、1280×720 输出窗口连续复测三组、每组取运行后的 160 帧：平均 `8.33 / 8.60 / 8.33 ms`，P95 `8.80 / 10.49 / 8.92 ms`，最慢 `17.20 / 14.48 / 10.79 ms`，每组 `0/160` 帧超过 `33.4 ms`，平均 `116.3–120.0 FPS`。项目将帧率上限设为 120，因此该结果证明没有持续掉帧或长卡顿，不等同于放开上限后的峰值。
- 加入接触水花后的 A/B 定位发现：最初每帧同步更新全部 448 个岸线站点，会把稳态平均拖到 `13.97 ms`、P95 `19.36 ms`；临时停用接触更新则为 `8.33 / 8.72 ms`。现在岸线更新分成 4 片轮流提交、每站只做一次波高采样，启动碰撞扫描按每帧 `1.8 ms` 预算摊到前几帧，稳态恢复到上表。首帧还包含引擎字体与管线初始化，不能用它代替稳态帧间隔。
- 外墙早期原型曾另开实时遗迹掩膜视口并输出整屏白沫叠加层，那份实现已被真实不透明砖石取代。当前场景不再创建额外的 `SubViewport` 或整屏泡沫 pass：地表砖石在海水之前正常写深度、输出受光颜色，无界海面随后统一采样并染色，保留该场景原生的 `640×360` 输出与共享小船物理。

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
- **全海面潮汐水体**：`shaders/exterior_full_sea.gdshader` 与 `scripts/church_exterior.gd` 将原先只覆盖模型周围的局部浅水换成无界水体，整张 `640×360` 视口的底色都是连续海面。可见浪形不再由正弦叠浪绘制，而由 128×128 无缝随机噪波图 `assets/church_exterior/tide_noise_map.png` 控制：R/G/B 通道分别是独立播种的宽带、中频涌浪与细浪随机场，以不同方向与速度滚动采样，再与共享物理波面的高度轻微耦合，在 `pixel_cells = 9.0` 的像素网格上分成深青、靛蓝、湖蓝、浅青到白沫。贴图由 `tools/generate_exterior_tide_noise.py` 可重复生成；粒子浮力仍使用 `ocean_water.gd` 的共享波场。`foam_amount` 默认 `0.32`、`sparkle_amount` 默认 `0.055`；浪峰用连续的 `smoothstep` 从青蓝经海玻璃青过渡到低彩度亮芯，不再硬切到近白平涂。右下角色板通过 `ocean_water.gd` 的 `water_palette_changed(shallow, deep)` 同步驱动外海 `foam_color / glint_color / crest_glow`、尾浪、飞沫与淹没石材；默认色仍逐字节保留手工校准的 `CREST_EDGE #2d9fc0`、`CREST_BODY #56c4d8`、`CREST_LIGHT #9be3dd`（`CREST_LIGHT_GAIN 0.74`），非默认水色则取深色向浅色的 0.58 过渡作浪肩、浅色提亮 0.13 作浪身、与纸白混合 0.52 作浪光。转向、缩放和全图航行时不会露出旧水盘边界；标题与底部键位提示的墨色底板在亮浪上保持可读。
- **无外圈的开放潮汐水体**：外墙直接使用无界海面着色器，整张视口仍是连续海面，不生成抬高水位的椭圆潮汐柱、亮色浪脊外圈或透明剖切侧壁。`scripts/submerged_ruins.gd` 生成完全沉在潮面以下（水位 `1.72`，最高覆石约 `1.05`）的沉没地基、扶壁、地下厅、尖拱窗与倒塌石块；它是正常写深度的前置不透明几何（`render_priority = 0`，早于优先级 `10` 的无界海面），由全海面 pass 的 `screen_texture` 像圣堂立面一样统一穿透染色，而不是叠在海水上的透明壳。`set_sea_palette(shallow, deep)` 随实时浅／深水色整体重染阴影石色、受光高光、接缝、苔藓与焦散：默认保持靛青板岩阴影配暖石灰岩亮边，绿潮转向苔绿石色，珊瑚潮把墙身转成赭玫砖色，并可在改色后恢复默认。共享 `ocean_foam.gdshader`、`ocean_shore_foam.gdshader` 与 `ocean_spray.gdshader` 仍按色板调制船尾、碰撞与飞沫颜色；船体浮力采样和高度雾同步到潮汐水位。旧金橙地基、椭圆亮缘、随相机移动的明暗“水壳”均已移除。
- **真实法线的砖石，而非屏幕描边**：`shaders/submerged_ruins.gdshader` 以 `unshaded, cull_back, depth_draw_opaque` 输出不透明表面。顶点阶段从 `MODEL_MATRIX` 取真实世界法线，片元用面朝向生成连续的世界空间砌层：每层 `0.43`、块宽 `0.92`，上下行错缝并带每层抖动，水平压顶与竖直墙面分别采用不同的板岩铺砌比例；倒角高光、底边阴影、暗湿灰缝、角落崩口、矿色三级变化和颗粒全部由法线方向与砌层坐标计算。暖色矿物高光、冷色板岩阴影随真实面朝向量化分档；越深越暗、上表面结苔，两道世界空间焦散纹在水流时间上缓慢游移。旋转倒下的石块仍按各自模型法线受光，因此从任意环绕角度砖缝、顶面与侧壁都有正确明暗。`scripts/church_exterior.gd` 已删除旧的掩膜相机／视口、逐帧同步和整屏叠加；旧 `shaders/exterior_contact_foam.gdshader` 已删除，不再存在 `RuinWhiteFoam` 或第 `3` 渲染层的遗址壳。
- **真实水线接触白沫**：`scripts/church_exterior_contact_foam.gd` 对导入模型的实际三角形与水位 `y = 1.72` 求交，焊接交点、连接并简化轮廓，再把外墙、两侧树木、雕像和五丛水草的真实水线送入共享 `ocean_contact_fx.gd`。因此外墙也有沿墙面展开的泡沫，不再依赖十个手写圆环，开放网格边界也不会被长距离强行闭合。`ocean_water.gd` 的 `scan_static_shore` 在本场景关闭，避免给仅用于停船的不可见圆柱生成错误外圈；船体碰撞层与驾驶逻辑不变。共享 `ocean_shore_foam.gdshader` 按每点波高、行进中的拍岸相位和浪花池更新泡沫，形成有间隙的柔软水侧花边，而非固定贴片。白沫仍通过 `set_contact_light_palette` 跟随青潮、绿潮和珊瑚潮，材质优先级 `11` 高于潮汐波格 `10`，不改变砖石深度。
- **船底真实碰撞白沫**：`ocean_contact_fx.gd` 现在直接读取小船已有的 `BoatHullConvexCollision` 凸包，求它与平均潮面的真实三角形交线；当前外墙得到 20 个截面顶点、38 个连续泡沫采样点。采样点在船的局部空间保存，每帧随实际位置和转向变换到世界空间，再与岸线共用浪高、拍岸相位、侵蚀白沫和飞沫池；航速提高接触能量，停船后仍随浪轻拍船壳。它不是相机椭圆或固定包围盒，也不新增物理碰撞或改变驾驶手感。停泊与转向近景见 `render/church_exterior_hull_contact.png`、`render/church_exterior_hull_contact_turning.png`。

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
- **构图与 HUD**：基础透视机位为六按钮栏（右上）与操作提示（左下）预留空间，640×360 原生画面基座与最高叶尖均不裁切。左上暖金标题牌 `晴夏环礁 / SUNLIT ATOLL / PIXEL DIORAMA`，左下 `Q / E 环绕视角 · 滚轮缩放`。
- **预览**：`render/atoll_preview.gif`（72 帧、640×360、共享无抖动调色板、约 80 ms/帧、无限循环）、`render/atoll_preview.png`（1280×720 最近邻海报）、`render/atoll_native.png`（640×360 原生静帧）。中间帧位于 `render/atoll_frames/`，真实窗口切换截图位于 `render/scene_switch_ui/atoll.png`。
- **实现/验收细节**：见 [晴夏环礁设计、管线与测试报告](docs/SUNLIT_ATOLL.md)。

## 圣诞村落（第六场景 · 导入模型与蓝调时刻光影）

将用户提供的圣诞村落 3D 模型解压到 `assets/christmas_village/`，保留原始 OBJ、MTL 与 4096×4096 底色贴图；Godot 将其导入为两个几何分块、共 **9,022 个三角面**。`scenes/christmas_village.tscn` 是可直接运行的新场景，`scripts/christmas_village.gd` 挂载导入的网格、修正后的雪景 PBR 材质、光影模块、飘雪、标题与共享场景栏。它只供观景：`Q / E` 或方向键 `← / →` 可不限圈数连续 360° 环绕，按住鼠标左键横向拖动可自由旋转到任意方位，滚轮平滑缩放（29°..44° FOV），不生成小船或驾驶逻辑。

- **可复用光影模块**：`scripts/christmas_lighting_module.gd`（`ChristmasLightingModule`，继承 `Node3D`）在场景中作为一个真实子节点挂载，拥有自己的 `WorldEnvironment`、天空与全部灯光。`shaders/christmas_night_sky.gdshader` 绘制深蓝暮色、星尘与缓慢漂移的青绿／紫蓝极光；正面的手绘极光主视图向四周交叉淡入世界固定的环绕天空，地平线冷光、薄紫雾、第二层环绕极光帘幕与穹顶星点一直铺到模型背面，360° 均有同样完整的天空而不露出空背景。冷银月光 `MoonKey` 是唯一投射阴影的方向光（能量 `0.60`），暖桃色 `FiresideBounce`（`0.13`）与蓝色 `SnowSkyFill`（`0.11`）提供柔和补光，冷蓝环境光仅 `0.26`。
- **暖光与自发光**：五盏真实 `OmniLight3D` 放在导入模型的灯罩、橱窗和树顶星位置：`LaneLanternLight`（`1.08`，唯一开点光阴影）、`CourtyardLanternLight`（`0.90`）、`AtelierWindowSpill`（`0.53`）、`PatisserieWindowSpill`（`0.79`）、`TreeStarLight`（`0.33`）。橱窗与树星的金色发光由 `tools/build_christmas_emissive.py` 从原贴图提取到 `assets/christmas_village/christmas_village_lit.png`，PBR 材质以 `EMISSION_OP_MULTIPLY`、单位能量叠加，未点亮的雪面保持暗部；灯柱、庭院灯与树星另有三个径向渐变、软 Alpha 混合的公告板光晕。模块不修改原始模型文件，运行时以雪景介质材质覆盖导入表面（`metallic=0`、`roughness=0.80`、`specular=0.34`，线性 Mipmap＋各向异性过滤）。
- **单一周期时钟**：`animate_at(t)` 用一个 12 秒整数谐波周期同时驱动灯光呼吸、光晕透明度与天空漂移；`light_energy_by_name()` 可读取实际能量。场景每帧只调用该时钟，`auto_animate` 保持关闭，避免双重推进。真实 OpenGL 专项测试验证同一时刻可复现、灯光与光晕确实变化、12 秒首尾无跳变。
- **实时灯光控制与环绕**：右下角 `灯光` 面板的 `灯光 开 / 灯光 关` 按钮实时切换全部冷、暖灯源、环境光与自发光（关灯后为可辨认的剪影，极光天空、星点和飘雪继续运行）；`亮度` 滑杆可在 `0%..200%` 连续调节灯光总增益，默认 `100%`。按钮悬停时有清晰边框反馈，关灯时滑杆锁定并保留原百分比，重新开灯恢复。光影模块公开 `set_lights_enabled(enabled)`、`toggle_lights()`、`set_brightness(value)`、`get_light_gain()` 与 `lighting_changed(enabled, brightness)` 信号；亮度设置与开关相互独立，关闭期间仍可写入。相机可连续旋转任意圈数，`Q / E`、方向键与鼠标拖动阈值保护和 `FOV 29°..44°` 平滑缩放均不受 UI 拖动干扰。
- **飘雪与构图**：156 片真实三维公告板雪粒由带逐实例颜色的 `MultiMesh` 绘制，分成远、中、近三个深度／速度带，周期内整数圈下落并轻微横摆；冷色雪粒靠近暖灯会被染成淡金。左上标题 `圣诞村落 / CHRISTMAS VILLAGE  /  BLUE HOUR`，左下 `Q / E / 鼠标拖动 360° 环绕 · 滚轮缩放`。右下角为灯光面板，两者互不遮挡；右上共享栏现为七个目的地与像素开关，当前项 `圣诞村落` 高亮并锁定。
- **实机预览与验证**：`render/christmas_village_preview.png`（1280×720 平滑原生实机，含新灯光面板）、`render/christmas_village_native.png`（640×360 像素模式实机）、`render/christmas_lighting_states.png`（100%／50%／200%／关灯四态实机拼图）与 `render/christmas_orbit_views.png`（45°／90°／180°／225° 四向实机拼图，展示背面与侧面仍有完整极光天空）；真实 GUI 点击测试在 `render/scene_switch_ui/village.png` 与 `village_smooth.png` 保存每段截图。`scripts/christmas_village_smoke_test.gd` 在真实 OpenGL 上验证原始资产与导入网格、模块节点、环境、三点布光、五盏暖光、三枚软光晕、乘算自发光、周期闭合、MultiMesh 飘雪、HUD、七目的地栏，以及 Q/E 连续超过 1.2 圈并经过背面、40 步全宽横向拖动请求 360° 且阻尼相机跟随超过 70% 后回到起点、灯光开关与 100%／50%／200%／0% 亮度边界、关灯时的极光／冷色雪与滑杆锁定、重新开灯恢复；`scene_switch_ui_smoke_test.gd` 用真实鼠标事件完成七场景往返并验证新增面板与共享按钮、像素／平滑帧缓冲不冲突。

## 雪夜·炉火小栈（第七场景 · 手动拆分模型与厚雪交互）

- **模型来源与优化**：从 `C:\Users\Administrator\Downloads\手动拆分部件.zip` 读取原始 FBX，原包不改写；Blender 将一个 861 连通分量的源网格按区域/语义拆成雪地地基、静态雪屋、圣诞树、雪人与 11 个礼物，共 15 个运行时物件。先焊接近距离接缝、去重面/退化/游离元素、只补实心道具的小孔、重算法线，再按前景可见贡献逐类 Collapse 减面并三角化；顶点 **28,190 → 20,470（−27.39%）**，三角面 **47,392 → 32,615（−31.18%）**。可编辑工程为 `source/yule_hearth_pixel.blend`，复现脚本为 `tools/optimize_yule_hearth.py`。
- **限色与分件**：4096² 源图集 → 2048²、56 色加权限色 + 3×3 众数去孤立噪点，独立暖窗 emissive 遮罩，最近邻 + Mipmap；运行时所有非树网格共用一套哑光 PBR 材质与两张规范贴图。五个 GLB 分别导出地基、背景建筑、树、雪人与礼物阵列，树和雪人以及每个礼物保留独立枢轴，不导源相机/灯光。完整逐件数据、材质与取舍见 [雪夜小栈优化与交互报告](docs/yule_hearth_optimization.md)。
- **美术、相机与界面修正**：默认 **45°** 俯角可自由调整，左键空白拖拽不限圈数环绕，右键平移、滚轮缩放，`V` 复位；天光台与场景栏可折叠，整个 HUD 可隐藏，不再常驻操作说明。Blender 优化脚本对三块被 FBX 挤成近两层楼高的屋顶积雪壳只压缩高度浮雕至原高度的 25%，保留原投影轮廓/UV/手绘雪纹；前山墙源模型缺面另以封闭局部补片修复，不重算或删改旧网格。飘雪为程序径向透明的圆形三维雪片。
- **极光背景与日月、灯光控制**：`shaders/yule_aurora_sky.gdshader` 用无贴图的解析天穹绘制星点、翡翠—紫罗兰双层极光帘和带月相的月亮，天空仅烘焙紧凑 128 px 辐射图；`scripts/yule_celestial.gd` 把一天 24 小时映射到真实太阳/月亮方向光、窗光与清昼/晨昏曝光。右侧「天光台」可拖时间、开/关自动流转；「窗灯开」「彩灯闪亮」「暖光 40%–200%」独立控制真实暖灯、窗格发光与 36 颗彩灯。三盏窗位 `SpotLight3D` Cookie 仍投影到雪地。树顶金色五角星使用独立常亮 HDR 自发光、可见软光晕和局部暖光，不被彩灯闪烁或窗灯开关影响；彩灯按灯珠独立呼吸闪烁。清昼会降低曝光避免手绘色被洗白，同时保持天穹饱和。
- **树枝积雪与抖雪**：`scripts/yule_tree_dressing.gd` 让 44 片树冠积雪盖随虚拟时间分阈值逐步增厚；点击树冠会释放有限数量的下落雪屑、抖落大部分表面积雪（仅留薄薄一层）并再次缓慢累积，同时树干根部固定、树冠做约 **3.74°** 的轻弹性摆动与 **4.3%** 软压缩回弹。保留原顶点风摆，星与彩球跟随树冠，但树顶星另做姿态/风偏移校正，避免环绕时漂离树梢。
- **可划厚雪、可弹道具与堆叠**：MultiMesh 圆形雪片持续下落，空格/HUD 可暂停。前景 `YuleSnowField` 是 192×180 采样网格的实时粉雪高度场，`Shift + 左键` 划过会实际下陷（实测峰值约 **0.056 m**）、两侧保留浅色雪缘，松手后 **0.50 s** 完全填平。点住礼物可提起并随指针移动，松开左键后重力下落、压扁回弹并衰减；放置范围覆盖完整地台，候选位置会同时避开所有房屋实体。11 个礼物之间具有真实软体碰撞/支撑求解，可搭成稳定的三层堆叠并产生横向碰撞回弹。点雪人仍会跳起、落地压扁晃动并可按 `R` 复位；`V` 复位相机。
- **循环圣诞背景音乐**：`assets/yule_hearth/audio/yule_christmas_medley.wav` 是由 `tools/generate_yule_bgm.py` 原创合成的 **97.000 s** 立体声圣诞串烧：Jingle Bells（132 BPM）→ Silent Night（88 BPM）→ We Wish You a Merry Christmas（160 BPM，完整两遍），主奏为音乐盒/钟琴，配竖琴、低音拨弦、弓弦与雪橇铃。GDScript 以整段 `LOOP_FORWARD` 自动播放，默认 −3 dB，尾音与混响用循环卷积折叠，首尾无静音断层。音乐资产说明见 [音频制作与循环说明](assets/yule_hearth/audio/README.md)。
- **实测**：`scripts/yule_hearth_smoke_test.gd` 当前 **158 项 PASS / failures=0**，退出码 0；覆盖真实鼠标自由环绕/俯仰、滚轮/右键平移、控件折叠与 HUD 隐藏、圆形降雪、划雪/恢复、全地台礼物抓放与三层堆叠/侧碰、雪人弹跳、窗光投影、极光天穹与日月控制、星常亮及可见光晕/36 灯独立闪烁、树积雪/抖雪/弹性、屋顶补片挂载及背景音乐自动播放和跨曲尾循环。最新实机预览见 [最终雪夜小栈](render/yule_hearth/final_yule_hearth.png)；历史预览保留于 `render/yule_hearth/` 与 `tools_out/`。

## 像素化管线

### 全场景显示开关

`scripts/pixel_mode.gd` 在 `project.godot` 中注册为 `PixelMode` 自动加载，六个场景共用的 `scripts/scene_switcher.gd` 只负责按钮与状态显示。像素模式使用 `Window.CONTENT_SCALE_MODE_VIEWPORT`，平滑模式使用 `Window.CONTENT_SCALE_MODE_CANVAS_ITEMS`；两者都保留 640×360 的逻辑 UI 坐标和 `scaling_3d_scale=1.0`。实测 1280×720 窗口下，切换后的真实帧缓冲分别从 **640×360 → 1280×720**，不是仅修改按钮文字或对低分辨率画面再做模糊。窗口缩放时也会重新应用当前模式。

对比图：`render/pixel_mode_comparison.png`；各场景的原生分辨率实机截图保存在 `render/scene_switch_ui/*_smooth.png`。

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
- `scripts/ocean_contact_fx.gd`、`shaders/ocean_shore_foam.gdshader`、`shaders/ocean_spray.gdshader`：静态碰撞轮廓的浪涌岸线沫、真实船体凸包水线的随船白沫、船首与滑行碰撞水花、有重力和落水检测的飞沫池；静态轮廓分帧扫描、分片更新，船体局部截面每帧跟随刚体变换。
- `shaders/pixel_portal.gdshader`：传送门色带与螺旋。
- `scripts/island_smoke_test.gd`：模型、船控制与真实碰撞、Q/E 相机、传送门和动画回归验证。
- `scripts/ocean_smoke_test.gd`：完整取景波格、GPU 顶点位移与真实材质、世界锚定重定位零误差、多点高度/法线动画、浪峰明暗、成对双道尾浪与船尾中线白沫配额/着色器分支断言、接触岸线/船首飞沫和独立交互高度验证。
- `scripts/p0_regression_test.gd`：验证编辑器相机/船脚本为 `@tool`、船体采样尺寸与尾浪位置、世界波场在跨格后不变、远距离涟漪保留世界圆心、雾与光柱显式相机参数在 8 个方位持续正确、外墙切换为封闭潮汐水体且水下倒影/投影阴影装置在线、雾与光柱渲染层级正确，以及水面着色器为无光照像素风格并真实采样反射与投影覆盖图。
- `scripts/water_performance_test.gd`：真实渲染帧间隔、P95 与慢帧统计。
- `scripts/island_preview.gd`：无损 PNG 帧捕获。
- `tools/export_mystic_preview.py`：无抖动共享调色板 GIF 导出。
- `assets/church_ruins_pixel.glb`：晨雾圣堂遗址的减面限色模型（19 个网格，由 `tools/optimize_church_ruins.py` 生成）。
- `scenes/church.tscn`、`scripts/church_diorama.gd`：晨雾圣堂主场景与全部布景/动画/交互逻辑。
- `shaders/rose_window.gdshader`、`shaders/rose_window_halo.gdshader`、`shaders/tide_gate.gdshader`、`shaders/morning_mist.gdshader`、`shaders/swaying_seaweed.gdshader`：圣堂专属着色器；水面使用上述共用连续海浪。
- `scripts/scene_travel.gd`、`shaders/pixel_travel.gdshader`：双向传送门自动加载、抵达泊位交接与像素溶解过渡。
- `scripts/pixel_mode.gd`：全场景像素／原生分辨率状态、P 快捷键、视口过滤与 MSAA；`scripts/scene_switcher.gd` 提供六个场景共用的右上角目的地栏、像素按钮、当前项高亮与转场锁定。
- `scripts/scene_switch_ui_smoke_test.gd`：真实 GUI 鼠标事件依次点击圣堂、外墙、神庙、晴夏环礁、圣诞村落、海岛，验证目标场景、外墙船只与雾气实例、环礁 GLB/HUD、圣诞村落导入网格／灯光控制面板／光影模块／HUD、目的地按钮和像素按钮状态；每段都在平滑模式跨场景，检查真实帧缓冲尺寸与状态保持，再恢复像素模式，另用真实 P 键事件验证快捷键。
- `scenes/atoll.tscn`、`scripts/atoll_diorama.gd`、`shaders/atoll_sea.gdshader`：第五场景晴夏环礁的运行时环境、材质、海面、6 秒海风循环、Q/E+滚轮透视相机与 HUD；`scripts/atoll_smoke_test.gd` 为其专项功能回归。
- `tools/build_sunlit_atoll.py`、`tools/generate_atoll_textures.py`、`source/sunlit_atoll_pixel.blend`、`assets/sunlit_atoll/`：原创环礁的 Blender bmesh 参数化建模/导出、64 色贴图生成、可编辑源与运行时资产。
- `scripts/atoll_preview.gd`、`scenes/atoll_preview.tscn`、`tools/export_atoll_preview.py`：环礁无损帧捕获、固定周期采样、共享调色板无抖动 GIF 与海报导出；详细统计见 [docs/SUNLIT_ATOLL.md](docs/SUNLIT_ATOLL.md)。
- `scenes/christmas_village.tscn`、`scripts/christmas_village.gd`：第六场景圣诞村落的运行时入口、导入 OBJ 挂载、雪景 PBR 覆盖、MultiMesh 飘雪、蓝调 HUD、右下角灯光开关／亮度控件、任意方位 360° 的 Q/E、方向键、鼠标拖动环绕与滚轮缩放相机；无小船或驾驶逻辑。
- `scripts/christmas_lighting_module.gd`、`shaders/christmas_night_sky.gdshader`：独立可复用的 `ChristmasLightingModule`，包含正背连续的环绕程序化极光天空、冷月主光阴影、暖反弹光、天空补光、五盏暖色实用灯、三枚软光晕、乘算发光遮罩材质、灯光开关／0..2 倍线性增益接口和 12 秒确定性光影周期。
- `assets/christmas_village/`、`tools/build_christmas_emissive.py`：解压后的原始圣诞村落 OBJ／MTL／4K 底色贴图、Godot 导入元数据、派生的 1024×1024 窗灯／星灯发光遮罩及生成工具。`scripts/christmas_village_smoke_test.gd` 是上述真实 OpenGL 专项回归。
- `scenes/church_exterior.tscn`、`scripts/church_exterior_diorama.gd`、`shaders/exterior_diorama_sea.gdshader`、`scripts/exterior_reflection.gd`、`scripts/exterior_sun_shadow.gd`、`scripts/church_exterior_contact_foam.gd`：遗迹外墙采用海底神庙的封闭正方形海玻璃潮汐水体（边长 `20.2m`，水面约为旧椭圆水盘的 `2.02` 倍）与阶梯像素水色；水位 `1.72` 以下保留 `94` 个沉没地基网格（砌石最高 `1.04`），通过清透水膜（`veil_strength = 0.08`）、柔和的水色吸收和减弱的浪花/倒影覆盖让砖缝、扶壁、地下厅与倒拱仍可辨认，水下砖石同时跟随浅/深水色板重染。含真实平面倒影、沿太阳方向投影的物体轮廓阴影、呼吸浪沿及太阳、雾气/光柱与水色控制面板；驾驶、浮力、水线接触轮廓与白沫仍复用共享引擎，小船限航在方形水域内。`scripts/church_exterior.gd` 保留旧的无限海面实现作为基类。`scripts/church_exterior_smoke_test.gd` 验证 19 个源模型部件与三角形统计、封闭方形水柱与双倍面积、沉没地基挂载/可见性与色板联动、倒影/投影纹理真实覆盖、调整太阳后投影轮廓旋转、五项雾气滑杆与重置、日影滑杆、色板同步、Q/E 环绕、WASD 在方形水域内驾驶，以及日月时钟与正午/子夜天体盘显示（`celestial_clock`、`day_moon`）。真实预览见 `render/exterior_diorama_preview.png`。
- **倒影渐隐、海水浑浊度与左侧手风琴控制栏**：`shaders/exterior_reflection_proxy.gdshader` 新增可选 `reflection_fade_enabled`（默认 `false`，旧的无界外海仍保持不透明镜面遮罩）。遗迹外墙的镜像代理把覆盖率与潮高衰减相乘写入 alpha：真实物体离水位越高，其虚像越深、权重越低；`reflection_fade_start = 0.16m`、`reflection_fade_length = 2.70m`，从贴近水面的基座、石阶到高塔尖按 `exp(-max(lift - start, 0) / length)` 平滑衰减，不再把整面高塔倒影等强地拉满到画布底端。`scripts/exterior_reflection.gd` 把参数同步到全部代理材质；`shaders/exterior_diorama_sea.gdshader` 对预乘镜像颜色先还原直色，再以 `16` 级权重叠加，低矮石基倒影清晰，立面、飞檐与高尖逐渐融入水色。默认镜像目标约 `3025` 个实心像素与 `3438` 个半透明渐变像素共同构成轮廓。
- **透明度与浑浊度是两条独立水体属性**：左侧 `水色` 卡片的 `透明度`（`WaterTransparencySlider`，`0%–100%`，默认 `100%`）线性混合水膜，`0%` 时不透明泻湖色遮住沉没石构，`100%` 保持 `veil_strength = 0.08` 清透外观。新增 `浑浊度`（`WaterTurbiditySlider`，`0%–100%`，默认 `0%`）驱动 `water_turbidity`：片元着色器用翻滚的低频噪声生成乳浊矿物悬浮云，把水下石构的吸收色向随浅/深水色派生的 `murk_color` 做前向散射混合，同时压低表层高光反差；`0%` 保持原清透外观，`50%` 呈半透明乳青浊水，`100%` 成为遮住大半沉没遗迹的奶绿色浑浊泻湖，而水上立面、夜色与礁石剪影仍清晰。悬浮物浓度同时缩短渐隐距离 `length / (1 + turbidity * 3.8)`、削弱剩余倒影权重（`ext_reflection_turbidity_loss = 0.58`），所以水越浑，高塔倒影越快消失；两条滑杆互不改写彼此数值。
- **三张卡片统一停靠左侧并可折叠**：`scripts/water_color_controls.gd` 与 `scripts/church_exterior_diorama.gd` 把 `水色/透明度/浑浊度`、`雾气/光柱`、`太阳方向/影子` 三张宽度 `204px` 的卡片统一放在左上标题下方（`x = 12px, y = 60px` 起，间隔 `5px`），不再占用右上角或遮挡左上之外的塔楼。手风琴同一时刻只展开一张卡片：默认展开 `水色`，`雾气` 与 `太阳方向` 收成单行标题；点击另一张的 `▾` 会展开它并把上一张自动收成 `▸` 标题，再点当前标题则全部收起，三张始终沿同一左边界纵向无重叠排布。顶部 `隐藏控件`（或 `H` 键）仍可一键隐藏全部卡片，恢复时回到隐藏前最后展开的那张。
- **日月天体盘与昼夜光照**：`scripts/church_exterior_diorama.gd` 新增 24 小时天体时钟（`time_of_day`、`set_sun_time`、`_solar_phase`、`_apply_time`）与 `日月` 卡片（`SunTimeSlider` `0:00–24:00`、`自动` 流转、`重置`），与太阳方位/高度/影子滑杆同卡联动。正午 `12:00` 金黄色太阳盘沿天空弧线升到画面顶部，子夜 `0:00` 同点位换成冷白月亮盘；黎明与黄昏在地平线以 `smoothstep` 平滑渐隐，落日弧线滑到立面之后被真实深度遮挡（“太阳沉入遗迹后”），方位角按 `SUN_AZIMUTH_AT_SUNRISE + (t-6)*15°` 推进，月亮接管时主光切换为低能量冷蓝。`_apply_sky_palette` 按 `day/night/twilight` 同步环境背景、环境光、冷补光、水下补光、天光柱强度与水面 `sunlit_tint/shadow_tint/cast_shadow_strength`，玫瑰窗点光随夜色点亮。天体盘由 `shaders/exterior_celestial_disc.gdshader` 解析绘制（核心+光晕、`unshaded`、`depth_draw_never`），摆放采用 `DISC_TARGET_DEPTH = 13m` 固定深度窗口：正午顶点射线首个不透明命中约 `65m`、立面穿越约 `30m`，正交投影下盘的屏幕位置与大小和深度无关，缩放/环绕时相机距离与深度同向推进，固定 `13m` 始终落在遮挡窗口内，盘既不被水下地形误遮也不挡在立面之前。实测回归 `scripts/church_exterior_smoke_test.gd` 的 `celestial_clock=true day_moon=true` 与 `scripts/scene_switch_ui_smoke_test.gd`、`scripts/p0_regression_test.gd` 全部通过。四时预览见 `render/exterior_daymoon_noon.png`、`render/exterior_daymoon_dusk.png`、`render/exterior_daymoon_night.png`、`render/exterior_daymoon_dawn.png`。
- **右键抓景平移**：`scripts/orbit_camera.gd` 在空白画布按住右键拖动会让场景、小船、平面倒影与投影随光标整体平移；`pan_offset` 与 `orbit_target` 同步移动，镜像相机矩阵实时跟随。在卡片上右键拖动只操作控件不移动场景，松手/失焦或 `reset_pan()` 会结束或复位，`Q/E` 环绕、滚轮缩放与 `WASD` 驾船保持原有行为。预览与状态图见 `render/exterior_diorama_preview.png`、`render/exterior_diorama_clarity_50.png`、`render/exterior_diorama_clarity_0.png`、`render/exterior_diorama_turbidity_50.png`、`render/exterior_diorama_turbidity_100.png`、`render/exterior_diorama_fog_open.png`、`render/exterior_diorama_folded.png` 与 `render/exterior_diorama_panned.png`。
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

圣诞村落主预览（1280×720 窗口实机平滑／640×360 像素模式，含互动灯光面板；也可由上面的真实 GUI 回归重新采集）：

```powershell
Copy-Item -LiteralPath 'render/scene_switch_ui/village_smooth.png' -Destination 'render/christmas_village_preview.png'
Copy-Item -LiteralPath 'render/scene_switch_ui/village.png' -Destination 'render/christmas_village_native.png'
```

派生发光遮罩可随时用 `C:\Users\Administrator\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe tools/build_christmas_emissive.py` 从原始底色贴图重新生成。

`render/christmas_lighting_states.png` 由真实 OpenGL 渲染的 640×360 像素模式静帧组成：左上为 `灯光 开 / 亮度 100%` 默认蓝调夜景，右上 `50%` 保留暖窗与雪面层次并明显压暗，左下 `200%` 更明亮但保留轮廓与色彩，右下 `灯光 关` 时建筑转为剪影而极光、星点与飘雪继续运行。`render/christmas_orbit_views.png` 取 45°、90°、180°、225° 四个真实机位，可见环绕天空在背面与侧向的青绿／紫蓝帘幕及星尘没有边界或空白。四向与调光静帧用于检查实际渲染器效果，不替代自动输入回归。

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

海底神庙、晴夏环礁、圣诞村落与六场景 UI 点击回归：

```powershell
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --path 'D:\AI\Project\godotGame' --audio-driver Dummy --rendering-method gl_compatibility --script 'res://scripts/scene_switch_ui_smoke_test.gd'
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --path 'D:\AI\Project\godotGame' --audio-driver Dummy --rendering-method gl_compatibility --script 'res://scripts/undersea_temple_smoke_test.gd'
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --headless --path 'D:\AI\Project\godotGame' --script 'res://scripts/atoll_smoke_test.gd'
& 'D:\software\godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --path 'D:\AI\Project\godotGame' --audio-driver Dummy --rendering-method gl_compatibility --script 'res://scripts/christmas_village_smoke_test.gd'
```

测试发送真实鼠标移动、按下和释放事件，完成 `秘境之海 → 晨雾圣堂 → 遗迹外墙 → 海底神庙 → 晴夏环礁 → 圣诞村落 → 秘境之海`，并检查当前项高亮、转场锁定、遮罩退出、三座驾驶场景的小船控制器与雾气、非驾驶的神庙／环礁／圣诞村落均不生成小船。每段旅程都先关闭像素化，抵达后验证 `PixelMode` 状态和 1280×720 原生帧缓冲仍保持，再用共享按钮恢复 640×360；海岛还验证真实 P 键按下／释放能同步按钮。像素与平滑实际画面均保存在 `render/scene_switch_ui/`。神庙单独测试还检查 21 个网格、35,261 三角形、材质完整、贴图不超过 256px、Q/E 旋转和按钮状态；环礁专项测试检查 68 个网格/7,642 三角、10 项基础材质与海面着色器、单 surface 484 三角的水平完整水面、68 节点名称中无动物/船/触手、31 叶无缝摆动、6 个目的地按钮、Q/E 实际环绕限位及滚轮 FOV 缓动。圣诞村落专项测试在真实 OpenGL 上检查导入 OBJ 的两个分块合计 9,022 三角、原始底色图与派生发光遮罩、乘算自发光、雪景 PBR 参数、独立模块子节点及正背连续的环绕极光天空、三点布光与五盏暖光、三枚 Alpha 混合径向光晕、12 秒能量／天空／光晕闭合、156 片 MultiMesh 三维飘雪的位移／着色／无缝循环、HUD、六目的地与 Q/E／滚轮相机。本次控制回归还验证：连续 Q/E 各自跨越多于 1.2 圈并检测到背面；40 步全宽鼠标拖动请求 360°、阻尼相机向同方向跟随超过 70%、松手后回到起始机位；按 50%／200%／100% 调光后三向主光、天空环境、五盏暖光、三枚光晕和橱窗发光同步缩放；代码越界输入被钳到 0%／200%；0% 时发光归零但开关仍开；按真实按钮关灯后所有可控灯源、环境、发光和光晕归零而极光时钟与冷色雪继续，滑杆变灰锁定并记住原亮度，重新开灯后恢复。

## 网页版与部署

**在线游玩：** [Mystic Tide — 七座像素微缩景观](https://starryskyjia.github.io/mystic-tide-diorama/)

- 网页版由本仓库的 Godot 4.7.2 项目直接导出，包含七个可切换场景、雪夜配乐与中文字体，不是另行简化的展示页。需要支持 WebGL 2 的现代浏览器；首次进入需下载约 133 MB 的引擎与资源，之后由浏览器缓存。
- 为兼容普通静态托管（无需自定义跨域隔离响应头），使用官方 Web 导出模板的**单线程 no-threads** 配置；`export_presets.cfg` 已保存 `"Web"` 预设。中文字体使用 SIL OFL 许可的 Noto Sans SC，许可原文位于 `assets/fonts/OFL.txt`。
- `main` 分支保存可编辑源码、资源、测试与导出预设。`gh-pages` 分支只保存 `build/web/` 的静态发布产物（含 `.nojekyll`），GitHub Pages 从该分支根目录发布；生成目录 `build/`、`render/` 和旧版 Three.js 原型不属于正式构建，不进入源码提交。

本地重新导出（将 `$godot` 指向本机 Godot 4.7.2 可执行文件，并已安装对应导出模板）：

```powershell
& $godot --headless --path . --import
& $godot --headless --path . --export-release "Web" build/web/index.html
python -m http.server 8765 --bind 127.0.0.1 --directory build/web
```

更新线上版本时，重新导出后将 `build/web/` 的全部内容（另加空文件 `.nojekyll`）提交到无历史关联的 `gh-pages` 分支并推送；不需要把 132 MB 的运行产物写回 `main`。发布后以浏览器实际加载页面、切换场景并检查控制台为准。
