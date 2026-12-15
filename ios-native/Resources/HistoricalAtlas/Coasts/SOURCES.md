# 列国纪 · 七区地理底图

这些文件仅描述现代自然地理。剧本的年代、势力、政区与城址独立存放。画幅只规定所展示的范围。现代国界和行政界不参与历史领土划分。

## 随包地理数据

- [NOAA ETOPO1 全球高程与海深](https://coastwatch.pfeg.noaa.gov/erddap/griddap/etopo180.html)（冰面版）。日本取 2′，亚欧大陆及邻海取 6′，全球与太平洋东部取 12′。在项目根目录运行 `node scripts/bake-regional-relief.mjs` 可校对三个原始文件的 SHA-256 并重建 `jp.dem`、`eur.dem` 和 `global.dem`。每个采样点以 1 字节存储推演所用相对高度。陆海分类以岸线为准。
- 新局使用详览的投影，按每个格心反查高程、海陆、原年代归属与旧政区。旧画幅外没有可信归属的陆地保留未分配。低分辨率下部分小岛以一个格子代表，详览保留岸线原形。地貌来自现代测绘，不能代替逐年代的地貌复原。

- [Natural Earth](https://www.naturalearthdata.com/downloads/10m-physical-vectors/) 的 1∶10,000,000 陆地、湖泊、河流及湖心线数据。[公有领域使用说明](https://www.naturalearthdata.com/about/terms-of-use/)。取陆地、非水库湖泊和天然河流，排除零经线与赤道交点的定位占位多边形。全球图保留南极洲。太平洋图沿东经展开至 212°，对应西经 148°。
- 「国土数値情報（行政区域データ）」（国土交通省）（https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N03-2026.html）を加工して作成。[Geodata](https://geo.maderaojen.me/en/) 转换版 [jp-prefectures 2026-08-04.1](https://geo.maderaojen.me/datasets/jp-prefectures/releases/v1/2026-08-04.1/data.geojson)。合并 47 都道府县，保留日本本土画幅内的群岛海岸，去除现代府县内界。该文件不能用来判定 1560 年大名领地。
- 「国土数値情報（湖沼データ）」（国土交通省）（https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-W09-v2_2.html）を加工して作成。[W09-05 全国版](https://nlftp.mlit.go.jp/ksj/gml/data/W09/W09-05/W09-05_GML.zip) 的 GML 按名称选取 34 处天然湖泊，保留湖中岛屿，未将现代水库名录整体引入战国图。JGD2000 经纬度在本图比例尺下近似使用。历史湖面、围垦和古河道尚需逐年代考证。

## 制作与复核

1. 在仓库根目录用 Python 3 和 Shapely 2.1.2 执行 `python asset-pipeline/bake-regional-coasts.py --fetch`。五份地理数据的原始文件路径、下载地址及 SHA-256 见脚本 `INPUTS`。已缓存的数据可离线复做。上游改版导致校验失败时先核对内容再升级。
2. `LGC1` 的坐标为 1/100000 度有符号定点数，属于存储精度。图形精度受源数据比例尺限制。48 字节小端头记录格式、战区、画幅、路径数、顶点数。每条路径以图层号和顶点数开头。陆地和湖泊分别按奇偶规则填充。文件末尾存放前文的 SHA-256。世界详览使用 [Equal Earth](https://proj.org/en/stable/operations/projections/eqearth.html)，六区详览使用球面[兰伯特方位等积投影](https://proj.org/en/stable/operations/projections/laea.html)。官方历史新局把同一投影等比放进实际网格，按格心反算并查同一套轮廓。旧存档保留原框。
3. 将 `ios-native/Tests/RegionalCoastlineProbe.swift` 与当前 LieguojiCore 链接。向可执行文件传入 `ios-native/Resources` 和本机输出 JSON 路径。开局检查使用同目录的 `RegionalCreationProbe.swift`，将 HistoricalAtlas/Coasts 放在探针的应用资源目录，传入 Resources 路径。
4. 另用 [GSHHG 2.3.7](https://www.soest.hawaii.edu/pwessel/gshhg/) 的[完整二进制档](https://github.com/GenericMappingTools/gshhg-gmt/releases/download/2.3.7/gshhg-bin-2.3.7.zip) 作独立水陆检查。执行 `python asset-pipeline/audit-regional-sites.py 原点.json gshhg-bin-2.3.7.zip 对照.json --review docs/HISTORICAL_GEO_SITE_REVIEW_42_1_4.md`，需 NumPy 和 Shapely。对照结果只列剧本原坐标的水陆分类。GSHHG 轮廓没有写入随包文件。两份资料判断不一致的地方需要更细的当地资料。

## 剧本城址与据点

地理坐标按经度、纬度排列。下列点用于定位城市或城址。它们不决定历史国界，也不代表各时期所有行政机关的具体所在地。

- 日本战国（1560）的诹访据点取[上原城跡](https://geoshape.ex.nii.ac.jp/nrct-poi/resource/20/200000115700.html) 138.149006、36.008835。『日本歴史地名大系』施設・地点項目データセット（CODH作成） doi:10.20676/00000456，[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)。换用游戏的经纬度顺序及中文地名。[茅野市历史](https://www.city.chino.lg.jp/site/chinomiryoku/2017.html)记载武田氏以此为据点。[高岛城](https://www.city.suwa.lg.jp/site/enjoy/4446.html?id=1348)建成时间晚于本剧本。
- 澳门（1937）取联合国教科文组织[澳门历史城区第一区](https://whc.unesco.org/en/list/1110/maps/)的参考点。东经 113°32′11″、北纬 22°11′28″，换算为 113.536389、22.191111。该点用作旧城位置参考。
- 欧洲四个城市点取自 [GeoNames](https://www.geonames.org/)，[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)。改用中文与游戏内的经纬度顺序。[哥本哈根](https://www.geonames.org/2618425/copenhagen.html) 12.56553、55.67594，[奥斯陆](https://www.geonames.org/3143244/oslo.html) 10.74609、59.91273，[赫尔辛基](https://www.geonames.org/658225/helsinki.html) 24.93545、60.16952，[里斯本](https://www.geonames.org/2267057/lisbon.html) −9.1498、38.72509。现代市区参考点用来纠正过粗坐标造成的海上落点。城名依剧本年份取游戏已有的时代译名。参照[奥斯陆市档案](https://www.oslo.kommune.no/OBA/tobias/tobiasartikler/pdf_arkiv/Tobias2014.pdf#page=22)和[赫尔辛基市史](https://historia.hel.fi/en/kaannekohdat/1800-luku/1812-capital-city)。
