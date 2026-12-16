# 659 小州定位与邻州点选

## 为什么会点进邻州

标准地图有 19,928 个采样格。两个剧本各有一州保留了行军面，却没有独立的可点陆格。城标隐藏时，手指按到的是邻州干地。扩大底图的点击范围会挡住本来就能点中的邻州。

| 真实开局 | 州治 | 州心下的地格 | 裸地命中 | 行军目标节点 |
| --- | --- | ---: | --- | ---: |
| 2025 年世界 | 特拉维夫 157 | 5938 | 耶路撒冷 151 | 5469 |
| 1941 年太平洋 | 太行根据地 25 | 6446 | 沂蒙根据地 26 | 12376 |

两个州心及其校正后的显示点都在干地。各州有一个本州行军面，地图读回后地格数组及行军目标保持一致。表中编号只用于定位这两份测试输入。

特拉维夫的原始州心为 (937.3196, 265.18982)。岸线排布完成后，城徽和建筑都画在 (937.1617, 270.73758)。两者在 2.6 倍相距 14.43 点，在 34 倍随转向相距 148.73–188.67 点。太行根据地的显示点与原点一致，13 倍和 34 倍都只显示州徽。

## 定位和点击规则

- 邻州提供可选的小州入口。只有缺陆格且州心落在有效邻州干地上的州才列入候选。两个样本都能查到唯一正确的候选。
- 手动定位优先使用已绘出的建筑中心，其次使用城徽的校正中心，再回退城址或州心。飞行保持原有较高倍率，缺陆格的州在允许范围内至少放大到 2.6 倍。原先只按全图下界的四倍定位，手机竖横屏从开局分别只能到 0.878 和 1.562 倍，低于州徽显示门槛。
- 关闭城标、尚未绘出或低于门槛时，裸地按原属州响应。军队指令沿用地面和行军图。定位入口不能把城标周围一整块邻州变成无形热区。

## 本地验证

[独立探针](../ios-native/Tests/SeatLocation659Probe.swift) 以历史模式和最细分州创建 `real-modern_2025`、`real-pacific_1941` 两局，序列化后重新读取地图。使用 390×844、844×390、1024×1366 三种视口与八个方向。角度遍历是投影压力测试，远景手势仍按游戏规则限制旋转。

| 场景 | 结果 |
| --- | --- |
| 1.6、2.05 倍，未选中且城徽隐藏 | 96 组短按和长按均命中邻州 |
| 2.06、2.6、4.8、13、34 倍，按实际城标中心 | 短按和长按各 240/240 命中目标州 |
| 同五档仍按原州心 | 特拉维夫 120/120 落在耶路撒冷，太行根据地 120/120 命中本州 |
| 沿可见城徽半径向外多移 0.25 点 | 192/192 未误触小州 |
| 所有七档关闭城标、取消旧坐标 | 336/336 组保留邻州地面命中，平移 1 点后旧徽章记录均失效 |
| 从开局、13、34 倍分别执行普通定位和显式标记 | 36/36 个终点落在抽屉或侧栏外，短按和长按均命中目标州 |

Windows Swift 6.1.2，使用单独复制的 653 地理核心测试库和本轮十个 Render 源文件。654 的网格改动未涉及本探针调用的城徽透明度、半径和镜头变换。实际地图、投影、城镇布局、候选索引、镜头飞行与命中判断均调用游戏实现。用默认图标尺寸按 Metal 的顺序和墨圈半径生成城徽记录，未执行 Metal 或 UIKit。还需验证实机上的军牌或港口遮挡、布局尚在后台准备时首次定位、手势中断、跨局和回放。这里没有验证历史地名与现实经纬度的吻合程度。

## 复测

在独立目录准备测试模式的 `LieguojiCore.swiftmodule`、对应文档和源信息，以及同次构建的静态库 `geo.lib`。从仓库根目录复制下列渲染文件和测试文件。在可调用 Windows Swift 及 lld 的 PowerShell 中执行，`$work` 指向上述独立目录。

```powershell
$root = (Get-Location).Path
$src = @("SettlementLayout", "SettlementGrade", "SettlementRoads", "SettlementMarch",
         "RiverBankIndex", "RiverCrossings", "HarbourGangway", "CityLabelIndex",
         "MapGestureMotion", "SeatLocatorIndex")
foreach ($f in $src) {
    Copy-Item -LiteralPath "$root/ios-native/Render/$f.swift" -Destination $work
}
Copy-Item -LiteralPath "$root/ios-native/Tests/SeatLocation659Probe.swift" -Destination $work
$env:LGJ_CONTENT_PACKS_DIR = "$root/ios-native/Resources/ContentPacks"
$files = @($src | ForEach-Object { "$_.swift" }) + @("SeatLocation659Probe.swift")
Push-Location -LiteralPath $work
try {
    swiftc -swift-version 5 -I . -whole-module-optimization -parse-as-library -Onone -c @files -o official.o
    if ($LASTEXITCODE) { throw "编译失败" }
    swiftc -use-ld=lld official.o geo.lib -Xlinker /WHOLEARCHIVE:geo.lib -Xlinker /STACK:25165824 -o official.exe
    if ($LASTEXITCODE) { throw "链接失败" }
    .\official.exe "$root/ios-native/Resources"
    if ($LASTEXITCODE) { throw "定位验证失败" }
} finally { Pop-Location }
```

两州应分别打印 `PASS 157 18 flights` 和 `PASS 25 18 flights`。若测试资源或地图分区变化，先按州名和邻州检查实际输入，再判断旧编号是否仍有意义。
