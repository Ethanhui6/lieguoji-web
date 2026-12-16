# 近景的山口与关址

原先州志可以查到 35 个山口和关址，地图准备地名时会跳过整类记录。现在有真实投影的地图放大后，也能在原坐标看到点名。日本战国可见箱根山口，抵达江户时期才会在其附近增加箱根关所。欧洲图可查布伦纳、圣哥达等山口。

## 位置与年代

沿用[离线地名志来源清单](../ios-native/Resources/HistoricalAtlas/Gazetteer/SOURCES.md)和[编译表 PASSES](../asset-pipeline/bake-historical-gazetteer.py)。2 点来自 [Natural Earth 地貌数据](https://www.naturalearthdata.com/downloads/10m-physical-vectors/10m-geography-regions/)，33 点取自按修订号固定的 Wikidata P625 坐标。28 处自然山口仅作辨认地势的参考，现代通名不能证明古时称呼、道路和岸线。包内没有独立渡口坐标，港湾、河段和省界都未用于推定渡口。此次只添地图文字，不修改交通、归属、事件或存档。

下列 7 处关址沿用地名志的显示范围，起止年均计入。起点指采用该处地名的依据，不能据此推定完整沿革或当地历年都有关卡执勤。无年份时跳过全部 7 处。

| 关址 | 显示年份 | 取值依据与限制 |
| --- | --- | --- |
| 剑门关 | 234 年起 | [文化和旅游部](https://sjfw.mct.gov.cn/site/dataservice/culdetails?curId=10&id=35055)记有诸葛亮设关，沿用[其卒年](https://www.nanyang.gov.cn/2020/07-06/295653.html)作保守界线，设关确年待考。 |
| 不破关 | 701–789 年 | [关原町历史民俗学习馆](https://rekimin-sekigahara.jp/main/fuwa_no_seki/about/)记八世纪初设置、789 年停止关务。701 年为地名志按[大宝律令](https://kotobank.jp/word/%E4%B8%8D%E7%A0%B4%E9%96%A2-128284)选用的展示起点，后来征费用途另计。 |
| 居庸关 | 1345 年起 | 用[北京市文物局所载云台营造年代](https://wwj.beijing.gov.cn/bjww/362679/362680/482911/xxgkgzdt/1783768/index.html)的下限确定点位，早期关址另考。 |
| 嘉峪关关城 | 1372 年起 | [嘉峪关市文旅局](https://www.jyg.gov.cn/wlj/xwdt/bmdt/gzdt/art/2022/art_62ed11ca1488431e86691c9a57d5fd76.html)所载初建年，区别于现代城市。 |
| 山海关 | 1381 年起 | [河北省文旅厅](https://whly.hebei.gov.cn/c/2018-07-16/556514.html)所载筑城建关年。 |
| 八达岭关城 | 1505 年起 | [北京市政府](https://www.beijing.gov.cn/renwen/rwzyd/lyjq/5A/bdlcc/202210/t20221018_2838198.html)所载明代工程始建年。 |
| 箱根关所 | 1619–1869 年 | [箱根关所资料馆记现址设置年](https://www.hakonesekisyo.jp/english/)与[制度废止年](https://www.hakonesekisyo.jp/db/hs_disp_fr_sp.html?hdid=data_03_03_03)。停用后建筑留存不延长关务显示期。 |

## 绘制与换年

- [地理标注准备器](../ios-native/Render/RegionalFeatureLabels.swift)沿用既有区域投影和图边留白。近景阈值分别为区域图 3.4、世界图 6.0。近景遵守城市标注开关，Metal 渲染路径渐显，极近景沿用原退场规则。自绘地图与缺少相应投影的旧档不补猜地点。
- 先保留原地貌水系的 96 个候选名额，再加入按年和画幅过滤的山口。点名用同一套文字去重，近邻点留到按屏幕尺寸避让时取舍，关址排在自然山口之前。箱根两个点各自保留真实坐标，拥挤时可能只显示关所。绘制上限不变。
- `labelYear` 只供这一层的两条渲染路径使用。独立探针从 2,752 条地貌、河流、湖、海、海峡及山口记录复算起年和止年次年，结果为 234、701、790、1345、1372、1381、1505、1619、1870。主线程使用这些分界，冷启动无年保持空值。城名另有历代异名，必须使用实际年份。今后若扩充地名或异名，应同步复核分界。

## 复测记录

Windows Swift 6.1.2 分别将 [RegionalPass655Probe](../ios-native/Tests/RegionalPass655Probe.swift) 和 [RegionalFeatureLabelsProbe](../ios-native/Tests/RegionalFeatureLabelsProbe.swift) 与准备器、LieguojiCore 链接。将原版 `HistoricalAtlas/Gazetteer/places.lgp` 按原目录放在可执行文件旁。此次复用本机 Swift 静态库，核对地名志、区域投影、区域枚举和取消令牌四份源码与主树逐字一致。资源共 14,270 条，SHA-256 为 `21efa1e33ff7fe6d0bf0fc527f3c13b62279992a3625174b4b3bceea5c9d5f3a`。

两项探针通过。下表为 1600 × 900 画幅中通过区域和年份筛选的候选数，屏幕避让后可能更少。跨区域画幅会收进相邻地带，统计范围按经纬度裁切。

| 画幅 | 无年份 | 1560 | 1619 | 1870 |
| --- | ---: | ---: | ---: | ---: |
| 华夏 | 0 | 5 | 5 | 5 |
| 中国 | 13 | 18 | 19 | 18 |
| 欧洲 | 13 | 13 | 13 | 13 |
| 东亚及日本 | 12 | 17 | 18 | 17 |
| 日本详图 | 11 | 11 | 12 | 11 |
| 地中海 | 13 | 13 | 13 | 13 |
| 世界 | 28 | 33 | 34 | 33 |

专项还复测了 1024 × 768 日本图从 1618 年前进至 1870 年再退回 1560 年，检查坐标误差小于 0.002 地图单位、阈值、去重、候选次序和各关址起止界线。已有探针覆盖取消、缓存淘汰、画幅变化、日界线与沿河排字。两者均未在 Windows 上实绘 Metal 或 UIKit。真机仍需在三套主题分别查看城市标注开关、近景文字避让、跨年回放与关所退场。
