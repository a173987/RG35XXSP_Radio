# 掌上电台（RG35XX SP / H700）

纯脚本网络电台：一个端口入口，黑底卡片界面，L1/R1 或十字键左右切台，74 个国内电台。

![界面](preview_card.png)

## 安装

把下面这些放进卡里的 `Roms\PORTS\`：

```
Roms\PORTS\
├── Radio.sh                 主程序
└── radio\
    ├── stations.txt         电台列表（74 个）
    ├── radio.conf           配置
    ├── font_atlas.bmp       中文字模图集（界面显示台名用，别删）
    └── font_chars.txt       字模索引（和上面的 bmp 配套，别删）
```

`font_atlas.bmp` 和 `font_chars.txt` 必须成对存在，缺了界面就只显示频率、不显示台名。

## 按键

| 按键 | 动作 |
|---|---|
| L1 | 上一个台 |
| R1 | 下一个台 |
| 十字键 ← / → | 上一个 / 下一个台 |
| 十字键 ↑ / ↓ | 音量 + / − |
| SELECT | 暂停 / 继续 |
| START | 退出 |
| 音量 + / - | 每次 ±10% |
| 静音键 | 静音切换 |

十字键走的是 `ABS_HAT0X` / `ABS_HAT0Y` 轴事件，不是普通按键码。如果某个方向没反应，
用 `Radio Probe.sh` 跑一次，日志里 `ABS` 开头的那行会打出这台机器实际的轴号。

## 界面

黑底卡片：顶部 `序号/总数`，中间台名（白色）和频率（柔蓝），下方进度条，底部中文按键提示
（`L1 上一个` / `R1 下一个` / `SELECT 暂停` / `START 退出`）。切台时整张卡片重绘。

## 配置（`radio\radio.conf`）

```ini
ALSA_DEV=        # 输出设备，留空用系统默认
START=0          # 启动播第几个台（0 = 列表第一个）
START_VOL=60     # 启动音量 0-100，0 = 不改动当前音量
MAX_MIN=0        # 限时退出（分钟），0 = 不限时
```

## 换台 / 加台

编辑 `radio\stations.txt`，一行一个：

```
台名|流地址|频率
```

频率可以省略（会自动生成一个）。改完重启程序生效；序号顺序就是列表顺序，可用 `START` 指定默认台。

## 原理（方便以后维护）

- 音频：`mpv --ao=alsa`，每次切台重启一个 mpv 进程；
- 画面：`ffplay` 全屏循环显示一张 640×480 的 BMP（这台机器的 `/dev/fb0` 不驱动面板，只能走 SDL）；
- 卡片：python3 直接写 BMP 像素，中文用预渲染的字模图集贴上去（不依赖字体引擎）；
- 输入：python3 常驻读 `/dev/input/event*`，按 24 字节精确分帧解 evdev；普通按键（KEY）和十字键（ABS_HAT）分别入队，导航键做百分秒级去抖；
- 音量：`amixer` 调 `lineout volume`（sunxi 编解码器，不是常见的 Master/PCM）。

## 版本号约定

版本号只有一个出处：`Radio.sh` 里的 `VERSION="1.1"`。启动时会在 `radio\radio.log` 里打一行
`version: v1.1`，提 Issue 时带上这行就行。

发新版的顺序：

1. 改 `Radio.sh` 的 `VERSION="1.x"`，顺手把第 2 行注释 `# Radio v1.x` 一起改；
2. 提交、推送；
3. 发 Release：**tag、标题、附件名用同一个号**——tag `v1.2`、标题 `RG35XX SP 掌上电台 v1.2`、
   附件 `RG35XXSP_Radio-v1.2.zip`。

版本号别写在别的地方。以前出现过脚本里写 v8、Release 写 v1.0 的情况，用户和我们自己都对不上。

## 已知限制

1. 端口列表只扫顶层 `.sh`，不能再分文件夹；
2. 十字键没有长按连发：按住不放只动一次（轴事件只在状态变化时上报，程序另做了 600 ms 去重，防止一按两跳）；
3. 部分地方台有地区限制，连不上按 R1 跳过；
4. 界面无中文输入、无滚动列表，只有当前台信息。

## 鸣谢

这个端口是站在别人肩膀上做出来的，能跑起来靠的是下面这些东西：

- **[mpv](https://mpv.io/)** —— 音频播放。每次切台就是杀掉旧的 mpv、起一个新的。
- **[FFmpeg](https://ffmpeg.org/) / [ffplay](https://ffmpeg.org/ffplay.html)** —— 画面输出。这台机器的 `/dev/fb0` 不驱动面板，只能靠 ffplay 走 SDL 全屏。
- **[Python 3](https://www.python.org/)** —— 卡片是 python3 直接往 BMP 上写像素，按键是 python3 读 evdev，不依赖任何第三方库。
- **[ALSA](https://www.alsa-project.org/) / amixer** —— 音量控制，走的是 sunxi 编解码器的 `lineout volume`。
- **[EmuELEC](https://github.com/EmuELEC/EmuELEC)** —— 提供端口（ports）这套运行环境，没有它这些脚本没地方跑。
- **Anbernic RG35XX SP / H700 社区** —— 按键码、`/dev/fb0`、音频设备这些坑，基本都是在社区里踩出来再传开的。

电台的流地址来自各电台公开的直播源，版权归各电台所有；本项目只负责播放，不转播、不存储音频。

