# 657 地图松手滑行与定点缩放

## 玩家能看到的变化

单指拖动只对累计位移作差。原来抬手只要还有一点位移，就会先清零位移再读速度。[Apple 对 setTranslation 的说明](https://developer.apple.com/documentation/uikit/uipangesturerecognizer/settranslation%28_%3Ain%3A%29)确认，清零会同时重置速度。现在抬手先取速度。捏合切回单指时重新定基准，保留 120 毫秒防误甩。

滑行从松手起用单调时钟计算已过时间。原来用下一帧的预计间隔，跳过回调后滑行也会拖长。[Apple 对 targetTimestamp 的说明](https://developer.apple.com/documentation/quartzcore/cadisplaylink/targettimestamp)给出了它对应的显示时刻。新版按原每毫秒 0.988 的阻尼积分，保持原 60 Hz 下每个完整帧的位移，到 24 点/秒时精确停止。仍在超过 220 点/秒时起滑，速度上限 1100，保留 0.65 倍初速。两轴都受边界限制时立即停，沿边仍能滑。新触摸、全屏抽屉冻结或退后台会取消滑行。

双击放大、双指轻点缩小和按钮缩放共用当前手势的最新镜头。每帧按起点、锚点和目标倍率重算中心。地图边缘仍优先服从边界，远距离跳转保留原弧线。

## 本地对照

Windows Swift 6.1.2，优化编译，使用实际 `MapCamera.swift` 和 `MapGestureMotion.swift`。旧版取自 55fd0368 的 `MapView`，截取松手、动画和逐帧方法。视口 390 × 844 点，地图 1600 × 900，缩放 6，甩动 1100 点/秒。表中时间为输入时钟下最后一次滑行回调距松手的时间，取决于回调到达时刻。

| 输入时钟 | 原滑距（点） | 新滑距（点） | 原结束（毫秒） | 新结束（毫秒） |
| --- | ---: | ---: | ---: | ---: |
| 120 Hz | 60.219 | 63.188 | 283.3 | 283.3 |
| 60 Hz | 63.245 | 63.188 | 283.3 | 283.3 |
| 30 Hz | 70.016 | 63.188 | 300 | 300 |
| 20 Hz | 76.779 | 63.188 | 300 | 300 |
| 15 Hz | 76.779 | 63.188 | 400 | 333.3 |
| 10 Hz | 76.779 | 63.188 | 600 | 300 |
| 60 Hz 每两次回调取一次 | 63.245 | 63.188 | 566.7 | 300 |
| 120 Hz 每三次回调取一次 | 60.219 | 63.188 | 850 | 300 |

- 30 Hz 向右、120 Hz 等速向左，原来留下 9.797 点。新落点误差小于 0.000001 点。
- 锚点为 (340, 750)，平面 6 倍、立体 13 倍，两者分别放大一倍和缩小一半。旧插值途中最多偏移 22.989 点，新实现每组 121 个采样的偏移均小于 0.000001 点。
- 另用模拟的 UIKit 事件与时钟驱动实际手势分支。松手末段为 0、1、−0.125 点，旧启动速度分别为 715、0、0，新版首个 60 Hz 帧均移动 11.917 点。验证反向触摸、冻结后恢复、取消、两指转单指和排队的 40 点平移后立即点缩放。最后一种旧实现下一帧会回跳，新版保留刚拖到的中心。

## 复测范围

在 Windows Swift 工具链已就绪的独立目录，复制 `ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/MapCamera.swift`、`ios-native/Render/MapGestureMotion.swift`、`ios-native/Tests/MapGesture657Probe.swift` 后运行以下命令。

```powershell
swiftc -parse-as-library -O -emit-module -module-name LieguojiCore -emit-module-path LieguojiCore.swiftmodule -emit-library MapCamera.swift -o LieguojiCore.dll
swiftc -O -parse-as-library -I . -L . -lLieguojiCore MapGestureMotion.swift MapGesture657Probe.swift -o probe657.exe
.\probe657.exe
```

另行运行仓库现有 `ios-native/Tests/check_map_render.py`，24 组检查通过，包括触点定位、缩放往返、地图切换与路径显示。

独立探针只测相机计算和输入时序。还需在 iPhone 上复核 60 Hz 与高刷设备的 UIKit 速度采样、连续反向拖动、贴边缩放、切后台和抽屉收放，观察真实帧间隔与手感。此处没有测量 GPU 帧耗、温度或功耗。
