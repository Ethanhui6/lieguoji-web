import Foundation

/// v23.0.0（Stage M3+ 24 剧本满血补完）新增 8 部纵贯两千六百年的旗舰历史剧本（`expansionScenariosV23`）：
/// 1. `chunqiu_632bce`   《春秋争霸 · 城濮之战》（公元前632年 · 华夏 · 10国）
/// 2. `hanwu_133bce`     《汉武大帝 · 漠南决战》（公元前133年 · 中国 · 8国）
/// 3. `wudai_936`        《五代十国 · 燕云风云》（公元936年 · 华夏 · 10国）
/// 4. `opium_1840`       《鸦片战争 · 千年变局》（公元1840年 · 东亚 · 8国）
/// 5. `jiawu_1894`       《甲午风云 · 黄海决战》（公元1894年 · 东亚 · 7国）
/// 6. `beifa_1927`       《北伐中原 · 龙战于野》（公元1927年 · 中国 · 9国）
/// 7. `liberation_1946`  《解放战争 · 决战中原》（公元1946年 · 中国 · 6国）
/// 8. `cuban_1962`       《古巴导弹危机 · 十三日悬崖》（公元1962年 · 世界全图 · 14国）
/// 连同 12 部核心剧本与 4 部 v22 旗舰剧本，内置官方历史剧本正式达成完整 **24 部**（叠加 HotPack 热更可无限扩展）。
extension HistoricalScenarios {

    public static let expansionScenariosV23: [HistoricalScenario] = [
        china1937,
        chunqiu632BCE,
        hanwu133BCE,
        wudai936,
        opium1840,
        jiawu1894,
        beifa1927,
        liberation1946,
        cuban1962,
    ]

    // 剧本 25（v39.0.4 旗舰）：全面抗战 · 卢沟桥事变（1937年7月7日 · 中国精图 · 19势力全实景还原）
    private static let china1937 = HistoricalScenario(
        id: "china_1937",
        title: "全面抗战 · 卢沟桥事变",
        subtitle: "1937年7月7日 · 平津局势与国共合作谈判 · 19势力精绘",
        region: .china,
        year: 1937,
        startMonth: 7,
        startDay: 7,
        eraName: "民国二十六年",
        description: "1937年7月7日，北平西南的卢沟桥发生冲突。南京国民政府与延安仍在商谈合作抗日，红军尚未改编为八路军。平津形势危急，各地如何应对，取决于接下来的交涉和战局。",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 380,
        nations: [
            HistoricalNationSpec(
                id: "roc", name: "中华民国国民政府", shortName: "国", color: "#463EC4",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "presidential",
                capitalLon: 118.80, capitalLat: 32.06, capitalName: "南京",
                anchors: [
                    HistoricalAnchor(lon: 121.47, lat: 31.23, provinceName: "上海", weight: 1.18),
                    HistoricalAnchor(lon: 120.15, lat: 30.28, provinceName: "杭州", weight: 1.06),
                    HistoricalAnchor(lon: 121.55, lat: 29.87, provinceName: "宁波", weight: 0.96),
                    HistoricalAnchor(lon: 117.18, lat: 34.26, provinceName: "徐州", weight: 1.08),
                    HistoricalAnchor(lon: 117.28, lat: 31.86, provinceName: "合肥", weight: 1.02),
                    HistoricalAnchor(lon: 115.86, lat: 28.68, provinceName: "南昌", weight: 1.06),
                    HistoricalAnchor(lon: 114.30, lat: 30.59, provinceName: "武汉", weight: 1.22),
                    HistoricalAnchor(lon: 112.94, lat: 28.23, provinceName: "长沙", weight: 1.15),
                    HistoricalAnchor(lon: 112.57, lat: 26.89, provinceName: "衡阳", weight: 1.02),
                    HistoricalAnchor(lon: 113.65, lat: 34.76, provinceName: "郑州", weight: 1.14),
                    HistoricalAnchor(lon: 116.40, lat: 39.90, provinceName: "北平", weight: 1.08),
                    HistoricalAnchor(lon: 114.88, lat: 40.82, provinceName: "张家口", weight: 1.1),
                    HistoricalAnchor(lon: 117.20, lat: 39.12, provinceName: "天津", weight: 1.02),
                    HistoricalAnchor(lon: 115.46, lat: 38.87, provinceName: "保定", weight: 0.98),
                    HistoricalAnchor(lon: 114.51, lat: 38.04, provinceName: "石家庄", weight: 0.98),
                    HistoricalAnchor(lon: 108.94, lat: 34.27, provinceName: "西安", weight: 1.12),
                    HistoricalAnchor(lon: 119.30, lat: 26.07, provinceName: "福州", weight: 1.08),
                    HistoricalAnchor(lon: 118.09, lat: 24.48, provinceName: "厦门", weight: 0.98),
                    HistoricalAnchor(lon: 113.26, lat: 23.13, provinceName: "广州", weight: 1.14),
                    HistoricalAnchor(lon: 116.68, lat: 23.35, provinceName: "汕头", weight: 0.98),
                    HistoricalAnchor(lon: 110.32, lat: 20.03, provinceName: "海口", weight: 0.96),
                    HistoricalAnchor(lon: 106.71, lat: 26.57, provinceName: "贵阳", weight: 1.04),
                ],
                rulerName: "林森", rulerTitle: "国民政府主席",
                rulerMilitary: 48, rulerAdmin: 82, rulerDiplo: 86, rulerCharisma: 86,
                rulerTraits: ["Patient", "Just"],
                headOfGovernment: "蒋中正", headOfGovernmentTitle: "行政院院长兼军事委员会委员长",
                historicalPopScale: 1.38
            ),
            HistoricalNationSpec(
                id: "cpc", name: "陕甘宁革命根据地", shortName: "共", color: "#C82829",
                culture: "chinese", religion: "chineseFolk", polity: "Republic", style: "communist",
                capitalLon: 109.49, capitalLat: 36.59, capitalName: "延安",
                anchors: [
                    HistoricalAnchor(lon: 109.73, lat: 38.29, provinceName: "榆林", weight: 0.88),
                    HistoricalAnchor(lon: 107.64, lat: 35.73, provinceName: "庆阳", weight: 0.84),
                    HistoricalAnchor(lon: 110.26, lat: 37.51, provinceName: "绥德", weight: 0.82),
                ],
                rulerName: "毛泽东", rulerTitle: "中央军委主席",
                rulerMilitary: 96, rulerAdmin: 92, rulerDiplo: 88, rulerCharisma: 96,
                rulerTraits: ["Genius", "Strategist", "Visionary", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "japan", name: "大日本帝国", shortName: "日", color: "#D48166",
                culture: "japanese", religion: "shinto", polity: "Empire", style: "dualMonarchy",
                capitalLon: 139.69, capitalLat: 35.69, capitalName: "东京",
                anchors: [
                    HistoricalAnchor(lon: 135.50, lat: 34.69, provinceName: "大阪", weight: 1.25),
                    HistoricalAnchor(lon: 136.91, lat: 35.18, provinceName: "名古屋", weight: 1.12),
                    HistoricalAnchor(lon: 132.46, lat: 34.39, provinceName: "广岛", weight: 1.12),
                    HistoricalAnchor(lon: 130.40, lat: 33.59, provinceName: "福冈", weight: 1.24),
                    HistoricalAnchor(lon: 129.72, lat: 33.16, provinceName: "佐世保", weight: 1.08),
                    HistoricalAnchor(lon: 140.87, lat: 38.27, provinceName: "仙台", weight: 1.15),
                    HistoricalAnchor(lon: 141.35, lat: 43.06, provinceName: "札幌", weight: 1.25),
                    HistoricalAnchor(lon: 127.00, lat: 37.57, provinceName: "汉城", weight: 1.20),
                    HistoricalAnchor(lon: 125.75, lat: 39.02, provinceName: "平壤", weight: 1.14),
                    HistoricalAnchor(lon: 129.04, lat: 35.18, provinceName: "釜山", weight: 1.16),
                    HistoricalAnchor(lon: 121.62, lat: 38.91, provinceName: "旅大", weight: 0.90),
                    HistoricalAnchor(lon: 118.18, lat: 39.63, provinceName: "唐山", weight: 0.82),
                    HistoricalAnchor(lon: 121.56, lat: 25.03, provinceName: "台北", weight: 1.22),
                    HistoricalAnchor(lon: 120.30, lat: 22.63, provinceName: "高雄", weight: 1.08),
                ],
                rulerName: "裕仁", rulerTitle: "天皇",
                rulerMilitary: 76, rulerAdmin: 80, rulerDiplo: 72, rulerCharisma: 84,
                rulerTraits: ["Stubborn", "Patient", "NaturalLeader"],
                headOfGovernment: "近卫文麿", headOfGovernmentTitle: "内阁总理大臣",
                historicalArmyScale: 1.38
            ),
            HistoricalNationSpec(
                id: "manchukuo", name: "伪满洲国", shortName: "满", color: "#D9B44A",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "protectorate",
                capitalLon: 125.32, capitalLat: 43.88, capitalName: "长春",
                anchors: [
                    HistoricalAnchor(lon: 123.43, lat: 41.80, provinceName: "沈阳", weight: 1.14),
                    HistoricalAnchor(lon: 126.55, lat: 43.84, provinceName: "吉林", weight: 1.02),
                    HistoricalAnchor(lon: 126.64, lat: 45.75, provinceName: "哈尔滨", weight: 1.24),
                    HistoricalAnchor(lon: 129.63, lat: 44.55, provinceName: "牡丹江", weight: 1.02),
                    HistoricalAnchor(lon: 130.36, lat: 46.80, provinceName: "佳木斯", weight: 1.02),
                    HistoricalAnchor(lon: 123.95, lat: 47.34, provinceName: "齐齐哈尔", weight: 1.20),
                    HistoricalAnchor(lon: 127.53, lat: 50.25, provinceName: "黑河", weight: 1.02),
                    HistoricalAnchor(lon: 119.76, lat: 49.21, provinceName: "海拉尔", weight: 1.06),
                    HistoricalAnchor(lon: 121.13, lat: 41.11, provinceName: "锦州", weight: 1.04),
                    HistoricalAnchor(lon: 118.96, lat: 42.26, provinceName: "赤峰", weight: 0.96),
                    HistoricalAnchor(lon: 117.93, lat: 40.97, provinceName: "承德", weight: 0.96),
                ],
                rulerName: "爱新觉罗·溥仪", rulerTitle: "傀儡皇帝",
                rulerMilitary: 42, rulerAdmin: 50, rulerDiplo: 52, rulerCharisma: 54,
                rulerTraits: ["Timid", "Stubborn"],
                headOfGovernment: "张景惠", headOfGovernmentTitle: "国务总理"
            ),
            HistoricalNationSpec(
                id: "mengjiang", name: "伪蒙古军政府", shortName: "伪蒙", color: "#A48654",
                culture: "mongol", religion: "buddhism", polity: "Republic", style: "protectorate",
                capitalLon: 114.01, capitalLat: 41.90, capitalName: "嘉卜寺",
                anchors: [
                    HistoricalAnchor(lon: 116.09, lat: 43.93, provinceName: "锡林浩特", weight: 1.02),
                    HistoricalAnchor(lon: 113.11, lat: 41.03, provinceName: "集宁", weight: 0.92),
                ],
                rulerName: "德穆楚克栋鲁普", rulerTitle: "德王",
                rulerMilitary: 58, rulerAdmin: 62, rulerDiplo: 66, rulerCharisma: 64,
                rulerTraits: ["Ambitious", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "shanxi", name: "晋绥地方", shortName: "晋", color: "#8B6C42",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "junta",
                capitalLon: 112.55, capitalLat: 37.87, capitalName: "太原",
                anchors: [
                    HistoricalAnchor(lon: 113.30, lat: 40.08, provinceName: "大同", weight: 0.98),
                    HistoricalAnchor(lon: 111.67, lat: 40.84, provinceName: "归绥", weight: 1.04),
                    HistoricalAnchor(lon: 109.84, lat: 40.66, provinceName: "包头", weight: 1.02),
                    HistoricalAnchor(lon: 111.52, lat: 36.09, provinceName: "临汾", weight: 0.96),
                ],
                rulerName: "阎锡山", rulerTitle: "太原绥靖公署主任",
                rulerMilitary: 80, rulerAdmin: 86, rulerDiplo: 84, rulerCharisma: 78,
                rulerTraits: ["Financier", "Administrator", "Patient"]
            ),
            HistoricalNationSpec(
                id: "shandong", name: "山东地方", shortName: "鲁", color: "#4D829E",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "junta",
                capitalLon: 117.00, capitalLat: 36.67, capitalName: "济南",
                anchors: [
                    HistoricalAnchor(lon: 120.38, lat: 36.07, provinceName: "青岛", weight: 0.98),
                    HistoricalAnchor(lon: 121.45, lat: 37.46, provinceName: "烟台", weight: 0.96),
                    HistoricalAnchor(lon: 116.59, lat: 35.41, provinceName: "济宁", weight: 0.92),
                ],
                rulerName: "韩复榘", rulerTitle: "山东省主席",
                rulerMilitary: 68, rulerAdmin: 72, rulerDiplo: 66, rulerCharisma: 68,
                rulerTraits: ["Stubborn", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "guangxi", name: "新桂系地方", shortName: "桂", color: "#2D8A68",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "junta",
                capitalLon: 110.29, capitalLat: 25.27, capitalName: "桂林",
                anchors: [
                    HistoricalAnchor(lon: 108.37, lat: 22.82, provinceName: "南宁", weight: 1.06),
                    HistoricalAnchor(lon: 109.41, lat: 24.33, provinceName: "柳州", weight: 1.00),
                    HistoricalAnchor(lon: 111.30, lat: 23.48, provinceName: "梧州", weight: 0.95),
                ],
                rulerName: "李宗仁", rulerTitle: "桂系主政者",
                rulerMilitary: 92, rulerAdmin: 84, rulerDiplo: 84, rulerCharisma: 90,
                rulerTraits: ["Tactician", "BattleHardened", "NaturalLeader"]
            ),
            HistoricalNationSpec(
                id: "sichuan", name: "川康地方", shortName: "川", color: "#C68B2C",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "junta",
                capitalLon: 104.07, capitalLat: 30.67, capitalName: "成都",
                anchors: [
                    HistoricalAnchor(lon: 106.55, lat: 29.56, provinceName: "重庆", weight: 1.12),
                    HistoricalAnchor(lon: 104.64, lat: 28.75, provinceName: "宜宾", weight: 1.00),
                    HistoricalAnchor(lon: 101.96, lat: 30.05, provinceName: "康定", weight: 1.06),
                ],
                rulerName: "刘湘", rulerTitle: "四川省主席",
                rulerMilitary: 84, rulerAdmin: 80, rulerDiplo: 78, rulerCharisma: 86,
                rulerTraits: ["BattleHardened", "Brave", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "yunnan", name: "云南地方", shortName: "滇", color: "#6A8E4E",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "junta",
                capitalLon: 102.71, capitalLat: 25.04, capitalName: "昆明",
                anchors: [
                    HistoricalAnchor(lon: 100.23, lat: 25.60, provinceName: "大理", weight: 1.18),
                    HistoricalAnchor(lon: 99.16, lat: 25.11, provinceName: "保山", weight: 1.15),
                ],
                rulerName: "龙云", rulerTitle: "云南省主席",
                rulerMilitary: 83, rulerAdmin: 82, rulerDiplo: 80, rulerCharisma: 84,
                rulerTraits: ["BattleHardened", "Veteran", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "ma_clique", name: "甘宁青马氏", shortName: "马", color: "#A85632",
                culture: "chinese", religion: "islam", polity: "Republic", style: "junta",
                capitalLon: 103.83, capitalLat: 36.06, capitalName: "兰州",
                anchors: [
                    HistoricalAnchor(lon: 101.78, lat: 36.62, provinceName: "西宁", weight: 1.22),
                    HistoricalAnchor(lon: 106.27, lat: 38.47, provinceName: "银川", weight: 1.15),
                    HistoricalAnchor(lon: 98.49, lat: 39.73, provinceName: "酒泉", weight: 1.26),
                ],
                rulerName: "马步芳", rulerTitle: "青海地方军政首领",
                rulerMilitary: 82, rulerAdmin: 74, rulerDiplo: 72, rulerCharisma: 76,
                rulerTraits: ["BattleHardened", "IronFist"]
            ),
            HistoricalNationSpec(
                id: "xinjiang", name: "新疆地方", shortName: "新", color: "#8E5A9E",
                culture: "chinese", religion: "islam", polity: "Republic", style: "junta",
                capitalLon: 87.62, capitalLat: 43.82, capitalName: "迪化",
                anchors: [
                    HistoricalAnchor(lon: 75.99, lat: 39.47, provinceName: "喀什", weight: 1.35),
                    HistoricalAnchor(lon: 81.33, lat: 43.92, provinceName: "伊犁", weight: 1.25),
                    HistoricalAnchor(lon: 93.51, lat: 42.82, provinceName: "哈密", weight: 1.25),
                ],
                rulerName: "盛世才", rulerTitle: "新疆边防督办",
                rulerMilitary: 76, rulerAdmin: 78, rulerDiplo: 76, rulerCharisma: 72,
                rulerTraits: ["Paranoid", "Administrator", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "tibet", name: "西藏地方政府", shortName: "藏", color: "#55828B",
                culture: "tibetan", religion: "tantric", polity: "Theocracy", style: "lamaism",
                capitalLon: 91.13, capitalLat: 29.65, capitalName: "拉萨",
                anchors: [
                    HistoricalAnchor(lon: 88.88, lat: 29.27, provinceName: "日喀则", weight: 1.32),
                    HistoricalAnchor(lon: 94.36, lat: 29.65, provinceName: "林芝", weight: 1.25),
                    HistoricalAnchor(lon: 97.17, lat: 31.14, provinceName: "昌都", weight: 1.20),
                    HistoricalAnchor(lon: 80.10, lat: 32.50, provinceName: "阿里", weight: 1.35),
                ],
                rulerName: "热振呼图克图", rulerTitle: "西藏摄政",
                rulerMilitary: 60, rulerAdmin: 76, rulerDiplo: 76, rulerCharisma: 82,
                rulerTraits: ["Patient", "Just"]
            ),
            HistoricalNationSpec(
                id: "uk_hk", name: "英属香港", shortName: "港", color: "#D65A5A",
                culture: "english", religion: "protestant", polity: "Republic", style: "protectorate",
                capitalLon: 114.22, capitalLat: 22.34, capitalName: "香港",
                anchors: [],
                rulerName: "郝德杰", rulerTitle: "香港总督",
                rulerMilitary: 68, rulerAdmin: 82, rulerDiplo: 80, rulerCharisma: 76,
                rulerTraits: ["Financier", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "portugal_macau", name: "葡属澳门", shortName: "澳", color: "#3A7D5C",
                culture: "portuguese", religion: "catholic", polity: "Republic", style: "protectorate",
                capitalLon: 113.536389, capitalLat: 22.191111, capitalName: "澳门",
                anchors: [],
                rulerName: "巴波沙", rulerTitle: "澳门总督",
                rulerMilitary: 58, rulerAdmin: 74, rulerDiplo: 78, rulerCharisma: 70,
                rulerTraits: ["Patient", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "uk_india", name: "英属印缅", shortName: "英印", color: "#C95252",
                culture: "english", religion: "hinduism", polity: "Republic", style: "protectorate",
                capitalLon: 77.21, capitalLat: 28.61, capitalName: "新德里",
                anchors: [
                    HistoricalAnchor(lon: 88.36, lat: 22.57, provinceName: "加尔各答", weight: 1.08),
                    HistoricalAnchor(lon: 96.08, lat: 21.95, provinceName: "曼德勒", weight: 1.04),
                    HistoricalAnchor(lon: 96.16, lat: 16.84, provinceName: "仰光", weight: 1.02),
                    HistoricalAnchor(lon: 74.35, lat: 31.55, provinceName: "拉合尔", weight: 1.12),
                ],
                rulerName: "林利思戈勋爵", rulerTitle: "印度总督",
                rulerMilitary: 78, rulerAdmin: 84, rulerDiplo: 82, rulerCharisma: 78,
                rulerTraits: ["Administrator", "Financier"]
            ),
            HistoricalNationSpec(
                id: "indochina", name: "法属印度支那", shortName: "印支", color: "#4A74B4",
                culture: "vietnamese", religion: "catholic", polity: "Republic", style: "protectorate",
                capitalLon: 105.84, capitalLat: 21.03, capitalName: "河内",
                anchors: [
                    HistoricalAnchor(lon: 102.63, lat: 17.97, provinceName: "万象", weight: 1.12),
                    HistoricalAnchor(lon: 107.59, lat: 16.46, provinceName: "顺化", weight: 1.06),
                ],
                rulerName: "儒勒·布雷维耶", rulerTitle: "印支总督",
                rulerMilitary: 66, rulerAdmin: 76, rulerDiplo: 74, rulerCharisma: 70,
                rulerTraits: ["Administrator", "Patient"]
            ),
            HistoricalNationSpec(
                id: "ussr_fe", name: "苏联", shortName: "苏", color: "#9B1C1C",
                culture: "slavic", religion: "orthodox", polity: "Republic", style: "communist",
                capitalLon: 131.90, capitalLat: 43.12, capitalName: "海参崴",
                anchors: [
                    HistoricalAnchor(lon: 135.10, lat: 48.50, provinceName: "伯力", weight: 1.40),
                    HistoricalAnchor(lon: 113.50, lat: 52.00, provinceName: "赤塔", weight: 1.60),
                    HistoricalAnchor(lon: 104.30, lat: 52.30, provinceName: "伊尔库茨克", weight: 1.60),
                ],
                rulerName: "约瑟夫·斯大林", rulerTitle: "最高领袖",
                rulerMilitary: 90, rulerAdmin: 88, rulerDiplo: 82, rulerCharisma: 86,
                rulerTraits: ["IronFist", "BattleHardened", "Strategist"]
            ),
            HistoricalNationSpec(
                id: "mongolia", name: "蒙古人民共和国", shortName: "蒙", color: "#B7950B",
                culture: "mongol", religion: "buddhism", polity: "Republic", style: "communist",
                capitalLon: 106.91, capitalLat: 47.92, capitalName: "乌兰巴托",
                anchors: [
                    HistoricalAnchor(lon: 91.64, lat: 48.00, provinceName: "科布多", weight: 1.40),
                    HistoricalAnchor(lon: 114.50, lat: 48.07, provinceName: "巴彦图门", weight: 1.40),
                ],
                rulerName: "霍尔洛·乔巴山", rulerTitle: "大元帅",
                rulerMilitary: 78, rulerAdmin: 78, rulerDiplo: 76, rulerCharisma: 78,
                rulerTraits: ["IronFist", "Veteran"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "japan", defenderId: "roc", casusBelli: "七七卢沟桥事变 · 全民族抗战"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "本局抗日协作", memberIds: ["roc", "cpc", "shanxi", "shandong", "guangxi", "sichuan", "yunnan", "ma_clique"]),
            HistoricalAllianceSpec(name: "苏蒙互助协定", memberIds: ["ussr_fe", "mongolia"]),
        ],
        openingVassals: [
            HistoricalVassalSpec(overlordId: "japan", vassalId: "manchukuo", tributeRate: 0.20),
            HistoricalVassalSpec(overlordId: "japan", vassalId: "mengjiang", tributeRate: 0.18),
        ],
        tags: ["民国", "全面抗战", "统一战线", "两栖登陆", "19势力精绘"],
        rebelMode: "historical",
        eraOverride: "ww2"
    )

    // 剧本 17：春秋争霸 · 城濮之战（公元前 632 年 · 华夏精图 · 10 国）
    private static let chunqiu632BCE = HistoricalScenario(
        id: "chunqiu_632bce",
        title: "春秋争霸 · 城濮之战",
        subtitle: "晋文复国退避三舍 · 晋楚争霸中原",
        region: .huaxia,
        year: -632,
        startMonth: 4,
        startDay: 1,
        eraName: "周襄王二十年",
        description: "公元前632年，重耳历尽十九年流亡归国即位晋文公，值楚成王令子玉大举围宋。晋军履行诺言退避三舍诱敌深入，于城濮与楚军展开决定百年中原霸权的决战；秦穆公虎视关中，齐宋郑鲁燕吴越各怀经略。",
        author: "列国纪 M3+ 资料片",
        isOfficial: true,
        provinceCount: 220,
        nations: [
            HistoricalNationSpec(
                id: "jin_632", name: "晋国", shortName: "晋", color: "#3D5A80",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 111.75, capitalLat: 35.73, capitalName: "绛城",
                anchors: [
                    HistoricalAnchor(lon: 112.55, lat: 37.87, provinceName: "晋阳", weight: 1.3),
                    HistoricalAnchor(lon: 114.48, lat: 36.60, provinceName: "邯郸", weight: 1.1),
                    HistoricalAnchor(lon: 111.19, lat: 34.77, provinceName: "陕塬", weight: 1.1),
                ],
                rulerName: "姬重耳", rulerTitle: "晋文公", rulerMilitary: 94, rulerAdmin: 88, rulerDiplo: 92, rulerCharisma: 95
            ),
            HistoricalNationSpec(
                id: "chu_632", name: "楚国", shortName: "楚", color: "#9B2C2C",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "despotism",
                capitalLon: 112.19, capitalLat: 30.35, capitalName: "郢都",
                anchors: [
                    HistoricalAnchor(lon: 112.14, lat: 32.01, provinceName: "襄阳", weight: 1.3),
                    HistoricalAnchor(lon: 114.30, lat: 30.59, provinceName: "江夏", weight: 1.2),
                    HistoricalAnchor(lon: 112.94, lat: 28.23, provinceName: "长沙", weight: 1.1),
                    HistoricalAnchor(lon: 116.98, lat: 32.63, provinceName: "寿春", weight: 1.1),
                ],
                rulerName: "熊恽", rulerTitle: "楚成王", rulerMilitary: 88, rulerAdmin: 84, rulerDiplo: 82, rulerCharisma: 86
            ),
            HistoricalNationSpec(
                id: "qi_632", name: "齐国", shortName: "齐", color: "#2B7A78",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 118.31, capitalLat: 36.81, capitalName: "临淄",
                anchors: [
                    HistoricalAnchor(lon: 117.00, lat: 36.65, provinceName: "历下", weight: 1.2),
                    HistoricalAnchor(lon: 120.38, lat: 36.07, provinceName: "即墨", weight: 1.1),
                ],
                rulerName: "姜潘", rulerTitle: "齐昭公", rulerMilitary: 76, rulerAdmin: 78, rulerDiplo: 78, rulerCharisma: 76
            ),
            HistoricalNationSpec(
                id: "qin_632", name: "秦国", shortName: "秦", color: "#363E4A",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "despotism",
                capitalLon: 107.39, capitalLat: 34.47, capitalName: "雍城",
                anchors: [
                    HistoricalAnchor(lon: 108.94, lat: 34.27, provinceName: "丰镐", weight: 1.25),
                    HistoricalAnchor(lon: 105.72, lat: 34.58, provinceName: "西犬丘", weight: 1.1),
                ],
                rulerName: "嬴任好", rulerTitle: "秦穆公", rulerMilitary: 90, rulerAdmin: 88, rulerDiplo: 90, rulerCharisma: 92
            ),
            HistoricalNationSpec(
                id: "song_632", name: "宋国", shortName: "宋", color: "#C89D3C",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 115.65, capitalLat: 34.41, capitalName: "商丘",
                anchors: [
                    HistoricalAnchor(lon: 117.18, lat: 34.26, provinceName: "彭城", weight: 1.1),
                ],
                rulerName: "子王臣", rulerTitle: "宋成公", rulerMilitary: 68, rulerAdmin: 76, rulerDiplo: 78, rulerCharisma: 74
            ),
            HistoricalNationSpec(
                id: "zheng_632", name: "郑国", shortName: "郑", color: "#8C6239",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 113.74, capitalLat: 34.39, capitalName: "新郑",
                anchors: [
                    HistoricalAnchor(lon: 112.45, lat: 34.62, provinceName: "洛邑", weight: 1.15),
                ],
                rulerName: "姬捷", rulerTitle: "郑文公", rulerMilitary: 70, rulerAdmin: 76, rulerDiplo: 82, rulerCharisma: 72
            ),
            HistoricalNationSpec(
                id: "lu_632", name: "鲁国", shortName: "鲁", color: "#5C7C47",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 116.99, capitalLat: 35.59, capitalName: "曲阜",
                anchors: [],
                rulerName: "姬申", rulerTitle: "鲁僖公", rulerMilitary: 66, rulerAdmin: 84, rulerDiplo: 80, rulerCharisma: 80
            ),
            HistoricalNationSpec(
                id: "yan_632", name: "燕国", shortName: "燕", color: "#6D597A",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 116.38, capitalLat: 39.90, capitalName: "蓟城",
                anchors: [
                    HistoricalAnchor(lon: 118.18, lat: 39.63, provinceName: "无终", weight: 1.1),
                ],
                rulerName: "姬庄", rulerTitle: "燕襄公", rulerMilitary: 74, rulerAdmin: 76, rulerDiplo: 74, rulerCharisma: 76
            ),
            HistoricalNationSpec(
                id: "wu_632", name: "吴国", shortName: "吴", color: "#2E6F95",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 120.43, capitalLat: 31.54, capitalName: "梅里",
                anchors: [
                    HistoricalAnchor(lon: 118.78, lat: 32.06, provinceName: "金陵", weight: 1.15),
                ],
                rulerName: "姬去齐", rulerTitle: "吴君", rulerMilitary: 78, rulerAdmin: 76, rulerDiplo: 72, rulerCharisma: 76
            ),
            HistoricalNationSpec(
                id: "yue_632", name: "越国", shortName: "越", color: "#4D8B55",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 120.58, capitalLat: 30.00, capitalName: "会稽",
                anchors: [
                    HistoricalAnchor(lon: 120.16, lat: 30.27, provinceName: "钱塘", weight: 1.1),
                ],
                rulerName: "姒无壬", rulerTitle: "越君", rulerMilitary: 76, rulerAdmin: 74, rulerDiplo: 72, rulerCharisma: 78
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "chu_632", defenderId: "song_632", casusBelli: "城濮前哨·楚军围宋"),
            HistoricalWarSpec(attackerId: "jin_632", defenderId: "chu_632", casusBelli: "城濮争霸之战"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "尊王攘夷盟约", memberIds: ["jin_632", "song_632", "qi_632", "qin_632"]),
            HistoricalAllianceSpec(name: "楚郑南盟", memberIds: ["chu_632", "zheng_632"]),
        ],
        tags: ["春秋", "华夏", "晋楚争霸", "M3+资料片"],
        rebelMode: "historical",
        eraOverride: "antiquity"
    )

    // 剧本 18：汉武大帝 · 漠南决战（公元前 133 年 · 中国全图 · 8 国）
    private static let hanwu133BCE = HistoricalScenario(
        id: "hanwu_133bce",
        title: "汉武大帝 · 漠南决战",
        subtitle: "马邑启衅卫霍出塞 · 凿空西域大汉天威",
        region: .china,
        year: -133,
        startMonth: 6,
        startDay: 1,
        eraName: "汉武帝元光二年",
        description: "公元前133年，历经文景之治积蓄七十年国力的大汉帝国终结和亲屈辱，汉武帝刘彻发兵马邑揭开汉匈百年战略决战序幕。卫青、霍去病将星璀璨，张骞西使凿空丝路，南越、闽越与卫满朝鲜皆在汉家视野之中。",
        author: "列国纪 M3+ 资料片",
        isOfficial: true,
        provinceCount: 250,
        nations: [
            HistoricalNationSpec(
                id: "han_133", name: "大汉帝国", shortName: "汉", color: "#B83B2A",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "empire",
                capitalLon: 108.94, capitalLat: 34.27, capitalName: "长安",
                anchors: [
                    HistoricalAnchor(lon: 112.45, lat: 34.62, provinceName: "洛阳", weight: 1.4),
                    HistoricalAnchor(lon: 104.07, lat: 30.67, provinceName: "成都", weight: 1.3),
                    HistoricalAnchor(lon: 118.78, lat: 32.06, provinceName: "金陵", weight: 1.25),
                    HistoricalAnchor(lon: 112.55, lat: 37.87, provinceName: "晋阳", weight: 1.25),
                    HistoricalAnchor(lon: 116.38, lat: 39.90, provinceName: "蓟城", weight: 1.2),
                    HistoricalAnchor(lon: 112.94, lat: 28.23, provinceName: "长沙", weight: 1.15),
                ],
                rulerName: "刘彻", rulerTitle: "汉武帝", rulerMilitary: 95, rulerAdmin: 92, rulerDiplo: 90, rulerCharisma: 96
            ),
            HistoricalNationSpec(
                id: "xiongnu_133", name: "匈奴帝国", shortName: "匈奴", color: "#4A5568",
                culture: "mongol", religion: "tengri", polity: "Tribal", style: "horde",
                capitalLon: 106.90, capitalLat: 47.92, capitalName: "龙城",
                anchors: [
                    HistoricalAnchor(lon: 111.67, lat: 40.82, provinceName: "单于庭", weight: 1.35),
                    HistoricalAnchor(lon: 102.64, lat: 37.93, provinceName: "武威", weight: 1.3),
                    HistoricalAnchor(lon: 98.49, lat: 39.73, provinceName: "酒泉", weight: 1.25),
                    HistoricalAnchor(lon: 94.66, lat: 40.14, provinceName: "敦煌", weight: 1.2),
                ],
                rulerName: "军臣", rulerTitle: "大单于", rulerMilitary: 88, rulerAdmin: 76, rulerDiplo: 78, rulerCharisma: 86
            ),
            HistoricalNationSpec(
                id: "nanyue_133", name: "南越国", shortName: "南越", color: "#2F855A",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "despotism",
                capitalLon: 113.26, capitalLat: 23.13, capitalName: "番禺",
                anchors: [
                    HistoricalAnchor(lon: 108.32, lat: 22.82, provinceName: "桂林", weight: 1.2),
                    HistoricalAnchor(lon: 105.85, lat: 21.03, provinceName: "交趾", weight: 1.15),
                ],
                rulerName: "赵眜", rulerTitle: "南越文王", rulerMilitary: 74, rulerAdmin: 82, rulerDiplo: 80, rulerCharisma: 80
            ),
            HistoricalNationSpec(
                id: "minyue_133", name: "闽越国", shortName: "闽越", color: "#319795",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 119.30, capitalLat: 26.08, capitalName: "冶城",
                anchors: [],
                rulerName: "驺丑", rulerTitle: "越繇王", rulerMilitary: 72, rulerAdmin: 74, rulerDiplo: 70, rulerCharisma: 74
            ),
            HistoricalNationSpec(
                id: "dian_133", name: "滇国", shortName: "滇", color: "#805AD5",
                culture: "tibetan", religion: "buddhism", polity: "Kingdom", style: "feudal",
                capitalLon: 102.71, capitalLat: 25.04, capitalName: "滇池",
                anchors: [
                    HistoricalAnchor(lon: 100.23, lat: 25.60, provinceName: "洱海", weight: 1.1),
                ],
                rulerName: "尝羌", rulerTitle: "滇王", rulerMilitary: 70, rulerAdmin: 74, rulerDiplo: 74, rulerCharisma: 76
            ),
            HistoricalNationSpec(
                id: "wiman_133", name: "卫满朝鲜", shortName: "朝鲜", color: "#3B6FA0",
                culture: "korean", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 125.76, capitalLat: 39.04, capitalName: "王险城",
                anchors: [
                    HistoricalAnchor(lon: 126.98, lat: 37.57, provinceName: "慰礼", weight: 1.1),
                ],
                rulerName: "卫右渠", rulerTitle: "朝鲜王", rulerMilitary: 76, rulerAdmin: 76, rulerDiplo: 72, rulerCharisma: 74
            ),
            HistoricalNationSpec(
                id: "wusun_133", name: "乌孙国", shortName: "乌孙", color: "#B7791F",
                culture: "mongol", religion: "tengri", polity: "Tribal", style: "horde",
                capitalLon: 81.32, capitalLat: 43.92, capitalName: "赤谷城",
                anchors: [
                    HistoricalAnchor(lon: 87.62, lat: 43.82, provinceName: "车师后庭", weight: 1.2),
                ],
                rulerName: "猎骄靡", rulerTitle: "大昆莫", rulerMilitary: 82, rulerAdmin: 74, rulerDiplo: 84, rulerCharisma: 80
            ),
            HistoricalNationSpec(
                id: "xiyu_133", name: "西域诸国", shortName: "西域", color: "#C05621",
                culture: "persian", religion: "buddhism", polity: "Federation", style: "confederation",
                capitalLon: 75.99, capitalLat: 39.47, capitalName: "疏勒",
                anchors: [
                    HistoricalAnchor(lon: 82.96, lat: 41.72, provinceName: "龟兹", weight: 1.25),
                    HistoricalAnchor(lon: 79.92, lat: 37.11, provinceName: "于阗", weight: 1.2),
                    HistoricalAnchor(lon: 89.19, lat: 42.95, provinceName: "楼兰", weight: 1.05),
                ],
                rulerName: "安归", rulerTitle: "国主", rulerMilitary: 72, rulerAdmin: 78, rulerDiplo: 82, rulerCharisma: 76
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "han_133", defenderId: "xiongnu_133", casusBelli: "马邑启衅·汉匈大决战"),
        ],
        openingAlliances: [],
        tags: ["西汉", "汉武帝", "河西走廊", "丝绸之路", "M3+资料片"],
        rebelMode: "historical",
        eraOverride: "antiquity"
    )

    // 剧本 19：五代十国 · 燕云风云（公元 936 年 · 华夏精图 · 10 国）
    private static let wudai936 = HistoricalScenario(
        id: "wudai_936",
        title: "五代十国 · 燕云风云",
        subtitle: "石敬瑭割燕云十六州 · 中原乱世十国并立",
        region: .huaxia,
        year: 936,
        startMonth: 11,
        startDay: 1,
        eraName: "后晋天福元年",
        description: "公元936年冬，河东节度使石敬瑭借契丹铁骑入主中原建号后晋，割让燕云十六州致使华北门户洞开。江南杨吴由徐知诰（李昪）摄政即将禅代为南唐，巴蜀后蜀安居天府，钱氏吴越保境安民，契丹正雄视中原。",
        author: "列国纪 M3+ 资料片",
        isOfficial: true,
        provinceCount: 240,
        nations: [
            HistoricalNationSpec(
                id: "later_jin_936", name: "后晋", shortName: "晋", color: "#7B4B2A",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "despotism",
                capitalLon: 114.31, capitalLat: 34.80, capitalName: "汴京",
                anchors: [
                    HistoricalAnchor(lon: 112.45, lat: 34.62, provinceName: "洛阳", weight: 1.3),
                    HistoricalAnchor(lon: 112.55, lat: 37.87, provinceName: "晋阳", weight: 1.35),
                    HistoricalAnchor(lon: 108.94, lat: 34.27, provinceName: "京兆", weight: 1.25),
                    HistoricalAnchor(lon: 117.00, lat: 36.65, provinceName: "济南", weight: 1.15),
                ],
                rulerName: "石敬瑭", rulerTitle: "高祖皇帝", rulerMilitary: 80, rulerAdmin: 72, rulerDiplo: 66, rulerCharisma: 72
            ),
            HistoricalNationSpec(
                id: "liao_936", name: "契丹", shortName: "契丹", color: "#B8860B",
                culture: "mongol", religion: "buddhism", polity: "Empire", style: "empire",
                capitalLon: 118.96, capitalLat: 42.26, capitalName: "上京临潢府",
                anchors: [
                    HistoricalAnchor(lon: 116.38, lat: 39.90, provinceName: "燕京", weight: 1.35),
                    HistoricalAnchor(lon: 113.30, lat: 40.08, provinceName: "云州", weight: 1.3),
                    HistoricalAnchor(lon: 123.43, lat: 41.80, provinceName: "辽阳", weight: 1.2),
                ],
                rulerName: "耶律德光", rulerTitle: "太宗皇帝", rulerMilitary: 92, rulerAdmin: 82, rulerDiplo: 84, rulerCharisma: 88
            ),
            HistoricalNationSpec(
                id: "southern_tang_936", name: "南吴", shortName: "吴", color: "#2D6A4F",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "dynasty",
                capitalLon: 118.78, capitalLat: 32.06, capitalName: "江宁",
                anchors: [
                    HistoricalAnchor(lon: 119.41, lat: 32.39, provinceName: "扬州", weight: 1.25),
                    HistoricalAnchor(lon: 115.86, lat: 28.68, provinceName: "洪州", weight: 1.2),
                    HistoricalAnchor(lon: 117.28, lat: 31.86, provinceName: "庐州", weight: 1.15),
                ],
                rulerName: "杨溥", rulerTitle: "睿皇帝", rulerMilitary: 62, rulerAdmin: 70, rulerDiplo: 76, rulerCharisma: 74,
                headOfGovernment: "徐知诰", headOfGovernmentTitle: "齐王摄政"
            ),
            HistoricalNationSpec(
                id: "later_shu_936", name: "后蜀", shortName: "蜀", color: "#7F4F24",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "dynasty",
                capitalLon: 104.07, capitalLat: 30.67, capitalName: "成都",
                anchors: [
                    HistoricalAnchor(lon: 106.55, lat: 29.56, provinceName: "渝州", weight: 1.2),
                    HistoricalAnchor(lon: 107.03, lat: 33.07, provinceName: "汉中", weight: 1.15),
                ],
                rulerName: "孟昶", rulerTitle: "后蜀皇帝", rulerMilitary: 72, rulerAdmin: 84, rulerDiplo: 78, rulerCharisma: 82
            ),
            HistoricalNationSpec(
                id: "wuyue_936", name: "吴越国", shortName: "吴越", color: "#2B7A78",
                culture: "chinese", religion: "buddhism", polity: "Kingdom", style: "feudal",
                capitalLon: 120.16, capitalLat: 30.27, capitalName: "杭州",
                anchors: [
                    HistoricalAnchor(lon: 120.62, lat: 31.30, provinceName: "苏州", weight: 1.15),
                ],
                rulerName: "钱元瓘", rulerTitle: "吴越王", rulerMilitary: 76, rulerAdmin: 88, rulerDiplo: 86, rulerCharisma: 84
            ),
            HistoricalNationSpec(
                id: "chu_936", name: "马楚", shortName: "楚", color: "#6B4E71",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 112.94, capitalLat: 28.23, capitalName: "长沙",
                anchors: [
                    HistoricalAnchor(lon: 110.29, lat: 25.27, provinceName: "桂州", weight: 1.15),
                ],
                rulerName: "马希范", rulerTitle: "楚王", rulerMilitary: 74, rulerAdmin: 76, rulerDiplo: 76, rulerCharisma: 74
            ),
            HistoricalNationSpec(
                id: "southern_han_936", name: "南汉", shortName: "南汉", color: "#2E8B57",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "despotism",
                capitalLon: 113.26, capitalLat: 23.13, capitalName: "广州",
                anchors: [
                    HistoricalAnchor(lon: 108.32, lat: 22.82, provinceName: "邕州", weight: 1.15),
                ],
                rulerName: "刘龑", rulerTitle: "高祖皇帝", rulerMilitary: 76, rulerAdmin: 78, rulerDiplo: 74, rulerCharisma: 76
            ),
            HistoricalNationSpec(
                id: "min_936", name: "闽国", shortName: "闽", color: "#3A86FF",
                culture: "chinese", religion: "buddhism", polity: "Kingdom", style: "feudal",
                capitalLon: 119.30, capitalLat: 26.08, capitalName: "福州",
                anchors: [
                    HistoricalAnchor(lon: 118.59, lat: 24.91, provinceName: "泉州", weight: 1.1),
                ],
                rulerName: "王继鹏", rulerTitle: "闽康宗", rulerMilitary: 68, rulerAdmin: 70, rulerDiplo: 72, rulerCharisma: 68
            ),
            HistoricalNationSpec(
                id: "jingnan_936", name: "荆南", shortName: "荆南", color: "#8D99AE",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 112.24, capitalLat: 30.33, capitalName: "江陵",
                anchors: [],
                rulerName: "高从诲", rulerTitle: "南平王", rulerMilitary: 66, rulerAdmin: 78, rulerDiplo: 88, rulerCharisma: 76
            ),
            HistoricalNationSpec(
                id: "dingnan_936", name: "定难军", shortName: "夏", color: "#C87D2F",
                culture: "tibetan", religion: "buddhism", polity: "Kingdom", style: "feudal",
                capitalLon: 109.73, capitalLat: 38.29, capitalName: "夏州",
                anchors: [
                    HistoricalAnchor(lon: 106.27, lat: 38.47, provinceName: "灵州", weight: 1.15),
                ],
                rulerName: "李彝殷", rulerTitle: "定难节度使", rulerMilitary: 82, rulerAdmin: 78, rulerDiplo: 80, rulerCharisma: 80
            ),
        ],
        openingWars: [],
        openingAlliances: [
            HistoricalAllianceSpec(name: "燕云父子盟约", memberIds: ["later_jin_936", "liao_936"]),
        ],
        tags: ["五代十国", "华夏", "燕云十六州", "M3+资料片"],
        rebelMode: "historical",
        eraOverride: "medieval"
    )

    // 剧本 20：鸦片战争 · 千年变局（公元 1840 年 · 东亚 · 8 国）
    private static let opium1840 = HistoricalScenario(
        id: "opium_1840",
        title: "鸦片战争 · 千年变局",
        subtitle: "虎门销烟与坚船利炮 · 三千年未有之大变局",
        region: .eastAsiaJapan,
        year: 1840,
        startMonth: 6,
        startDay: 1,
        eraName: "清道光二十年",
        description: "公元1840年，林则徐虎门销烟震动中外，大英帝国派遣东方舰队封锁珠江口并北上定海、大沽口。绵延两千年的东亚朝贡秩序遭遇工业时代海权帝国的剧烈冲击，清廷、江户幕府、朝鲜王朝与周边诸国皆立于历史十字路口。",
        author: "列国纪 M3+ 资料片",
        isOfficial: true,
        provinceCount: 250,
        nations: [
            HistoricalNationSpec(
                id: "qing_1840", name: "大清帝国", shortName: "清", color: "#C89D3C",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "empire",
                capitalLon: 116.40, capitalLat: 39.90, capitalName: "北京",
                anchors: [
                    HistoricalAnchor(lon: 113.26, lat: 23.13, provinceName: "广州", weight: 1.5),
                    HistoricalAnchor(lon: 118.78, lat: 32.06, provinceName: "南京", weight: 1.45),
                    HistoricalAnchor(lon: 121.47, lat: 31.23, provinceName: "上海", weight: 1.35),
                    HistoricalAnchor(lon: 117.20, lat: 39.13, provinceName: "天津", weight: 1.35),
                    HistoricalAnchor(lon: 123.43, lat: 41.80, provinceName: "奉天", weight: 1.35),
                    HistoricalAnchor(lon: 126.64, lat: 45.75, provinceName: "哈尔滨", weight: 1.3),
                    HistoricalAnchor(lon: 114.30, lat: 30.59, provinceName: "武昌", weight: 1.3),
                    HistoricalAnchor(lon: 104.07, lat: 30.67, provinceName: "成都", weight: 1.3),
                    HistoricalAnchor(lon: 121.56, lat: 25.03, provinceName: "台北", weight: 1.15),
                    HistoricalAnchor(lon: 102.71, lat: 25.04, provinceName: "昆明", weight: 1.25),
                    HistoricalAnchor(lon: 108.94, lat: 34.27, provinceName: "西安", weight: 1.3),
                    HistoricalAnchor(lon: 106.90, lat: 47.92, provinceName: "库伦", weight: 1.2),
                ],
                rulerName: "爱新觉罗·旻宁", rulerTitle: "道光皇帝", rulerMilitary: 68, rulerAdmin: 76, rulerDiplo: 68, rulerCharisma: 74,
                historicalPopScale: 1.35
            ),
            HistoricalNationSpec(
                id: "uk_1840", name: "大英帝国", shortName: "英", color: "#C0392B",
                culture: "english", religion: "protestant", polity: "Empire", style: "constitutional",
                capitalLon: 88.36, capitalLat: 22.57, capitalName: "加尔各答",
                anchors: [
                    HistoricalAnchor(lon: 103.82, lat: 1.35, provinceName: "新加坡", weight: 1.35),
                    HistoricalAnchor(lon: 100.33, lat: 5.41, provinceName: "槟城", weight: 1.1),
                    HistoricalAnchor(lon: 96.16, lat: 16.84, provinceName: "仰光", weight: 1.1),
                    HistoricalAnchor(lon: 114.17, lat: 22.28, provinceName: "香港", weight: 0.58),
                ],
                rulerName: "维多利亚", rulerTitle: "大英女王", rulerMilitary: 92, rulerAdmin: 92, rulerDiplo: 94, rulerCharisma: 90,
                headOfGovernment: "墨尔本子爵", headOfGovernmentTitle: "首相",
                historicalArmyScale: 1.25
            ),
            HistoricalNationSpec(
                id: "tokugawa_1840", name: "江户幕府", shortName: "日", color: "#3B5998",
                culture: "japanese", religion: "shinto", polity: "Kingdom", style: "feudal",
                capitalLon: 139.69, capitalLat: 35.69, capitalName: "江户",
                anchors: [
                    HistoricalAnchor(lon: 135.77, lat: 35.01, provinceName: "京都", weight: 1.3),
                    HistoricalAnchor(lon: 135.50, lat: 34.69, provinceName: "大坂", weight: 1.25),
                    HistoricalAnchor(lon: 129.87, lat: 32.75, provinceName: "长崎", weight: 1.2),
                    HistoricalAnchor(lon: 140.73, lat: 41.77, provinceName: "箱馆", weight: 1.15),
                ],
                rulerName: "德川家庆", rulerTitle: "征夷大将军", rulerMilitary: 72, rulerAdmin: 78, rulerDiplo: 70, rulerCharisma: 74
            ),
            HistoricalNationSpec(
                id: "joseon_1840", name: "朝鲜王朝", shortName: "朝鲜", color: "#4A89DC",
                culture: "korean", religion: "confucian", polity: "Kingdom", style: "dynasty",
                capitalLon: 126.98, capitalLat: 37.57, capitalName: "汉城",
                anchors: [
                    HistoricalAnchor(lon: 125.76, lat: 39.04, provinceName: "平壤", weight: 1.2),
                    HistoricalAnchor(lon: 129.08, lat: 35.18, provinceName: "釜山", weight: 1.15),
                ],
                rulerName: "李烉", rulerTitle: "朝鲜宪宗", rulerMilitary: 64, rulerAdmin: 72, rulerDiplo: 70, rulerCharisma: 70,
                headOfGovernment: "纯元王后", headOfGovernmentTitle: "大王大妃摄政"
            ),
            HistoricalNationSpec(
                id: "russia_1840", name: "俄罗斯帝国", shortName: "俄", color: "#2D6A4F",
                culture: "slavic", religion: "orthodox", polity: "Empire", style: "empire",
                capitalLon: 104.28, capitalLat: 52.29, capitalName: "伊尔库茨克",
                anchors: [
                    HistoricalAnchor(lon: 135.07, lat: 48.48, provinceName: "伯力", weight: 1.2),
                ],
                rulerName: "尼古拉一世", rulerTitle: "全俄沙皇", rulerMilitary: 86, rulerAdmin: 80, rulerDiplo: 82, rulerCharisma: 84
            ),
            HistoricalNationSpec(
                id: "vietnam_1840", name: "大南帝国", shortName: "越", color: "#B7791F",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "dynasty",
                capitalLon: 107.59, capitalLat: 16.46, capitalName: "顺化",
                anchors: [
                    HistoricalAnchor(lon: 105.85, lat: 21.03, provinceName: "河内", weight: 1.25),
                    HistoricalAnchor(lon: 106.70, lat: 10.78, provinceName: "嘉定", weight: 1.2),
                ],
                rulerName: "阮福晈", rulerTitle: "明命皇帝", rulerMilitary: 76, rulerAdmin: 82, rulerDiplo: 74, rulerCharisma: 78
            ),
            HistoricalNationSpec(
                id: "siam_1840", name: "暹罗王国", shortName: "暹罗", color: "#7C4D8F",
                culture: "indian", religion: "buddhism", polity: "Kingdom", style: "absolute",
                capitalLon: 100.50, capitalLat: 13.76, capitalName: "曼谷",
                anchors: [
                    HistoricalAnchor(lon: 98.98, lat: 18.79, provinceName: "清迈", weight: 1.15),
                ],
                rulerName: "拉玛三世", rulerTitle: "暹罗国王", rulerMilitary: 76, rulerAdmin: 82, rulerDiplo: 82, rulerCharisma: 80
            ),
            HistoricalNationSpec(
                id: "burma_1840", name: "贡榜王朝", shortName: "缅", color: "#A0522D",
                culture: "indian", religion: "buddhism", polity: "Kingdom", style: "despotism",
                capitalLon: 96.08, capitalLat: 21.96, capitalName: "阿瓦",
                anchors: [],
                rulerName: "沙耶瓦底王", rulerTitle: "缅甸国王", rulerMilitary: 72, rulerAdmin: 72, rulerDiplo: 68, rulerCharisma: 72
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "uk_1840", defenderId: "qing_1840", casusBelli: "第一次鸦片战争"),
        ],
        openingAlliances: [],
        tags: ["近代", "东亚", "鸦片战争", "海权冲击", "M3+资料片"],
        rebelMode: "historical",
        eraOverride: "gunpowder"
    )

    // 剧本 21：甲午风云 · 黄海决战（公元 1894 年 · 东亚 · 7 国）
    private static let jiawu1894 = HistoricalScenario(
        id: "jiawu_1894",
        title: "甲午风云 · 黄海决战",
        subtitle: "铁甲巨舰决战大东沟 · 东亚近代霸权易手",
        region: .eastAsiaJapan,
        year: 1894,
        startMonth: 7,
        startDay: 25,
        eraName: "清光绪二十年 · 明治二十七年",
        description: "公元1894年夏，朝鲜东学党起事引燃中日积怨。三十载洋务新政练就的北洋水师与明治维新后的联合舰队在黄海大东沟正面交锋，平壤、旅顺、威海卫战云密布，俄英法德列强环伺远东。",
        author: "列国纪 M3+ 资料片",
        isOfficial: true,
        provinceCount: 250,
        nations: [
            HistoricalNationSpec(
                id: "qing_1894", name: "大清帝国", shortName: "清", color: "#C89D3C",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "empire",
                capitalLon: 116.40, capitalLat: 39.90, capitalName: "北京",
                anchors: [
                    HistoricalAnchor(lon: 117.20, lat: 39.13, provinceName: "天津", weight: 1.4),
                    HistoricalAnchor(lon: 122.12, lat: 37.51, provinceName: "威海卫", weight: 1.45),
                    HistoricalAnchor(lon: 121.26, lat: 38.81, provinceName: "旅顺", weight: 1.45),
                    HistoricalAnchor(lon: 123.43, lat: 41.80, provinceName: "奉天", weight: 1.35),
                    HistoricalAnchor(lon: 126.64, lat: 45.75, provinceName: "哈尔滨", weight: 1.3),
                    HistoricalAnchor(lon: 121.47, lat: 31.23, provinceName: "上海", weight: 1.35),
                    HistoricalAnchor(lon: 121.56, lat: 25.03, provinceName: "台北", weight: 1.25),
                    HistoricalAnchor(lon: 114.30, lat: 30.59, provinceName: "武昌", weight: 1.3),
                    HistoricalAnchor(lon: 113.26, lat: 23.13, provinceName: "广州", weight: 1.5),
                    HistoricalAnchor(lon: 104.07, lat: 30.67, provinceName: "成都", weight: 1.3),
                    HistoricalAnchor(lon: 108.94, lat: 34.27, provinceName: "西安", weight: 1.3),
                    HistoricalAnchor(lon: 106.90, lat: 47.92, provinceName: "库伦", weight: 1.2),
                ],
                rulerName: "爱新觉罗·载湉", rulerTitle: "光绪皇帝", rulerMilitary: 74, rulerAdmin: 76, rulerDiplo: 74, rulerCharisma: 78,
                headOfGovernment: "李鸿章", headOfGovernmentTitle: "北洋大臣",
                historicalPopScale: 1.30
            ),
            HistoricalNationSpec(
                id: "japan_1894", name: "大日本帝国", shortName: "日", color: "#C93B4B",
                culture: "japanese", religion: "shinto", polity: "Empire", style: "constitutional",
                capitalLon: 139.69, capitalLat: 35.69, capitalName: "东京",
                anchors: [
                    HistoricalAnchor(lon: 132.45, lat: 34.39, provinceName: "广岛", weight: 1.35),
                    HistoricalAnchor(lon: 135.50, lat: 34.69, provinceName: "大阪", weight: 1.25),
                    HistoricalAnchor(lon: 129.72, lat: 33.17, provinceName: "佐世保", weight: 1.3),
                    HistoricalAnchor(lon: 141.35, lat: 43.06, provinceName: "札幌", weight: 1.2),
                    HistoricalAnchor(lon: 127.68, lat: 26.21, provinceName: "那霸", weight: 1.0),
                ],
                rulerName: "睦仁", rulerTitle: "明治天皇", rulerMilitary: 92, rulerAdmin: 90, rulerDiplo: 88, rulerCharisma: 90,
                headOfGovernment: "伊藤博文", headOfGovernmentTitle: "内阁总理大臣",
                historicalArmyScale: 1.25
            ),
            HistoricalNationSpec(
                id: "joseon_1894", name: "朝鲜王朝", shortName: "朝鲜", color: "#4A89DC",
                culture: "korean", religion: "confucian", polity: "Kingdom", style: "dynasty",
                capitalLon: 126.98, capitalLat: 37.57, capitalName: "汉城",
                anchors: [
                    HistoricalAnchor(lon: 125.76, lat: 39.04, provinceName: "平壤", weight: 1.4),
                    HistoricalAnchor(lon: 129.08, lat: 35.18, provinceName: "釜山", weight: 1.25),
                ],
                rulerName: "李熙", rulerTitle: "朝鲜高宗", rulerMilitary: 62, rulerAdmin: 70, rulerDiplo: 72, rulerCharisma: 70
            ),
            HistoricalNationSpec(
                id: "russia_1894", name: "俄罗斯帝国", shortName: "俄", color: "#2D6A4F",
                culture: "slavic", religion: "orthodox", polity: "Empire", style: "empire",
                capitalLon: 131.89, capitalLat: 43.12, capitalName: "海参崴",
                anchors: [
                    HistoricalAnchor(lon: 135.07, lat: 48.48, provinceName: "伯力", weight: 1.25),
                    HistoricalAnchor(lon: 104.28, lat: 52.29, provinceName: "伊尔库茨克", weight: 1.2),
                ],
                rulerName: "亚历山大三世", rulerTitle: "全俄沙皇", rulerMilitary: 88, rulerAdmin: 84, rulerDiplo: 86, rulerCharisma: 84
            ),
            HistoricalNationSpec(
                id: "uk_1894", name: "大英帝国", shortName: "英", color: "#B83B2A",
                culture: "english", religion: "protestant", polity: "Empire", style: "constitutional",
                capitalLon: 103.82, capitalLat: 1.35, capitalName: "新加坡",
                anchors: [
                    HistoricalAnchor(lon: 114.17, lat: 22.28, provinceName: "香港", weight: 0.60),
                    HistoricalAnchor(lon: 96.16, lat: 16.84, provinceName: "仰光", weight: 1.25),
                    HistoricalAnchor(lon: 88.36, lat: 22.57, provinceName: "加尔各答", weight: 1.3),
                ],
                rulerName: "维多利亚", rulerTitle: "大英女王", rulerMilitary: 92, rulerAdmin: 92, rulerDiplo: 94, rulerCharisma: 90
            ),
            HistoricalNationSpec(
                id: "france_1894", name: "法兰西第三共和国", shortName: "法", color: "#2E6F95",
                culture: "french", religion: "catholic", polity: "Republic", style: "parliamentary",
                capitalLon: 105.85, capitalLat: 21.03, capitalName: "河内",
                anchors: [
                    HistoricalAnchor(lon: 106.70, lat: 10.78, provinceName: "西贡", weight: 1.3),
                ],
                rulerName: "让·卡西米尔-佩里埃", rulerTitle: "共和国总统", rulerMilitary: 84, rulerAdmin: 86, rulerDiplo: 86, rulerCharisma: 82
            ),
            HistoricalNationSpec(
                id: "siam_1894", name: "暹罗王国", shortName: "暹罗", color: "#7C4D8F",
                culture: "indian", religion: "buddhism", polity: "Kingdom", style: "absolute",
                capitalLon: 100.50, capitalLat: 13.76, capitalName: "曼谷",
                anchors: [],
                rulerName: "朱拉隆功", rulerTitle: "拉玛五世", rulerMilitary: 76, rulerAdmin: 88, rulerDiplo: 90, rulerCharisma: 88
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "japan_1894", defenderId: "qing_1894", casusBelli: "甲午中日战争"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "中朝宗藩协防", memberIds: ["qing_1894", "joseon_1894"]),
        ],
        tags: ["近代", "甲午战争", "北洋水师", "东亚", "M3+资料片"],
        rebelMode: "historical",
        eraOverride: "ww1"
    )

    // 剧本 22：北伐中原 · 龙战于野（公元 1927 年 · 中国全图 · 9 国）
    private static let beifa1927 = HistoricalScenario(
        id: "beifa_1927",
        title: "北伐中原 · 龙战于野",
        subtitle: "铁军挥师渡江北上 · 民国军阀纵横中原",
        region: .china,
        year: 1927,
        startMonth: 4,
        startDay: 1,
        eraName: "民国十六年",
        description: "1927年4月初，国民政府在武汉，北伐军刚刚占领南京、上海。北方的奉系安国军仍掌握京津，阎锡山据守山西，冯玉祥立足西北。南方的政治分歧也正在加深。",
        author: "列国纪 M3+ 资料片",
        isOfficial: true,
        provinceCount: 280,
        nations: [
            HistoricalNationSpec(
                id: "nra_1927", name: "国民政府", shortName: "国府", color: "#2B5B84",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "parliamentary",
                capitalLon: 114.30, capitalLat: 30.59, capitalName: "武汉",
                anchors: [
                    HistoricalAnchor(lon: 121.47, lat: 31.23, provinceName: "上海", weight: 1.4),
                    HistoricalAnchor(lon: 118.78, lat: 32.06, provinceName: "南京", weight: 1.4),
                    HistoricalAnchor(lon: 113.26, lat: 23.13, provinceName: "广州", weight: 1.35),
                    HistoricalAnchor(lon: 115.86, lat: 28.68, provinceName: "南昌", weight: 1.25),
                    HistoricalAnchor(lon: 112.94, lat: 28.23, provinceName: "长沙", weight: 1.25),
                    HistoricalAnchor(lon: 120.16, lat: 30.27, provinceName: "杭州", weight: 1.2),
                ],
                rulerName: "蒋中正", rulerTitle: "总司令", rulerMilitary: 84, rulerAdmin: 82, rulerDiplo: 84, rulerCharisma: 84
            ),
            HistoricalNationSpec(
                id: "fengtian_1927", name: "奉系安国军", shortName: "奉", color: "#8B5E3C",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "despotism",
                capitalLon: 116.40, capitalLat: 39.90, capitalName: "北京",
                anchors: [
                    HistoricalAnchor(lon: 123.43, lat: 41.80, provinceName: "奉天", weight: 1.45),
                    HistoricalAnchor(lon: 117.20, lat: 39.13, provinceName: "天津", weight: 1.35),
                    HistoricalAnchor(lon: 125.32, lat: 43.82, provinceName: "长春", weight: 1.3),
                    HistoricalAnchor(lon: 126.64, lat: 45.75, provinceName: "哈尔滨", weight: 1.3),
                    HistoricalAnchor(lon: 114.51, lat: 38.04, provinceName: "石家庄", weight: 1.2),
                ],
                rulerName: "张作霖", rulerTitle: "安国军总司令", rulerMilitary: 84, rulerAdmin: 80, rulerDiplo: 78, rulerCharisma: 86
            ),
            HistoricalNationSpec(
                id: "zhilu_1927", name: "直鲁联军", shortName: "鲁", color: "#7F6040",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "despotism",
                capitalLon: 117.00, capitalLat: 36.65, capitalName: "济南",
                anchors: [
                    HistoricalAnchor(lon: 120.38, lat: 36.07, provinceName: "青岛", weight: 1.25),
                    HistoricalAnchor(lon: 117.18, lat: 34.26, provinceName: "徐州", weight: 1.35),
                ],
                rulerName: "张宗昌", rulerTitle: "督办", rulerMilitary: 74, rulerAdmin: 62, rulerDiplo: 64, rulerCharisma: 68
            ),
            HistoricalNationSpec(
                id: "shanxi_1927", name: "晋绥公署", shortName: "晋", color: "#6D597A",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "despotism",
                capitalLon: 112.55, capitalLat: 37.87, capitalName: "太原",
                anchors: [
                    HistoricalAnchor(lon: 111.67, lat: 40.82, provinceName: "归绥", weight: 1.25),
                    HistoricalAnchor(lon: 113.30, lat: 40.08, provinceName: "大同", weight: 1.2),
                ],
                rulerName: "阎锡山", rulerTitle: "省主席", rulerMilitary: 80, rulerAdmin: 86, rulerDiplo: 84, rulerCharisma: 80
            ),
            HistoricalNationSpec(
                id: "guominjun_1927", name: "国民军联军", shortName: "西北", color: "#4A7C59",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "parliamentary",
                capitalLon: 108.94, capitalLat: 34.27, capitalName: "西安",
                anchors: [
                    HistoricalAnchor(lon: 113.62, lat: 34.75, provinceName: "郑州", weight: 1.35),
                    HistoricalAnchor(lon: 103.83, lat: 36.06, provinceName: "兰州", weight: 1.25),
                ],
                rulerName: "冯玉祥", rulerTitle: "总司令", rulerMilitary: 84, rulerAdmin: 78, rulerDiplo: 78, rulerCharisma: 84
            ),
            HistoricalNationSpec(
                id: "guangxi_1927", name: "两广新桂系", shortName: "桂", color: "#2D8A7B",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "parliamentary",
                capitalLon: 108.32, capitalLat: 22.82, capitalName: "南宁",
                anchors: [
                    HistoricalAnchor(lon: 110.29, lat: 25.27, provinceName: "桂林", weight: 1.25),
                ],
                rulerName: "李宗仁", rulerTitle: "总指挥", rulerMilitary: 88, rulerAdmin: 82, rulerDiplo: 80, rulerCharisma: 84
            ),
            HistoricalNationSpec(
                id: "sichuan_1927", name: "川康公署", shortName: "川", color: "#A0623A",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "despotism",
                capitalLon: 104.07, capitalLat: 30.67, capitalName: "成都",
                anchors: [
                    HistoricalAnchor(lon: 106.55, lat: 29.56, provinceName: "重庆", weight: 1.35),
                ],
                rulerName: "刘湘", rulerTitle: "国民革命军第二十一军军长", rulerMilitary: 78, rulerAdmin: 76, rulerDiplo: 78, rulerCharisma: 78
            ),
            HistoricalNationSpec(
                id: "yunnan_1927", name: "滇黔公署", shortName: "滇", color: "#7B68A6",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "despotism",
                capitalLon: 102.71, capitalLat: 25.04, capitalName: "昆明",
                anchors: [],
                rulerName: "龙云", rulerTitle: "省主席", rulerMilitary: 80, rulerAdmin: 80, rulerDiplo: 78, rulerCharisma: 80
            ),
            HistoricalNationSpec(
                id: "xinjiang_1927", name: "新疆省公署", shortName: "疆", color: "#C89B3C",
                culture: "chinese", religion: "islam", polity: "Republic", style: "despotism",
                capitalLon: 87.62, capitalLat: 43.82, capitalName: "迪化",
                anchors: [
                    HistoricalAnchor(lon: 75.99, lat: 39.47, provinceName: "喀什", weight: 1.25),
                ],
                rulerName: "杨增新", rulerTitle: "省长", rulerMilitary: 72, rulerAdmin: 84, rulerDiplo: 82, rulerCharisma: 78
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "nra_1927", defenderId: "zhilu_1927", casusBelli: "北伐津浦线之战"),
            HistoricalWarSpec(attackerId: "nra_1927", defenderId: "fengtian_1927", casusBelli: "北伐中原决战"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "北伐国民革命同盟", memberIds: ["nra_1927", "guangxi_1927", "guominjun_1927"]),
            HistoricalAllianceSpec(name: "安国军北方同盟", memberIds: ["fengtian_1927", "zhilu_1927"]),
        ],
        tags: ["民国", "北伐战争", "中原逐鹿", "中国", "M3+资料片"],
        rebelMode: "historical",
        eraOverride: "ww1"
    )

    // 剧本 23：解放战争 · 决战中原（公元 1946 年 · 中国全图 · 6 国）
    private static let liberation1946 = HistoricalScenario(
        id: "liberation_1946",
        title: "解放战争 · 决战中原",
        subtitle: "战略防御转入三大战役 · 百万雄师过大江",
        region: .china,
        year: 1946,
        startMonth: 6,
        startDay: 26,
        eraName: "1946年夏",
        description: "公元1946年6月，全面内战爆发。中国共产党领导人民解放军在陕北、华东、东北与中原灵活机动作战，从粉碎全面与重点进攻转向千里跃进大别山，进而展开辽沈、淮海、平津三大战略决战。",
        author: "列国纪 M3+ 资料片",
        isOfficial: true,
        provinceCount: 300,
        nations: [
            HistoricalNationSpec(
                id: "cpc_1946", name: "中国共产党解放区", shortName: "解放区", color: "#B83226",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "socialist",
                capitalLon: 109.49, capitalLat: 36.59, capitalName: "延安",
                anchors: [
                    HistoricalAnchor(lon: 126.64, lat: 45.75, provinceName: "哈尔滨", weight: 1.5),
                    HistoricalAnchor(lon: 114.88, lat: 40.82, provinceName: "张家口", weight: 1.4),
                    HistoricalAnchor(lon: 118.35, lat: 35.10, provinceName: "临沂", weight: 1.35),
                    HistoricalAnchor(lon: 114.51, lat: 38.04, provinceName: "石家庄", weight: 1.35),
                    HistoricalAnchor(lon: 123.95, lat: 47.34, provinceName: "齐齐哈尔", weight: 1.3),
                    HistoricalAnchor(lon: 114.48, lat: 36.60, provinceName: "邯郸", weight: 1.3),
                ],
                rulerName: "毛泽东", rulerTitle: "中共中央主席", rulerMilitary: 98, rulerAdmin: 94, rulerDiplo: 92, rulerCharisma: 98
            ),
            HistoricalNationSpec(
                id: "roc_1946", name: "中华民国国民政府", shortName: "国民政府", color: "#28588A",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "parliamentary",
                capitalLon: 118.78, capitalLat: 32.06, capitalName: "南京",
                anchors: [
                    HistoricalAnchor(lon: 116.40, lat: 39.90, provinceName: "北平", weight: 1.45),
                    HistoricalAnchor(lon: 123.43, lat: 41.80, provinceName: "沈阳", weight: 1.45),
                    HistoricalAnchor(lon: 125.32, lat: 43.82, provinceName: "长春", weight: 1.35),
                    HistoricalAnchor(lon: 117.18, lat: 34.26, provinceName: "徐州", weight: 1.4),
                    HistoricalAnchor(lon: 121.47, lat: 31.23, provinceName: "上海", weight: 1.4),
                    HistoricalAnchor(lon: 114.30, lat: 30.59, provinceName: "武汉", weight: 1.35),
                    HistoricalAnchor(lon: 108.94, lat: 34.27, provinceName: "西安", weight: 1.35),
                    HistoricalAnchor(lon: 106.55, lat: 29.56, provinceName: "重庆", weight: 1.3),
                    HistoricalAnchor(lon: 113.26, lat: 23.13, provinceName: "广州", weight: 1.55),
                    HistoricalAnchor(lon: 116.68, lat: 23.35, provinceName: "汕头", weight: 1.3),
                    HistoricalAnchor(lon: 110.36, lat: 21.27, provinceName: "湛江", weight: 1.25),
                    HistoricalAnchor(lon: 108.37, lat: 22.82, provinceName: "南宁", weight: 1.3),
                    HistoricalAnchor(lon: 119.30, lat: 26.07, provinceName: "福州", weight: 1.3),
                    HistoricalAnchor(lon: 121.56, lat: 25.03, provinceName: "台北", weight: 1.25),
                ],
                rulerName: "蒋中正", rulerTitle: "国民政府主席", rulerMilitary: 78, rulerAdmin: 74, rulerDiplo: 84, rulerCharisma: 80
            ),
            HistoricalNationSpec(
                id: "tibet_1946", name: "西藏地方政府", shortName: "藏", color: "#C87D2F",
                culture: "tibetan", religion: "buddhism", polity: "Theocracy", style: "theocracy",
                capitalLon: 91.11, capitalLat: 29.65, capitalName: "拉萨",
                anchors: [
                    HistoricalAnchor(lon: 88.88, lat: 29.27, provinceName: "日喀则", weight: 1.2),
                ],
                rulerName: "达札·阿旺松绕", rulerTitle: "摄政", rulerMilitary: 62, rulerAdmin: 72, rulerDiplo: 72, rulerCharisma: 76
            ),
            HistoricalNationSpec(
                id: "ussr_1946", name: "苏联", shortName: "苏", color: "#8B1E24",
                culture: "slavic", religion: "orthodox", polity: "Federation", style: "socialist",
                capitalLon: 135.07, capitalLat: 48.48, capitalName: "伯力",
                anchors: [
                    HistoricalAnchor(lon: 131.89, lat: 43.12, provinceName: "海参崴", weight: 1.3),
                ],
                rulerName: "约瑟夫·斯大林", rulerTitle: "部长会议主席", rulerMilitary: 90, rulerAdmin: 88, rulerDiplo: 88, rulerCharisma: 86
            ),
            HistoricalNationSpec(
                id: "mongolia_1946", name: "蒙古人民共和国", shortName: "蒙", color: "#5C7C47",
                culture: "mongol", religion: "buddhism", polity: "Republic", style: "socialist",
                capitalLon: 106.90, capitalLat: 47.92, capitalName: "乌兰巴托",
                anchors: [],
                rulerName: "霍尔洛·乔巴山", rulerTitle: "总理", rulerMilitary: 76, rulerAdmin: 76, rulerDiplo: 76, rulerCharisma: 76
            ),
            HistoricalNationSpec(
                id: "uk_1946", name: "英属香港", shortName: "港", color: "#C0392B",
                culture: "english", religion: "protestant", polity: "Republic", style: "protectorate",
                capitalLon: 114.17, capitalLat: 22.28, capitalName: "香港",
                anchors: [],
                rulerName: "杨慕琦", rulerTitle: "香港总督", rulerMilitary: 68, rulerAdmin: 80, rulerDiplo: 80, rulerCharisma: 76
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "roc_1946", defenderId: "cpc_1946", casusBelli: "全国解放战争"),
        ],
        openingAlliances: [],
        tags: ["现代", "解放战争", "三大战役", "中国", "M3+资料片"],
        rebelMode: "historical",
        eraOverride: "ww2"
    )

    // 剧本 24：古巴导弹危机 · 十三日悬崖（公元 1962 年 · 世界全图 · 14 国）
    private static let cuban1962 = HistoricalScenario(
        id: "cuban_1962",
        title: "古巴导弹危机 · 十三日悬崖",
        subtitle: "加勒比海核对峙 · 美苏冷战巅峰大博弈",
        region: .world,
        year: 1962,
        startMonth: 10,
        startDay: 16,
        eraName: "1962年10月",
        description: "1962年10月16日，肯尼迪获悉苏联在古巴部署导弹的侦察结果，召集顾问商议应对。公开讲话和海上隔离尚未发生。加勒比海危机将考验美苏之间的沟通与克制。",
        author: "列国纪 M3+ 资料片",
        isOfficial: true,
        provinceCount: 320,
        nations: [
            HistoricalNationSpec(
                id: "usa_1962", name: "美利坚合众国", shortName: "美", color: "#2B5B84",
                culture: "english", religion: "protestant", polity: "Federation", style: "federal",
                capitalLon: -77.04, capitalLat: 38.91, capitalName: "华盛顿",
                anchors: [
                    HistoricalAnchor(lon: -74.01, lat: 40.71, provinceName: "纽约", weight: 1.5),
                    HistoricalAnchor(lon: -80.19, lat: 25.76, provinceName: "迈阿密", weight: 1.4),
                    HistoricalAnchor(lon: -118.24, lat: 34.05, provinceName: "洛杉矶", weight: 1.45),
                    HistoricalAnchor(lon: -87.63, lat: 41.88, provinceName: "芝加哥", weight: 1.4),
                ],
                rulerName: "约翰·肯尼迪", rulerTitle: "总统", rulerMilitary: 88, rulerAdmin: 88, rulerDiplo: 92, rulerCharisma: 94
            ),
            HistoricalNationSpec(
                id: "ussr_1962", name: "苏联", shortName: "苏", color: "#A82A2A",
                culture: "slavic", religion: "orthodox", polity: "Federation", style: "socialist",
                capitalLon: 37.62, capitalLat: 55.75, capitalName: "莫斯科",
                anchors: [
                    HistoricalAnchor(lon: 30.31, lat: 59.93, provinceName: "列宁格勒", weight: 1.45),
                    HistoricalAnchor(lon: 30.52, lat: 50.45, provinceName: "基辅", weight: 1.4),
                    HistoricalAnchor(lon: 44.51, lat: 48.71, provinceName: "伏尔加格勒", weight: 1.35),
                    HistoricalAnchor(lon: 82.93, lat: 55.01, provinceName: "新西伯利亚", weight: 1.35),
                    HistoricalAnchor(lon: 131.89, lat: 43.12, provinceName: "海参崴", weight: 1.3),
                ],
                rulerName: "尼基塔·赫鲁晓夫", rulerTitle: "第一书记", rulerMilitary: 88, rulerAdmin: 84, rulerDiplo: 84, rulerCharisma: 86
            ),
            HistoricalNationSpec(
                id: "prc_1962", name: "中华人民共和国", shortName: "中", color: "#C93B2B",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "socialist",
                capitalLon: 116.40, capitalLat: 39.90, capitalName: "北京",
                anchors: [
                    HistoricalAnchor(lon: 121.47, lat: 31.23, provinceName: "上海", weight: 1.45),
                    HistoricalAnchor(lon: 123.43, lat: 41.80, provinceName: "沈阳", weight: 1.4),
                    HistoricalAnchor(lon: 114.30, lat: 30.59, provinceName: "武汉", weight: 1.35),
                    HistoricalAnchor(lon: 104.07, lat: 30.67, provinceName: "成都", weight: 1.35),
                    HistoricalAnchor(lon: 113.26, lat: 23.13, provinceName: "广州", weight: 1.35),
                ],
                rulerName: "毛泽东", rulerTitle: "中共中央主席", rulerMilitary: 94, rulerAdmin: 88, rulerDiplo: 90, rulerCharisma: 96
            ),
            HistoricalNationSpec(
                id: "cuba_1962", name: "古巴共和国", shortName: "古巴", color: "#D64541",
                culture: "spanish", religion: "catholic", polity: "Republic", style: "socialist",
                capitalLon: -82.37, capitalLat: 23.11, capitalName: "哈瓦那",
                anchors: [
                    HistoricalAnchor(lon: -75.83, lat: 20.02, provinceName: "圣地亚哥", weight: 1.25),
                ],
                rulerName: "菲德尔·卡斯特罗", rulerTitle: "总理", rulerMilitary: 86, rulerAdmin: 80, rulerDiplo: 84, rulerCharisma: 92
            ),
            HistoricalNationSpec(
                id: "uk_1962", name: "大不列颠及北爱尔兰联合王国", shortName: "英", color: "#C05248",
                culture: "english", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: -0.13, capitalLat: 51.51, capitalName: "伦敦",
                anchors: [
                    HistoricalAnchor(lon: -3.19, lat: 55.95, provinceName: "爱丁堡", weight: 1.25),
                ],
                rulerName: "哈罗德·麦克米伦", rulerTitle: "首相", rulerMilitary: 82, rulerAdmin: 86, rulerDiplo: 90, rulerCharisma: 82
            ),
            HistoricalNationSpec(
                id: "france_1962", name: "法兰西第五共和国", shortName: "法", color: "#3D6C94",
                culture: "french", religion: "catholic", polity: "Republic", style: "parliamentary",
                capitalLon: 2.35, capitalLat: 48.86, capitalName: "巴黎",
                anchors: [
                    HistoricalAnchor(lon: 5.37, lat: 43.30, provinceName: "马赛", weight: 1.25),
                ],
                rulerName: "夏尔·戴高乐", rulerTitle: "总统", rulerMilitary: 88, rulerAdmin: 88, rulerDiplo: 92, rulerCharisma: 92
            ),
            HistoricalNationSpec(
                id: "wger_1962", name: "德意志联邦共和国", shortName: "西德", color: "#5B6573",
                culture: "german", religion: "protestant", polity: "Federation", style: "federal",
                capitalLon: 7.10, capitalLat: 50.73, capitalName: "波恩",
                anchors: [
                    HistoricalAnchor(lon: 11.58, lat: 48.14, provinceName: "慕尼黑", weight: 1.3),
                    HistoricalAnchor(lon: 9.99, lat: 53.55, provinceName: "汉堡", weight: 1.3),
                ],
                rulerName: "康拉德·阿登纳", rulerTitle: "联邦总理", rulerMilitary: 80, rulerAdmin: 92, rulerDiplo: 90, rulerCharisma: 86
            ),
            HistoricalNationSpec(
                id: "poland_1962", name: "波兰人民共和国", shortName: "波兰", color: "#B85C5C",
                culture: "slavic", religion: "catholic", polity: "Republic", style: "socialist",
                capitalLon: 21.01, capitalLat: 52.23, capitalName: "华沙",
                anchors: [
                    HistoricalAnchor(lon: 13.40, lat: 52.52, provinceName: "东柏林", weight: 1.3),
                    HistoricalAnchor(lon: 14.44, lat: 50.08, provinceName: "布拉格", weight: 1.25),
                ],
                rulerName: "瓦迪斯瓦夫·哥穆尔卡", rulerTitle: "第一书记", rulerMilitary: 78, rulerAdmin: 78, rulerDiplo: 78, rulerCharisma: 76
            ),
            HistoricalNationSpec(
                id: "india_1962", name: "印度共和国", shortName: "印", color: "#D48A3B",
                culture: "indian", religion: "hinduism", polity: "Republic", style: "federal",
                capitalLon: 77.21, capitalLat: 28.61, capitalName: "新德里",
                anchors: [
                    HistoricalAnchor(lon: 72.88, lat: 19.08, provinceName: "孟买", weight: 1.4),
                    HistoricalAnchor(lon: 88.36, lat: 22.57, provinceName: "加尔各答", weight: 1.4),
                ],
                rulerName: "贾瓦哈拉尔·尼赫鲁", rulerTitle: "总理", rulerMilitary: 76, rulerAdmin: 84, rulerDiplo: 88, rulerCharisma: 88
            ),
            HistoricalNationSpec(
                id: "japan_1962", name: "日本", shortName: "日", color: "#D46A7E",
                culture: "japanese", religion: "shinto", polity: "Kingdom", style: "constitutional",
                capitalLon: 139.69, capitalLat: 35.69, capitalName: "东京",
                anchors: [
                    HistoricalAnchor(lon: 135.50, lat: 34.69, provinceName: "大阪", weight: 1.25),
                ],
                rulerName: "池田勇人", rulerTitle: "内阁总理大臣", rulerMilitary: 72, rulerAdmin: 92, rulerDiplo: 86, rulerCharisma: 84
            ),
            HistoricalNationSpec(
                id: "egypt_1962", name: "阿拉伯联合共和国", shortName: "埃及", color: "#3D9970",
                culture: "arab", religion: "islam", polity: "Republic", style: "parliamentary",
                capitalLon: 31.24, capitalLat: 30.04, capitalName: "开罗",
                anchors: [
                    HistoricalAnchor(lon: 29.92, lat: 31.20, provinceName: "亚历山大", weight: 1.25),
                ],
                rulerName: "加麦尔·阿卜杜勒·纳赛尔", rulerTitle: "总统", rulerMilitary: 82, rulerAdmin: 84, rulerDiplo: 88, rulerCharisma: 92
            ),
            HistoricalNationSpec(
                id: "turkey_1962", name: "土耳其共和国", shortName: "土", color: "#B84A39",
                culture: "turkic", religion: "islam", polity: "Republic", style: "parliamentary",
                capitalLon: 32.86, capitalLat: 39.93, capitalName: "安卡拉",
                anchors: [
                    HistoricalAnchor(lon: 28.98, lat: 41.01, provinceName: "伊斯坦布尔", weight: 1.35),
                ],
                rulerName: "伊斯梅特·伊纳尼", rulerTitle: "总理", rulerMilitary: 82, rulerAdmin: 82, rulerDiplo: 84, rulerCharisma: 80
            ),
            HistoricalNationSpec(
                id: "brazil_1962", name: "巴西合众国", shortName: "巴", color: "#27AE60",
                culture: "portuguese", religion: "catholic", polity: "Federation", style: "federal",
                capitalLon: -47.93, capitalLat: -15.78, capitalName: "巴西利亚",
                anchors: [
                    HistoricalAnchor(lon: -43.17, lat: -22.91, provinceName: "里约热内卢", weight: 1.45),
                    HistoricalAnchor(lon: -46.63, lat: -23.55, provinceName: "圣保罗", weight: 1.45),
                ],
                rulerName: "若昂·古拉特", rulerTitle: "总统", rulerMilitary: 74, rulerAdmin: 78, rulerDiplo: 80, rulerCharisma: 80
            ),
            HistoricalNationSpec(
                id: "australia_1962", name: "澳大利亚联邦", shortName: "澳", color: "#5B9BD5",
                culture: "english", religion: "protestant", polity: "Federation", style: "federal",
                capitalLon: 149.13, capitalLat: -35.28, capitalName: "堪培拉",
                anchors: [
                    HistoricalAnchor(lon: 151.21, lat: -33.87, provinceName: "悉尼", weight: 1.4),
                    HistoricalAnchor(lon: 144.96, lat: -37.81, provinceName: "墨尔本", weight: 1.4),
                ],
                rulerName: "罗伯特·孟席斯", rulerTitle: "总理", rulerMilitary: 76, rulerAdmin: 86, rulerDiplo: 86, rulerCharisma: 82
            ),
        ],
        openingWars: [],
        openingAlliances: [
            HistoricalAllianceSpec(name: "北大西洋公约组织", memberIds: ["usa_1962", "uk_1962", "france_1962", "wger_1962", "turkey_1962"]),
            HistoricalAllianceSpec(name: "华沙条约组织", memberIds: ["ussr_1962", "poland_1962"]),
        ],
        tags: ["冷战", "古巴危机", "世界全图", "核威慑", "M3+资料片"],
        rebelMode: "historical",
        eraOverride: "modern"
    )
}
