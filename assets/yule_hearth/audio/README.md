# 雪夜小栈 · 圣诞背景音乐

`yule_christmas_medley.wav` 是游戏运行时唯一播放的背景音乐，由 `tools/generate_yule_bgm.py` 从零合成并直接写入本目录；不使用外部录音、采样或版权曲库。

| 顺序 | 传统曲目 | 调性 / 速度 | 段落 |
|---|---|---|---|
| 1 | Jingle Bells（1857） | C 大调 / 132 BPM | 0.000–29.091 s，铃儿响叮当六音主旋律与雪橇铃伴奏 |
| 2 | Silent Night（1818） | C 大调 / 88 BPM | 29.091–70.000 s，八音盒主旋律、宽弓弦与拨弦竖琴 |
| 3 | We Wish You a Merry Christmas（传统英国颂歌） | G 大调 / 160 BPM | 70.000–97.000 s，同一旋律完整演奏两遍，第二遍加入更明亮的和声与钟琴 |

三首均为公有领域传统旋律。编曲只使用 NumPy 加法合成（音乐盒/钟琴、竖琴、低音拨弦、弓弦和声、雪橇铃）与立体声环形混响，不包含任何第三方音频。完整成曲长 **97.000 s**、44.1 kHz、16-bit 立体声；首尾的乐器尾音与混响以循环卷积折叠，最后一位直接衔接开头，不分段留静音、不加淡出。Godot 导入后由 `scripts/yule_hearth.gd::_build_music()` 设置整段 `LOOP_FORWARD`，默认 `-3 dB` 播放。

重新生成（在项目根目录使用带 NumPy 的 Python）：

```powershell
python tools/generate_yule_bgm.py
godot --headless --path . --import
```

生成统计写入 `render/yule_bgm_stats.json`：整曲 RMS −18.34 dBFS、峰值 −2.47 dBFS；三首/两遍的段落 RMS 为 −17.54 / −20.26 / −17.42 / −16.86 dBFS，循环接缝样本跳变 0.005005，小于全曲典型相邻样本步长 0.008564。旋律钟琴的干声 RMS 高于弦乐和声约 2–5 dB，雪橇铃只作高频点缀。
