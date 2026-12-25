# 教堂外墙：独立像素材质优化版

## 定位

这是从原始 `D:\AI\Project\workSpace\mystic-sea\assets\scene_b.glb` 单独制作的教堂外墙场景。它不覆盖现有 `church_diorama`，不修改海岛主场景，也不依赖另一模型 `church_ruins_pixel`。

- 主场景：`scenes/church_exterior.tscn`
- 场景逻辑：`scripts/church_exterior.gd`
- 独立 GLB：`assets/church_exterior/church_exterior_pixel.glb`
- 可编辑 Blender 源文件：`source/church_exterior_pixel.blend`
- Blender 重建脚本：`tools/optimize_church_exterior.py`
- 几何与贴图审计：`tools_out/church_exterior/optimization.json`

## 最终数据

| 项目 | 原始保留部件 | 优化版 |
| --- | ---: | ---: |
| 网格 | 19 | 19 |
| 顶点 | 19,602 | 5,161（-73.7%） |
| 三角形 | 15,628 | 10,247（-34.4%） |
| 退化三角面 | 各部件合计 | 全部部件为 0 |

- 外墙：3,583 → 2,816 三角形，BaseColor 为 256×256。
- 两棵树：各使用 128×128 BaseColor，按原图实际亮度重新展开绿色层次。
- 雕像：128×128；水草 64–96；藤蔓 96；水母 64。
- 全部 19 张 BaseColor 合计 786,432 个 RGBA 字节，即 0.75 MiB 原始像素数据；无 Normal/MR 贴图。
- 共享 64 色语义调色板，单张贴图实际颜色数通常低于 64。
- GLB 为 822,588 字节，Blender 文件为 965,883 字节。

## 几何与材质处理

1. 按原部件拆分，焊接因 UV/法线拆开的重复顶点，避免直接合并不同实体造成穿插。
2. 清除退化面、重复面和松散元素；只补小边界孔洞，不把树、水草等开放结构强行变成实心体。
3. 使用保守 Decimate 比例：立面 0.78、雕像 0.72、树 0.58、水草 0.60、藤蔓 0.78、水母 0.55。
4. 重算法线并三角化，导出独立 GLB；原始方形水板被排除，由 Godot 的八角水座替代。
5. 石材、苔藓、玻璃、水草分别映射到有限调色板；保留原玫瑰窗图案，没有生成替代圆窗。
6. Godot 使用最近邻过滤和 mipmap，原生 480×360 视口整数放大，不叠加全屏噪声抖动。

## 场景内容

- 原外墙、两棵树、雕像、水草、藤蔓和五只水母。
- 连续全海面、克制的暖色玻璃反射、高度雾、定向光柱与漂浮微尘。
- 外墙 shader 只对原纹理中的玻璃色域增加暖色发光，不洗白石材。
- 水母浮动、水草摇摆、Q/E 相机环绕。
- 可使用 WASD / 方向键驾驶小船，具有真实凸包碰撞、随浪浮沉、船尾浪与接触飞沫。
- 右上角共用五场景切换栏，可进入秘境之海、晨雾圣堂、海底神庙与晴夏环礁。

外墙、树根、雕像与水草通过 `church_exterior_contact_foam.gd` 提取真实模型水线；船底则由共享 `ocean_contact_fx.gd` 对现有 `BoatHullConvexCollision` 凸包和平均潮面求三角形交线。船体截面保留在局部空间，每帧随船移动和转向，再复用岸线泡沫的浪高、拍岸、颜色与飞沫逻辑。当前 20 个截面顶点产生 38 个船体泡沫采样点；不添加额外物理碰撞，也不使用固定椭圆。外墙关闭 `scan_static_shore`，避免不可见停船圆柱产生白沫，船体仍由专用动态轮廓处理。

## 运行与验证

在项目根目录运行：

```powershell
godot --path . res://scenes/church_exterior.tscn
godot --path . --audio-driver Dummy --script res://scripts/church_exterior_smoke_test.gd
```

当前环境使用的引擎是 Godot 4.7.2，Compatibility / OpenGL。功能测试通过：

```text
CHURCH_EXTERIOR_SMOKE_OK meshes=19 triangles=10247 materials_complete=true source_rose_window=true jellies=5 orbit=true boat=true fog=true opaque_masonry=true palette=true waterline_contours=22 contact_sites=347 hull_foam_sites=38
```

最终 72 帧真实 OpenGL 预览与功能测试日志均无 `ERROR` / `SCRIPT ERROR`。不要用 `--headless` 判断画面：该模式的 Dummy renderer 不会生成有效截图。

重新生成资产与预览：

```powershell
blender -b -t 8 --python tools/optimize_church_exterior.py
godot --path . --audio-driver Dummy --rendering-method gl_compatibility --quit-after 900 res://scenes/church_exterior_preview.tscn
python tools/package_church_exterior.py
```

预览文件：

- `render/church_exterior_preview.png`
- `render/church_exterior_preview.gif`
- `render/church_exterior_comparison.png`
- `render/church_exterior_hull_contact.png`：停泊时真实船底水线白沫，2× 最近邻放大。
- `render/church_exterior_hull_contact_turning.png`：航行转向时仍贴合船体碰撞截面的白沫，2× 最近邻放大。

`tools/package_church_exterior.py` 要求 Pillow；它保持原生像素尺寸，不通过放大后缩小制造模糊。GIF 使用 128 色、无抖动量化。
