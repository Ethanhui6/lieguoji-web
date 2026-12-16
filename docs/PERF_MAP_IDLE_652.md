# 646 地图空闲调度与长帧核对

## 已定位的问题

- 644 的 `MapView.step` 里，手指压住但没有新镜头数据时仍一直走交互分支。静止时显示回调不停，且 `renderer.isAnimating` 含特效存在标记。普通播放分支会判断推演是否暂停，按住分支漏了此条件。
- 收到异步轮廓后既请求绘制又启动显示链路。无过渡动画时，链路在最后一个空闲回调又请求一次绘制。标题页自动漂移到地图边界后，旧代码仍不断提交钳制后的相同镜头。
- 旧版在每次绘制完成后用 250 毫秒过滤间隔，真实连续卡顿也会消失。单次静帧之间的空闲时间与连续绘制的间隔需要分开。

## 处理方式

- 只要镜头样本在动、惯性未结束、正在展开或导演镜头仍在飞行，保持原有工作。手指静止且没有实际动画就停显示链路。暂停时仍允许手动行动、渐变、战场收尾等真实运动。只剩持续特效标记时按推演是否在播放判断。没有更改玩家设置、热档、刷新率、特效开关或渲染比例。
- 从休眠状态收到首个不同的镜头时直接提交，后续输入仍按显示节拍取最后一个样本。静止按住不清理手势状态，松手强制校正覆盖层和文字。动态内容结束后补一帧，静态轮廓到达只请求本帧，提交后若出现新的动态效果再唤醒。
- 窗口移除、所属场景失活、切换世界及全屏遮挡会清理相应显示链路。场景恢复时，在原有遮挡状态允许时刷新积压变化。标题漂移到边界会停下，有可移动空间时沿用原来速度。地图和标题漂移都停止后，清除连续绘制的计时基准。
- `MapSubmissionClock` 仅统计连续提交。保留任何长度的有效正间隔。沿用 `FrameStatistics` 的 240 样本环形缓冲和原百分位算法。记录的是编码提交间隔，不能据此推断真实上屏帧率。

## 可复测结果

Windows x86_64、Swift 6.1.2、`-O`。从 `68b2e620` 与工作区抽取实际 `step` 和 `driftStep`，新版还抽取了手势提交、停链和内容判定函数。使用项目的相机、时钟、帧统计与温控策略。测试替身只提供显示回调、渲染状态和绘制请求计数，以下每条用例最多给 240 次回调机会。

| 触发条件 | 回调 旧→新 | 绘制请求 旧→新 |
|---|---:|---:|
| 暂停，按住不动，无动画 | 240→1 | 0→0 |
| 暂停，按住不动，仍有特效标记 | 240→1 | 240→0 |
| 无动画，已有一次静态唤醒，计额外请求 | 1→1 | 1→0 |
| 暂停中的手动动作 | 240→240 | 240→240 |
| 正在行军 | 240→240 | 240→240 |
| 正在播放战斗特效 | 240→240 | 240→240 |
| 标题漂移已到边缘 | 240→1 | 240→0 |

移动中的漂移和展开各保留 240 次请求。手动动作与行军结束后各补一次收尾。首样本立即交给相机，接着 11 个输入合到下一次回调，静止后继续移动可以唤醒。合成连续序列记录 10、350、20 毫秒三段，峰值 350 毫秒，超过 50 毫秒共一次，数百秒空闲未算入。低电量及热档控制代码未修改，8 个交互档位断言通过。

原始输出在本机 `.autopilot/batch652/map-idle/results.txt`。根目录可运行 `& ./.autopilot/batch652/map-idle/run.ps1`。以下命令使用同一组源文件，供其他具备 Swift、Git 和 Node 的主机执行。

```bash
set -eu
tmp="$(mktemp -d)"
node ios-native/Tests/MapFrameDemandProbe.mjs "$tmp" 68b2e620
swiftc -parse-as-library -O -whole-module-optimization \
  ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/MapCamera.swift \
  ios-native/Core/Sources/LieguojiCore/01_CoreKernel/FrameStatistics.swift \
  ios-native/Render/Energy.swift ios-native/Render/MapFrameDemand.swift \
  "$tmp/MapFrameDemandBranches.swift" ios-native/Tests/MapFrameDemandProbe.swift -o "$tmp/check"
"$tmp/check"
```

## 真机待验

Windows 只验证了 CPU 调度分支、事件顺序、数值和 Swift 源码解析。UIKit 生命周期、手指到上屏的延迟、松手清晰度、过渡残影、战斗画面、Metal 实际提交次数和热耗都需要在设备上核对。建议在同设备和场景固定亮度、环境及刷新率，分开测暂停按住、暂停松手、无战播放、战斗、前后台和全屏遮挡恢复。记录显示回调、实际呈现时间与能耗，留意暂停后的首个动作和恢复后的首个完整画面。

## 图形队列与巡览

三帧均未结束时，以前每隔 8 毫秒尝试再画一遍。现在由实际腾出位置的那一帧通知主线程。多次变化只安排一次重画，若新手势已经画过就取消待送的重复请求。控制器卸载或视图换主时不再重画。1000 轮并发完成、连续饱和、抢先提交和缺少绘制表面测试通过。

巡览在原有 visual-review.json 镜头段、wash-demo.json 战场段附加 renderer 字段，记录等绘制表面、编码、GPU 与真实呈现间隔、温控等级和低电量状态。panel-profile.json 的 callbackOpen 与 callbackClose 仅指开合期间主线程的显示回调，不能拿来替代真实呈现。在模拟器或没有呈现样本时，超预算毫秒数为空。同一场景要保持屏幕最高刷新率、玩家帧率设置和操作轨迹一致。暂停或动画已经结束后的间隔不作连续交互的十倍验收。

测试用 swiftc -parse-as-library 分别编译以下两组，加对应的 -D 条件并执行。

| 条件 | 文件 |
|---|---|
| FRAME_SUBMISSION_PROBE | Render/FrameSubmissionGate.swift、Tests/FrameSubmissionProbe.swift |
| FRAME_PACING_PROBE | App/FramePacingReport.swift、Tests/FramePacingProbe.swift |
