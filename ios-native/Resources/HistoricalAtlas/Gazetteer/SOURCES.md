# 列国纪 · 离线地名志

本目录的 `places.lgp` 供州郡查阅、古今异名检索和地图标注使用。它独立于建图用的 `cities_zh.json`，不会修改剧本、旧存档、模拟规则或开局城址。原有城市表中的 7,590 行没有计入下面的总数。

## 地理资料

九份基础地图资料均出自 [Natural Earth 1∶10,000,000 矢量数据](https://github.com/nvkelso/natural-earth-vector/tree/ca96624a56bd078437bca8184e78163e5039ad19/geojson)。Natural Earth 对其矢量和栅格数据作了[公有领域声明](https://www.naturalearthdata.com/about/terms-of-use/)。资料经筛选、合并和简化，中文名主要取自原始 `name_zh` 字段，原文名可用于搜索。河流与港口的中文名按脚本中的编号表对照原文名录入。欧洲水系的来源说明见下表。

| 资料与用途 | 本版独立条目 | 精度与适用范围 |
|---|---:|---|
| [居民点](https://www.naturalearthdata.com/downloads/10m-cultural-vectors/10m-populated-places/) | 7,230 | 城镇参考点。7,194 座城镇可与单一同代码现代区划匹配，其余留空。 |
| [一级行政区](https://www.naturalearthdata.com/downloads/10m-cultural-vectors/10m-admin-1-states-provinces/) | 4,257 | 用最大部分的面内点定位。名称按该版资料，仅供辨认现代方位。剧本中的归属查对应年份和本局控制权。 |
| [地貌范围、地貌点与高程点](https://www.naturalearthdata.com/downloads/10m-physical-vectors/10m-geography-regions/) | 1,877 处地貌、2 处山口 | 地貌范围为标注区。这组资料中的山口包括开伯尔与奇尔库特，新增的关隘见下节。 |
| [天然湖泊](https://www.naturalearthdata.com/downloads/10m-physical-vectors/10m-lakes/) | 509 | 排除标为水库的要素。保留湖中岛洞。湖面随季节和历史时期变化。 |
| [海域标注](https://www.naturalearthdata.com/downloads/10m-physical-vectors/) | 246 处海域、36 道海峡 | 保留濑户内海、台湾海峡和马六甲海峡等标注面。范围仅表示地名位置。 |
| [河流与湖泊中心线](https://www.naturalearthdata.com/downloads/10m-physical-vectors/10m-rivers-lake-centerlines/) | 49 | 只取列明编号的河流段。长江、黄河、莱茵河、多瑙河等多段合为各自一条记录，不跨空白连接。欧洲补充水系源含 European Commission JRC 的 CCM 2.1。 |
| [港口](https://www.naturalearthdata.com/downloads/10m-cultural-vectors/ports/) | 31 | 取原始港口编号和位置。部分点位是城市或港区概位，不能据此安放某年栈桥、城门或泊位。 |

## 山口与历史关址

除 Natural Earth 自带的 2 处山口外，另收录中国 7 处、日本 13 处、欧洲 13 处，合计 **35 处**。新增的 33 处采用 [Wikidata 结构化数据的 CC0 授权](https://www.wikidata.org/wiki/Wikidata:Licensing)，以实体编号和具体修订固定 P625 地球坐标，并在编译表 `PASSES` 中逐条列出。中文译名按原文适配，日本山口同时保留当地写法以供查找。若某一版有多个有效点且不能确定所指，则暂不收录。

现代地貌层的 28 处山口供各年代辨认地势，例如[箱根山口](https://www.wikidata.org/wiki/Special:EntityData/Q11284656.json?revision=2180190097)与[布伦纳山口](https://www.wikidata.org/wiki/Special:EntityData/Q212946.json?revision=2567935000)。它们不能用来推断当时的道路、关所或古岸线。下表 7 处是另有年代依据的关址。无年份时不显示这些关址。设有起始年但没有结束年的地名只表示该年代起有依据的遗址方位。年内开设或裁撤统一精确到年。

| 关址 | 可显示年代 | 依据及限制 |
|---|---|---|
| 剑门关 | 234 年起 | [文化和旅游部](https://sjfw.mct.gov.cn/site/dataservice/culdetails?curId=10&id=35055)记载诸葛亮曾设关。以[诸葛亮卒年](https://m.nanyang.gov.cn/2020/07-06/295653.html)为保守显示起点，确切设关年份待考。 |
| 居庸关 | 1345 年起 | 据[北京市文物局的关内云台登记](https://wwj.beijing.gov.cn/bjww/wwjzzcslm/1737418/1738088/1742737/523226/index.html)及[北京通史陈列的元代过街塔建成年](https://m.canalmuseum.org.cn/res/mpwork/be39852bcd974f12962108850c059dfb.pdf#page=139)设显示起点。更早关址另考。 |
| 嘉峪关关城 | 1372 年起 | 采用[甘肃文旅的关城防线始建年](https://www.gswbj.gov.cn/a/2024/08/21/21719.html)，与现代嘉峪关市点分开。 |
| 山海关 | 1381 年起 | [河北省文物局](https://wenwu.hebei.gov.cn/system/2023/10/16/030257948.shtml)记载的明代设关年代。 |
| 八达岭关城 | 1505 年起 | [北京市政府](https://www.beijing.gov.cn/renwen/rwzyd/lyjq/5A/bdlcc/202210/t20221018_2838198.html)记载的明代始建年。 |
| 不破关 | 701–789 年 | [关原町历史民俗学习馆](https://rekimin-sekigahara.jp/main/fuwa_no_seki/about/)记述八世纪初设置、789 年停用。取[大宝律令定制年](https://kotobank.jp/word/%E4%B8%8D%E7%A0%B4%E9%96%A2-128284)为本条起点。镰仓时期征费等其他用途不纳入。 |
| 箱根关所 | 1619–1869 年 | [箱根关所](https://www.hakonesekisyo.jp/english/)记载该点位的江户时期设置年代，[关所废止令](https://www.hakonesekisyo.jp/data_pdf/data_04_03_11_01.pdf#page=1)为其下限。1560 年的战国剧本仅可见附近的自然山口。 |

## 怎样计数与查找

- 共 **14,270 个地点**，对应 14,270 个不同的编号和经纬度组合、13,989 个不同的显示名。一个地点的多段线、多片区域、历代名称和原文名共用一个编号。重复的图幅分片按同一个 Natural Earth 编号归并。排除无中文名、水库、气象站、占位岛、极点和已发现的误译点等。
- 同一 Natural Earth 编号、同一 Wikidata 项、居民点共用的 GeoNames 编号、相同经纬度，以及同一国家代码内的同名城市和行政区，都只保留一条。另按纬度校正后的局部角距离合并 3.6 度以内的同名点，避免岛屿名、群岛与同名行政区重复计数。这项保守筛选可能省去部分真实的同名地点。异地同名的伦敦、太原等可按所在区域区分。
- 已有游戏沿革表 `EraCityNameResolver` 提供分年代称呼与异名。按江户查到东京、按北平查到北京，并不表明古城中心、城墙和现代参考点重合。原有沿革表中的部分早期名称反映同一区域的历史沿革，精确城址要逐年代另考。港湾、地貌、河道及区划均用现代参照层。
- `HistoricalGazetteer` 在首次读取时核验完整性。缺文件、格式损坏或校验不符时返回空值。检索先匹配全称、异名，再匹配前缀和片段。附近地点按经纬度计算，点位用球面距离，河段用局部投影的最近距离，面内距离为零。结果用于附近地名提示，航路由游戏的通行图计算。
- 3,164 段折线和环共 144,883 个顶点。河线按 0.002°、标注面按 0.012° 简化。两处在南极闭合时跨越整幅图的地貌只保留参考点。经纬度以十万分之一度保存，这是编码精度。轮廓和原始坐标仍受资料比例尺所限。

## 复做与核验

从仓库根目录使用 Python 3.12 与 Shapely 2.1.2。所有下载只进入本机忽略目录。编译器在读入前对照固定版本的九个 SHA-256，已有缓存一致时可直接离线重建。

```sh
python asset-pipeline/bake-historical-gazetteer.py --fetch
python asset-pipeline/bake-historical-gazetteer.py --check
```

另可运行 `python asset-pipeline/bake-historical-gazetteer.py --check --verify-passes` 联网核验 33 个固定修订的坐标及其唯一性。

本版 `places.lgp` 为 2,069,793 字节，SHA-256 为 `21efa1e33ff7fe6d0bf0fc527f3c13b62279992a3625174b4b3bceea5c9d5f3a`。格式由四字节 `LGP1`、小端条数、按显示级别和编号排序的条目、末尾 32 字节正文摘要组成。每条携带编号、坐标、显示级别、类别、UTF-8 名称及可选路径。编号前缀 `ne:` 对应源要素，`river:` 后接编译表所列首段编号。`wd:Q` 对应 Wikidata 实体号。此类编号的最高位置 1，条目头后跟两个 16 位有符号年值，0 代表对应一侧没有限制。

对应测试在 `ios-native/Core/Tests/LieguojiCoreTests/HistoricalGazetteerTests.swift`，核验条数、重复项、古今名与异地同名、八处重点水域、关所年代与附近山口、跨日界线及损坏回退。
