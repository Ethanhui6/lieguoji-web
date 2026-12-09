/**
 * 《列国纪》v39.1.3 历史事件大扩容 Part 2B（60 条多分支因果链历史事件，覆盖诺曼底 1944、抗美援朝 1950、现代风云 2025，每部 20 条）
 */

function C(title, subtitle, isHistorical, effectCode, aiWeight) {
  return { title, subtitle, isHistorical, effectCode, aiWeight };
}

function E(id, sid, y, m, minDay, maxY, art, actor, target, title, headline, dateLabel, body, eff, choices, req = null) {
  const out = {
    id,
    scenarioIds: [sid],
    triggerYear: y,
    triggerMonth: m,
    minDay,
    maxYear: maxY,
    title,
    headline,
    dateLabel,
    body,
    effectSummary: eff,
    illustration: art,
    actorSpecId: actor,
    choices,
  };
  if (target) {
    out.targetSpecId = target;
    out.obsoleteIf = [{ type: 'nationDead', specId: target }];
  }
  if (req) out.requiresEvent = req;
  return out;
}

function buildScenarioChain(sid, artMap, rows) {
  return rows.map((r) =>
    E(
      r.id, sid, r.y, r.m, r.d, r.maxY, artMap[r.art] || r.art,
      r.actor, r.target || null, r.title, r.head, r.date, r.body, r.eff, r.choices, r.req || null
    )
  );
}

const ART = {
  normandy: 'scroll_normandy_1944',
  bagration: 'scroll_bagration_1944',
  berlin: 'scroll_berlin_1945',
  airlift: 'scroll_berlin_airlift_1948',
  dunkirk: 'scroll_dunkirk_1940',
  britain: 'scroll_britain_1940',
  alamein: 'scroll_el_alamein_1942',
  kursk: 'scroll_kursk_1943',
  korean: 'event_korean_war_1950',
  hurricane: 'event_uk_hurricane_1952',
  nato: 'scroll_nato_warsaw_1955',
  cuban: 'scroll_cuban_1962',
  peace: 'scroll_silkroad_peace',
  leyte: 'scroll_leyte_1944',
  august: 'event_august_storm_1945',
  hundred: 'scroll_hundred_regiments',
  moscow: 'event_moscow_winter',
};

export const EVENTS_PART_2B = [
  // ==================== 11. europe_1944 (20 events) ====================
  ...buildScenarioChain('europe_1944', ART, [
    {
      id: 'v39_e44_01_dday_overlord', y: 1944, m: 6, d: 2, maxY: 1947, art: 'normandy', actor: 'usa', target: 'germany',
      title: '最长的一日 · 霸王行动登陆诺曼底', head: '五千艘盟军舰船与一万架战机蔽空横渡英吉利海峡，美英加联军血战奥马哈滩头', date: '1944年6月6日',
      body: '艾森豪威尔下达「出发」令，空降师夜降科唐坦半岛，五路两栖登陆艇冒着大西洋壁垒密集机枪火力冲上诺曼底海滩，人工桑树港迅速架起，第二战场正式开辟。',
      eff: '美英联军获得两栖登陆与制空锐气猛攻西欧，或推迟登陆等待更好海况。',
      choices: [
        C('按期强登诺曼底五处海滩开辟第二战场', '史实 · 撕开大西洋壁垒并锚定西欧桥头堡', true, 'buff:usa:霸王登陆:30:14:1.16:30:180|buff:uk:海峡铁流:24:14:1.12:28:180|tension:18', 0.86),
        C('改道加莱海峡直扑莱茵河工业心脏', '架空 · 迎头撞上德军重兵但路径更短', false, 'buff:usa:强突加莱:34:6:1.18:24:140|gold_months:usa:-2', 0.14),
      ],
    },
    {
      id: 'v39_e44_02_bagration_e44', y: 1944, m: 6, d: 18, maxY: 1947, art: 'bagration', actor: 'ussr', target: 'germany',
      title: '巴格拉季昂 · 红军粉碎中央集团军群', head: '两百四十万红军在白俄罗斯展开教科书式大纵深合围，东线防线撕开五百公里缺口', date: '1944年6月22日',
      body: '苏军四个方面军精准呼应诺曼底登陆，在维捷布斯克、博布鲁伊斯克与明斯克连环包抄，德军中央集团军群主力几乎荡然无存，红军铁流滚滚逼近华沙。',
      eff: '苏联东线大纵深机械化攻势全速爆发，或先扫清芬兰与波罗的海海岸。',
      choices: [
        C('全面发动巴格拉季昂摧毁白俄罗斯防线', '史实 · 东线德军彻底丧失战略预备队', true, 'buff:ussr:白俄铁流:36:16:1.22:0:190|gold_months:germany:-3.5', 0.86),
        C('重点强攻波罗的海三国切断北方集团军群', '架空 · 提前围歼北方重兵却放慢直扑柏林', false, 'buff:ussr:波罗的海铁钳:26:18:1.14:14:190', 0.14),
      ],
    },
    {
      id: 'v39_e44_03_rome_liberated', y: 1944, m: 6, d: 10, maxY: 1947, art: 'alamein', actor: 'italy_south', target: 'rsi_italy',
      title: '光复罗马 · 哥特防线拉锯', head: '盟军攻破卡西诺山修道院天险挺进永恒之城，亚平宁战线北移托斯卡纳', date: '1944年6月4日',
      body: '历经半年血战，英美法波与南意王军终于突破古斯塔夫防线解放罗马，将萨罗共和国与德军C集团军群压缩至波河以南的亚平宁哥特防线。',
      eff: '南意王国与盟军士气提升并推进北意战线，或德军固守亚平宁山地消耗盟军。',
      choices: [
        C('乘胜北进托斯卡纳压缩萨罗政权', '史实 · 牵制二十余个德军师于南欧战场', true, 'buff:italy_south:光复罗马:20:16:1.10:0:180|gold_months:italy_south:2.5', 0.80),
        C('德意萨罗军在哥特防线强化永备工事', '架空 · 依托山地天险拖住盟军直至冬末', false, 'buff:rsi_italy:哥特防线:12:26:1.0:0:200', 0.20),
      ],
    },
    {
      id: 'v39_e44_04_july20_valkyrie', y: 1944, m: 7, d: 44, maxY: 1947, art: 'kursk', actor: 'germany', target: null, req: 'v39_e44_01_dday_overlord',
      title: '瓦尔基里暗潮 · 狼穴爆炸案', head: '东普鲁士狼穴大本营巨响震动柏林，国防军内部反对派企图接管政权议和', date: '1944年7月20日',
      body: '施陶芬贝格将定时公文包置于狼穴地图桌下引爆。随着政变流产，柏林掀起残酷肃清，前线名将人心惶惶，党卫军进一步接管国防军指挥大权。',
      eff: '德国高层肃反引发短期动荡但强推焦土死战，或军方温和派掌权试探西线停火。',
      choices: [
        C('铁腕镇压瓦尔基里并推行全国总体焦土动员', '史实 · 彻底断绝妥协退路血战到底', true, 'buff:germany:绝境总体战:16:22:1.0:0:180|gold_months:germany:-2.5', 0.80),
        C('国防军务实派接管统帅部收缩防线保国', '架空 · 恢复专业参谋弹性防御效能', false, 'buff:germany:参谋弹性防御:14:28:1.08:0:220', 0.20),
      ],
    },
    {
      id: 'v39_e44_05_cobra_falaise', y: 1944, m: 7, d: 52, maxY: 1947, art: 'normandy', actor: 'usa', target: 'germany', req: 'v39_e44_01_dday_overlord',
      title: '眼镜蛇行动 · 法莱斯口袋合围', head: '巴顿第三集团军撕开圣洛树篱阵地，英美法波联军将德军西线主力装进口袋', date: '1944年7月25日',
      body: '重型轰炸机地毯式开路后，美军装甲纵队突破诺曼底树篱迷宫狂飙突进布列塔尼与塞纳河，并在法莱斯将德军第七集团军与第五装甲集团军重重围困。',
      eff: '美军与自由法国装甲推进极速飙升，或蒙哥马利先稳固卡昂海峡港口。',
      choices: [
        C('发动眼镜蛇突破并合围法莱斯口袋', '史实 · 彻底粉碎德军法国野战主力', true, 'buff:usa:巴顿铁骑:32:12:1.24:0:180|buff:free_france:光复法兰西:24:14:1.16:0:180', 0.84),
        C('稳步推进塞纳河沿线优先夺取勒阿弗尔深水港', '架空 · 后勤更充裕但错失全歼口袋良机', false, 'buff:usa:稳固海港:18:18:1.10:16:200', 0.16),
      ],
    },
    {
      id: 'v39_e44_06_dragoon_paris', y: 1944, m: 8, d: 74, maxY: 1947, art: 'normandy', actor: 'free_france', target: 'germany', req: 'v39_e44_05_cobra_falaise',
      title: '龙骑兵登陆与巴黎光复', head: '盟军登陆普罗旺斯北上罗纳河谷，勒克莱尔第二装甲师凯旋香榭丽舍大街', date: '1944年8月25日',
      body: '法国内地军发动巴黎大起义，戴高乐与勒克莱尔装甲师冒着欢呼浪潮入城。南部龙骑兵登陆同步解放马赛土伦，法兰西全境重归三色旗之下。',
      eff: '自由法国产能、兵源与国库暴涨并恢复欧陆大国声势，或优先支援盟军直冲鲁尔。',
      choices: [
        C('光复巴黎并整合法国内地军重建法兰西陆军', '史实 · 自由法国跻身反法西斯核心列强', true, 'ic:free_france:4|gold_months:free_france:4|buff:free_france:巴黎凯旋:26:18:1.14:0:220', 0.84),
        C('绕过巴黎直插莱茵河渡口抢占齐格菲防线', '架空 · 战术更迅猛但延缓法国政治复兴', false, 'buff:free_france:直扑莱茵:30:10:1.22:0:160', 0.16),
      ],
    },
    {
      id: 'v39_e44_07_romania_bulgaria_flip', y: 1944, m: 8, d: 78, maxY: 1947, art: 'bagration', actor: 'romania_1944', target: 'germany', req: 'v39_e44_02_bagration_e44',
      title: '八二三倒戈 · 巴尔干轴心崩盘', head: '布加勒斯特与索非亚相继反正对德宣战，普洛耶什蒂油田落入红军之手', date: '1944年8月23日',
      body: '雅西—基什尼奥夫战役一举击溃德罗南方乌克兰集团军群，罗马尼亚与保加利亚顺势调转枪口，德军失去最后一片天然油田与巴尔干门户。',
      eff: '罗马尼亚与保加利亚倒向苏联并重创德国能源与后勤，或强硬据守喀尔巴阡山脉。',
      choices: [
        C('罗马尼亚与保加利亚宣布倒戈对德作战', '史实 · 红军长驱直入多瑙河流域', true, 'peace:romania_1944:ussr|war:romania_1944:germany:0|peace:bulgaria_1944:ussr|war:bulgaria_1944:germany:0|gold_months:germany:-4', 0.84),
        C('巴尔干仆从国联手德军死守喀尔巴阡山口', '架空 · 延迟南翼崩溃但招致更惨重战火', false, 'buff:romania_1944:山脉防线:12:24:1.0:0:180', 0.16),
      ],
    },
    {
      id: 'v39_e44_08_finland_moscow_armistice', y: 1944, m: 9, d: 92, maxY: 1947, art: 'peace', actor: 'finland_1944', target: 'ussr', req: 'v39_e44_02_bagration_e44',
      title: '莫斯科停战 · 拉普兰驱德之战', head: '曼纳海姆接任总统与苏联停战保住芬兰独立，转而在北极圈清剿驻芬德军', date: '1944年9月19日',
      body: '苏军卡累利阿总攻后，曼纳海姆审时度势与莫斯科签署停战协定，成功使芬兰免遭占领并保住主权，同时挥师拉普兰迫使德军撤往挪威。',
      eff: '芬兰与苏联停战保全独立并缓和北欧战线，或死战卡累利阿直至全境焦土。',
      choices: [
        C('缔结莫斯科停战协定保全国本', '史实 · 芬兰成为唯一未被占领的前轴心欧陆国', true, 'peace:finland_1944:ussr|peace:finland_1944:uk|gold_months:finland_1944:2.5', 0.82),
        C('依托曼纳海姆纵深冰湖血战到底', '架空 · 拖延红军北翼却耗尽芬兰青壮', false, 'buff:finland_1944:寒冬雪战:16:28:1.06:0:180', 0.18),
      ],
    },
    {
      id: 'v39_e44_09_market_garden', y: 1944, m: 9, d: 96, maxY: 1947, art: 'dunkirk', actor: 'uk', target: 'germany', req: 'v39_e44_05_cobra_falaise',
      title: '市场花园行动 · 遥远的桥', head: '蒙哥马利投入三大空降师奇袭荷兰莱茵河大桥，阿纳姆激战德军党卫军装甲师', date: '1944年9月17日',
      body: '为图圣诞节前结束战争，盟军发动史上最大规模昼间空降战役夺取埃因霍温、奈梅亨与阿纳姆三座桥梁。然而阿纳姆恰好驻有休整中的德军党卫军装甲军，英军第一空降师孤军血战九日。',
      eff: '英军空降强袭低地并消耗德军预备队，或优先疏通安特卫普斯海尔德河口补给港。',
      choices: [
        C('冒险发动市场花园空降奇袭阿纳姆大桥', '史实 · 虽差最后一桥却展示盟军立体攻势', true, 'buff:uk:空降红魔:22:14:1.12:0:160|buff:germany:阿纳姆反击:14:18:1.06:0:120', 0.72),
        C('先全力清扫斯海尔德河口开放安特卫普大港', '架空 · 彻底解决西线盟军燃油弹药瓶颈', false, 'gold_months:uk:3.5|gold_months:usa:3.5|buff:uk:安特卫普后勤:16:18:1.10:20:200', 0.28),
      ],
    },
    {
      id: 'v39_e44_10_belgrade_yugoslavia', y: 1944, m: 10, d: 120, maxY: 1947, art: 'bagration', actor: 'yugoslav_part', target: 'germany', req: 'v39_e44_07_romania_bulgaria_flip',
      title: '贝尔格莱德解放 · 南斯拉夫铁骑', head: '铁托游击队与红军乌克兰第三方面军协同克复贝尔格莱德，截断希腊德军退路', date: '1944年10月20日',
      body: '坚持敌后游击三年之久的南斯拉夫人民解放军扩编为正规野战集团军，配合红军机械化部队猛攻塞尔维亚首府，迫使驻希腊德军E集团军群仓皇北撤。',
      eff: '南斯拉夫游击队战力与兵源跃升为正规军并猛攻轴心南翼，或专注清剿克罗地亚山地。',
      choices: [
        C('协同红军解放贝尔格莱德全线追击', '史实 · 南斯拉夫成为巴尔干强硬独立力量', true, 'ally:yugoslav_part:ussr|buff:yugoslav_part:游击正规军:26:20:1.14:0:220|ic:yugoslav_part:2', 0.82),
        C('独自解放巴尔干重镇确保战后自主权', '架空 · 独立作战进程稍缓但声望更高', false, 'buff:yugoslav_part:巴尔干铁拳:22:22:1.10:0:240|gold_months:yugoslav_part:3', 0.18),
      ],
    },
    {
      id: 'v39_e44_11_budapest_hungary', y: 1944, m: 10, d: 132, maxY: 1947, art: 'kursk', actor: 'hungary_1944', target: 'ussr', req: 'v39_e44_07_romania_bulgaria_flip',
      title: '铁拳行动与布达佩斯围城', head: '霍尔蒂密谋停战失败遭德军扣押，红军围攻多瑙河明珠展开百日雪夜巷战', date: '1944年10月',
      body: '匈牙利企图步罗马尼亚后尘退出战争之际，德军特种部队突袭布达城堡扶持箭十字党死守匈牙利油田，红军与德匈守军在布达佩斯展开仅次于斯大林格勒的残酷围城。',
      eff: '匈牙利成为德军最后陆上盟友死守多瑙河，或匈牙利成功起义停战加快维也纳易手。',
      choices: [
        C('箭十字党接管布达佩斯与德军死守多瑙河', '史实 · 拖住乌克兰第二三方面军三个余月', true, 'buff:hungary_1944:布达坚壁:14:28:1.0:0:180|buff:germany:潘诺尼亚盾牌:12:16:1.0:0:140', 0.78),
        C('霍尔蒂成功联手匈牙利第一集团军倒戈停战', '架空 · 奥地利门户提前洞开', false, 'peace:hungary_1944:ussr|war:hungary_1944:germany:0', 0.22),
      ],
    },
    {
      id: 'v39_e44_12_battle_of_the_bulge', y: 1944, m: 12, d: 170, maxY: 1947, art: 'moscow', actor: 'germany', target: 'usa', req: 'v39_e44_09_market_garden',
      title: '守望莱茵 · 阿登森林大反攻', head: '暴风雪掩护下德军倾尽最后二十五万精锐与虎王坦克猛扑巴斯托涅与安特卫普', date: '1944年12月16日',
      body: '趁冬季大雾令盟军空军停飞之机，德军集结最后两支装甲集团军突袭阿登密林，将美军战线砸出巨大突出部。美军101空降师在巴斯托涅高呼「见鬼去吧」死守待援。',
      eff: '德军孤注一掷发动最后装甲反扑，随后油料枯竭，或将这些最后精锐调往东线守维斯瓦河。',
      choices: [
        C('孤注一掷突袭阿登森林直指安特卫普', '史实 · 烧尽第三帝国最后装甲与油料家底', true, 'buff:germany:守望莱茵:32:8:1.18:0:80|buff:usa:巴斯托涅死守:18:24:1.08:0:140|gold_months:germany:-3', 0.80),
        C('将最后装甲预备队全部东调加固维斯瓦—奥得防线', '架空 · 极大延缓苏军扑向柏林的速度', false, 'buff:germany:奥得铁墙:16:30:1.04:0:180', 0.20),
      ],
    },
    {
      id: 'v39_e44_13_vistula_oder', y: 1945, m: 1, d: 198, maxY: 1948, art: 'berlin', actor: 'ussr', target: 'germany', req: 'v39_e44_12_battle_of_the_bulge',
      title: '维斯瓦—奥得河风暴 · 兵临柏林六十公里', head: '朱可夫与科涅夫两百二十万铁军提前发动雪原总攻，三周狂飙五百公里直抵奥得河', date: '1945年1月12日',
      body: '应丘吉尔紧急求援，红军提前于严冬发起维斯瓦—奥得河攻势。IS-2重型坦克与T-34-85洪流碾碎波兰全境德军防线，一举解放华沙、克拉科夫并渡过奥得河建立桥头堡。',
      eff: '苏军获得终局级装甲突击与推进速度，或先稳固东普鲁士与波美拉尼亚翼侧。',
      choices: [
        C('发起维斯瓦—奥得河雪原大冲锋', '史实 · 一举扫平波兰并兵临柏林城郊', true, 'buff:ussr:奥得风暴:38:16:1.24:0:180|gold_months:germany:-3', 0.86),
        C('先彻底肃清柯尼斯堡与西里西亚工业重镇', '架空 · 拔除侧翼钉子稳妥进军中欧', false, 'buff:ussr:稳清两翼:26:22:1.12:0:200', 0.14),
      ],
    },
    {
      id: 'v39_e44_14_yalta_conference', y: 1945, m: 2, d: 222, maxY: 1948, art: 'peace', actor: 'usa', target: 'ussr', req: 'v39_e44_13_vistula_oder',
      title: '雅尔塔三巨头峰会 · 重划战后欧洲', head: '罗斯福、丘吉尔与斯大林聚首克里米亚，规划德国分区占领与联合国蓝图', date: '1945年2月',
      body: '在胜利曙光已清晰可见之时，同盟国三巨头于黑海畔雅尔塔宫商定终局战略协同、战后德国去军事化方案以及东欧政治安排，奠定随后半个世纪的雅尔塔体系。',
      eff: '美英苏三强巩固终局协同与财政支援，或围绕东欧未来产生提前冷战裂痕。',
      choices: [
        C('签署雅尔塔公报巩固反法西斯最终协同', '史实 · 加速东西两线合围彻底消灭纳粹', true, 'ally:usa:ussr|gold_months:usa:3|gold_months:ussr:3|gold_months:uk:3', 0.82),
        C('美英坚持强硬东欧自由选举方案令同盟生隙', '架空 · 美英加速东进争抢中欧控制区', false, 'buff:usa:竞逐中欧:22:14:1.18:0:180|buff:uk:直扑吕贝克:18:14:1.14:0:180|tension:14', 0.18),
      ],
    },
    {
      id: 'v39_e44_15_remagen_rhine', y: 1945, m: 3, d: 245, maxY: 1948, art: 'normandy', actor: 'usa', target: 'germany', req: 'v39_e44_12_battle_of_the_bulge',
      title: '雷马根奇迹 · 强渡莱茵河', head: '美军第九装甲师奇迹般夺取尚未炸毁的鲁登道夫铁路桥，西线盟军全线跨过莱茵天险', date: '1945年3月7日',
      body: '德军撤退爆破引信失灵，雷马根铁路大桥在浓烟中依然耸立。美军先锋不顾弹雨蜂拥冲过莱茵河，随即南北夹击鲁尔工业区合围莫德尔B集团军群三十余万人。',
      eff: '美英法全线突破莱茵天险、德军鲁尔心脏停摆，或德军成功炸毁全部桥梁拖延一月。',
      choices: [
        C('抢占雷马根大桥并合围鲁尔工业重镇', '史实 · 彻底粉碎西线德军最后有组织抵抗', true, 'buff:usa:跨过莱茵:34:14:1.22:0:180|ic:germany:-4', 0.84),
        C('德军工兵成功爆破全部莱茵河桥拖延渡河', '架空 · 为柏林争取最后数周整补时间', false, 'buff:germany:莱茵阻击:12:24:1.0:0:120', 0.16),
      ],
    },
    {
      id: 'v39_e44_16_seelow_heights_berlin', y: 1945, m: 4, d: 280, maxY: 1948, art: 'berlin', actor: 'ussr', target: 'germany', req: 'v39_e44_13_vistula_oder',
      title: '施劳弗高地与柏林总攻 · 红旗插上国会大厦', head: '一百四十余盏探照灯划破夜空，红军万炮齐鸣强攻第三帝国最后巢穴', date: '1945年4月16日',
      body: '白俄罗斯第一方面军与乌克兰第一方面军两百五十万大军配以六千辆坦克对柏林发起总攻，突破施劳弗高地泥泞防线后在柏林街头展开最后十日决战。',
      eff: '苏军发动欧战终极总攻一举攻克柏林，或围而不攻以重炮彻底摧毁城防降低伤亡。',
      choices: [
        C('两翼铁钳合围强攻柏林国会大厦', '史实 · 红旗升起于国会大厦穹顶宣告纳粹覆灭', true, 'buff:ussr:柏林总攻:40:18:1.20:0:160|gold_months:germany:-5', 0.86),
        C('严密封锁柏林外围静候盟军易北河会师', '架空 · 减少柏林巷战数万伤亡但拉长战局', false, 'buff:ussr:重炮围城:24:26:1.06:0:200', 0.14),
      ],
    },
    {
      id: 'v39_e44_17_elbe_day', y: 1945, m: 4, d: 295, maxY: 1948, art: 'berlin', actor: 'usa', target: 'ussr', req: 'v39_e44_15_remagen_rhine',
      title: '易北河会师 · 托尔高握手', head: '美苏先头部队在萨克森托尔高残桥上热烈拥抱，第三帝国被彻底拦腰截断', date: '1945年4月25日',
      body: '美军第69步兵师与苏军近卫第58师在易北河畔历史性会师，将残存德国国土分割为南北互不相通的两块孤岛，欧洲胜利日已近在咫尺。',
      eff: '美苏共同庆贺欧战大胜、大幅提振全盟国士气，或美军试图抢渡易北河抢占布拉格。',
      choices: [
        C('在易北河托尔高举行历史性会师', '史实 · 共同完成对纳粹帝国的最终合围', true, 'buff:usa:易北会师:22:18:1.12:0:160|buff:ussr:易北会师:22:18:1.12:0:160', 0.84),
        C('巴顿装甲师违令东越边境直扑捷克布拉格', '架空 · 改写中欧占领版图却引爆盟军摩擦', false, 'buff:usa:疾驰布拉格:28:10:1.22:0:140|tension:16', 0.16),
      ],
    },
    {
      id: 'v39_e44_18_spain_sweden_postwar', y: 1945, m: 3, d: 255, maxY: 1948, art: 'peace', actor: 'spain_1944', target: 'uk',
      title: '伊比利亚与北欧中立国的战后转身', head: '马德里与斯德哥尔摩紧急撤回志愿军并开放情报外交渠道，谋求战后融入欧洲', date: '1945年3月',
      body: '面对盟军排山倒海的绝对优势，西班牙、瑞典、瑞士与土耳其等中立国迅速清理亲轴心政策、接纳盟军战俘并转向与美英苏重建贸易与外交关系。',
      eff: '西班牙与北欧中立国改善同盟国关系并稳定贸易财政，或坚守武装中立扩充边防。',
      choices: [
        C('转向同盟国阵营重开大西洋与北海贸易', '史实 · 避免战后遭到严厉孤立与制裁', true, 'pact:spain_1944:uk:6|pact:sweden_1944:uk:6|gold_months:spain_1944:3|gold_months:sweden_1944:3', 0.80),
        C('强化比利牛斯山与阿尔卑斯武装中立堡垒', '架空 · 以高度军事戒备捍卫绝对中立', false, 'buff:spain_1944:武装中立:10:22:1.0:0:220|buff:switzerland_1944:国家堡垒:10:26:1.0:0:220', 0.20),
      ],
    },
    {
      id: 'v39_e44_19_ve_day_potsdam', y: 1945, m: 5, d: 320, maxY: 1949, art: 'berlin', actor: 'uk', target: 'germany', req: 'v39_e44_16_seelow_heights_berlin',
      title: '欧战胜利日 · 波茨坦风云', head: '柏林卡尔斯霍斯特签字受降，伦敦莫斯科巴黎彻夜欢腾，冷战铁幕却已悄然浮现', date: '1945年5月8日',
      body: '历经六年血火洗礼，欧洲战场终于迎来和平钟声。然而波茨坦会议桌上，围绕德国赔偿、波兰边界与巴尔干势力范围的暗战，已悄然开启下一场长达半世纪的冷战。',
      eff: '反法西斯同盟庆贺欧战胜利并转向战后重建，或丘吉尔秘密起草「不可思议行动」备战。',
      choices: [
        C('庆贺欧战胜利启动欧洲战后重建秩序', '史实 · 结束欧陆大战迈入雅尔塔格局', true, 'gold_months:uk:4|gold_months:usa:4|gold_months:ussr:4|tension:-12', 0.82),
        C('英国暗中保留战备警惕中欧力量失衡', '架空 · 提前点燃东西方阵营冷战对峙', false, 'buff:uk:铁幕警觉:18:20:1.06:16:220|tension:18', 0.18),
      ],
    },
    {
      id: 'v39_e44_20_marshall_and_iron_curtain', y: 1946, m: 3, d: 410, maxY: 1950, art: 'airlift', actor: 'usa', target: 'ussr', req: 'v39_e44_19_ve_day_potsdam',
      title: '铁幕演说与欧洲复兴博弈', head: '从什切青到里雅斯特，一道横贯欧洲大陆的铁幕缓缓落下', date: '1946年3月',
      body: '昔日反法西斯盟友迅速因制度与地缘分歧走向全面冷战。美国筹划巨额欧洲复兴计划稳固西欧经济，苏联则加速整编中东欧防务缓冲区。',
      eff: '美英法西欧工业复兴、苏联巩固东欧工业带，两极冷战格局彻底成形。',
      choices: [
        C('推行西欧经济复兴与中东欧安全带对峙', '史实 · 冷战两极体系在欧洲全面定型', true, 'ic:usa:3|ic:uk:3|ic:free_france:3|ic:ussr:4|tension:16', 0.80),
        C('推动全欧中立化缓冲方案缓和紧张局势', '架空 · 尝试维系大国协调延缓冷战分裂', false, 'pact:usa:ussr:6|gold_months:usa:3|gold_months:ussr:3|tension:-10', 0.20),
      ],
    },
  ]),

  // ==================== 12. korean_1950 (20 events) ====================
  ...buildScenarioChain('korean_1950', ART, [
    {
      id: 'v39_kr_01_june25_38th', y: 1950, m: 6, d: 2, maxY: 1954, art: 'korean', actor: 'dprk', target: 'rok',
      title: '越过三八线 · 汉城三日易手', head: '暴雨黎明朝鲜人民军T-34-85装甲纵队突越三八线，三日攻克汉城震动全球', date: '1950年6月25日',
      body: '凌晨四时，朝鲜半岛三八线全线炮火轰鸣。装备百余辆T-34-85坦克的人民军势如破竹击溃缺乏反坦克武器的韩军防线，迅疾南下直指大田与洛东江。',
      eff: '朝鲜人民军全面南下并获开战装甲锐气，或先在三八线边境制造有限摩擦试探美方。',
      choices: [
        C('人民军装甲纵队全线南下直取汉城釜山', '史实 · 朝鲜战争爆发引发大国全面介入', true, 'war:dprk:rok:0|buff:dprk:铁流南下:30:12:1.22:0:120|tension:24', 0.86),
        C('先抢占开城瓮津半岛巩固北方前哨', '架空 · 有限军事行动延缓美军全面出兵', false, 'war:dprk:rok:0|buff:dprk:稳步南进:18:16:1.08:0:150|tension:12', 0.14),
      ],
    },
    {
      id: 'v39_kr_02_un_intervention_7thfleet', y: 1950, m: 6, d: 8, maxY: 1954, art: 'leyte', actor: 'usa_un', target: 'dprk', req: 'v39_kr_01_june25_38th',
      title: '联合国军出兵与第七舰队巡航台海', head: '杜鲁门下令驻日美军驰援半岛，同时派遣第七舰队开进台湾海峡', date: '1950年6月27日',
      body: '华盛顿迅速推动联合国安理会决议组建联合国军，驻日第八集团军火速空运釜山，同时第七舰队闯入台湾海峡强行阻断中国统一进程，激起北京极大警觉。',
      eff: '联合国军参战增援韩国并掌握绝对制海制空权，或美军仅提供海空掩护不派地面部队。',
      choices: [
        C('派遣联合国军全面介入半岛并部署第七舰队', '史实 · 美军迅速稳住釜山防线并重塑东亚局势', true, 'ally:usa_un:rok|war:usa_un:dprk:0|buff:usa_un:海空压制:24:14:1.10:36:200|tension:18', 0.86),
        C('仅以远东空军与海军封锁援助韩国', '架空 · 避免美军地面卷入但釜山防线告急', false, 'ally:usa_un:rok|gold_months:rok:4|buff:usa_un:远东海空:12:12:1.04:32:200', 0.14),
      ],
    },
    {
      id: 'v39_kr_03_pusan_perimeter', y: 1950, m: 8, d: 35, maxY: 1954, art: 'korean', actor: 'usa_un', target: 'dprk', req: 'v39_kr_02_un_intervention_7thfleet',
      title: '洛东江血战 · 釜山防御圈', head: '人民军攻抵洛东江畔却补给线绵长，沃克第八集团军依托内线铁路死守釜山', date: '1950年8月',
      body: '朝鲜人民军将联军压缩至仅占半岛一隅的釜山防御圈，但因制空权丧失与后勤拉伸过度，在洛东江与大邱外围展开长达六周的惨烈消耗战。',
      eff: '联合国军与韩军稳固釜山防线消耗人民军主力，或人民军孤注一掷强渡洛东江。',
      choices: [
        C('死守洛东江防线为侧翼反攻赢得时间', '史实 · 耗干人民军南下最后装甲锐气', true, 'buff:usa_un:釜山坚壁:16:28:1.04:20:160|buff:rok:洛东守土:14:24:1.0:0:160', 0.82),
        C('人民军倾尽最后预备队猛扑大邱与马山', '架空 · 险些将联军赶下朝鲜海峡', false, 'buff:dprk:釜山孤注:28:8:1.14:0:100', 0.18),
      ],
    },
    {
      id: 'v39_kr_04_inchon_landing', y: 1950, m: 9, d: 62, maxY: 1954, art: 'leyte', actor: 'usa_un', target: 'dprk', req: 'v39_kr_03_pusan_perimeter',
      title: '铬铁行动 · 仁川潮汐奇袭', head: '麦克阿瑟力排众议赌五千分之一潮汐窗口，海军陆战队登陆仁川截断人民军后路', date: '1950年9月15日',
      body: '面对高达十米的仁川潮差与泥滩，麦克阿瑟坚持奇袭汉城门户。美军第十军一举攻克月尾岛收复汉城，南线人民军主力瞬间陷入南北夹击。',
      eff: '联合国军实现战役大逆转全线北推，或选择群山稳妥登陆避开险峻潮汐。',
      choices: [
        C('冒潮汐奇险强登仁川截断人民军腰部', '史实 · 朝鲜战场态势瞬间全面反转', true, 'buff:usa_un:仁川奇袭:34:14:1.22:32:150|gold_months:dprk:-3', 0.84),
        C('改在潮差较小的群山港稳妥登陆', '架空 · 战术安全但人民军主力得以从容北撤', false, 'buff:usa_un:稳步两栖:20:18:1.10:24:160', 0.16),
      ],
    },
    {
      id: 'v39_kr_05_pva_cross_yalu', y: 1950, m: 10, d: 88, maxY: 1955, art: 'korean', actor: 'prc', target: 'usa_un', req: 'v39_kr_04_inchon_landing',
      title: '雄赳赳跨过鸭绿江 · 抗美援朝保家卫国', head: '美军无视严正警告越过三八线直扑鸭绿江，彭德怀率中国人民志愿军秘密入朝', date: '1950年10月19日',
      body: '面对唇亡齿寒的严峻危局与东北工业基地安全威胁，北京毅然作出「打得一拳开，免得百拳来」的伟大决策。数十万志愿军精锐昼伏夜行秘密跨过鸭绿江，布下云山天罗地网。',
      eff: '中国与朝鲜结盟对联合国军与韩国开战，获得穿插夜战铁军奇袭优势，或陈兵鸭绿江北岸严阵以待。',
      choices: [
        C('志愿军跨过鸭绿江抗美援朝保家卫国', '史实 · 改写亚洲地缘格局并打出新中国数十年和平', true, 'ally:prc:dprk|war:prc:usa_un:0|war:prc:rok:0|buff:prc:志愿军奇袭:34:24:1.20:0:180|tension:24', 0.88),
        C('仅沿鸭绿江北岸构筑防线并密援朝鲜军械', '架空 · 避开正面交锋却令东北边疆直面美军兵锋', false, 'gold_months:dprk:4|ic:prc:3|buff:prc:鸭绿江戒备:14:26:1.0:0:220', 0.12),
      ],
    },
    {
      id: 'v39_kr_06_unsan_chongchon', y: 1950, m: 11, d: 112, maxY: 1955, art: 'korean', actor: 'prc', target: 'usa_un', req: 'v39_kr_05_pva_cross_yalu',
      title: '第二次战役 · 清川江大穿插与三所里飞兵', head: '三十八军十四小时强行军七十二公里抢占三所里，打出「万岁军」威名', date: '1950年11月25日',
      body: '面对麦克阿瑟「圣诞节前回家」总攻势，彭德怀采取诱敌深入再全线反包围战法。志愿军第38军奇迹般抢占三所里与龙源里，将美军机械化纵队死死堵在松骨峰火海之中。',
      eff: '志愿军获得极高穿插机动与攻坚爆发并重创联军补给，或稳打稳扎正面逐山清扫。',
      choices: [
        C('全军纵深穿插三所里打垮美军圣诞攻势', '史实 · 联合国军遭遇美军史上最长撤退', true, 'buff:prc:万岁军穿插:36:20:1.26:0:160|gold_months:usa_un:-3', 0.86),
        C('在清川江北岸正面层层阻击消耗联军', '架空 · 战损略降但未获大规模围歼战果', false, 'buff:prc:清川阻击:20:28:1.06:0:180', 0.14),
      ],
    },
    {
      id: 'v39_kr_07_chosin_reservoir', y: 1950, m: 11, d: 122, maxY: 1955, art: 'moscow', actor: 'prc', target: 'usa_un', req: 'v39_kr_05_pva_cross_yalu',
      title: '长津湖冰雕连 · 零下四十度的钢铁意志', head: '志愿军九兵团顶着百年不遇极寒奇袭长津湖，全歼北极熊团并将美军逐出东线', date: '1950年11月27日',
      body: '盖马高原暴雪肆虐、气温骤降至零下四十度。身着单薄棉衣的志愿军第九兵团以血肉之躯死死咬住装备最精良的美陆战一师与步七师，将其彻底赶下兴南港海面。',
      eff: '志愿军极大震慑东线联军并重获咸镜道，或等待苏联防寒冬装齐备后再入东线。',
      choices: [
        C('九兵团冒极寒强袭长津湖收复东线全境', '史实 · 彻底粉碎联军东西钳形攻势', true, 'buff:prc:长津铁魂:30:28:1.12:0:180|gold_months:usa_un:-2.5', 0.84),
        C('先在江界配齐厚棉冬装再发动东线反击', '架空 · 大幅减少非战斗冻伤但延迟半月', false, 'buff:prc:齐装寒战:24:24:1.14:0:200', 0.16),
      ],
    },
    {
      id: 'v39_kr_08_mig_alley_ussr', y: 1950, m: 11, d: 130, maxY: 1955, art: 'hurricane', actor: 'ussr', target: 'usa_un', req: 'v39_kr_05_pva_cross_yalu',
      title: '米格走廊 · 喷气时代空战黎明', head: '苏联秘密派遣米格-15航空师掩护鸭绿江大桥，年轻的中国空军迅速在实战中腾飞', date: '1950年11月',
      body: '面对美军B-29超级堡垒与F-86佩刀战机，苏联红军航空兵与刚组建的中国人民志愿军空军在清川江至鸭绿江上空开辟著名的「米格走廊」，迫使美军昼间战略轰炸退避三舍。',
      eff: '中国获苏联装备军援与防空工业加成、苏联提升高空制空经验，或苏联严守隐蔽仅售装备。',
      choices: [
        C('派遣米格-15机群掩护后勤并大规模援华装备', '史实 · 中苏空军在米格走廊打出惊人战绩', true, 'ic:prc:4|gold_months:prc:3.5|buff:prc:米格走廊:18:22:1.06:0:240|buff:ussr:喷气空战:16:14:1.08:0:220', 0.84),
        C('仅秘密移交米格战机与喀秋莎由中方自行训练', '架空 · 规避苏美直接空战摩擦', false, 'ic:prc:3|gold_months:prc:3', 0.16),
      ],
    },
    {
      id: 'v39_kr_09_japan_procurement_boom', y: 1950, m: 12, d: 145, maxY: 1956, art: 'peace', actor: 'japan_sc', target: null, req: 'v39_kr_02_un_intervention_7thfleet',
      title: '朝鲜特需景气 · 日本工业全面复苏', head: '美军海量军车修缮、钢铁与军需订单涌向列岛，日本战后经济一举腾飞', date: '1950年12月',
      body: '作为联合国军最核心的近海后勤修理与兵站基地，日本钢铁、造船、汽车与纺织业承接了数十亿美元的特需订单，战后萧条一扫而空。',
      eff: '日本工业产能与外汇财政大幅跃升，同时协助美军后勤，或保持温和民用重建节奏。',
      choices: [
        C('全面承接特需订单重振重化与造船工业', '史实 · 奠定日本战后经济奇迹起跳板', true, 'ic:japan_sc:5|gold_months:japan_sc:5|ally:japan_sc:usa_un', 0.82),
        C('优先聚焦轻工业与战后民生基础设施建设', '架空 · 财政稳步改善且避免卷入地区对抗', false, 'ic:japan_sc:3|gold_months:japan_sc:3.5', 0.18),
      ],
    },
    {
      id: 'v39_kr_10_third_offensive_seoul', y: 1951, m: 1, d: 165, maxY: 1955, art: 'korean', actor: 'prc', target: 'rok', req: 'v39_kr_06_unsan_chongchon',
      title: '第三次战役 · 元旦突破三八线克复汉城', head: '中朝联军趁元旦夜雪强渡临津江，一举攻占汉城将战线推至三七线', date: '1951年1月4日',
      body: '志愿军打破联军借休战喘息企图，冒着暴雪强渡冰封临津江再度解放汉城。然而此时战线拉长、美军「磁性战术」与航空封锁令补给承受极限压力。',
      eff: '中朝联军威震全球攻入三七线，或就在三八线高地转入有利防御休整。',
      choices: [
        C('元旦突破三八线一举光复汉城', '史实 · 极大震撼西方世界却拉长后勤线', true, 'buff:prc:元旦破线:26:16:1.14:0:140|buff:dprk:重夺汉城:22:14:1.12:0:140', 0.78),
        C('在三八线以北险峻山地主动转入休整反击', '架空 · 缩短补给线避开美军优势火力消耗', false, 'buff:prc:临津铁壁:16:30:1.04:0:200', 0.22),
      ],
    },
    {
      id: 'v39_kr_11_ridgway_magnetic_tactics', y: 1951, m: 2, d: 195, maxY: 1955, art: 'korean', actor: 'usa_un', target: 'prc', req: 'v39_kr_10_third_offensive_seoul',
      title: '李奇微磁性战术 · 砥平里与汉江南岸阻击', head: '美军换帅后重整陆空协同反推，志愿军于汉江两岸血战五十昼夜', date: '1951年2月',
      body: '李奇微敏锐捕捉志愿军「礼拜攻势」补给周期，以重炮坦克稳步推进的杀手行动反攻北上。志愿军以顽强运动防御在汉江南岸与横城予以沉重还击。',
      eff: '联合国军恢复火力推进效率，朝鲜战局逐步转入三八线拉锯阵地战。',
      choices: [
        C('实施稳扎稳打的陆空重炮磁性推进', '史实 · 扭转联军颓势将战线推回三八线附近', true, 'buff:usa_un:磁性火力:26:22:1.08:20:180', 0.80),
        C('联合韩军全速突击企图再次直冲平壤', '架空 · 兵力拉散易再度落入志愿军穿插陷阱', false, 'buff:usa_un:冒险北进:30:8:1.18:16:120', 0.20),
      ],
    },
    {
      id: 'v39_kr_12_macarthur_relieved', y: 1951, m: 4, d: 235, maxY: 1955, art: 'peace', actor: 'usa_un', target: 'prc', req: 'v39_kr_11_ridgway_magnetic_tactics',
      title: '解职麦克阿瑟 · 坚守有限战争红线', head: '白宫拒绝将战火扩大至中国本土与核升级，杜鲁门深夜宣布解除五星上将职务', date: '1951年4月11日',
      body: '麦克阿瑟公开主张轰炸中国东北工业区甚至动用核武器，引发华盛顿与北约欧洲盟友极大恐慌。杜鲁门果断维护文官统军原则将其免职，避免引爆第三次世界大战。',
      eff: '世界紧张度回落、战局锁定半岛有限冲突，或鹰派强硬升级令全面大战一触即发。',
      choices: [
        C('解除麦克阿瑟职务坚持有限战争战略', '史实 · 防止核大战爆发并开启和谈契机', true, 'tension:-14|buff:usa_un:稳健指挥:16:22:1.04:16:200', 0.84),
        C('纵容战区扩大空袭东北交通枢纽', '架空 · 刺激苏联全力介入东亚紧张骤升', false, 'tension:25|ally:ussr:prc|buff:prc:全国总动员:28:26:1.12:0:220', 0.16),
      ],
    },
    {
      id: 'v39_kr_13_vietminh_border_campaign', y: 1950, m: 10, d: 100, maxY: 1955, art: 'hundred', actor: 'vietminh_1950', target: 'french_ic_1950',
      title: '边界战役 · 越北解放区打通中越通道', head: '武元甲在军事顾问团协助下连克高平东溪，法军四号公路精锐全军覆没', date: '1950年10月',
      body: '在朝鲜战事吸引西方全部目光之际，越南独立同盟军发起边界战役，彻底扫清中越边境法军据点，法属印度支那殖民防线开始全面动摇。',
      eff: '越盟攻势锐气与补给大幅增强对法宣战，或法军收缩红河三角洲构筑德拉特尔防线。',
      choices: [
        C('发起边界战役打通北方国际补给线', '史实 · 扭转印支战场攻守态势', true, 'war:vietminh_1950:french_ic_1950:0|buff:vietminh_1950:越北铁军:24:18:1.12:0:220|gold_months:vietminh_1950:3', 0.82),
        C('维持越北游击保存有生力量', '架空 · 消耗法军殖民财政延缓决战', false, 'buff:vietminh_1950:密林游击:14:24:1.06:0:240', 0.18),
      ],
    },
    {
      id: 'v39_kr_14_fifth_offensive_stabilize', y: 1951, m: 5, d: 265, maxY: 1956, art: 'korean', actor: 'prc', target: 'usa_un', req: 'v39_kr_11_ridgway_magnetic_tactics',
      title: '铁原阻击战 · 战线定格三八线', head: '第六十三军血肉之躯死顶美军四个机械化师十二昼夜，奠定持久阵地战格局', date: '1951年5月',
      body: '第五次战役转入转移阶段，联军集中优势装甲重炮猛扑铁原战略枢纽。志愿军第63军化整为零、寸土血战，硬生生将美军铁流钉死在三八线沿线，迫使华盛顿走上谈判桌。',
      eff: '志愿军阵地防御与坑道战术成熟成型，朝鲜战事进入边打边谈新阶段。',
      choices: [
        C('死守铁原并全线构筑纵深防御坑道', '史实 · 以钢铁防线迫使美国开启停战谈判', true, 'buff:prc:铁原长城:18:36:1.0:0:260|buff:dprk:三八防线:12:28:1.0:0:240', 0.84),
        C('主动退回平壤—元山蜂腰部缩短战线', '架空 · 后勤更短但失去大片缓冲地带', false, 'buff:prc:蜂腰铁壁:14:32:1.04:0:240', 0.16),
      ],
    },
    {
      id: 'v39_kr_15_kaesong_panmunjom_talks', y: 1951, m: 7, d: 300, maxY: 1956, art: 'peace', actor: 'prc', target: 'usa_un', req: 'v39_kr_14_fifth_offensive_stabilize',
      title: '开城与板门店谈判 · 边打边谈', head: '双方代表团齐聚三八线来凤庄，谈判桌上的唇枪舌剑与前沿山头的炮火交织', date: '1951年7月10日',
      body: '经历五次大战役后，交战双方均意识到无法在短期内彻底吞并半岛，遂于开城与板门店展开长达两年的停战马拉松，每一寸军事分界线都需在战场上反复博弈。',
      eff: '缓和全面升级风险并给各国工业重建赢得宝贵空间，或强硬施压扩大前线攻势。',
      choices: [
        C('开启板门店停战谈判坚持边打边谈', '史实 · 逐步锁定三八线战略均势', true, 'tension:-10|ic:prc:3|gold_months:prc:3|gold_months:usa_un:3', 0.82),
        C('拒绝妥协发动新一轮秋季全线突击', '架空 · 以更高战损换取谈判桌主动权', false, 'buff:prc:秋季强攻:24:14:1.10:0:160|tension:10', 0.18),
      ],
    },
    {
      id: 'v39_kr_16_shangganling_1952', y: 1952, m: 10, d: 420, maxY: 1957, art: 'korean', actor: 'prc', target: 'usa_un', req: 'v39_kr_15_kaesong_panmunjom_talks',
      title: '上甘岭血战 · 坑道钢铁奇迹', head: '四十三昼夜倾泻近两百万发炮弹削低山头两米，黄继光邱少云英烈名垂青史', date: '1952年10月14日',
      body: '范弗里特为在谈判桌上施压，对面积不足四平方公里的上甘岭597.9与537.7高地发起倾泻弹药量的「摊牌行动」。志愿军十五军与十二军依托地下坑道反复争夺，粉碎美军全部进攻。',
      eff: '志愿军阵地防守达到巅峰、极大动摇美军继续耗战意志，或联军集中装甲转攻西线。',
      choices: [
        C('依托地下坑道死守上甘岭粉碎摊牌行动', '史实 · 彻底打掉联军营以上规模进攻企图', true, 'buff:prc:上甘岭精神:24:40:1.04:0:260|gold_months:usa_un:-3', 0.86),
        C('以弹性撤离诱敌入伏再施喀秋莎覆盖', '架空 · 减少前沿固守伤亡改行炮兵歼敌', false, 'buff:prc:炮群覆盖:28:24:1.06:0:220', 0.14),
      ],
    },
    {
      id: 'v39_kr_17_prc_first_five_year', y: 1953, m: 1, d: 465, maxY: 1958, art: 'peace', actor: 'prc', target: 'ussr', req: 'v39_kr_08_mig_alley_ussr',
      title: '156项重点工程 · 新中国工业化起航', head: '鞍钢无缝钢管厂、长春一汽破土动工，苏联全套重工业体系援华落地', date: '1953年1月',
      body: '凭借抗美援朝赢得的崇高战略信誉与和平屏障，新中国正式启动第一个五年计划，苏联156项核心工业项目全面铺开，中国迈出从农业国向工业大国的决定性一步。',
      eff: '中国重工业产能与国库显著跃升、中苏经贸协同紧密，或优先投入海空现代化军备。',
      choices: [
        C('全面推进一五计划156项重工业工程', '史实 · 奠定中国现代工业与国防自主根基', true, 'ic:prc:6|gold_months:prc:4|ally:prc:ussr', 0.84),
        C('将资金重点倾斜至海军潜艇与喷气航空工业', '架空 · 提前形成远海与台海立体投送力', false, 'ic:prc:3|buff:prc:海空跃升:18:16:1.08:22:260', 0.16),
      ],
    },
    {
      id: 'v39_kr_18_jincheng_offensive', y: 1953, m: 7, d: 520, maxY: 1958, art: 'korean', actor: 'prc', target: 'rok', req: 'v39_kr_16_shangganling_1952',
      title: '金城战役 · 促签停战的最后一记重拳', head: '千门大炮一小时倾泻两千吨钢铁，志愿军二十军团击溃韩军四个师拓展百余平方公里', date: '1953年7月13日',
      body: '面对李承晚蓄意破坏停战协议的挑衅，志愿军集中炮火发起朝鲜战争最后一场大规模攻坚战——金城战役，一举拉直金城以南战线，迫使美韩乖乖坐回签字桌。',
      eff: '志愿军以凌厉重炮攻坚威慑全线并重创韩军，或直接签署停战减少最后伤亡。',
      choices: [
        C('发动金城重炮总攻以打促签', '史实 · 迫使美韩保证履行停战协议', true, 'buff:prc:金城重炮:32:18:1.12:0:140|gold_months:rok:-3', 0.84),
        C('克制军事报复专心催促板门店直接签字', '架空 · 减少终战前夕官兵牺牲', false, 'gold_months:prc:2.5|tension:-8', 0.16),
      ],
    },
    {
      id: 'v39_kr_19_panmunjom_armistice', y: 1953, m: 7, d: 538, maxY: 1958, art: 'peace', actor: 'prc', target: 'usa_un', req: 'v39_kr_18_jincheng_offensive',
      title: '板门店签字 · 朝鲜停战协定生效', head: '历经三年零一个月的血火鏖战，三八线枪声终于沉寂，东方大国挺直脊梁', date: '1953年7月27日',
      body: '中朝代表与联合国军代表在板门店签署《朝鲜停战协定》，沿军事分界线设立非军事区。这是近代以来中国军队首次在境外与世界头号强权打成战略平手，极大重塑了东亚百年格局。',
      eff: '交战各方签署停战协定休养生息、东亚局势缓和，或拒绝签字继续争夺半岛统一。',
      choices: [
        C('签署朝鲜停战协定赢得数十年和平建设期', '史实 · 三八线恢复和平，各国转入经济腾飞', true, 'peace:prc:usa_un|peace:prc:rok|peace:dprk:usa_un|peace:dprk:rok|tension:-20|gold_months:prc:4|gold_months:usa_un:3', 0.86),
        C('拒绝停战协定继续在半岛展开长期消耗', '架空 · 战火延宕至五十年代中期', false, 'buff:prc:持久决胜:20:20:1.06:0:220|tension:14', 0.14),
      ],
    },
    {
      id: 'v39_kr_20_dien_bien_phu_1954', y: 1954, m: 5, d: 600, maxY: 1959, art: 'hundred', actor: 'vietminh_1950', target: 'french_ic_1950', req: 'v39_kr_13_vietminh_border_campaign',
      title: '奠边府大捷 · 法属印支终结', head: '越盟人力推重炮上群山俯射盆地要塞，法军空降精锐全军覆没日内瓦和会定局', date: '1954年5月7日',
      body: '朝鲜停战后大量重炮弹药源源南运，武元甲依托群山隐蔽炮阵将法军精心打造的奠边府「刺猬要塞」轰成废墟，法国近百年印支殖民统治就此画上句号。',
      eff: '越盟攻城炮兵威势飙升彻底动摇法属印支，或法军及时空运撤离保存主力。',
      choices: [
        C('群山重炮合围攻克奠边府盆地要塞', '史实 · 终结法属印度支那殖民时代', true, 'buff:vietminh_1950:奠边府重炮:32:18:1.12:0:200|gold_months:french_ic_1950:-4', 0.84),
        C('法军放弃盆地孤堡退守河内海防三角洲', '架空 · 延缓印支殖民防线崩溃', false, 'buff:french_ic_1950:红河坚壁:14:24:1.0:14:200', 0.16),
      ],
    },
  ]),

  // ==================== 13. modern_2025 (20 events) ====================
  ...buildScenarioChain('modern_2025', ART, [
    {
      id: 'v39_m25_01_ai_semiconductor_race', y: 2025, m: 2, d: 12, maxY: 2032, art: 'nato', actor: 'usa', target: 'china',
      title: '算力与芯片世纪竞速', head: '全球万亿级AI数据中心与先进制程晶圆厂竞赛白热化，科技供应链深度重构', date: '2025年2月',
      body: '大模型算力集群与2纳米光刻生态成为21世纪国运核心。美欧日韩强化高端芯片联盟，中国则全力突破国产算力架构与自主光刻全产业链，世界迈入双核科技竞争时代。',
      eff: '中美双强均大幅提升工业科技实力但战略摩擦升温，或推动科技标准务实对话。',
      choices: [
        C('全面投入自主算力与先进制程产业竞速', '史实 · 全球科技投入井喷且阵营竞争加剧', true, 'ic:usa:5|ic:china:5|gold_months:usa:-1.5|gold_months:china:-1.5|tension:10', 0.78),
        C('建立双边经贸与AI安全护栏缓和科技脱钩', '架空 · 降低全球供应链摩擦促进经贸共赢', false, 'pact:usa:china:5|gold_months:usa:3|gold_months:china:3|tension:-8', 0.22),
      ],
    },
    {
      id: 'v39_m25_02_eastern_europe_attrition', y: 2025, m: 3, d: 28, maxY: 2032, art: 'kursk', actor: 'russia', target: 'ukraine',
      title: '东欧无人机蜂群与纵深防线拉锯', head: 'FPV无人机、电子战与滑翔制导炸弹彻底改写现代陆战形态，顿巴斯战线寸土相争', date: '2025年3月',
      body: '廉价穿越机与卫星侦察令传统大规模装甲集群暴露无遗，俄乌双方围绕东欧漫长防线展开激烈电子对抗与军工产能持久战，欧洲安全架构承受空前考验。',
      eff: '俄乌现代无人机与纵深战力同步演化，或促成东欧停火谈判冻结接触线。',
      choices: [
        C('量产无人蜂群与远程精确火力维持高强度拉锯', '史实 · 现代陆战全面进入无人信息化时代', true, 'buff:russia:无人炮群:20:18:1.06:0:220|buff:ukraine:蜂群韧性:18:24:1.06:0:220|ic:russia:2|tension:10', 0.76),
        C('在多方斡旋下达成东欧临时停火协议', '架空 · 冻结接触线缓和欧洲安全危机', false, 'peace:russia:ukraine|pact:russia:ukraine:4|tension:-14', 0.24),
      ],
    },
    {
      id: 'v39_m25_03_eu_strategic_autonomy', y: 2025, m: 5, d: 52, maxY: 2033, art: 'nato', actor: 'eu', target: 'poland',
      title: '欧洲防务自主基金 · 八千亿再武装计划', head: '布鲁塞尔通过联合防务采购与东翼威慑计划，欧盟军工产能全面重启', date: '2025年5月',
      body: '面对跨大西洋安全承诺的不确定性与东翼高压，欧盟协同波兰及北欧重振炮弹、防空反导与卫星通信产线，力图从单纯经济巨人转型为战略自主一极。',
      eff: '欧盟与波兰工业军备全面增强并巩固防务协同，或继续倚重贸易与绿色基建投资。',
      choices: [
        C('启动联合防务自主计划全面扩建欧洲军工', '史实 · 欧洲加速迈向防务一体化', true, 'ally:eu:poland|ic:eu:5|ic:poland:3|buff:eu:欧陆联合防务:18:22:1.06:14:240|gold_months:eu:-2', 0.78),
        C('维持低军费支出优先重振欧元区制造竞争力', '架空 · 财政充裕但安全仍高度依赖外部', false, 'gold_months:eu:4.5|ic:eu:3', 0.22),
      ],
    },
    {
      id: 'v39_m25_04_middle_east_redsea', y: 2025, m: 6, d: 74, maxY: 2033, art: 'alamein', actor: 'israel', target: 'iran',
      title: '红海航道博弈与中东防空对峙', head: '曼德海峡商船绕行好望角抬升全球海运成本，中东多国展开远程导弹与反导较量', date: '2025年6月',
      body: '中东安全格局持续紧绷，红海—苏伊士运河咽喉承受持续袭扰，以色列与伊朗围绕导弹威慑与地区代理人展开高危试探，沙特与埃及则力推地区局势降温。',
      eff: '中东防空导弹战备升级且苏伊士贸易承压，或海湾阿拉伯国家促成全面外交缓和。',
      choices: [
        C('强化多层反导威慑与高强度前沿戒备', '史实 · 中东维持高烈度威慑平衡', true, 'buff:israel:铁穹多层盾:22:26:1.08:12:220|buff:iran:非对称导弹网:20:20:1.04:14:220|gold_months:egypt_2025:-1.5|tension:12', 0.74),
        C('沙特埃及居中斡旋达成中东航道安全共识', '架空 · 恢复红海苏伊士商道繁荣', false, 'pact:saudi:iran:5|gold_months:egypt_2025:3.5|gold_months:saudi:3|tension:-10', 0.26),
      ],
    },
    {
      id: 'v39_m25_05_china_bluewater_carrier', y: 2025, m: 9, d: 108, maxY: 2034, art: 'leyte', actor: 'china', target: null, req: 'v39_m25_01_ai_semiconductor_race',
      title: '电磁弹射航母编队 · 远洋护航新纪元', head: '新一代平直甲板电磁弹射航母配属隐身舰载机与万吨大驱，西太海权格局剧变', date: '2025年9月',
      body: '随着电磁弹射超级航母成军与双航母远海协同演训常态化，中国海军正式具备全天候远洋制海、护航能源通道与区域拒止综合战力，全球海洋力量迈入多极时代。',
      eff: '中国远洋海军与工业投送力大幅跃升，或优先扩充商业远洋船队与深水港网络。',
      choices: [
        C('加快电磁弹射航母编队与隐身舰载机成军', '史实 · 蓝水海军体系实现跨越式突破', true, 'buff:china:蓝水电磁舰队:22:18:1.10:36:280|ic:china:3|gold_months:china:-1.5', 0.80),
        C('重点扩张全球集装箱海运与绿色新能源出口', '架空 · 外汇财力与全球贸易影响力登顶', false, 'gold_months:china:5|ic:china:4', 0.20),
      ],
    },
    {
      id: 'v39_m25_06_india_manufacturing_surge', y: 2025, m: 11, d: 135, maxY: 2034, art: 'peace', actor: 'india', target: 'pakistan',
      title: '印度洋门户 · 制造强国与双航母雄心', head: '次大陆人口红利叠加全球产业转移，新德里加速扩建电子制造走廊与印度洋舰队', date: '2025年11月',
      body: '依托十四亿人口庞大内需与东西方左右逢源的多向结盟外交，印度承接大批消费电子与化工制造投资，同时稳步打造覆盖印度洋航道的双航母海上力量。',
      eff: '印度工业产能、国库与印度洋制海力全面跃升，或优先强化喜马拉雅与克什米尔陆防。',
      choices: [
        C('推进印度制造与印度洋双航母海军战略', '史实 · 次大陆综合国力加速攀升', true, 'ic:india:5|gold_months:india:3.5|buff:india:印度洋雄心:16:16:1.06:24:240', 0.78),
        C('重兵加强西北边境山地师与远程火箭炮威慑', '架空 · 压制南亚陆地对手却放缓工业节奏', false, 'buff:india:山地重旅:22:22:1.06:0:220|tension:8', 0.22),
      ],
    },
    {
      id: 'v39_m25_07_aukus_indo_pacific', y: 2026, m: 3, d: 185, maxY: 2035, art: 'leyte', actor: 'usa', target: 'australia', req: 'v39_m25_05_china_bluewater_carrier',
      title: '美英澳核潜艇协同 · 印太岛链强化', head: '珀斯深水海军基地迎来弗吉尼亚级核潜艇轮驻，美澳日菲联合海空演训加密', date: '2026年3月',
      body: '面对西太平洋海军力量天平变化，美英澳推进核动力攻击潜艇与高超音速导弹联合研发，同时拉拢日本、韩国强化第一二岛链综合反潜防空网络。',
      eff: '美英澳同盟深化、三国海空协同大幅增强，或澳大利亚兼顾对华铁矿能源贸易缓和姿态。',
      choices: [
        C('全面落实核潜艇与印太联合威慑网络', '史实 · 美英澳日构建严密海洋防务体系', true, 'ally:usa:australia|ally:usa:uk|buff:usa:印太联合网:18:16:1.08:28:260|buff:australia:南太潜艇盾:14:18:1.06:26:260|tension:10', 0.76),
        C('保持战略平衡深化亚太自由贸易合作', '架空 · 澳洲与日韩收获丰厚经贸红利', false, 'gold_months:australia:4|gold_months:japan:3|tension:-8', 0.24),
      ],
    },
    {
      id: 'v39_m25_08_japan_skorea_defense_tech', y: 2026, m: 6, d: 220, maxY: 2035, art: 'hurricane', actor: 'japan', target: 'south_korea', req: 'v39_m25_07_aukus_indo_pacific',
      title: '东亚高端军工崛起 · 航母化改造与K-防务出口', head: '日本出云级搭载F-35B隐身战机，韩国K2坦克与K9自行火炮热销全球多国', date: '2026年6月',
      body: '东北亚两大发达工业国大幅提升防务研发投入：东京完成轻型航母与远程防区外导弹部署，首尔凭借高性价比装甲、宙斯盾驱逐舰与战斗机跻身世界军贸前列。',
      eff: '日韩军工产能与海空精锐度双双跃升，或因历史领土争端再度爆发经贸冷战。',
      choices: [
        C('推进日韩高端军工互补与海空联防协作', '史实 · 东北亚海空技术密度冠绝全球', true, 'pact:japan:south_korea:6|ic:japan:3|ic:south_korea:3|buff:japan:海空精锐:18:18:1.08:28:240|buff:south_korea:K防务重甲:20:20:1.08:16:240', 0.76),
        C('聚焦本国半导体与造船主业规避地缘卷入', '架空 · 工业现金流更加充沛', false, 'gold_months:japan:4|gold_months:south_korea:4', 0.24),
      ],
    },
    {
      id: 'v39_m25_09_brics_global_south', y: 2026, m: 9, d: 260, maxY: 2036, art: 'peace', actor: 'brazil', target: 'south_africa',
      title: '大金砖扩员 · 全球南方本币结算潮', head: '巴西、南非、埃及、沙特、印尼共推跨境本币结算与矿产粮食协作网络', date: '2026年9月',
      body: '全球南方新兴经济体加速整合能源、锂矿、大豆与制造市场。巴西与南非牵头扩大新开发银行放贷规模，印尼与埃及借机吸引跨国基建资本落地。',
      eff: '巴西、南非、印尼与沙特财政贸易共同提振，或拉美非洲各国转向单边关税保护。',
      choices: [
        C('深化大金砖本币贸易与全球南方基建互联', '史实 · 多极世界金融与经贸韧性大增', true, 'pact:brazil:south_africa:6|gold_months:brazil:3.5|gold_months:south_africa:3.5|gold_months:indonesia:3.5|ic:indonesia:3', 0.80),
        C('各国优先实施本土资源国有化与高关税壁垒', '架空 · 短期增收但延缓外资技术流入', false, 'gold_months:brazil:4|gold_months:south_africa:3', 0.20),
      ],
    },
    {
      id: 'v39_m25_10_arctic_northern_sea_route', y: 2027, m: 2, d: 310, maxY: 2036, art: 'moscow', actor: 'russia', target: 'canada',
      title: '北极冰道破冰 · 核动力破冰船竞逐极地航线', head: '随着北极夏冰消融，北方海航道缩短欧亚航程三分之一，俄加美展开极地博弈', date: '2027年2月',
      body: '俄罗斯依托全球唯一核动力破冰船队力推北极油气与欧亚捷径航道，加拿大与美国则紧急更新极地预警雷达与北极巡逻舰队，冰雪北疆成为新世纪地缘前线。',
      eff: '俄罗斯与加拿大极地海运和寒冷作战能力大增，或国际签署北极航道共管公约。',
      choices: [
        C('扩建核动力破冰船队与北极沿岸防空基地', '史实 · 极地资源与新航道战略价值凸显', true, 'gold_months:russia:3.5|buff:russia:极地铁甲:16:22:1.06:18:240|buff:canada:北美极盾:14:22:1.04:18:240|tension:8', 0.76),
        C('推动北极理事会商业通航互惠公约', '架空 · 欧亚北美共享低成本极地航运红利', false, 'pact:russia:canada:5|gold_months:russia:3|gold_months:canada:3|tension:-8', 0.24),
      ],
    },
    {
      id: 'v39_m25_11_turkey_middle_corridor', y: 2027, m: 5, d: 345, maxY: 2036, art: 'peace', actor: 'turkey', target: 'eu',
      title: '欧亚中间走廊 · 安卡拉多边平衡外交', head: '土耳其凭借黑海海峡与高性价比无人机军工，在欧俄中东三方间左右逢源', date: '2027年5月',
      body: '博斯普鲁斯海峡与里海中间走廊成为连接欧亚的新动脉。土耳其国产隐身战机、无人机航母与跨洲铁路齐头并进，确立区域枢纽强国地位。',
      eff: '土耳其工业军工与外交筹码跃升，或因东地中海油气争端与欧盟紧张加剧。',
      choices: [
        C('依托中间走廊与国产无人机产业做强区域枢纽', '史实 · 安卡拉成为欧亚非关键平衡支点', true, 'ic:turkey:4|gold_months:turkey:3.5|buff:turkey:突厥苍穹:20:16:1.08:16:240', 0.78),
        C('高调宣示东地中海海洋专属区施压欧陆', '架空 · 强化海军威慑但招致欧盟经贸反制', false, 'buff:turkey:蓝海家园:14:16:1.06:24:220|tension:10', 0.22),
      ],
    },
    {
      id: 'v39_m25_12_asean_supply_chain', y: 2027, m: 8, d: 380, maxY: 2036, art: 'peace', actor: 'vietnam', target: 'indonesia',
      title: '东南亚制造黄金十年 · 镍矿电动车与电子走廊', head: '越南电子组装与印尼新能源电池产业链爆发，东盟跃居全球第四大经济引擎', date: '2027年8月',
      body: '在中美欧跨国资本多元化布局浪潮下，越南承接大批芯片封测与消费电子集群，印尼依托全球第一镍矿储量建成完整动力电池生态，东南亚国力蒸蒸日上。',
      eff: '越南与印尼工业产能和国库双双跃升并深化海事贸易合作，或卷入南海摩擦。',
      choices: [
        C('深化东盟产业链协作与新能源深水港建设', '史实 · 东南亚成为全球增长最快热土', true, 'pact:vietnam:indonesia:6|ic:vietnam:4|ic:indonesia:4|gold_months:vietnam:3.5|gold_months:indonesia:3.5', 0.82),
        C('优先扩充南海近岸巡逻舰队与反舰导弹营', '架空 · 强化海疆防务但放慢基建节奏', false, 'buff:vietnam:海疆盾牌:14:22:1.04:18:240|buff:indonesia:群岛铁壁:14:20:1.04:20:240', 0.18),
      ],
    },
    {
      id: 'v39_m25_13_saudi_vision_2030', y: 2027, m: 11, d: 415, maxY: 2037, art: 'peace', actor: 'saudi', target: 'egypt_2025',
      title: '2030愿景转型 · 海湾主权资本与红海新城', head: '利雅得以万亿主权基金押注AI超算、光伏绿氢与旅游港口，摆脱单一石油依赖', date: '2027年11月',
      body: '沙特与海湾国家挥舞庞大主权财富基金，在红海沿岸兴建超大型智慧港口与数据中心，并携手埃及打通阿拉伯半岛与北非的能源金融走廊。',
      eff: '沙特与埃及工业多元化与财政实力双双攀升，或重回高油价减产博弈策略。',
      choices: [
        C('全力推进2030愿景多元工业与红海资本合作', '史实 · 中东核心产油国实现科技财政双转型', true, 'ally:saudi:egypt_2025|ic:saudi:4|ic:egypt_2025:3|gold_months:saudi:4', 0.80),
        C('联合产油国大幅减产维持国际油价高位', '架空 · 短期石油美元暴涨但冲击全球通胀', false, 'gold_months:saudi:6|tension:8', 0.20),
      ],
    },
    {
      id: 'v39_m25_14_nigeria_africa_renaissance', y: 2028, m: 3, d: 460, maxY: 2037, art: 'peace', actor: 'nigeria', target: 'south_africa',
      title: '非洲大陆自贸区 · 西非人口工业觉醒', head: '拉各斯深水港与大型炼油化工投产，尼日利亚与南非双核引领非洲制造业起飞', date: '2028年3月',
      body: '拥有两亿多年轻人口的尼日利亚打通大型炼油与西非铁路电网，配合非洲大陆自由贸易区落地，与南非共同撬动非洲大陆前所未有的工业化与城市化浪潮。',
      eff: '尼日利亚与南非产能与贸易国库大幅成长，或受萨赫勒安全危机拖累军费激增。',
      choices: [
        C('全面启动非洲自贸区基建与能源精炼中心', '史实 · 非洲成为21世纪新增长极', true, 'pact:nigeria:south_africa:6|ic:nigeria:4|gold_months:nigeria:4|ic:south_africa:3', 0.80),
        C('组建西非联合反恐快速反应军团稳固内陆', '架空 · 强化区域维和威慑与陆军战力', false, 'buff:nigeria:西非雄狮:20:18:1.10:0:240', 0.20),
      ],
    },
    {
      id: 'v39_m25_15_americas_nearshoring', y: 2028, m: 6, d: 495, maxY: 2037, art: 'peace', actor: 'mexico_2025', target: 'usa',
      title: '美洲近岸制造与南锥锂三角', head: '墨西哥北部汽车与机电园区井喷，阿根廷与巴西开发锂矿与深水油田提振拉美', date: '2028年6月',
      body: '北美供应链重构令墨西哥跃升美国第一大贸易伙伴，而南美洲阿根廷依托页岩油气与安第斯锂矿改革走出通胀阴霾，西半球经济版图迎来深度洗牌。',
      eff: '墨西哥、美国与阿根廷工业贸易共同受益，或北美关税摩擦引发供应链震荡。',
      choices: [
        C('深化北美近岸制造协作与南美锂能开发', '史实 · 美墨加与南美能源走廊活力迸发', true, 'pact:mexico_2025:usa:6|ic:mexico_2025:4|ic:argentina_2025:3|gold_months:mexico_2025:3.5|gold_months:argentina_2025:3.5', 0.78),
        C('推行全面高额边境关税重塑本土制造', '架空 · 美国重工业回流但推升西半球贸易紧张', false, 'ic:usa:4|gold_months:mexico_2025:-2|tension:8', 0.22),
      ],
    },
    {
      id: 'v39_m25_16_sixth_gen_space_domain', y: 2028, m: 10, d: 535, maxY: 2038, art: 'hurricane', actor: 'china', target: 'usa', req: 'v39_m25_01_ai_semiconductor_race',
      title: '第六代空天战机与低轨星座竞赛', head: '无人忠诚僚机、六代隐身平台与万星低轨卫星互联网重塑全球侦察打击体系', date: '2028年10月',
      body: '中美两国相继推进下一代无尾隐身空天平台、高超音速拦截系统与大规模低轨通信星座组网，制空权正式向临近空间与近地轨道全面延伸。',
      eff: '中美海空与信息化联合作战上限再上台阶，或大国签署外层空间非武器化协定。',
      choices: [
        C('竞逐六代空天平台与全球低轨卫星组网', '史实 · 军工科技跨入空天一体化新纪元', true, 'buff:china:空天一体:26:20:1.12:22:280|buff:usa:全域空天:26:20:1.12:22:280|tension:10', 0.78),
        C('在联合国推动外层空间军控与轨道共享协议', '架空 · 避免近地轨道太空碎片危机', false, 'gold_months:china:3|gold_months:usa:3|tension:-12', 0.22),
      ],
    },
    {
      id: 'v39_m25_17_fusion_clean_energy_leap', y: 2029, m: 4, d: 590, maxY: 2038, art: 'peace', actor: 'eu', target: 'china',
      title: '第四代核电与特高压储能突破', head: '欧亚多国电网实现超高比例清洁能源与小型模块化核电并网，全球能源地缘重构', date: '2029年4月',
      body: '固态电池、第四代钍基/快中子核电与跨洲特高压电网实现商业化突破，制造业强国对传统化石能源海运咽喉的脆弱度显著下降。',
      eff: '中欧日韩美清洁工业产能全面跃升、降低战略封锁风险，或传统产油国降价保份额。',
      choices: [
        C('大规模普及清洁核电与跨洲特高压储能网', '史实 · 工业强国步入低成本清洁能源时代', true, 'ic:china:4|ic:eu:4|ic:usa:3|ic:japan:3|gold_months:eu:3', 0.80),
        C('放缓能源转型维持传统油气与重化基础盘', '架空 · 短期财政稳健但错失绿电先机', false, 'gold_months:saudi:3|gold_months:russia:3|gold_months:usa:3', 0.20),
      ],
    },
    {
      id: 'v39_m25_18_south_asia_water_corridor', y: 2029, m: 9, d: 640, maxY: 2038, art: 'cuban', actor: 'pakistan', target: 'india', req: 'v39_m25_06_india_manufacturing_surge',
      title: '印度河水资源与瓜达尔港博弈', head: '气候变暖叠加南亚水坝争端，印巴在克什米尔实控线展开高海拔危机管控', date: '2029年9月',
      body: '喜马拉雅冰川融水波动令印度河流域水资源协议面临考验，巴基斯坦依托瓜达尔深水港与现代化空军力保能源安全，新德里与伊斯兰堡在核威慑阴影下谨慎角力。',
      eff: '印巴加强边防戒备并提升空海战力，或重新确认印度河水条约维系南亚和平。',
      choices: [
        C('重申印度河水条约并建立边境热线上限管控', '史实 · 避免两个核大国滑向失控冲突', true, 'pact:pakistan:india:5|gold_months:pakistan:3|gold_months:india:3|tension:-8', 0.72),
        C('在实控线展开大规模空炮联演展示强硬威慑', '架空 · 南亚军事紧张再度飙升', false, 'buff:pakistan:雄鹰防空:20:22:1.06:12:220|buff:india:铁拳威慑:20:20:1.06:14:220|tension:14', 0.28),
      ],
    },
    {
      id: 'v39_m25_19_uk_commonwealth_tech', y: 2030, m: 2, d: 690, maxY: 2039, art: 'britain', actor: 'uk', target: 'canada', req: 'v39_m25_07_aukus_indo_pacific',
      title: '大西洋—太平洋科技金融联盟', head: '伦敦金融城联合加拿大、澳大利亚与欧盟重塑量子计算、生物医药与远洋海军协作', date: '2030年2月',
      body: '英国充分发挥金融服务、人工智能研究与伊丽莎白女王级双航母编队优势，与英联邦伙伴加拿大、澳大利亚缔结新一代科研防务共享协定。',
      eff: '英加澳科研产能与海军远洋协防全面增强，或英国专注欧洲近海防务收缩全球存在。',
      choices: [
        C('缔结英加澳量子科技与远洋航母共享联盟', '史实 · 重振大西洋与印太跨洋影响力', true, 'ally:uk:canada|ic:uk:4|ic:canada:3|buff:uk:新海洋金融:16:18:1.06:28:260', 0.78),
        C('聚焦北海能源安全与对欧自贸升级', '架空 · 稳健提振英伦三岛本土财政', false, 'pact:uk:eu:6|gold_months:uk:4.5', 0.22),
      ],
    },
    {
      id: 'v39_m25_20_multipolar_accord_2030', y: 2030, m: 9, d: 750, maxY: 2040, art: 'peace', actor: 'china', target: 'usa', req: 'v39_m25_16_sixth_gen_space_domain',
      title: '2030多极新秩序 · 命运抉择十字路口', head: '全球主要大国齐聚联合国未来峰会：迈向多极共赢合作抑或全面集团冷战', date: '2030年9月',
      body: '步入二十一世纪三十年代，人类站在人工智能治理、气候转型与多极霸权更迭的历史关口。中美欧俄印五大板块的战略抉择，将直接书写未来半个世纪的世界版图。',
      eff: '达成多极战略稳定框架共促全球繁荣，或彻底滑向全球多极军备全面竞速。',
      choices: [
        C('缔结多极战略稳定与全球AI安全共识', '史实 · 管控大国竞争风险守护人类和平发展', true, 'pact:china:usa:8|gold_months:china:4|gold_months:usa:4|gold_months:eu:4|tension:-18', 0.74),
        C('进入全面多极军备与地缘势力范围竞速', '架空 · 各大强权全速扩军引爆世纪大博弈', false, 'buff:china:强军兴国:24:22:1.10:24:300|buff:usa:全球霸权重铸:24:22:1.10:24:300|buff:eu:欧陆雄起:20:20:1.08:18:300|tension:24', 0.26),
      ],
    },
  ]),
];
