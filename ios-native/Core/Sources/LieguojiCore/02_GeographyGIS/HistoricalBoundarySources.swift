import Foundation

/// These dates concern the political reference, not the terrain or exact front.
/// Derived from scripts/bake-real-world-gis-v4212.mjs and the reviewed overlays.
public enum HistoricalBoundarySources {
    public static func note(for scenario: HistoricalScenario) -> String? {
        guard scenario.isOfficial else { return nil }
        switch (scenario.id, scenario.year) {
        case ("china_1931", 1931):
            return "1931 年开局 · 政区参考 1930 年。大连按当时的关东州租借地标示，京城为当时地名。"
        case ("china_1937", 1937):
            return "1937 年开局 · 政区参考 1938 年。华北控制范围按开局推定。"
        case ("ww2_eve_1936", 1936):
            return "1936 年开局 · 政区参考 1938 年。奥地利、捷克斯洛伐克仍独立。北非仅补入有依据的沿海据点。"
        case ("ww2_europe_1939", 1939):
            return "1939 年开局 · 政区参考 1938 年。但泽自由市在本局并入波方战区推演。拉巴特按法方保护地据点标示。"
        case ("barbarossa_1941", 1941):
            return "1941 年开局 · 政区参考 1938 年。苏德分界与法国占领区为推定。"
        case ("ww2_asia_1941", 1941):
            return "1941 年亚太开局 · 13 方，政区参考 1945 年。沿海战线按开局推定。"
        case ("pacific_1941", 1941):
            return "1941 年太平洋开局 · 14 方，政区参考 1945 年。岛屿归属按开局推定。"
        case ("coldwar_1950", 1950):
            return "1950 年开局 · 政区参考 1960 年。部分国家合并为阵营，边界为推定。"
        case ("modern_2025", 2025):
            return "2025 年开局 · 政区参考 2010 年。部分地区合并为阵营。朝鲜未参演，留白不代表无主。"
        case ("ww1_1914", 1914):
            return "1914 年扩区 · 阿尔及利亚按法国管辖，自治冰岛和格陵兰归丹麦王国。留白不代表中立。"
        case ("europe_1944", 1944):
            return "1944 年 6 月 · 维斯岛为游击队据点。萨拉热窝等城的轴心占领由德方代表，战线为推定。"
        default:
            return nil
        }
    }
}
