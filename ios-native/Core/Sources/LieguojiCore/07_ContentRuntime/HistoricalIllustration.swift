import Foundation

extension HistoricalEvents {
    /// Legacy cards share 53 named paintings and photographs. When the only
    /// available image depicts an unrelated era or campaign, show the two
    /// parties' own colors instead. Leave custom pack illustration keys alone.
    public static func illustrationFits(eventId: String, key: String) -> Bool {
        guard let event = eventById[eventId] else { return true }
        let scenes: Set<String>
        switch key {
        case "scroll_changping_260bce": scenes = ["zhanguo_260bce"]
        case "scroll_guandu_200", "event_chibi_208": scenes = ["sanguo_208"]
        case "scroll_anshi_755": scenes = ["tang_755"]
        case "scroll_yancheng_1140": scenes = ["song_jin_1142"]
        case "event_sengoku_gun": scenes = ["sengoku_1560"]
        case "scroll_sekigahara_1600": return eventId == "sekigahara_1600" && event.triggerYear == 1600
        case "scroll_austerlitz_1805", "scroll_borodino_1812", "event_winter_1812": scenes = ["napoleon_1812"]
        case "event_schlieffen_1914", "scroll_tannenberg_1914", "scroll_marne_1914", "scroll_jutland_1916", "scroll_verdun_1916":
            scenes = ["ww1_1914"]
        case "event_mukden_1931", "scroll_songhu_1937", "event_manchukuo_1932", "event_marco_polo_1937",
             "scroll_hundred_regiments", "event_xian_1936", "scroll_taierzhuang_1938", "scroll_changsha_1939":
            scenes = ["china_1931", "china_1937", "ww2_asia_1941"]
        case "event_pearl_harbor_1941", "scroll_singapore_1942", "event_midway_1942", "scroll_leyte_1944", "event_august_storm_1945":
            scenes = ["pacific_1941", "ww2_asia_1941", "china_1931", "china_1937"]
        case "event_korean_war_1950": scenes = ["korean_1950", "coldwar_1950"]
        case "scroll_berlin_airlift_1948", "event_uk_hurricane_1952", "scroll_nato_warsaw_1955", "scroll_cuban_1962":
            scenes = ["coldwar_1950", "cuban_1962"]
        case "scroll_silkroad_peace":
            return event.triggerYear < 1500 && (event.title.contains("丝路") || event.title.contains("商路") || event.title.contains("西域"))
        case "event_anschluss_1938", "event_molotov_ribbentrop", "scroll_stalingrad_1942", "scroll_britain_1940",
             "event_munich_1938", "event_bohemia_1939", "event_weserubung_1940", "event_fall_weiss_1939",
             "event_poland_partition", "event_moscow_winter", "event_fall_gelb_1940", "scroll_dunkirk_1940",
             "scroll_el_alamein_1942", "event_barbarossa_1941", "scroll_kursk_1943", "scroll_normandy_1944",
             "scroll_bagration_1944", "scroll_berlin_1945":
            scenes = ["ww2_eve_1936", "ww2_europe_1939", "barbarossa_1941", "europe_1944"]
        default: return true
        }
        return !event.scenarioIds.isDisjoint(with: scenes)
    }
}
