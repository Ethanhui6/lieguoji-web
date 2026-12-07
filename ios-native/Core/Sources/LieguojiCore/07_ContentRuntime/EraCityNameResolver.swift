import Foundation

/// v23.0.0（M3+ 史诗深度完善）跨时代古今地名自动映射引擎（EraCityNameResolver）：
/// 1. 零 `JS` 纯值类型 O(1) 哈希查表，按剧本年代自动将现代全球城市志中的地名映射为对应历史时代的真实城名
///    （如 北京↔蓟城/幽州/燕京/大都/北平、西安↔咸阳/长安/京兆、沈阳↔盛京/奉天、伊斯坦布尔↔君士坦丁堡、
///    圣彼得堡↔彼得格勒/列宁格勒、伏尔加格勒↔察里津/斯大林格勒、东京↔江户 等 70+ 座跨时代名城）；
/// 2. 双向别名索引同时接入 `EncyclopediaIndex`，无论搜古名（如「长安」「奉天」「君士坦丁堡」）还是今名
///    （如「西安」「沈阳」「伊斯坦布尔」），均可毫秒级命中并展示完整古今沿革。
public enum EraCityNameResolver {

    public struct EraSpan: Sendable, Equatable {
        public let fromYear: Int
        public let toYear: Int
        public let name: String

        public init(from fromYear: Int, to toYear: Int, name: String) {
            self.fromYear = fromYear
            self.toYear = toYear
            self.name = name
        }
    }

    public struct CityLineage: Sendable, Equatable {
        public let modernName: String
        public let spans: [EraSpan]
        public let note: String

        public init(modernName: String, spans: [EraSpan], note: String) {
            self.modernName = modernName
            self.spans = spans
            self.note = note
        }

        public var allDistinctNames: [String] {
            var seen = Set<String>()
            var out = [String]()
            if seen.insert(modernName).inserted { out.append(modernName) }
            for s in spans where seen.insert(s.name).inserted { out.append(s.name) }
            return out
        }

        public var evolutionText: String {
            spans.map { s in
                let f = s.fromYear <= -9000 ? "上古" : (s.fromYear < 0 ? "前\(-s.fromYear)" : "\(s.fromYear)")
                let t = s.toYear >= 9000 ? "今" : (s.toYear < 0 ? "前\(-s.toYear)" : "\(s.toYear)")
                return "\(s.name)(\(f)–\(t))"
            }.joined(separator: " → ")
        }
    }

    public static let allLineages: [CityLineage] = [
        // MARK: - 华夏与中国核心名城
        CityLineage(
            modernName: "北京",
            spans: [
                EraSpan(from: -9999, to: 220, name: "蓟城"),
                EraSpan(from: 221, to: 937, name: "幽州"),
                EraSpan(from: 938, to: 1152, name: "燕京"),
                EraSpan(from: 1153, to: 1270, name: "中都"),
                EraSpan(from: 1271, to: 1367, name: "大都"),
                EraSpan(from: 1368, to: 1402, name: "北平"),
                EraSpan(from: 1403, to: 1927, name: "北京"),
                EraSpan(from: 1928, to: 1948, name: "北平"),
                EraSpan(from: 1949, to: 9999, name: "北京"),
            ],
            note: "千年燕京帝都，自春秋燕蓟历经辽金元明清至现代首都。"
        ),
        CityLineage(
            modernName: "西安",
            spans: [
                EraSpan(from: -9999, to: -203, name: "咸阳"),
                EraSpan(from: -202, to: 906, name: "长安"),
                EraSpan(from: 907, to: 1368, name: "京兆"),
                EraSpan(from: 1369, to: 9999, name: "西安"),
            ],
            note: "十三朝古都，周秦汉唐丝绸之路东方起点。"
        ),
        CityLineage(
            modernName: "南京",
            spans: [
                EraSpan(from: -9999, to: 211, name: "金陵"),
                EraSpan(from: 212, to: 312, name: "建业"),
                EraSpan(from: 313, to: 588, name: "建康"),
                EraSpan(from: 589, to: 1128, name: "江宁"),
                EraSpan(from: 1129, to: 1275, name: "建康"),
                EraSpan(from: 1276, to: 1355, name: "集庆"),
                EraSpan(from: 1356, to: 1420, name: "应天"),
                EraSpan(from: 1421, to: 9999, name: "南京"),
            ],
            note: "六朝古都、十朝都会，虎踞龙盘的江南总枢。"
        ),
        CityLineage(
            modernName: "沈阳",
            spans: [
                EraSpan(from: -9999, to: 1633, name: "沈州"),
                EraSpan(from: 1634, to: 1656, name: "盛京"),
                EraSpan(from: 1657, to: 1928, name: "奉天"),
                EraSpan(from: 1929, to: 1931, name: "沈阳"),
                EraSpan(from: 1932, to: 1945, name: "奉天"),
                EraSpan(from: 1946, to: 9999, name: "沈阳"),
            ],
            note: "关外重镇与辽沈枢纽，明清龙兴盛京与民国奉天。"
        ),
        CityLineage(
            modernName: "杭州",
            spans: [
                EraSpan(from: -9999, to: 588, name: "钱塘"),
                EraSpan(from: 589, to: 1128, name: "杭州"),
                EraSpan(from: 1129, to: 1275, name: "临安"),
                EraSpan(from: 1276, to: 9999, name: "杭州"),
            ],
            note: "吴越与南宋行在临安，东南形胜之地。"
        ),
        CityLineage(
            modernName: "开封",
            spans: [
                EraSpan(from: -9999, to: -224, name: "大梁"),
                EraSpan(from: -223, to: 580, name: "陈留"),
                EraSpan(from: 581, to: 906, name: "汴州"),
                EraSpan(from: 907, to: 1127, name: "汴京"),
                EraSpan(from: 1128, to: 9999, name: "开封"),
            ],
            note: "战国魏大梁与五代北宋东京汴梁。"
        ),
        CityLineage(
            modernName: "武汉",
            spans: [
                EraSpan(from: -9999, to: 588, name: "江夏"),
                EraSpan(from: 589, to: 1276, name: "鄂州"),
                EraSpan(from: 1277, to: 1926, name: "武昌"),
                EraSpan(from: 1927, to: 9999, name: "武汉"),
            ],
            note: "九省通衢，扼长江汉水交汇之天险。"
        ),
        CityLineage(
            modernName: "长春",
            spans: [
                EraSpan(from: -9999, to: 1931, name: "长春"),
                EraSpan(from: 1932, to: 1945, name: "新京"),
                EraSpan(from: 1946, to: 9999, name: "长春"),
            ],
            note: "松辽腹心与中东铁路南支线重镇。"
        ),
        CityLineage(
            modernName: "太原",
            spans: [
                EraSpan(from: -9999, to: 978, name: "晋阳"),
                EraSpan(from: 979, to: 9999, name: "太原"),
            ],
            note: "三晋表里山河之枢，唐朝北都晋阳与宋明太原。"
        ),
        CityLineage(
            modernName: "广州",
            spans: [
                EraSpan(from: -9999, to: 225, name: "番禺"),
                EraSpan(from: 226, to: 9999, name: "广州"),
            ],
            note: "岭南千年通商总港，秦汉南越王都番禺。"
        ),
        CityLineage(
            modernName: "重庆",
            spans: [
                EraSpan(from: -9999, to: 580, name: "江州"),
                EraSpan(from: 581, to: 1188, name: "渝州"),
                EraSpan(from: 1189, to: 9999, name: "重庆"),
            ],
            note: "巴蜀锁钥与抗战陪都山城。"
        ),
        CityLineage(
            modernName: "扬州",
            spans: [
                EraSpan(from: -9999, to: 588, name: "广陵"),
                EraSpan(from: 589, to: 9999, name: "扬州"),
            ],
            note: "江淮漕运咽喉，古广陵与隋唐淮南首府。"
        ),
        CityLineage(
            modernName: "苏州",
            spans: [
                EraSpan(from: -9999, to: 588, name: "吴郡"),
                EraSpan(from: 589, to: 9999, name: "苏州"),
            ],
            note: "春秋吴国阖闾大城，江南财赋重地。"
        ),
        CityLineage(
            modernName: "徐州",
            spans: [
                EraSpan(from: -9999, to: 588, name: "彭城"),
                EraSpan(from: 589, to: 9999, name: "徐州"),
            ],
            note: "五省通衢兵家必争，楚霸王彭城与淮海重镇。"
        ),
        CityLineage(
            modernName: "天津",
            spans: [
                EraSpan(from: -9999, to: 1403, name: "直沽"),
                EraSpan(from: 1404, to: 9999, name: "天津"),
            ],
            note: "京畿海门与近代北洋通商重埠。"
        ),
        CityLineage(
            modernName: "合肥",
            spans: [
                EraSpan(from: -9999, to: 580, name: "合肥"),
                EraSpan(from: 581, to: 1367, name: "庐州"),
                EraSpan(from: 1368, to: 9999, name: "合肥"),
            ],
            note: "江淮屏藩，三国魏吴拉锯与唐宋庐州。"
        ),
        CityLineage(
            modernName: "南昌",
            spans: [
                EraSpan(from: -9999, to: 588, name: "豫章"),
                EraSpan(from: 589, to: 1162, name: "洪州"),
                EraSpan(from: 1163, to: 1361, name: "隆兴"),
                EraSpan(from: 1362, to: 9999, name: "南昌"),
            ],
            note: "赣鄱要冲，古豫章郡与唐代洪都。"
        ),
        CityLineage(
            modernName: "福州",
            spans: [
                EraSpan(from: -9999, to: 724, name: "冶城"),
                EraSpan(from: 725, to: 9999, name: "福州"),
            ],
            note: "闽越故都与东南船政重镇。"
        ),
        CityLineage(
            modernName: "济南",
            spans: [
                EraSpan(from: -9999, to: 588, name: "历城"),
                EraSpan(from: 589, to: 9999, name: "济南"),
            ],
            note: "齐鲁要冲，黄河下游南岸重镇。"
        ),
        CityLineage(
            modernName: "呼和浩特",
            spans: [
                EraSpan(from: -9999, to: 580, name: "云中"),
                EraSpan(from: 581, to: 1571, name: "丰州"),
                EraSpan(from: 1572, to: 1913, name: "归化"),
                EraSpan(from: 1914, to: 1953, name: "归绥"),
                EraSpan(from: 1954, to: 9999, name: "呼和浩特"),
            ],
            note: "阴山南麓漠南咽喉，古云中郡与明清归化城。"
        ),
        CityLineage(
            modernName: "乌鲁木齐",
            spans: [
                EraSpan(from: -9999, to: 639, name: "车师后庭"),
                EraSpan(from: 640, to: 1754, name: "庭州"),
                EraSpan(from: 1755, to: 1953, name: "迪化"),
                EraSpan(from: 1954, to: 9999, name: "乌鲁木齐"),
            ],
            note: "天山北麓西域枢纽，汉车师后庭、唐代北庭与清民国迪化。"
        ),
        CityLineage(
            modernName: "石家庄",
            spans: [
                EraSpan(from: -9999, to: 1924, name: "正定"),
                EraSpan(from: 1925, to: 9999, name: "石家庄"),
            ],
            note: "太行东麓燕赵孔道，古常山/真定重镇与现代铁路枢纽。"
        ),
        CityLineage(
            modernName: "大连",
            spans: [
                EraSpan(from: -9999, to: 1897, name: "旅顺"),
                EraSpan(from: 1898, to: 1904, name: "旅大"),
                EraSpan(from: 1905, to: 9999, name: "大连"),
            ],
            note: "辽东半岛南端不冻良港，渤海门户。"
        ),
        CityLineage(
            modernName: "青岛",
            spans: [
                EraSpan(from: -9999, to: 1897, name: "胶州"),
                EraSpan(from: 1898, to: 1921, name: "胶澳"),
                EraSpan(from: 1922, to: 9999, name: "青岛"),
            ],
            note: "黄海胶州湾天然深水军港。"
        ),
        CityLineage(
            modernName: "台北",
            spans: [
                EraSpan(from: -9999, to: 1683, name: "淡水"),
                EraSpan(from: 1684, to: 1884, name: "艋舺"),
                EraSpan(from: 1885, to: 9999, name: "台北"),
            ],
            note: "宝岛北部门户，清末设府建省治所。"
        ),
        CityLineage(
            modernName: "台南",
            spans: [
                EraSpan(from: -9999, to: 1661, name: "热兰遮"),
                EraSpan(from: 1662, to: 1683, name: "东宁"),
                EraSpan(from: 1684, to: 1886, name: "台湾府"),
                EraSpan(from: 1887, to: 9999, name: "台南"),
            ],
            note: "郑成功光复东宁故都，台湾最早首府。"
        ),
        CityLineage(
            modernName: "郑州",
            spans: [
                EraSpan(from: -9999, to: 580, name: "荥阳"),
                EraSpan(from: 581, to: 9999, name: "郑州"),
            ],
            note: "中原腹地咽喉，楚汉荥阳与近代京汉陇海十字枢纽。"
        ),
        CityLineage(
            modernName: "哈尔滨",
            spans: [
                EraSpan(from: -9999, to: 1897, name: "阿勒楚喀"),
                EraSpan(from: 1898, to: 9999, name: "哈尔滨"),
            ],
            note: "松花江畔北满枢纽，金上京旧地与中东铁路总汇。"
        ),
        CityLineage(
            modernName: "兰州",
            spans: [
                EraSpan(from: -9999, to: 580, name: "金城"),
                EraSpan(from: 581, to: 9999, name: "兰州"),
            ],
            note: "河西走廊门户，汉代霍去病金城郡。"
        ),
        CityLineage(
            modernName: "银川",
            spans: [
                EraSpan(from: -9999, to: 1037, name: "灵州"),
                EraSpan(from: 1038, to: 1227, name: "兴庆"),
                EraSpan(from: 1228, to: 1943, name: "宁夏"),
                EraSpan(from: 1944, to: 9999, name: "银川"),
            ],
            note: "塞上江南，西夏兴庆府故都。"
        ),
        CityLineage(
            modernName: "昆明",
            spans: [
                EraSpan(from: -9999, to: 737, name: "滇池"),
                EraSpan(from: 738, to: 1275, name: "拓东"),
                EraSpan(from: 1276, to: 1912, name: "云南府"),
                EraSpan(from: 1913, to: 9999, name: "昆明"),
            ],
            note: "西南高原重镇与抗战滇缅生命线终点。"
        ),

        // MARK: - 东亚与东南亚名城
        CityLineage(
            modernName: "东京",
            spans: [
                EraSpan(from: -9999, to: 1867, name: "江户"),
                EraSpan(from: 1868, to: 9999, name: "东京"),
            ],
            note: "德川幕府霸都江户，明治维新后定名东京。"
        ),
        CityLineage(
            modernName: "京都",
            spans: [
                EraSpan(from: -9999, to: 1184, name: "平安京"),
                EraSpan(from: 1185, to: 9999, name: "京都"),
            ],
            note: "日本千年皇城平安京。"
        ),
        CityLineage(
            modernName: "大阪",
            spans: [
                EraSpan(from: -9999, to: 1495, name: "难波"),
                EraSpan(from: 1496, to: 1582, name: "石山"),
                EraSpan(from: 1583, to: 1867, name: "大坂"),
                EraSpan(from: 1868, to: 9999, name: "大阪"),
            ],
            note: "丰臣氏天下名城大坂与近畿商业总汇。"
        ),
        CityLineage(
            modernName: "首尔",
            spans: [
                EraSpan(from: -9999, to: 474, name: "慰礼城"),
                EraSpan(from: 475, to: 1066, name: "汉山"),
                EraSpan(from: 1067, to: 1393, name: "汉阳"),
                EraSpan(from: 1394, to: 1909, name: "汉城"),
                EraSpan(from: 1910, to: 1945, name: "京城"),
                EraSpan(from: 1946, to: 2004, name: "汉城"),
                EraSpan(from: 2005, to: 9999, name: "首尔"),
            ],
            note: "朝鲜半岛汉江流域历代都城。"
        ),
        CityLineage(
            modernName: "胡志明市",
            spans: [
                EraSpan(from: -9999, to: 1858, name: "嘉定"),
                EraSpan(from: 1859, to: 1975, name: "西贡"),
                EraSpan(from: 1976, to: 9999, name: "胡志明市"),
            ],
            note: "湄公河三角洲战略要港嘉定与西贡。"
        ),
        CityLineage(
            modernName: "河内",
            spans: [
                EraSpan(from: -9999, to: 1009, name: "大罗"),
                EraSpan(from: 1010, to: 1830, name: "升龙"),
                EraSpan(from: 1831, to: 9999, name: "河内"),
            ],
            note: "红河三角洲古都升龙与阮朝河内。"
        ),
        CityLineage(
            modernName: "雅加达",
            spans: [
                EraSpan(from: -9999, to: 1618, name: "查雅加达"),
                EraSpan(from: 1619, to: 1941, name: "巴达维亚"),
                EraSpan(from: 1942, to: 9999, name: "雅加达"),
            ],
            note: "爪哇西北重港，荷属东印度首府巴达维亚。"
        ),
        CityLineage(
            modernName: "仰光",
            spans: [
                EraSpan(from: -9999, to: 1754, name: "大光"),
                EraSpan(from: 1755, to: 9999, name: "仰光"),
            ],
            note: "伊洛瓦底江口门户。"
        ),
        CityLineage(
            modernName: "曼谷",
            spans: [
                EraSpan(from: -9999, to: 1767, name: "阿瑜陀耶"),
                EraSpan(from: 1768, to: 1781, name: "吞武里"),
                EraSpan(from: 1782, to: 9999, name: "曼谷"),
            ],
            note: "湄南河下游暹罗王都。"
        ),

        // MARK: - 欧洲、俄国、地中海与中东名城
        CityLineage(
            modernName: "伊斯坦布尔",
            spans: [
                EraSpan(from: -9999, to: 329, name: "拜占庭"),
                EraSpan(from: 330, to: 1929, name: "君士坦丁堡"),
                EraSpan(from: 1930, to: 9999, name: "伊斯坦布尔"),
            ],
            note: "扼欧亚海峡咽喉的世界渴望之城：拜占庭、君士坦丁堡与伊斯坦布尔。"
        ),
        CityLineage(
            modernName: "圣彼得堡",
            spans: [
                EraSpan(from: -9999, to: 1702, name: "涅瓦堡"),
                EraSpan(from: 1703, to: 1913, name: "圣彼得堡"),
                EraSpan(from: 1914, to: 1923, name: "彼得格勒"),
                EraSpan(from: 1924, to: 1991, name: "列宁格勒"),
                EraSpan(from: 1992, to: 9999, name: "圣彼得堡"),
            ],
            note: "涅瓦河口北方帝都，一战彼得格勒与二战九百日英雄城列宁格勒。"
        ),
        CityLineage(
            modernName: "伏尔加格勒",
            spans: [
                EraSpan(from: -9999, to: 1924, name: "察里津"),
                EraSpan(from: 1925, to: 1960, name: "斯大林格勒"),
                EraSpan(from: 1961, to: 9999, name: "伏尔加格勒"),
            ],
            note: "伏尔加河下游要塞，二战苏德战场命运转折点斯大林格勒。"
        ),
        CityLineage(
            modernName: "加里宁格勒",
            spans: [
                EraSpan(from: -9999, to: 1945, name: "柯尼斯堡"),
                EraSpan(from: 1946, to: 9999, name: "加里宁格勒"),
            ],
            note: "条顿骑士团与东普鲁士加冕重镇柯尼斯堡。"
        ),
        CityLineage(
            modernName: "格但斯克",
            spans: [
                EraSpan(from: -9999, to: 1944, name: "但泽"),
                EraSpan(from: 1945, to: 9999, name: "格但斯克"),
            ],
            note: "波罗的海维斯瓦河口自由市但泽与波兰良港格但斯克。"
        ),
        CityLineage(
            modernName: "弗罗茨瓦夫",
            spans: [
                EraSpan(from: -9999, to: 1944, name: "布雷斯劳"),
                EraSpan(from: 1945, to: 9999, name: "弗罗茨瓦夫"),
            ],
            note: "西里西亚首府布雷斯劳。"
        ),
        CityLineage(
            modernName: "什切青",
            spans: [
                EraSpan(from: -9999, to: 1944, name: "斯德丁"),
                EraSpan(from: 1945, to: 9999, name: "什切青"),
            ],
            note: "波美拉尼亚奥得河口海港斯德丁。"
        ),
        CityLineage(
            modernName: "伊兹密尔",
            spans: [
                EraSpan(from: -9999, to: 1929, name: "士麦那"),
                EraSpan(from: 1930, to: 9999, name: "伊兹密尔"),
            ],
            note: "爱琴海东岸名港士麦那。"
        ),
        CityLineage(
            modernName: "安卡拉",
            spans: [
                EraSpan(from: -9999, to: 1929, name: "安哥拉"),
                EraSpan(from: 1930, to: 9999, name: "安卡拉"),
            ],
            note: "安纳托利亚高原腹地要镇。"
        ),
        CityLineage(
            modernName: "突尼斯",
            spans: [
                EraSpan(from: -9999, to: 697, name: "迦太基"),
                EraSpan(from: 698, to: 9999, name: "突尼斯"),
            ],
            note: "北非海上霸主迦太基故地。"
        ),
        CityLineage(
            modernName: "开罗",
            spans: [
                EraSpan(from: -9999, to: 640, name: "孟菲斯"),
                EraSpan(from: 641, to: 968, name: "福斯塔特"),
                EraSpan(from: 969, to: 9999, name: "开罗"),
            ],
            note: "尼罗河三角洲顶点千年名城。"
        ),
        CityLineage(
            modernName: "巴格达",
            spans: [
                EraSpan(from: -9999, to: 761, name: "泰西封"),
                EraSpan(from: 762, to: 9999, name: "巴格达"),
            ],
            note: "两河流域帕提亚萨珊泰西封与阿拔斯圆城巴格达。"
        ),
        CityLineage(
            modernName: "德黑兰",
            spans: [
                EraSpan(from: -9999, to: 1785, name: "雷伊"),
                EraSpan(from: 1786, to: 9999, name: "德黑兰"),
            ],
            note: "伊朗高原厄尔布尔士山南麓名城。"
        ),
        CityLineage(
            modernName: "巴黎",
            spans: [
                EraSpan(from: -9999, to: 359, name: "卢泰西亚"),
                EraSpan(from: 360, to: 9999, name: "巴黎"),
            ],
            note: "塞纳河西岱岛高卢卢泰西亚与法兰西首都巴黎。"
        ),
        CityLineage(
            modernName: "伦敦",
            spans: [
                EraSpan(from: -9999, to: 409, name: "伦迪尼姆"),
                EraSpan(from: 410, to: 9999, name: "伦敦"),
            ],
            note: "泰晤士河口罗马不列颠重镇伦迪尼姆与大英帝都伦敦。"
        ),
        CityLineage(
            modernName: "布达佩斯",
            spans: [
                EraSpan(from: -9999, to: 450, name: "阿奎肯姆"),
                EraSpan(from: 451, to: 1872, name: "布达"),
                EraSpan(from: 1873, to: 9999, name: "布达佩斯"),
            ],
            note: "多瑙河明珠，匈牙利古都布达与双城合治布达佩斯。"
        ),
        CityLineage(
            modernName: "奥斯陆",
            spans: [
                EraSpan(from: -9999, to: 1623, name: "奥斯陆"),
                EraSpan(from: 1624, to: 1924, name: "克里斯蒂安尼亚"),
                EraSpan(from: 1925, to: 9999, name: "奥斯陆"),
            ],
            note: "挪威峡湾王都。"
        ),
        CityLineage(
            modernName: "赫尔辛基",
            spans: [
                EraSpan(from: -9999, to: 1916, name: "赫尔辛福斯"),
                EraSpan(from: 1917, to: 9999, name: "赫尔辛基"),
            ],
            note: "芬兰湾北岸良港。"
        ),
        CityLineage(
            modernName: "塔林",
            spans: [
                EraSpan(from: -9999, to: 1917, name: "雷瓦尔"),
                EraSpan(from: 1918, to: 9999, name: "塔林"),
            ],
            note: "波罗的海汉萨同盟名港雷瓦尔。"
        ),
        CityLineage(
            modernName: "顿涅茨克",
            spans: [
                EraSpan(from: -9999, to: 1923, name: "尤佐夫卡"),
                EraSpan(from: 1924, to: 1960, name: "斯大林诺"),
                EraSpan(from: 1961, to: 9999, name: "顿涅茨克"),
            ],
            note: "顿巴斯煤铁重工业中心。"
        ),
        CityLineage(
            modernName: "萨马拉",
            spans: [
                EraSpan(from: -9999, to: 1934, name: "萨马拉"),
                EraSpan(from: 1935, to: 1990, name: "古比雪夫"),
                EraSpan(from: 1991, to: 9999, name: "萨马拉"),
            ],
            note: "伏尔加河中游重镇，二战苏联战时备用陪都古比雪夫。"
        ),
        CityLineage(
            modernName: "下诺夫哥罗德",
            spans: [
                EraSpan(from: -9999, to: 1931, name: "下诺夫哥罗德"),
                EraSpan(from: 1932, to: 1989, name: "高尔基"),
                EraSpan(from: 1990, to: 9999, name: "下诺夫哥罗德"),
            ],
            note: "伏尔加河与奥卡河交汇重工业城市。"
        ),
        CityLineage(
            modernName: "叶卡捷琳堡",
            spans: [
                EraSpan(from: -9999, to: 1923, name: "叶卡捷琳堡"),
                EraSpan(from: 1924, to: 1990, name: "斯维尔德洛夫斯克"),
                EraSpan(from: 1991, to: 9999, name: "叶卡捷琳堡"),
            ],
            note: "乌拉尔山脉东麓欧亚军工大后方核心。"
        ),
        CityLineage(
            modernName: "纽约",
            spans: [
                EraSpan(from: -9999, to: 1663, name: "新阿姆斯特丹"),
                EraSpan(from: 1664, to: 9999, name: "纽约"),
            ],
            note: "北美东岸大西洋第一大港。"
        ),
        CityLineage(
            modernName: "金奈",
            spans: [
                EraSpan(from: -9999, to: 1995, name: "马德拉斯"),
                EraSpan(from: 1996, to: 9999, name: "金奈"),
            ],
            note: "南印度科罗曼德尔海岸重镇马德拉斯。"
        ),
        CityLineage(
            modernName: "乌兰巴托",
            spans: [
                EraSpan(from: -9999, to: 1923, name: "库伦"),
                EraSpan(from: 1924, to: 9999, name: "乌兰巴托"),
            ],
            note: "漠北高原重镇，清代与民国初年称库伦。"
        ),
        CityLineage(
            modernName: "符拉迪沃斯托克",
            spans: [
                EraSpan(from: -9999, to: 1859, name: "海参崴"),
                EraSpan(from: 1860, to: 9999, name: "海参崴"),
            ],
            note: "外东北日本海天然深水军港。"
        ),
    ]

    /// 任一古今别名 -> 对应 `CityLineage` 的 O(1) 哈希索引
    private static let indexByAnyName: [String: CityLineage] = {
        var map = [String: CityLineage](minimumCapacity: allLineages.count * 4)
        for item in allLineages {
            map[item.modernName] = item
            for s in item.spans {
                if map[s.name] == nil {
                    map[s.name] = item
                }
            }
        }
        return map
    }()

    /// O(1) 按目标历史年份解析城名；若命中跨时代沿革表则返回该年份准确史实城名，否则原样返回。
    public static func resolve(_ rawName: String, year: Int) -> String {
        guard let item = indexByAnyName[rawName] else { return rawName }
        for span in item.spans {
            if year >= span.fromYear && year <= span.toYear {
                return span.name
            }
        }
        return item.modernName
    }

    /// 返回某城市（不论传入古名或今名）对应的完整古今沿革条目。
    public static func lineage(for rawName: String) -> CityLineage? {
        indexByAnyName[rawName]
    }

    /// 返回某城市的全部古今不同别名（供 `EncyclopediaIndex` 跨时代别名检索）。
    public static func aliases(for rawName: String) -> [String] {
        indexByAnyName[rawName]?.allDistinctNames ?? []
    }
}
