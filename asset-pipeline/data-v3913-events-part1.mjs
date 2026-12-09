/**
 * 《列国纪》v39.1.3 历史事件大扩容 Part 1（140 条多分支因果链历史事件，覆盖楚汉、隋唐、蒙宋、元明、三十年战争、七年战争、维多利亚 7 部新剧本，每部 20 条）
 * 每条事件均具真实史实年份窗口、双分支抉择（含 1 史实 + 1 架空）、合法 EventArt 插图、严格 effectCode 与真实因果依赖链。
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

// 紧凑历史事件工厂：确保 20 条/剧本均为独特史实主题、合理时间梯队与零环路 DAG
function buildScenarioChain(sid, artMap, rows) {
  return rows.map((r) =>
    E(
      r.id, sid, r.y, r.m, r.d, r.maxY, artMap[r.art] || r.art,
      r.actor, r.target || null, r.title, r.head, r.date, r.body, r.eff, r.choices, r.req || null
    )
  );
}

const ART = {
  war: 'scroll_changping_260bce',
  cavalry: 'scroll_guandu_200',
  river: 'event_chibi_208',
  siege: 'scroll_yancheng_1140',
  tang: 'scroll_anshi_755',
  peace: 'scroll_silkroad_peace',
  gun: 'event_sengoku_gun',
  sekigahara: 'scroll_sekigahara_1600',
  austerlitz: 'scroll_austerlitz_1805',
  borodino: 'scroll_borodino_1812',
  winter: 'event_winter_1812',
  jutland: 'scroll_jutland_1916',
  marne: 'scroll_marne_1914',
  verdun: 'scroll_verdun_1916',
};

export const EVENTS_PART_1 = [
  // ==================== 1. chu_han_206bce (20 events) ====================
  ...buildScenarioChain('chu_han_206bce', ART, [
    {
      id: 'v39_ch_01_dengtan', y: -206, m: 6, d: 10, maxY: -195, art: 'war', actor: 'han_liu', target: 'yong_qin',
      title: '登坛拜将 · 韩信执印', head: '萧何月下追韩信，刘邦筑坛拜大将定还定三秦之策', date: '公元前206年6月',
      body: '汉王刘邦入主南郑后将士思归，萧何力荐国士无双韩信，筑坛拜将。韩信剖析楚军强弱，献「明修栈道、暗度陈仓」奇策，三秦防线危在旦夕。',
      eff: '汉中大军获韩信统兵锐气加速进军关中，或保守固守巴蜀积粮。',
      choices: [
        C('筑坛拜将奇袭陈仓', '史实 · 挥师北出还定三秦', true, 'war:han_liu:yong_qin:0|buff:han_liu:兵仙拜将:18:10:1.14:0:220', 0.78),
        C('稳守巴蜀广积粮饷', '架空 · 暂缓东出蓄积国力', false, 'gold_months:han_liu:3.5|buff:han_liu:巴蜀屯粮:0:16:1.0:0:180', 0.22),
      ],
    },
    {
      id: 'v39_ch_02_chencang', y: -206, m: 8, d: 28, maxY: -195, art: 'cavalry', actor: 'han_liu', target: 'sai_qin', req: 'v39_ch_01_dengtan',
      title: '暗度陈仓 · 席卷三秦', head: '汉军突袭陈仓击破章邯，顺势进逼栎阳与高奴', date: '公元前206年8月',
      body: '汉军出其不意绕道故道直抵陈仓，雍王章邯仓促迎战失利退守废丘，关中父老争相箪食壶浆以迎汉军，塞王司马欣与翟王董翳军心动摇。',
      eff: '汉军对塞、翟同步开战并强化攻城，或遣使劝降安抚关中。',
      choices: [
        C('乘胜扫荡塞翟二王', '史实 · 速定关中沃野千里', true, 'war:han_liu:sai_qin:0|war:han_liu:di_qin:0|buff:han_liu:还定三秦:16:8:1.10:0:200', 0.74),
        C('厚赏招抚关中旧吏', '架空 · 怀柔纳降充盈府库', false, 'gold_months:han_liu:3|pact:han_liu:sai_qin:4', 0.26),
      ],
    },
    {
      id: 'v39_ch_03_tianrong_qi', y: -206, m: 7, d: 20, maxY: -195, art: 'siege', actor: 'qi_tian', target: 'xichu',
      title: '田荣并三齐 · 齐地反楚', head: '田荣击杀田都并齐自立，西楚后院烈火熊熊', date: '公元前206年7月',
      body: '齐相田荣不满项羽分封，发兵兼并临淄、胶东与济北三齐之地，并授印彭越于梁地游击袭扰西楚后方，迫使霸王不得不倾主力北伐齐国。',
      eff: '齐楚爆发全面血战，或齐国暂且称臣以图休养。',
      choices: [
        C('举三齐之众抗楚到底', '史实 · 联结彭越拖住项羽主力', true, 'war:xichu:qi_tian:0|buff:qi_tian:三齐同仇:12:18:1.06:0:210', 0.72),
        C('献表彭城暂缓兵锋', '架空 · 缓兵之计充实齐库', false, 'peace:xichu:qi_tian|gold_months:qi_tian:2.5', 0.28),
      ],
    },
    {
      id: 'v39_ch_04_yidi_assassination', y: -206, m: 10, d: 45, maxY: -194, art: 'peace', actor: 'xichu', target: 'han_liu',
      title: '义帝遇弑 · 天下震怒', head: '项羽密令截杀楚义帝于江中，汉王发丧兴师讨楚', date: '公元前206年10月',
      body: '楚怀王熊心被徙江南途中遇害，刘邦闻讯于洛阳为义帝发丧三日，素服哭临，传檄天下诸侯共讨无道西楚，大义名分尽归汉室。',
      eff: '楚汉全面决裂并引发诸侯合纵，或西楚厚赏诸侯平息非议。',
      choices: [
        C('传檄天下为义帝发丧', '史实 · 汉室夺得讨楚大义旗帜', true, 'war:han_liu:xichu:0|buff:han_liu:兴师伐楚:14:12:1.08:0:210', 0.76),
        C('西楚重金犒赏安抚诸侯', '架空 · 暂维分封体系稳住外藩', false, 'gold_months:xichu:-2.5|buff:xichu:霸府威仪:10:12:1.0:0:180', 0.24),
      ],
    },
    {
      id: 'v39_ch_05_pengcheng', y: -205, m: 4, d: 75, maxY: -194, art: 'cavalry', actor: 'xichu', target: 'han_liu', req: 'v39_ch_04_yidi_assassination',
      title: '彭城之战 · 三万精骑破五十六万', head: '刘邦趁虚入彭城置酒高会，项羽千里回师一战惊天下', date: '公元前205年4月',
      body: '刘邦率五路诸侯五十六万众直取西楚国都彭城。项羽自齐地亲选三万铁骑昼夜兼程回救，晨攻汉军大营，斩首十余万，睢水为之不流！',
      eff: '西楚爆发无双铁骑狂飙反击，或汉军及时敛军固守荥阳。',
      choices: [
        C('三万精骑千里奔袭彭城', '史实 · 霸王神勇再震天下', true, 'buff:xichu:彭城破阵:26:8:1.18:0:180|gold_months:xichu:2', 0.72),
        C('汉军严阵防备稳退荥阳', '架空 · 避其锋芒保全主力', false, 'buff:han_liu:荥阳防线:6:20:1.04:0:190', 0.28),
      ],
    },
    {
      id: 'v39_ch_06_xingyang_canal', y: -205, m: 6, d: 95, maxY: -193, art: 'siege', actor: 'han_liu', target: 'xichu', req: 'v39_ch_05_pengcheng',
      title: '荥阳甬道 · 萧何转饷关中', head: '刘邦据荥阳成皋修甬道通敖仓，萧何征发关中源源补给', date: '公元前205年6月',
      body: '彭城惨败后汉军退守荥阳成皋一线，修筑高墙甬道直连黄河敖仓巨粮，萧何在关中计户转漕，汉军迅速重整十万雄师与楚对峙。',
      eff: '汉军稳固敖仓后勤与守城，或西楚全力抢攻切断甬道。',
      choices: [
        C('筑甬道守敖仓打持久战', '史实 · 关中转饷令汉军立于不败', true, 'gold_months:han_liu:3|buff:han_liu:敖仓粮道:8:22:1.02:0:240', 0.74),
        C('西楚精锐强攻荥阳正面', '架空 · 楚军死磕坚城寻求速决', false, 'buff:xichu:攻克荥阳:18:0:1.05:0:160', 0.26),
      ],
    },
    {
      id: 'v39_ch_07_weibao_revolt', y: -205, m: 8, d: 115, maxY: -193, art: 'river', actor: 'han_liu', target: 'wei_bao', req: 'v39_ch_05_pengcheng',
      title: '木罂渡河 · 韩信破西魏', head: '西魏王魏豹背汉归楚，韩信声东击西木罂偷渡安邑', date: '公元前205年8月',
      body: '魏豹见汉军彭城失利遂绝河津叛汉。韩信于临晋广设疑船吸引魏军主力，暗率精兵以木罂缶夜渡夏阳，一举生擒魏豹尽定河东。',
      eff: '汉军出兵讨伐西魏，或西魏与汉重修盟好。',
      choices: [
        C('韩信木罂偷渡奇袭安邑', '史实 · 速平河东打开北路战线', true, 'war:han_liu:wei_bao:0|buff:han_liu:木罂奇渡:18:8:1.12:0:180', 0.76),
        C('遣郦食其往说魏豹归附', '架空 · 外交安抚免损兵力', false, 'ally:han_liu:wei_bao|gold_months:wei_bao:2', 0.24),
      ],
    },
    {
      id: 'v39_ch_08_jingxing', y: -204, m: 10, d: 140, maxY: -192, art: 'war', actor: 'han_liu', target: 'zhao_chen', req: 'v39_ch_07_weibao_revolt',
      title: '井陉背水一战 · 拔帜易帜', head: '韩信以万余新兵背水列阵大破二十万赵军，斩陈余', date: '公元前204年10月',
      body: '陈余拒纳广武君李左车绝汉粮道之策，率赵军二十万出井陉口。韩信故意背水布阵诱赵军倾巢出垒，另遣二千轻骑驰入赵营尽拔赵帜立汉赤帜，赵军崩溃！',
      eff: '汉军闪击赵国震撼燕齐，或赵国采纳李左车之策截断汉军粮道。',
      choices: [
        C('背水列阵轻骑拔赵帜', '史实 · 兵仙经典以弱胜强', true, 'war:han_liu:zhao_chen:0|buff:han_liu:背水一战:24:12:1.12:0:200', 0.75),
        C('赵听李左车断汉井陉粮道', '架空 · 赵军深沟高垒反围韩信', false, 'buff:zhao_chen:井陉绝道:16:22:1.06:0:200', 0.25),
      ],
    },
    {
      id: 'v39_ch_09_yan_submission', y: -204, m: 11, d: 155, maxY: -192, art: 'peace', actor: 'han_liu', target: 'yan_zang', req: 'v39_ch_08_jingxing',
      title: '传檄定燕 · 李左车献谋', head: '韩信礼遇李左车，采其「北首燕路、发一乘之使」策降服燕王臧荼', date: '公元前204年11月',
      body: '井陉大捷后，韩信解缚北面师事广武君李左车。依其策休兵养士、发使传檄幽燕，燕王臧荼畏汉威势望风归附，北方尽成汉军战略大迂回基地。',
      eff: '汉燕结盟共制东齐，或燕王拒降引兵决战。',
      choices: [
        C('采广武君策传檄定燕', '史实 · 不战而屈燕王之心', true, 'ally:han_liu:yan_zang|gold_months:han_liu:2.5', 0.74),
        C('燕王臧荼联楚拒汉', '架空 · 北疆燃起新战火', false, 'war:han_liu:yan_zang:0|buff:yan_zang:燕赵铁骑:14:12:1.08:0:180', 0.26),
      ],
    },
    {
      id: 'v39_ch_10_suihe_yingbu', y: -204, m: 12, d: 168, maxY: -191, art: 'peace', actor: 'han_liu', target: 'jiujiang', req: 'v39_ch_06_xingyang_canal',
      title: '随何说九江 · 英布反楚归汉', head: '辩士随何深入寿春离间楚将英布，西楚南翼门户洞开', date: '公元前204年12月',
      body: '九江王英布拥精兵坐镇淮南却与项羽生隙。汉使随何单骑赴六安激怒楚使，迫使英布举兵背楚投汉，西楚顿失最善战的南方强藩。',
      eff: '九江倒戈与汉结盟夹击西楚，或英布坚守楚盟获重赏。',
      choices: [
        C('随何策反英布夹击西楚', '史实 · 淮南铁骑反戈一击', true, 'ally:han_liu:jiujiang|war:jiujiang:xichu:0|buff:jiujiang:淮南倒戈:16:10:1.08:0:200', 0.72),
        C('项羽亲赐厚礼稳住英布', '架空 · 楚系南翼安如磐石', false, 'gold_months:xichu:-2|gold_months:jiujiang:3|ally:xichu:jiujiang', 0.28),
      ],
    },
    {
      id: 'v39_ch_11_chenping_fanzeng', y: -204, m: 4, d: 185, maxY: -191, art: 'peace', actor: 'han_liu', target: 'xichu', req: 'v39_ch_06_xingyang_canal',
      title: '陈平反间计 · 霸王疑亚父', head: '四万斤黄金行反间，项羽猜忌忠臣范增致其愤懑离去', date: '公元前204年4月',
      body: '荥阳城危之际，陈平请金四万斤散布流言，并以太牢礼待楚使复换粗食，诱使生性多疑的项羽削夺亚父范增兵权，西楚自毁头号智囊！',
      eff: '西楚内耗士气与补给受损，或项羽识破反间更加倚重范增。',
      choices: [
        C('散金行间离间霸王范增', '史实 · 楚军失智囊战力受挫', true, 'gold_months:han_liu:-2|buff:xichu:亚父离楚:-12:-10:0.94:0:200', 0.70),
        C('霸王明察秋毫重用范增', '架空 · 君臣同心谋略倍增', false, 'buff:xichu:君臣协谋:14:14:1.06:0:200', 0.30),
      ],
    },
    {
      id: 'v39_ch_12_weishui_longju', y: -203, m: 11, d: 210, maxY: -190, art: 'river', actor: 'han_liu', target: 'qi_tian', req: 'v39_ch_09_yan_submission',
      title: '潍水半渡而击 · 斩龙且定齐', head: '韩信囊沙壅水决堤冲垮二十万楚齐联军，全歼龙且主力', date: '公元前203年11月',
      body: '韩信袭破临淄，项羽急遣头号猛将龙且率二十万楚军北援。韩信暗命士卒囊沙堵塞潍水上游，佯败诱龙且半渡而决堤冲散楚军，斩龙且于阵中！',
      eff: '汉军重创齐楚并威震海内，或龙且固守高地打赢正面对决。',
      choices: [
        C('囊沙壅水半渡击破龙且', '史实 · 尽定齐地合围西楚', true, 'war:han_liu:qi_tian:0|buff:han_liu:潍水大捷:22:10:1.12:0:200', 0.74),
        C('龙且识破水计稳守反击', '架空 · 楚齐联军顶住韩信锋芒', false, 'ally:xichu:qi_tian|buff:xichu:齐地铁盾:14:16:1.05:0:200', 0.26),
      ],
    },
    {
      id: 'v39_ch_13_pengyue_guerrilla', y: -203, m: 6, d: 225, maxY: -190, art: 'cavalry', actor: 'han_liu', target: 'xichu', req: 'v39_ch_11_chenping_fanzeng',
      title: '彭越游击梁地 · 断楚粮道', head: '彭越率数万轻骑反复袭扰睢阳外黄，疲于奔命的楚军断粮', date: '公元前203年6月',
      body: '正当项羽与刘邦相持广武之际，彭越不断于梁地烧毁楚军积聚，项羽东击则彭越遁、西返则彭越复出，西楚精锐陷入两头救火的绝境。',
      eff: '西楚粮草紧张攻防下滑、汉军士气振奋，或楚军抽调轻骑肃清后方。',
      choices: [
        C('重封彭越纵骑焚毁楚粮', '史实 · 拖垮西楚大军补给线', true, 'buff:xichu:粮道屡断:-10:-8:0.92:0:190|buff:han_liu:敌后袭扰:12:8:1.06:0:190', 0.74),
        C('项羽亲建骑哨稳固梁地', '架空 · 护住彭城后勤动脉', false, 'gold_months:xichu:-1.5|buff:xichu:清剿梁地:8:14:1.06:0:180', 0.26),
      ],
    },
    {
      id: 'v39_ch_14_honggou_treaty', y: -203, m: 8, d: 245, maxY: -189, art: 'peace', actor: 'xichu', target: 'han_liu', req: 'v39_ch_13_pengyue_guerrilla',
      title: '鸿沟议和 · 楚河汉界', head: '两军俱疲，中分天下鸿沟以西为汉、以东为楚', date: '公元前203年8月',
      body: '楚汉久战粮尽兵疲，项羽归还太公吕后，与刘邦约中分天下：鸿沟以西归汉、以东归楚。然张良陈平力劝「养虎遗患」，撕约追击的千古抉择摆在眼前。',
      eff: '汉军追击决战到底，或双方真以鸿沟为界休兵和平。',
      choices: [
        C('采张良计毁约追击到底', '史实 · 趁楚东归合围决胜', true, 'buff:han_liu:决战合围:18:10:1.12:0:200|gold_months:han_liu:2', 0.76),
        C('信守鸿沟之约南北分治', '架空 · 楚河汉界长期对峙', false, 'peace:han_liu:xichu|pact:han_liu:xichu:8|gold_months:xichu:3', 0.24),
      ],
    },
    {
      id: 'v39_ch_15_gaixia_ambush', y: -202, m: 1, d: 270, maxY: -188, art: 'war', actor: 'han_liu', target: 'xichu', req: 'v39_ch_14_honggou_treaty',
      title: '垓下十面埋伏 · 四面楚歌', head: '韩信彭越英布诸路合围垓下，夜起楚歌瓦解十万霸王军', date: '公元前202年1月',
      body: '汉军三十万诸侯联军将项羽重重铁桶围困于垓下。韩信亲统中军设伏，夜命汉营遍唱楚歌，项羽闻之大惊「汉皆已得楚乎」，西楚迎来悲壮终局。',
      eff: '汉军发动总攻歼灭西楚，或霸王挥戟死战突围东渡江东。',
      choices: [
        C('十面埋伏四面楚歌总攻', '史实 · 楚汉五年大战终定乾坤', true, 'war:han_liu:xichu:0|buff:han_liu:十面埋伏:26:12:1.14:0:200', 0.74),
        C('霸王率八百精骑血战突围', '架空 · 东渡乌江卷土重来', false, 'buff:xichu:背水江东:28:18:1.16:0:200', 0.26),
      ],
    },
    {
      id: 'v39_ch_16_nanyue_zhaotuo', y: -203, m: 9, d: 190, maxY: -185, art: 'river', actor: 'nanyue_206', target: 'hengshan',
      title: '赵佗立南越武国 · 和辑百越', head: '岭南封关绝道并桂林象郡，番禺商港兴起海上丝路', date: '公元前203年9月',
      body: '中原楚汉激战无暇南顾，南海尉赵佗封锁五岭雄关、兼容秦吏越民，在番禺自立为南越武王，兴修海港通商东南亚，称雄岭南近百年。',
      eff: '南越全面强化海军与商税，或北上争夺长沙衡山。',
      choices: [
        C('封关自保和辑百越兴海贸', '史实 · 富庶岭南长治久安', true, 'gold_months:nanyue_206:3.5|buff:nanyue_206:和辑百越:8:18:1.04:20:240', 0.72),
        C('出兵五岭北争荆湘之地', '架空 · 南越铁军北伐衡山', false, 'war:nanyue_206:hengshan:0|buff:nanyue_206:北出五岭:18:6:1.08:0:180', 0.28),
      ],
    },
    {
      id: 'v39_ch_17_hengshan_wurui', y: -203, m: 10, d: 200, maxY: -188, art: 'peace', actor: 'hengshan', target: 'han_liu',
      title: '吴芮归汉封长沙 · 稳控湘江', head: '衡山王吴芮弃楚归汉获封异姓忠王，屏护大汉南疆', date: '公元前203年10月',
      body: '深得百越民心的衡山王吴芮审时度势，率先助汉扫清江汉余敌，成为汉初唯一善终传世五代的异姓诸侯王。',
      eff: '衡山与汉缔结牢不可破同盟，或自立荆楚据险独大。',
      choices: [
        C('审时归汉屏护荆湘南疆', '史实 · 获封长沙传世绵延', true, 'ally:han_liu:hengshan|gold_months:hengshan:2.5', 0.74),
        C('趁楚汉两败称霸荆襄水陆', '架空 · 自立南国抗衡中原', false, 'buff:hengshan:荆湘雄师:16:14:1.06:16:200', 0.26),
      ],
    },
    {
      id: 'v39_ch_18_han_empire_founding', y: -202, m: 2, d: 295, maxY: -186, art: 'peace', actor: 'han_liu', target: null, req: 'v39_ch_15_gaixia_ambush',
      title: '汜水登基 · 大汉帝国肇兴', head: '刘邦于定陶汜水之阳即皇帝位，休养生息开启四百年大汉', date: '公元前202年2月',
      body: '诸侯王共尊汉王为皇帝，定国号为「汉」，诏令天下罢兵归农、减税十五税一，以萧何律法与叔孙通朝仪奠定中华盛世之基。',
      eff: '大汉迎来国运跃升与经济繁荣，或继续保持战备扫荡周边。',
      choices: [
        C('汜水登基颁行休养生息诏', '史实 · 轻徭薄赋开文景先声', true, 'gold_months:han_liu:4|buff:han_liu:大汉肇兴:12:18:1.06:0:260', 0.76),
        C('乘胜整军立威四夷边疆', '架空 · 铁骑即刻北逐匈奴', false, 'buff:han_liu:汉武先声:22:10:1.10:0:220', 0.24),
      ],
    },
    {
      id: 'v39_ch_19_qi_tianheng_island', y: -202, m: 3, d: 310, maxY: -186, art: 'river', actor: 'qi_tian', target: 'han_liu', req: 'v39_ch_12_weishui_longju',
      title: '田横五百义士 · 海岛誓节', head: '齐相田横率五百死士退保东海海岛，义气震动关东', date: '公元前202年3月',
      body: '大局将定之际，田横仍率五百义士据守海岛。汉廷颁诏赦罪招抚，若齐地尚存精锐亦可凭水师再争东海门户。',
      eff: '田横归附换取齐地安宁，或率齐国水师背海死战。',
      choices: [
        C('汉齐和解保全齐地民力', '史实 · 息兵安民融入大汉', true, 'peace:han_liu:qi_tian|gold_months:qi_tian:2.5', 0.66),
        C('五百死士据海誓死抗汉', '架空 · 东海义师拼死反击', false, 'buff:qi_tian:齐鲁死士:20:22:1.08:20:200', 0.34),
      ],
    },
    {
      id: 'v39_ch_20_changan_capital', y: -200, m: 2, d: 340, maxY: -182, art: 'tang', actor: 'han_liu', target: null, req: 'v39_ch_18_han_empire_founding',
      title: '定都长安 · 未央宫成', head: '娄敬张良力劝定都关中四塞之地，萧何营建未央长乐二宫', date: '公元前200年2月',
      body: '刘邦采纳娄敬、张良「关中左崤函右陇蜀，沃野千里」之议，弃洛阳西迁长安。未央宫巍峨落成，关中雄镇四海之局正式成型。',
      eff: '大汉获得宏伟都城防务与长期财政红利。',
      choices: [
        C('定都长安壮大关中根本', '史实 · 非壮丽无以重威', true, 'gold_months:han_liu:3.5|buff:han_liu:未央盛京:10:20:1.05:0:260', 0.78),
        C('仍居洛阳兼顾山东财赋', '架空 · 东都居中快速调度中原', false, 'gold_months:han_liu:4.5|buff:han_liu:洛阳中枢:12:12:1.08:0:220', 0.22),
      ],
    },
  ]),

  // ==================== 2. sui_tang_618 (20 events) ====================
  ...buildScenarioChain('sui_tang_618', ART, [
    {
      id: 'v39_st_01_qianshuiyuan', y: 618, m: 11, d: 20, maxY: 628, art: 'cavalry', actor: 'tang_li', target: 'qin_xue',
      title: '浅水原决战 · 秦王破西秦', head: '李世民坚壁六十日疲敝薛仁杲，轻骑直捣折墌城定陇西', date: '武德元年11月',
      body: '西秦霸王薛仁杲骁勇善战、屡挫唐军前锋。二十岁的秦王李世民亲自督师，坚壁不出耗尽秦军粮草，待其军心动摇一举铁骑猛攻浅水原，尽降陇右精兵！',
      eff: '大唐发动浅水原总攻西秦，或西秦以铁骑强袭长安侧翼。',
      choices: [
        C('坚壁疲敌后铁骑破浅水原', '史实 · 肃清关中背后心腹大患', true, 'war:tang_li:qin_xue:0|buff:tang_li:浅水破秦:20:12:1.12:0:200', 0.78),
        C('薛仁杲全军夜袭高墌唐营', '架空 · 西秦悍勇反客为主', false, 'buff:qin_xue:陇西狂飙:22:6:1.10:0:180', 0.22),
      ],
    },
    {
      id: 'v39_st_02_mangshan_wagang', y: 618, m: 9, d: 15, maxY: 628, art: 'war', actor: 'zheng_wang', target: 'wagang_li',
      title: '邙山血战 · 瓦岗倾覆危机', head: '王世充孤注一掷奇袭偃师，李密瓦岗雄兵遭遇生死考验', date: '武德元年9月',
      body: '瓦岗军连破宇文化及却兵疲将骄，洛阳王世充趁机倾城出击、伏兵北山夹攻邙山，秦琼、程咬金、徐世勣面临去留抉择。',
      eff: '郑军突击瓦岗，或瓦岗重整军纪反攻洛阳。',
      choices: [
        C('王世充伏兵北山破瓦岗', '史实 · 洛阳郑军夺占中原枢纽', true, 'war:zheng_wang:wagang_li:0|buff:zheng_wang:邙山奇袭:20:8:1.10:0:190', 0.72),
        C('李密听魏征纳谏稳守黎阳', '架空 · 保全瓦岗数十万精兵', false, 'buff:wagang_li:瓦岗中兴:16:18:1.08:0:210', 0.28),
      ],
    },
    {
      id: 'v39_st_03_bailing_liu', y: 619, m: 11, d: 55, maxY: 630, art: 'winter', actor: 'tang_li', target: 'liu_wuzhou', req: 'v39_st_01_qianshuiyuan',
      title: '柏壁寒冬千里追击 · 破宋金刚', head: '刘武周宋金刚南下席卷并州，李世民踏冰渡河七战全胜', date: '武德二年11月',
      body: '定杨名将宋金刚倚仗突厥马匹南陷晋阳，震动长安。李世民请缨踏冰渡黄河屯守柏壁，绝其粮道后两日夜急追二百里，一战收复三晋并收降悍将尉迟恭！',
      eff: '大唐收复河东重创定杨，或定杨联结突厥固守太原。',
      choices: [
        C('踏冰渡河柏壁断粮破金刚', '史实 · 光复龙兴之地并州', true, 'war:tang_li:liu_wuzhou:0|buff:tang_li:柏壁追击:22:10:1.14:0:200', 0.76),
        C('刘武周引突厥铁骑死守太原', '架空 · 北疆胡汉联军反扑关中', false, 'ally:liu_wuzhou:east_turks|buff:liu_wuzhou:雁门铁墙:12:20:1.06:0:200', 0.24),
      ],
    },
    {
      id: 'v39_st_04_xuanjia_corps', y: 620, m: 7, d: 85, maxY: 632, art: 'cavalry', actor: 'tang_li', target: 'zheng_wang', req: 'v39_st_03_bailing_liu',
      title: '玄甲军成 · 东征洛阳', head: '李世民精选三千五百黑甲重骑，秦琼尉迟恭程咬金统军东出', date: '武德三年7月',
      body: '关中河东俱定，秦王李世民以精铁锻造黑甲组建天下无双的「玄甲军」，自率秦琼、尉迟恭、程咬金东渡黄河兵临洛阳城下。',
      eff: '大唐玄甲军东征郑国，攻城与冲锋大幅跃升。',
      choices: [
        C('玄甲铁骑挥师围困洛阳', '史实 · 天策神兵震慑东都', true, 'war:tang_li:zheng_wang:0|buff:tang_li:玄甲破阵:24:12:1.14:0:220', 0.78),
        C('先修潼关大仓再图东进', '架空 · 积足粮草稳步推进', false, 'gold_months:tang_li:3.5|buff:tang_li:东征大仓:10:14:1.04:0:200', 0.22),
      ],
    },
    {
      id: 'v39_st_05_hulao_battle', y: 621, m: 5, d: 115, maxY: 632, art: 'war', actor: 'tang_li', target: 'xia_dou', req: 'v39_st_04_xuanjia_corps',
      title: '虎牢关决战 · 一战擒二王', head: '窦建德十万大军西援洛阳，李世民以三千五百玄甲据险破十万', date: '武德四年5月',
      body: '洛阳危急，河北夏王窦建德率十余万大军西进解围。李世民分兵继续围城，亲率玄甲精骑抢占天险虎牢关，待夏军午时饥渴倦怠，纵骑冲阵生擒窦建德，洛阳王世充随即出降！',
      eff: '唐夏决战虎牢关并确立中原霸权，或窦建德听凌敬策奇袭关中。',
      choices: [
        C('抢占虎牢关玄甲一战定中原', '史实 · 一战擒二王天下大势遂定', true, 'war:tang_li:xia_dou:0|buff:tang_li:虎牢神威:28:14:1.16:0:220', 0.76),
        C('窦建德采凌敬策绕袭河东关中', '架空 · 围魏救赵反制大唐', false, 'war:xia_dou:tang_li:0|buff:xia_dou:凌敬奇谋:22:12:1.14:0:210', 0.24),
      ],
    },
    {
      id: 'v39_st_06_lijing_xiao', y: 621, m: 10, d: 140, maxY: 634, art: 'river', actor: 'tang_li', target: 'liang_xiao', req: 'v39_st_05_hulao_battle',
      title: '秋汛顺流下江陵 · 李靖灭萧铣', head: '军神李靖趁秋江暴涨千帆出三峡，十日兵临江陵定荆楚岭南', date: '武德四年10月',
      body: '江南大梁萧铣拥兵四十万却散农休兵，以为秋水湍急唐军不敢出峡。卫国公李靖力排众议，乘江水暴涨日行数百里突现江陵城下，萧铣不及调兵只得开城归降！',
      eff: '大唐水陆并进南征萧铣大梁，或萧铣急调岭南精兵死守江陵。',
      choices: [
        C('李靖乘秋汛奇袭江陵', '史实 · 兵贵神速尽收江南岭表', true, 'war:tang_li:liang_xiao:0|buff:tang_li:三峡奇兵:22:10:1.14:24:220', 0.76),
        C('萧铣早备水师封锁三峡口', '架空 · 荆楚楼船以逸待劳', false, 'buff:liang_xiao:三峡水寨:14:22:1.04:26:210', 0.24),
      ],
    },
    {
      id: 'v39_st_07_dufuwei_submit', y: 622, m: 7, d: 165, maxY: 635, art: 'peace', actor: 'du_fuwei', target: 'tang_li', req: 'v39_st_06_lijing_xiao',
      title: '吴王杜伏威入朝 · 江淮风云', head: '大势已明，江淮枭雄杜伏威率部归唐或联合辅公祏割据东南', date: '武德五年7月',
      body: '随着中原与荆楚相继平定，割据江淮的吴王杜伏威审时度势，面临入长安受封吴王还是倚仗长江天险与唐军一战的重大抉择。',
      eff: '江淮归附与唐结盟，或辅公祏举兵反唐血战丹阳。',
      choices: [
        C('入长安归顺共享太平', '史实 · 江淮免遭战火涂炭', true, 'ally:tang_li:du_fuwei|gold_months:du_fuwei:2.5|gold_months:tang_li:2', 0.72),
        C('辅公祏拥兵丹阳誓争江南', '架空 · 东南水陆背水血战', false, 'war:du_fuwei:tang_li:0|buff:du_fuwei:江南抗唐:18:16:1.06:20:200', 0.28),
      ],
    },
    {
      id: 'v39_st_08_liuheita_revolt', y: 622, m: 1, d: 150, maxY: 635, art: 'cavalry', actor: 'xia_dou', target: 'tang_li', req: 'v39_st_05_hulao_battle',
      title: '刘黑闼再起河北 · 洺水决战', head: '窦建德旧将刘黑闼号召河北故部复仇，席卷山东震撼朝野', date: '武德五年1月',
      body: '夏王旧将刘黑闼与范愿在漳南振臂一呼，短短数月尽复窦建德故地，连破唐军数镇。李世民与太子李建成相继亲征河北，于洺水筑堰决战。',
      eff: '河北旧部奋起反攻，或大唐颁布宽赦诏安抚关东。',
      choices: [
        C('举河北旧部再战洺水', '史实 · 刘黑闼铁骑重振夏威', true, 'war:xia_dou:tang_li:0|buff:xia_dou:河北复起:20:14:1.12:0:200', 0.68),
        C('大唐宽赦租赋和平收心', '架空 · 仁政化干戈为玉帛', false, 'peace:tang_li:xia_dou|gold_months:tang_li:2', 0.32),
      ],
    },
    {
      id: 'v39_st_09_weishui_alliance', y: 626, m: 8, d: 215, maxY: 638, art: 'tang', actor: 'east_turks', target: 'tang_li',
      title: '渭水便桥之盟 · 突厥饮马长安', head: '颉利突利二十万控弦直逼长安渭水，太宗单骑隔水退敌', date: '武德九年8月',
      body: '玄武门之变刚定，东突厥颉利可汗趁唐初未稳亲率二十万铁骑长驱直入渭水便桥。刚即位的李世民仅率高士廉、房玄龄等六骑至渭水岸责其负约，随即陈列大军威慑，缔结便桥之盟！',
      eff: '唐突暂缔便桥停战卧薪尝胆，或突厥铁骑强渡渭水决战长安。',
      choices: [
        C('单骑便桥立盟卧薪尝胆', '史实 · 争得三年练兵灭突厥窗口', true, 'peace:east_turks:tang_li|pact:east_turks:tang_li:5|buff:tang_li:贞观练兵:16:16:1.08:0:240', 0.72),
        C('颉利纵二十万铁骑强攻长安', '架空 · 渭水血战提前爆发', false, 'war:east_turks:tang_li:0|buff:east_turks:控弦南下:22:6:1.14:0:190', 0.28),
      ],
    },
    {
      id: 'v39_st_10_zhenguan_reforms', y: 627, m: 1, d: 235, maxY: 642, art: 'peace', actor: 'tang_li', target: null, req: 'v39_st_09_weishui_alliance',
      title: '贞观之治 · 房谋杜断与魏征直谏', head: '减省冗官、完善三省六部与府兵制，大唐国力蒸蒸日上', date: '贞观元年1月',
      body: '唐太宗改元贞观，虚怀纳魏征直谏，委政房玄龄、杜如晦，行均田租庸调与府兵折冲府，天下大稔、斗米三钱、夜不闭户！',
      eff: '大唐获得持续经济、民生与全军精锐跃升。',
      choices: [
        C('行三省府兵开创贞观盛世', '史实 · 民富兵强威加四海', true, 'gold_months:tang_li:4.5|buff:tang_li:贞观盛世:16:18:1.10:12:280', 0.80),
        C('优先扩军铸甲准备大举北伐', '架空 · 提前开启漠北反攻', false, 'buff:tang_li:六军整备:24:10:1.12:0:220', 0.20),
      ],
    },
    {
      id: 'v39_st_11_liangshidu_pacify', y: 628, m: 4, d: 255, maxY: 642, art: 'siege', actor: 'tang_li', target: 'liang_shidu', req: 'v39_st_10_zhenguan_reforms',
      title: '柴绍破朔方 · 拔除漠南最后的割据', head: '唐军趁突厥大雪内乱出击夏州，扫平最后割据势力梁师都', date: '贞观二年4月',
      body: '草原连遭暴雪牲畜冻毙，依附东突厥的朔方梁师都外援断绝。柴绍、薛万均率精锐直扑朔方，一举结束隋末十年中原大分裂！',
      eff: '大唐出兵平定朔方，或梁师都弃城北遁草原。',
      choices: [
        C('柴绍督师合围收复朔方', '史实 · 终结隋末最后割据', true, 'war:tang_li:liang_shidu:0|buff:tang_li:一统河套:16:10:1.08:0:190', 0.76),
        C('遣使劝降梁洛仁和平交城', '架空 · 不血刃收复夏州', false, 'peace:tang_li:liang_shidu|gold_months:tang_li:2.5', 0.24),
      ],
    },
    {
      id: 'v39_st_12_yinshan_turks', y: 630, m: 2, d: 280, maxY: 645, art: 'cavalry', actor: 'tang_li', target: 'east_turks', req: 'v39_st_10_zhenguan_reforms',
      title: '雪夜奇袭阴山 · 李靖擒颉利', head: '李靖率三千精骑冒雪夜袭定襄，李勣白道截杀灭东突厥', date: '贞观四年2月',
      body: '军神李靖统率十万唐军六路出塞，先以三千轻骑雪夜奇袭定襄破其牙帐，再与李勣大军夹击阴山铁山，生擒颉利可汗，四夷共尊李世民为「天可汗」！',
      eff: '大唐发动灭东突厥总攻，或突厥迁庭漠北与唐持久周旋。',
      choices: [
        C('李靖李勣雪夜突袭定襄阴山', '史实 · 四夷咸服共尊天可汗', true, 'war:tang_li:east_turks:0|buff:tang_li:天可汗神威:26:12:1.16:0:240', 0.78),
        C('颉利焚营北遁依托漠北反击', '架空 · 草原游骑拖长唐军战线', false, 'buff:east_turks:漠北狼群:18:16:1.14:0:210', 0.22),
      ],
    },
    {
      id: 'v39_st_13_tuyuhun_campaign', y: 635, m: 5, d: 310, maxY: 650, art: 'cavalry', actor: 'tang_li', target: 'tuyuhun_618', req: 'v39_st_12_yinshan_turks',
      title: '李靖西征吐谷浑 · 贯通丝绸之路', head: '六十五岁李靖老骥伏枥，率侯君集分兵南北高原千里追击', date: '贞观九年5月',
      body: '吐谷浑屡犯凉州凉鄯，太宗起用老将李靖统帅侯君集、李道宗分道进击青海与星宿海，大破伏允可汗，彻底畅通大唐通往西域的丝绸大动脉。',
      eff: '大唐西征吐谷浑打通河西，或以和亲册封怀柔青海。',
      choices: [
        C('李靖分兵南北两路荡平青海', '史实 · 打通丝路威震西域', true, 'war:tang_li:tuyuhun_618:0|buff:tang_li:西域通途:18:10:1.12:0:210|gold_months:tang_li:2.5', 0.74),
        C('弘化公主和亲羁縻吐谷浑', '架空 · 和亲通商安宁西陲', false, 'ally:tang_li:tuyuhun_618|gold_months:tuyuhun_618:2.5', 0.26),
      ],
    },
    {
      id: 'v39_st_14_goguryeo_liaodong', y: 644, m: 11, d: 345, maxY: 660, art: 'siege', actor: 'tang_li', target: 'goguryeo_618', req: 'v39_st_12_yinshan_turks',
      title: '亲征辽东 · 安市城攻防战', head: '渊盖苏文政变掌权，太宗御驾亲征渡辽河连克辽东白岩', date: '贞观十八年11月',
      body: '高句丽权臣渊盖苏文弑君专政并联合百济进逼新罗。唐太宗遣李勣、张亮水陆十万亲征辽东，驻跸山大破十五万援军，却在坚城安市城下遭遇严冬考验。',
      eff: '唐与高句丽展开辽东水陆决战，或高句丽坚壁清野耗退唐师。',
      choices: [
        C('御驾亲征水陆并进伐辽东', '史实 · 驻跸山大捷扬威辽海', true, 'war:tang_li:goguryeo_618:0|buff:tang_li:亲征辽海:20:10:1.08:18:210', 0.72),
        C('高句丽坚壁安市待寒冬反击', '架空 · 死守坚城挫败远征', false, 'buff:goguryeo_618:安市铁壁:12:26:1.04:0:220', 0.28),
      ],
    },
    {
      id: 'v39_st_15_sui_remnant_fate', y: 619, m: 4, d: 45, maxY: 630, art: 'peace', actor: 'sui_remnant', target: 'zheng_wang',
      title: '皇泰主存亡 · 东都旧臣抉择', head: '王世充步步紧逼禅位，襄阳与东都隋室忠臣奋力一搏', date: '武德二年4月',
      body: '隋炀帝既逝，东都皇泰主杨侗孤立无援，王世充谋篡之势已成，唯有屈突通、尧君素等隋室旧将仍愿为大隋江山死守。',
      eff: '大隋残部抗击王世充，或并入中原强藩保全生民。',
      choices: [
        C('联手隋室忠良力拒王世充', '史实 · 忠烈护主血战荆豫', true, 'war:sui_remnant:zheng_wang:0|buff:sui_remnant:大隋忠魂:14:20:1.04:0:200', 0.66),
        C('委曲退位保全洛阳城池', '架空 · 休战保境避耗国力', false, 'pact:sui_remnant:zheng_wang:5|gold_months:sui_remnant:2', 0.34),
      ],
    },
    {
      id: 'v39_st_16_silkroad_envoy', y: 632, m: 6, d: 295, maxY: 650, art: 'peace', actor: 'tang_li', target: null, req: 'v39_st_12_yinshan_turks',
      title: '万国衣冠拜冕旒 · 丝路重开', head: '长安东西二市胡商云集，波斯大食与西域三十六国朝贡通商', date: '贞观六年6月',
      body: '随着草原与河西秩序重立，丝绸之路商队络绎不绝涌入长安，市舶与关市税赋暴增，盛唐气象震撼欧亚。',
      eff: '大唐迎来巨额商税与科研文化跃升。',
      choices: [
        C('广开东西二市招徕万国胡商', '史实 · 长安成为世界第一都会', true, 'gold_months:tang_li:4.5|buff:tang_li:万国来朝:10:14:1.06:16:260', 0.78),
        C('严控关津专供军需铁器', '架空 · 优先武装边塞军团', false, 'buff:tang_li:强边铸甲:18:14:1.06:0:220', 0.22),
      ],
    },
    {
      id: 'v39_st_17_xiao_southern_navy', y: 619, m: 8, d: 70, maxY: 632, art: 'river', actor: 'liang_xiao', target: 'du_fuwei',
      title: '萧铣大梁水师东下 · 争霸长江', head: '江陵巨舰顺江东巡，力图压服吴楚杜伏威统一整个江南', date: '武德二年8月',
      body: '大梁萧铣已尽有巴陵至交趾之地，若能先一步沿江东下收编江淮杜伏威水陆精锐，即可划江而治与北方群雄平分天下！',
      eff: '大梁水师东征吴楚，或双方结成江南抗北联盟。',
      choices: [
        C('结盟杜伏威共守长江天堑', '史实倾向 · 南方协防以拒北军', true, 'ally:liang_xiao:du_fuwei|buff:liang_xiao:长江水师:12:16:1.06:22:200', 0.64),
        C('水师东下强并江淮一统江南', '架空 · 决战丹阳鲸吞吴越', false, 'war:liang_xiao:du_fuwei:0|buff:liang_xiao:楼船东征:18:8:1.08:26:190', 0.36),
      ],
    },
    {
      id: 'v39_st_18_wagang_heroes', y: 619, m: 2, d: 35, maxY: 630, art: 'cavalry', actor: 'wagang_li', target: 'tang_li', req: 'v39_st_02_mangshan_wagang',
      title: '瓦岗群英归向 · 黎阳十县风云', head: '徐世勣坚守黎阳不降王世充，将十县户籍尽献大唐或自立北抗', date: '武德二年2月',
      body: '邙山战后，守卫黎阳粮仓的徐世勣谨守臣节，面临携瓦岗旧众联唐夹击王世充，还是重整旗鼓独霸河南的重大抉择。',
      eff: '瓦岗联唐夹攻洛阳，或瓦岗死守黎阳自成一极。',
      choices: [
        C('携黎阳粮仓与大唐缔盟讨郑', '史实 · 徐世勣忠义赢天下盛赞', true, 'ally:wagang_li:tang_li|gold_months:tang_li:2.5|gold_months:wagang_li:2', 0.72),
        C('重聚瓦岗义师独霸中原', '架空 · 魏公旗帜再振黄河', false, 'buff:wagang_li:瓦岗再起:18:14:1.10:0:200', 0.28),
      ],
    },
    {
      id: 'v39_st_19_goguryeo_cheolli', y: 631, m: 3, d: 290, maxY: 648, art: 'siege', actor: 'goguryeo_618', target: 'tang_li',
      title: '高句丽筑千里长城 · 严防辽东', head: '荣留王与渊盖苏文沿辽河修筑扶余至卑沙千里防御体系', date: '贞观五年3月',
      body: '见大唐覆灭东突厥威震漠北，高句丽深感唇亡齿寒，动用全国民力沿辽河险要连筑十六年千里山城要塞，严阵以待中原天兵。',
      eff: '高句丽防御大增但国库承压，或遣使长安纳贡修好。',
      choices: [
        C('沿辽河大筑千里山城长城', '史实 · 构筑东北铁壁防线', true, 'gold_months:goguryeo_618:-2|buff:goguryeo_618:千里山城:6:26:1.0:0:250', 0.70),
        C('厚献辽东特产与唐修睦', '架空 · 外交缓和延缓辽东大战', false, 'pact:goguryeo_618:tang_li:6|gold_months:goguryeo_618:2.5', 0.30),
      ],
    },
    {
      id: 'v39_st_20_tang_golden_zenith', y: 640, m: 8, d: 330, maxY: 660, art: 'tang', actor: 'tang_li', target: null, req: 'v39_st_13_tuyuhun_campaign',
      title: '安西都护府立 · 盛唐疆域初成', head: '侯君集平高昌设安西都护府，大唐成为东亚无上帝国', date: '贞观十四年8月',
      body: '从晋阳起兵短短二十余载，大唐扫平群雄、擒颉利、平青海、设安西，丝路与海疆万里同风，中华文明迈入千古璀璨盛唐！',
      eff: '大唐全维战力、财政与声望达到巅峰。',
      choices: [
        C('建安西都护府经略西域', '史实 · 盛唐气象光耀千古', true, 'gold_months:tang_li:4|buff:tang_li:盛唐雄风:18:18:1.10:14:280', 0.78),
        C('转向东海经略市舶大船坞', '架空 · 提前开启大唐大航海', false, 'gold_months:tang_li:3.5|buff:tang_li:大唐楼船:10:12:1.04:32:260', 0.22),
      ],
    },
  ]),

  // ==================== 3. mongol_1234 (20 events) ====================
  ...buildScenarioChain('mongol_1234', ART, [
    {
      id: 'v39_ms_01_duanping_ruoluo', y: 1234, m: 7, d: 12, maxY: 1245, art: 'war', actor: 'nsong', target: 'mongol',
      title: '端平入洛 · 三京收复与危机', head: '赵葵全子才率宋军北入汴洛，蒙古铁骑回师决黄河水反击', date: '端平元年7月',
      body: '灭金后南宋不顾孟珙忠告贸然发动「端平入洛」，虽一时收复汴京洛阳，却因粮草不继遭蒙军决寸金淀水淹反攻，长达四十五年的蒙宋决战全面引爆！',
      eff: '蒙军猛攻宋境或南宋稳健收兵回守江淮防线。',
      choices: [
        C('乘势北进与蒙军决战中原', '史实 · 端平风云拉开世纪大战', true, 'war:mongol:nsong:0|buff:mongol:铁骑南下:18:8:1.12:0:200', 0.70),
        C('听孟珙谏言稳守江淮荆襄', '架空 · 避开冒进筑牢纵深防线', false, 'buff:nsong:京湖铁壁:8:24:1.04:10:220', 0.30),
      ],
    },
    {
      id: 'v39_ms_02_menggong_jinghu', y: 1236, m: 3, d: 45, maxY: 1252, art: 'siege', actor: 'nsong', target: 'mongol', req: 'v39_ms_01_duanping_ruoluo',
      title: '孟珙三线御蒙 · 收复襄樊', head: '机动防御大师孟珙千里驰援黄州京湖，独撑南宋半壁江山', date: '端平三年3月',
      body: '蒙古阔端、口温不花三路大军攻破蜀口并逼近长江。南宋军神孟珙统筹京湖、江陵、夔州三线防务，奇袭光复襄阳与信阳，硬生生扼住蒙古灭宋第一波狂涛！',
      eff: '南宋大幅提升守城与反击战力，稳固中游防线。',
      choices: [
        C('拜孟珙统筹京湖三线防御', '史实 · 机动救火连破蒙军三路', true, 'buff:nsong:孟珙铁防:18:26:1.08:12:240|gold_months:nsong:2', 0.78),
        C('集中禁军强攻淮北牵制蒙军', '架空 · 以攻代守赌中原会战', false, 'buff:nsong:淮北锐师:22:6:1.08:0:190', 0.22),
      ],
    },
    {
      id: 'v39_ms_03_batu_west', y: 1236, m: 9, d: 65, maxY: 1250, art: 'cavalry', actor: 'mongol', target: 'chagatai_1234',
      title: '长子西征决议 · 黄金家族动员', head: '窝阔台忽里勒台大会议定拔都速不台统诸王精骑西进', date: '公元1236年9月',
      body: '哈拉和林大帐召开忽里勒台大会：分遣拔都、速不台主力西征欧亚，或集中全部宗王精锐全力南下解决南宋，将彻底改变欧亚历史轨迹！',
      eff: '蒙古调动西域与草原财赋扩军，或集结全军扑向江南。',
      choices: [
        C('西征与南伐并举彰显帝国声威', '史实 · 联结察合台扩展欧亚商路', true, 'ally:mongol:chagatai_1234|gold_months:mongol:3.5|buff:mongol:长子铁骑:16:10:1.12:0:220', 0.70),
        C('暂缓西征全军南下压垮南宋', '架空 · 十倍铁骑直扑长江', false, 'buff:mongol:倾国南征:26:8:1.16:0:210', 0.30),
      ],
    },
    {
      id: 'v39_ms_04_yujie_shancheng', y: 1243, m: 2, d: 110, maxY: 1260, art: 'siege', actor: 'nsong', target: 'mongol', req: 'v39_ms_02_menggong_jinghu',
      title: '余玠招贤馆 · 巴蜀山城防御网', head: '采播州冉氏兄弟之策筑钓鱼城等十余座山城，铁骑难越雷池', date: '淳祐三年2月',
      body: '四川残破不堪之际，余玠出任四川制置使，广开招贤馆采纳冉琎、冉璞兄弟绝妙方略，依托嘉陵江险峰连筑合州钓鱼城、云顶城、苦竹隘等十余座山城，以点控面锁死川陕！',
      eff: '南宋巴蜀城防与后勤韧性暴涨，极大削弱蒙军攻城速度。',
      choices: [
        C('采冉氏策筑钓鱼城山城体系', '史实 · 铸就上帝折鞭处铁壁', true, 'gold_months:nsong:-2|buff:nsong:山城铁网:10:32:1.02:0:280', 0.80),
        C('弃外险集中主力死守成都平原', '架空 · 平原野战与蒙军硬碰硬', false, 'buff:nsong:西川野战军:18:10:1.06:0:200', 0.20),
      ],
    },
    {
      id: 'v39_ms_05_kublai_dali', y: 1253, m: 9, d: 170, maxY: 1268, art: 'cavalry', actor: 'mongol', target: 'dali_1234', req: 'v39_ms_04_yujie_shancheng',
      title: '革囊渡江 · 忽必烈斡腹奇袭大理', head: '见川陕江淮久攻不下，忽必烈率十万大军跨越金沙江包抄南宋大后方', date: '公元1253年9月',
      body: '面对南宋密不透风的长江与山城防线，忽必烈与兀良合台采纳战略大迂回「斡腹之计」，率军自陇右穿行雪山草地、以革囊木筏夜渡金沙江突袭大理国！',
      eff: '蒙古对大理全面开战并提升行军机动，或大理联宋扼守金沙江天险。',
      choices: [
        C('革囊渡江千里斡腹灭大理', '史实 · 打开西南包抄江南走廊', true, 'war:mongol:dali_1234:0|buff:mongol:革囊奇兵:22:10:1.18:0:220', 0.76),
        C('大理高泰祥死守点苍山阻击', '架空 · 洱海天险拖住蒙古右翼', false, 'buff:dali_1234:苍山铁卫:16:26:1.06:0:220', 0.24),
      ],
    },
    {
      id: 'v39_ms_06_diaoyucheng', y: 1259, m: 2, d: 215, maxY: 1275, art: 'siege', actor: 'nsong', target: 'mongol', req: 'v39_ms_04_yujie_shancheng',
      title: '钓鱼城血战 · 上帝折鞭处', head: '蒙哥大汗御驾亲征合川，守将王坚血战五月令大汗陨落城下', date: '开庆元年2月',
      body: '蒙哥大汗亲统主力十万围攻合州钓鱼城。守将王坚、张珏率军民凭绝壁死战数月，夜袭炮击击伤蒙哥致其身陨，欧洲与中东蒙军被迫全面撤回争汗位，世界史为之一变！',
      eff: '钓鱼城大捷重挫蒙古攻势并震撼欧亚，或蒙军火炮强攻破城。',
      choices: [
        C('王坚率军民死守钓鱼城夜袭', '史实 · 上帝折鞭扭转欧亚战局', true, 'buff:nsong:上帝折鞭:22:30:1.06:0:240|buff:mongol:大汗陨落:-16:-12:0.90:0:200', 0.76),
        C('蒙军调回回巨炮昼夜强轰孤城', '架空 · 铁蹄血洗嘉陵江要塞', false, 'buff:mongol:回回巨炮:26:8:1.06:0:200', 0.24),
      ],
    },
    {
      id: 'v39_ms_07_goryeo_ganghwa', y: 1235, m: 6, d: 35, maxY: 1258, art: 'river', actor: 'goryeo_1234', target: 'mongol',
      title: '江华岛抗蒙与三别抄水军', head: '高丽朝廷迁都海岛凭借潮汐水师死守近三十年，编刻八万大藏经', date: '公元1235年6月',
      body: '蒙古铁骑不习水战，高丽执政崔瑀毅然迁都距岸仅里许的江华岛，令陆地山城坚壁清野、海上三别抄巡弋阻渡，迫使蒙古六度用兵无功而返。',
      eff: '高丽强化海岛防御与水军，或早日称臣保存半岛元气。',
      choices: [
        C('据守江华岛与蒙古持久周旋', '史实 · 隔海相峙近三十载', true, 'buff:goryeo_1234:江华海障:10:24:1.04:26:240', 0.70),
        C('遣世子入朝议和免遭兵燹', '架空 · 息兵保民与蒙通商', false, 'peace:mongol:goryeo_1234|pact:mongol:goryeo_1234:8|gold_months:goryeo_1234:2.5', 0.30),
      ],
    },
    {
      id: 'v39_ms_08_tibet_liangzhou', y: 1247, m: 1, d: 135, maxY: 1265, art: 'peace', actor: 'tibet_1234', target: 'mongol',
      title: '凉州会盟 · 萨迦班智达致书吐蕃', head: '阔端与萨迦法王凉州会谈，西藏和平归入大一统版图', date: '公元1247年1月',
      body: '西路宗王阔端礼聘藏传高僧萨迦班智达赴凉州商议大计，双方约定雪域和平归附并尊崇佛法，免去了青藏高原一场浩劫。',
      eff: '吐蕃与蒙古结盟归附共享和平，或吐蕃联结大理抗拒北军。',
      choices: [
        C('凉州会盟雪域和平归附', '史实 · 汉藏蒙交融开启新篇', true, 'ally:mongol:tibet_1234|gold_months:tibet_1234:3|gold_months:mongol:2', 0.76),
        C('闭关雪域联结大理拒蒙', '架空 · 高原铁骑据险死守', false, 'ally:tibet_1234:dali_1234|buff:tibet_1234:雪域天险:12:22:1.04:0:200', 0.24),
      ],
    },
    {
      id: 'v39_ms_09_daiviet_bachdang', y: 1258, m: 1, d: 195, maxY: 1275, art: 'river', actor: 'daiviet_1234', target: 'mongol', req: 'v39_ms_05_kublai_dali',
      title: '东步头大捷 · 大越抗蒙奇袭', head: '兀良合台由云南南扑升龙，陈太宗坚壁清野夜袭反攻', date: '公元1258年1月',
      body: '蒙军灭大理后南下红河流域直入升龙城。大越陈朝果断撤空都城、断绝粮秣，待蒙军畏暑疲病之际沿红河发起水陆猛攻，一举收复升龙！',
      eff: '大越迎击蒙军并激发水陆丛林防御，或大越入贡避免战火。',
      choices: [
        C('坚壁清野水陆反攻东步头', '史实 · 三抗蒙元铸就红河威名', true, 'war:mongol:daiviet_1234:0|buff:daiviet_1234:升龙坚壁:18:24:1.08:22:220', 0.72),
        C('遣使称臣换取边境和平', '架空 · 岁贡息兵发展农商', false, 'pact:mongol:daiviet_1234:6|gold_months:daiviet_1234:2', 0.28),
      ],
    },
    {
      id: 'v39_ms_10_kublai_reform', y: 1260, m: 5, d: 235, maxY: 1278, art: 'tang', actor: 'mongol', target: null, req: 'v39_ms_06_diaoyucheng',
      title: '中统建元 · 忽必烈行汉法', head: '忽必烈采刘秉忠姚枢之议建元中统，设中书省定都燕京', date: '中统元年5月',
      body: '经历汗位之争后，忽必烈毅然推行汉法、整饬农桑、编练水师与汉军火炮，将游牧帝国转化为足以攻克江南坚城的大元帝国！',
      eff: '蒙古综合工业、财政与水师全面跃升。',
      choices: [
        C('采汉法设中书省广造战船', '史实 · 大元水陆并进实力大增', true, 'gold_months:mongol:4|buff:mongol:中统新政:16:16:1.08:28:260', 0.78),
        C('恪守草原旧制强化弓骑机动', '架空 · 游牧铁骑极致奔袭', false, 'buff:mongol:大扎撒铁骑:24:8:1.18:0:220', 0.22),
      ],
    },
    {
      id: 'v39_ms_11_xiangyang_siege', y: 1268, m: 9, d: 270, maxY: 1282, art: 'siege', actor: 'mongol', target: 'nsong', req: 'v39_ms_10_kublai_reform',
      title: '襄樊六年血战 · 回回炮震汉水', head: '元军围困南宋咽喉襄阳樊城，造战船五千艘引入西域巨石炮', date: '咸淳四年9月',
      body: '「得襄阳则江南可图！」元将阿术、刘整围城六年并从伊利汗国招来亦思马因造回回巨炮轰塌樊城，吕文焕孤城绝援，大宋命运系于此战！',
      eff: '蒙古发动襄阳终极攻城战，或南宋倾力北援血战汉水。',
      choices: [
        C('亦思马因巨炮轰击襄樊', '史实 · 破荆楚锁钥直指临安', true, 'war:mongol:nsong:0|buff:mongol:襄樊巨炮:26:10:1.08:18:220', 0.72),
        C('南宋倾举国水陆强援解襄阳', '架空 · 张世杰水师冲破汉水铁索', false, 'buff:nsong:死援襄阳:22:24:1.08:26:220', 0.28),
      ],
    },
    {
      id: 'v39_ms_12_kamakura_defense', y: 1274, m: 10, d: 305, maxY: 1290, art: 'river', actor: 'kamakura_1234', target: 'mongol', req: 'v39_ms_10_kublai_reform',
      title: '文永之役 · 博多湾石垒与神风', head: '元丽联军巨舰东渡对马博多，镰仓武士死守石垒迎暴风破敌', date: '文永十一年10月',
      body: '忽必烈遣忻都率数万水陆东征日本，震天雷与密集弓箭令九州武士苦战。北条时宗急筑博多湾防垒，夜起飓风摧毁大批元船！',
      eff: '元日跨海大战爆发，或双方保持民间商舶往来。',
      choices: [
        C('博多湾筑垒死战迎战元军', '史实 · 镰仓武士守住九州海岸', true, 'war:mongol:kamakura_1234:0|buff:kamakura_1234:博多石垒:16:26:1.04:22:220', 0.68),
        C('通商互市暂免跨海大征', '架空 · 东海商船繁荣增税', false, 'pact:mongol:kamakura_1234:8|gold_months:kamakura_1234:3.5', 0.32),
      ],
    },
    {
      id: 'v39_ms_13_jurchen_east_fall', y: 1235, m: 4, d: 25, maxY: 1248, art: 'cavalry', actor: 'mongol', target: 'jurchen_east',
      title: '贵由东征东真 · 肃清松花江', head: '蒙古皇子贵由奉命进剿辽东蒲鲜万奴旧部，稳固东北后方', date: '公元1235年4月',
      body: '盘踞图们江与松花江流域的东真残部仍企图联合高丽牵制蒙古，大汗遣贵由、按赤台直捣南京城，彻底掌握黑水白山。',
      eff: '蒙古讨平东真，或东真结盟高丽顽强死守。',
      choices: [
        C('挥师东征肃清白山黑水', '史实 · 稳固蒙古东北翼侧', true, 'war:mongol:jurchen_east:0|buff:mongol:平定辽东:16:8:1.10:0:180', 0.74),
        C('东真联高丽共抗草原铁骑', '架空 · 东北半岛形成坚固同盟', false, 'ally:jurchen_east:goryeo_1234|buff:jurchen_east:长白死守:14:20:1.04:0:190', 0.26),
      ],
    },
    {
      id: 'v39_ms_14_song_maritime_boom', y: 1240, m: 5, d: 90, maxY: 1265, art: 'river', actor: 'nsong', target: null,
      title: '泉州广州大市舶 · 宋代海贸巅峰', head: '东南铜钱瓷器丝绸行销南海印度洋，市舶巨税支撑半壁军费', date: '嘉熙四年5月',
      body: '尽管北方烽烟不断，南宋泉州刺桐港、广州、明州千帆云集，指南针海船纵横南海，巨额市舶司岁入成为抗蒙持久战的最大财源。',
      eff: '南宋国库大增并提升水师实力。',
      choices: [
        C('广开市舶以商养战强化水师', '史实 · 财源滚滚支撑抗蒙大局', true, 'gold_months:nsong:4.5|buff:nsong:刺桐巨舶:8:12:1.04:24:240', 0.76),
        C('抽调商船悉数改装战舰北上', '架空 · 组建空前规模江海舰队', false, 'buff:nsong:万艘战船:16:12:1.06:34:220', 0.24),
      ],
    },
    {
      id: 'v39_ms_15_chagatai_silkroad', y: 1242, m: 8, d: 125, maxY: 1262, art: 'peace', actor: 'chagatai_1234', target: 'delhi_edge',
      title: '察合台经略河中 · 俯瞰旁遮普', head: '马合木牙剌瓦赤整顿绿洲农商，察合台万户铁骑南瞰印度河', date: '公元1242年8月',
      body: '西域察合台汗国掌控天山南北与河中富庶绿洲，既可收税保商畅通丝路，亦可南越开伯尔山口奇袭德里苏丹国。',
      eff: '察合台大兴丝路财赋，或南下进击北印德里。',
      choices: [
        C('整顿河中驿站坐收丝路厚利', '史实 · 充盈汗国府库稳固西域', true, 'gold_months:chagatai_1234:4|buff:chagatai_1234:天山丝路:10:14:1.08:0:220', 0.66),
        C('铁骑南越兴都库什进逼拉合尔', '架空 · 蒙印提前爆发决战', false, 'war:chagatai_1234:delhi_edge:0|buff:chagatai_1234:南下旁遮普:20:8:1.12:0:190', 0.34),
      ],
    },
    {
      id: 'v39_ms_16_delhi_balban', y: 1246, m: 4, d: 155, maxY: 1270, art: 'siege', actor: 'delhi_edge', target: 'chagatai_1234',
      title: '巴勒班筑印河要塞链 · 铁壁挡蒙', head: '德里名帅巴勒班沿旁遮普河岸广修堡垒与常备骑兵，力拒蒙古南侵', date: '公元1246年4月',
      body: '面对蒙古铁骑连年叩关，德里苏丹国名将巴勒班严明军纪、在木尔坦与拉合尔沿线建立坚固要塞防线，令北印度成为少数未陷于蒙古铁蹄的文明古国。',
      eff: '德里防御与动员大幅跃升。',
      choices: [
        C('沿旁遮普大筑边防铁堡链', '史实 · 成功挡住蒙古西域精骑', true, 'buff:delhi_edge:旁遮普铁链:14:24:1.06:0:240|gold_months:delhi_edge:2', 0.76),
        C('主动出击横扫西北边疆', '架空 · 先发制人震慑西域', false, 'buff:delhi_edge:苏丹铁骑:22:10:1.10:0:200', 0.24),
      ],
    },
    {
      id: 'v39_ms_17_pagan_war_elephants', y: 1256, m: 11, d: 185, maxY: 1278, art: 'war', actor: 'pagan_1234', target: 'dali_1234',
      title: '伊洛瓦底战象阵 · 蒲甘南疆戒备', head: '大理风云告急，蒲甘王国整编两千战象严守萨尔温江隘口', date: '公元1256年11月',
      body: '北方战火蔓延至滇西，缅甸蒲甘王朝紧急调集佛寺财富与战象部队，固守伊洛瓦底江上游门户。',
      eff: '蒲甘战象部队防卫大增，或与大理结盟共拒北军。',
      choices: [
        C('联手大理协防滇缅崇山峻岭', '史实倾向 · 唇齿相依共保西南', true, 'ally:pagan_1234:dali_1234|buff:pagan_1234:战象卫国:14:20:1.04:0:210', 0.68),
        C('闭关守江专修佛塔厚植民生', '架空 · 保境安民充盈国库', false, 'gold_months:pagan_1234:3.5|buff:pagan_1234:万塔佛国:6:18:1.0:0:200', 0.32),
      ],
    },
    {
      id: 'v39_ms_18_yeluchucai_tax', y: 1237, m: 3, d: 50, maxY: 1255, art: 'peace', actor: 'mongol', target: null,
      title: '耶律楚材定税制 · 儒臣救中原', head: '力阻「汉人无补于国、尽空为牧场」妄议，中原岁入暴增白银五十万两', date: '公元1237年3月',
      body: '面对宗王欲将中原沃土夷为牧场的荒唐提案，中书令耶律楚材立证「均定地税商税岁可得银五十万两、帛八万匹」，一举挽救千万生灵并铸就帝国财政基石！',
      eff: '蒙古获得丰厚稳定财政与科研增速。',
      choices: [
        C('采耶律楚材策置十路征收课税', '史实 · 以文治财滋养帝国', true, 'gold_months:mongol:4.5|buff:mongol:十路课税:8:14:1.04:0:260', 0.78),
        C('纵宗王分封汉地搜刮军资', '架空 · 短期暴增战备却损民力', false, 'buff:mongol:诸王掠征:20:4:1.10:0:180', 0.22),
      ],
    },
    {
      id: 'v39_ms_19_yashan_resolve', y: 1276, m: 2, d: 330, maxY: 1290, art: 'river', actor: 'nsong', target: 'mongol', req: 'v39_ms_11_xiangyang_siege',
      title: '文天祥张世杰勤王 · 崖山誓节', head: '临安危急之际，文天祥散尽家财举义勤王，张世杰陆秀夫护海死战', date: '景炎元年2月',
      body: '「人生自古谁无死，留取丹心照汗青！」面对元军铁骑南迫，文天祥、张世杰、陆秀夫号召天下忠义之士依托东南海师与山岭顽强抗争到底！',
      eff: '南宋爆发空前悲壮的守土与海战爆发力。',
      choices: [
        C('文天祥张世杰誓师抗元到底', '史实 · 丹心照汗青背海血战', true, 'buff:nsong:丹心照汗青:22:28:1.08:30:240', 0.74),
        C('东南水师携商舶远走南洋蓄势', '架空 · 保存火种图谋复国', false, 'gold_months:nsong:4|buff:nsong:沧海复国:14:16:1.10:34:240', 0.26),
      ],
    },
    {
      id: 'v39_ms_20_pax_mongolica', y: 1279, m: 6, d: 355, maxY: 1295, art: 'peace', actor: 'mongol', target: null, req: 'v39_ms_10_kublai_reform',
      title: '站赤驰道贯欧亚 · 草原帝国治世', head: '万里驿站、纸钞流通与泉州大港联通东西方，马可波罗惊叹东方繁华', date: '至元十六年6月',
      body: '大漠驿站日行千里，大运河重浚直通大都，东西方火药、印刷、天文与百货随「蒙古治世」交汇融通。',
      eff: '大元帝国全境商贸、财政与机动全面强化。',
      choices: [
        C('畅通万里站赤与大运河海运', '史实 · 盛世繁华震动欧亚', true, 'gold_months:mongol:5|buff:mongol:万里站赤:14:16:1.14:18:280', 0.80),
        C('大建巨舰准备再征海外诸岛', '架空 · 海权扩张威慑四洋', false, 'buff:mongol:四洋大舰:16:10:1.08:34:240', 0.20),
      ],
    },
  ]),

  // ==================== 4. yuan_ming_1360 (20 events) ====================
  ...buildScenarioChain('yuan_ming_1360', ART, [
    {
      id: 'v39_ym_01_longwan_ambush', y: 1360, m: 6, d: 12, maxY: 1368, art: 'river', actor: 'zhu_ming', target: 'chen_han',
      title: '龙湾设伏 · 康茂才诈降破陈友谅', head: '刘基力排众议拒降拒逃，朱元璋于石灰山伏兵大破十万大汉水师', date: '至正二十年6月',
      body: '陈友谅携大汉楼船数十万顺江东下，应天震动。刘伯温力主死战，朱元璋令降将康茂才诈降诱敌深入龙湾江口，徐达常遇春伏兵齐发，斩获万计夺战舰百余艘！',
      eff: '朱元璋大破陈友谅掌握长江主动，或陈友谅识破诈降强攻应天。',
      choices: [
        C('采刘基策龙湾设伏大破汉军', '史实 · 化险为夷反守为攻', true, 'war:zhu_ming:chen_han:0|buff:zhu_ming:龙湾奇胜:22:14:1.10:22:210', 0.78),
        C('陈友谅识破诡计主力强压应天', '架空 · 巨舰硬撼金陵城防', false, 'buff:chen_han:铁索巨舰:22:10:1.06:24:200', 0.22),
      ],
    },
    {
      id: 'v39_ym_02_hongdu_defense', y: 1363, m: 4, d: 55, maxY: 1372, art: 'siege', actor: 'zhu_ming', target: 'chen_han', req: 'v39_ym_01_longwan_ambush',
      title: '朱文正死守洪都八十五日', head: '陈友谅倾六十万举国精锐围攻南昌，朱文正以数万孤军铁血坚守', date: '至正二十三年4月',
      body: '陈友谅亲率六十万大军水陆合围洪都（南昌），城墙屡次崩塌。守将朱文正与邓愈亲自巡城以火铳竹盾死堵缺口八十五昼夜，成功拖垮汉军锐气等来朱元璋主力！',
      eff: '朱明守城与士气空前高涨，大幅消耗陈汉主力。',
      choices: [
        C('朱文正血战洪都拖垮六十万敌', '史实 · 为鄱阳决战赢得决定先机', true, 'buff:zhu_ming:洪都铁壁:14:30:1.06:0:220|buff:chen_han:顿兵坚城:-12:-8:0.94:0:180', 0.78),
        C('陈友谅绕过洪都直扑无备应天', '架空 · 闪电突击金陵腹心', false, 'buff:chen_han:直捣金陵:24:6:1.14:18:190', 0.22),
      ],
    },
    {
      id: 'v39_ym_03_poyang_lake', y: 1363, m: 7, d: 80, maxY: 1373, art: 'river', actor: 'zhu_ming', target: 'chen_han', req: 'v39_ym_02_hongdu_defense',
      title: '鄱阳湖惊天水战 · 火攻连环巨舰', head: '三十六昼夜中世纪最大水战，七艘敢死火船借东北风焚尽汉军巨舰', date: '至正二十三年7月',
      body: '朱元璋率二十万舟师入鄱阳湖与陈友谅六十万巨舰决战康郎山。见敌巨舰铁索相连难以近身，郭兴献火攻之计，俞通海常遇春乘东北劲风纵七艘芦苇火船直撞敌阵，湖面赤焰冲天，陈友谅突围湖口中流矢而亡！',
      eff: '朱明水陆战力爆表尽收荆湖，或陈汉凭借巨舰炮火绝地翻盘。',
      choices: [
        C('乘东北风纵火船焚毁大汉舰队', '史实 · 决定明朝建国的第一伟战', true, 'buff:zhu_ming:鄱阳火神:28:14:1.12:34:240|gold_months:zhu_ming:3', 0.78),
        C('张定边斩断铁索反扑朱元璋座船', '架空 · 大汉悍将绝地逆转乾坤', false, 'buff:chen_han:湖口翻盘:26:14:1.10:30:220', 0.22),
      ],
    },
    {
      id: 'v39_ym_04_chahan_shandong', y: 1361, m: 8, d: 35, maxY: 1370, art: 'cavalry', actor: 'chahan_yuan', target: 'red_turban',
      title: '察罕帖木儿扫荡山东 · 奇男子崛起', head: '元末忠将察罕帖木儿席卷河南山东，扩廓帖木儿王保保接掌精兵', date: '至正二十一年8月',
      body: '大元中流砥柱察罕帖木儿率义兵精骑横扫关陇河南，进围益都击溃红巾军主力。其甥扩廓帖木儿（王保保）继掌兵符，成为大明北伐最棘手的劲敌！',
      eff: '河南王部强化骑兵扫荡红巾，或与朝廷内讧削弱北军。',
      choices: [
        C('察罕与王保保铁骑扫荡中原', '史实 · 大元北方最后屏障巍然屹立', true, 'war:chahan_yuan:red_turban:0|buff:chahan_yuan:王保保精骑:22:14:1.14:0:220', 0.74),
        C('大都权臣猜忌引发元军内讧', '架空 · 孛罗与扩廓内耗削弱北疆', false, 'buff:yuan:北廷内斗:-14:-10:0.94:0:200', 0.26),
      ],
    },
    {
      id: 'v39_ym_05_pingjiang_siege', y: 1366, m: 10, d: 130, maxY: 1378, art: 'siege', actor: 'zhu_ming', target: 'zhang_wu', req: 'v39_ym_03_poyang_lake',
      title: '剪除羽翼 · 徐达常遇春围攻平江', head: '先克湖州杭州剪断东吴双翼，二十万明军合围苏州十月克之', date: '至正二十六年10月',
      body: '尽收荆湖后朱元璋挥师东向，采「先取湖杭剪其羽翼、再围平江」方略，徐达常遇春用襄阳炮猛轰苏州十月，生擒张士诚，江南天下财赋尽入明手！',
      eff: '朱明攻灭东吴囊括江南巨富，或张士诚散财死守平江。',
      choices: [
        C('先剪湖杭羽翼合围平江', '史实 · 尽得江南财赋备足北伐军资', true, 'war:zhu_ming:zhang_wu:0|buff:zhu_ming:平定东吴:20:12:1.10:16:220|gold_months:zhu_ming:4', 0.76),
        C('张士诚散尽金银死守苏州水网', '架空 · 江南豪富依托运河反击', false, 'gold_months:zhang_wu:-2|buff:zhang_wu:平江铁壁:16:24:1.04:18:220', 0.24),
      ],
    },
    {
      id: 'v39_ym_06_fang_surrender', y: 1367, m: 11, d: 155, maxY: 1380, art: 'river', actor: 'zhu_ming', target: 'fang_guozhen', req: 'v39_ym_05_pingjiang_siege',
      title: '汤和平定浙东 · 方国珍献船归附', head: '平江既克，汤和进军庆元温台，浙东海枭方国珍率海舟归降', date: '至正二十七年11月',
      body: '见张士诚覆灭、汤和廖永忠水陆压境，盘踞浙东沿海二十年的方国珍无力孤抗，献出海船数千艘与精锐水手，成为大明经略闽粤的利器。',
      eff: '方氏归附和平结盟，或朱明水师强攻庆元台州。',
      choices: [
        C('方国珍献船归附免动干戈', '史实 · 浙东水手尽归大明所用', true, 'ally:zhu_ming:fang_guozhen|gold_months:zhu_ming:3|buff:zhu_ming:浙东水师:10:10:1.04:24:200', 0.72),
        C('方氏率楼船退守舟山抗明到底', '架空 · 东海爆发激烈海战', false, 'war:zhu_ming:fang_guozhen:0|buff:fang_guozhen:舟山楼船:16:14:1.06:28:190', 0.28),
      ],
    },
    {
      id: 'v39_ym_07_northern_expedition', y: 1367, m: 10, d: 175, maxY: 1382, art: 'war', actor: 'zhu_ming', target: 'yuan', req: 'v39_ym_05_pingjiang_siege',
      title: '驱除胡虏恢复中华 · 廿五万雄师北伐', head: '徐达常遇春奉命先取山东河南撤其屏蔽，再直捣大都！', date: '吴元年10月',
      body: '宋濂起草千古名篇《谕中原檄》，朱元璋颁「先取山东、次下河南、拔潼关而定大都」之绝妙大战略，徐达常遇春统二十五万铁军浩荡北伐！',
      eff: '大明全面北伐大元，士气与攻城势如破竹。',
      choices: [
        C('颁《谕中原檄》二十五万大军北伐', '史实 · 先扫齐豫羽翼直取大都', true, 'war:zhu_ming:yuan:0|war:zhu_ming:chahan_yuan:0|buff:zhu_ming:恢复中华:26:12:1.16:0:250', 0.80),
        C('先稳江南十年教养再徐图北进', '架空 · 积蓄百倍财赋后发制人', false, 'gold_months:zhu_ming:5|buff:zhu_ming:厚积薄发:12:18:1.04:0:220', 0.20),
      ],
    },
    {
      id: 'v39_ym_08_hongwu_founding', y: 1368, m: 1, d: 195, maxY: 1384, art: 'tang', actor: 'zhu_ming', target: null, req: 'v39_ym_07_northern_expedition',
      title: '洪武登基 · 大明帝国建立', head: '朱元璋于应天府即皇帝位，国号大明、建元洪武', date: '洪武元年正月',
      body: '日月重光，汉官威仪再现！洪武帝颁行卫所屯田、黄册鱼鳞图册与严惩贪墨铁律，华夏重回一统盛世轨道。',
      eff: '大明财政、兵源与国运全面跃升。',
      choices: [
        C('建元洪武行卫所屯田与铁腕肃贪', '史实 · 养兵百万不费百姓一粒米', true, 'gold_months:zhu_ming:4.5|buff:zhu_ming:洪武大治:16:18:1.08:10:280', 0.80),
        C('放宽商禁大开市舶通海富国', '架空 · 海洋大明税赋倍增', false, 'gold_months:zhu_ming:5.5|buff:zhu_ming:海商大明:10:12:1.06:24:240', 0.20),
      ],
    },
    {
      id: 'v39_ym_09_dadu_fall', y: 1368, m: 8, d: 215, maxY: 1384, art: 'cavalry', actor: 'zhu_ming', target: 'yuan', req: 'v39_ym_08_hongwu_founding',
      title: '徐达克大都 · 元顺帝北遁上都', head: '北伐明军连克通州直逼京师，元廷北退漠北化为北元', date: '洪武元年8月',
      body: '徐达常遇春水陆并进击溃通州守军，元顺帝开健德门夜遁上都开平。明军秋毫无犯入大都改称北平，汉地百年沉沦一朝雪洗！',
      eff: '大明乘胜追击漠北，或北元稳住上都草原卷土重来。',
      choices: [
        C('常遇春追击上都威震漠北', '史实 · 乘胜扫荡元室残余', true, 'buff:zhu_ming:克复幽燕:22:10:1.14:0:220|gold_months:zhu_ming:3', 0.74),
        C('元顺帝联手王保保死守上都反扑', '架空 · 草原铁骑反击燕山', false, 'ally:yuan:chahan_yuan|buff:yuan:北元反扑:20:14:1.14:0:210', 0.26),
      ],
    },
    {
      id: 'v39_ym_10_mingxia_conquest', y: 1371, m: 1, d: 245, maxY: 1386, art: 'siege', actor: 'zhu_ming', target: 'ming_xia', req: 'v39_ym_08_hongwu_founding',
      title: '汤和傅友德伐蜀 · 平定明夏', head: '傅友德奇兵偷渡阶文直插成都，汤和突破瞿塘峡平定巴蜀', date: '洪武四年正月',
      body: '明夏少主明升守备瞿塘铁锁险关，傅友德却自陕西率轻骑穿行阴平险道奇袭阶州、文州与汉州，明夏腹背受敌开城归降，天府之国尽归大明！',
      eff: '大明出兵平定明夏巴蜀，或明夏奉表称臣免遭战火。',
      choices: [
        C('傅友德奇袭阶文水陆平蜀', '史实 · 兵不血刃收天府粮仓', true, 'war:zhu_ming:ming_xia:0|buff:zhu_ming:奇袭巴蜀:20:10:1.14:14:210', 0.76),
        C('明夏奉表和平归附大明', '架空 · 保全巴蜀免于兵燹', false, 'peace:zhu_ming:ming_xia|ally:zhu_ming:ming_xia|gold_months:ming_xia:2.5', 0.24),
      ],
    },
    {
      id: 'v39_ym_11_lingbei_wangbaobao', y: 1372, m: 5, d: 270, maxY: 1388, art: 'cavalry', actor: 'chahan_yuan', target: 'zhu_ming', req: 'v39_ym_09_dadu_fall',
      title: '岭北之战 · 奇男子王保保反击', head: '十五万明军三路深入漠北和林，王保保诱敌深入土拉河伏击徐达', date: '洪武五年5月',
      body: '大明十五万精锐分三路深入漠北决战，扩廓帖木儿（王保保）佯败诱使明军轻进，与贺宗哲于土拉河伏击反攻，明军虽西路冯胜傅友德连捷，中路却遭重创。',
      eff: '王保保爆发草原机动反击，或明军稳扎稳打联营破敌。',
      choices: [
        C('王保保诱敌深入血战土拉河', '史实 · 获朱元璋叹为天下奇男子', true, 'buff:chahan_yuan:奇男子反击:24:18:1.16:0:220', 0.68),
        C('徐达稳扎步营以火铳破骑阵', '架空 · 明军一举踏平和林王庭', false, 'buff:zhu_ming:神机步营:22:18:1.08:0:220', 0.32),
      ],
    },
    {
      id: 'v39_ym_12_goryeo_yiseonggye', y: 1364, m: 9, d: 105, maxY: 1385, art: 'war', actor: 'goryeo_1360', target: 'yuan',
      title: '恭愍王反元与李成桂崛起', head: '高丽收复双城总管府，神射名将李成桂屡破北虏倭寇威震半岛', date: '公元1364年9月',
      body: '趁元廷中原大乱，高丽恭愍王果断废除亲元派、收复铁岭以北失地，同时崔莹、李成桂与火药大师崔茂宣练出强军，半岛重获自主生机。',
      eff: '高丽全面振作并向明靠近，或与北元维持传统盟约。',
      choices: [
        C('反元自主与新生大明通好', '史实 · 稳固半岛开启朝鲜先声', true, 'ally:goryeo_1360:zhu_ming|buff:goryeo_1360:半岛中兴:16:16:1.08:16:220', 0.72),
        C('响应北元诏令合击辽东', '架空 · 辽东半岛烽烟再起', false, 'ally:goryeo_1360:yuan|buff:goryeo_1360:铁骑北征:18:10:1.08:0:190', 0.28),
      ],
    },
    {
      id: 'v39_ym_13_muromachi_yoshimitsu', y: 1368, m: 12, d: 205, maxY: 1392, art: 'sekigahara', actor: 'muromachi_1360', target: 'zhu_ming',
      title: '足利义满统一南北朝 · 勘合贸易', head: '室町幕府鼎盛时代开启，整肃海防与明朝开展勘合贸易', date: '洪武元年12月',
      body: '细川赖之辅佐少年将军足利义满励精图治，逐步平定日本南北朝纷争，面对明廷禁海与贸易诏书，幕府选择通好勘合还是纵容海商自拓东海。',
      eff: '室町与大明勘合贸易双赢，或海上争锋摩擦加剧。',
      choices: [
        C('肃清海盗与大明开展勘合贸易', '史实 · 金阁盛世与东海繁华', true, 'pact:muromachi_1360:zhu_ming:8|gold_months:muromachi_1360:4|gold_months:zhu_ming:2.5', 0.74),
        C('整备九州水军竞逐东海航道', '架空 · 东海商路风波骤起', false, 'buff:muromachi_1360:九州水军:14:12:1.06:26:210', 0.26),
      ],
    },
    {
      id: 'v39_ym_14_red_turban_north', y: 1362, m: 5, d: 65, maxY: 1372, art: 'war', actor: 'red_turban', target: 'zhang_wu',
      title: '安丰危局 · 小明王与刘福通生死存亡', head: '张士诚部将吕珍突袭安丰，红巾军主力向朱元璋紧急求援', date: '至正二十二年5月',
      body: '张士诚见朱元璋激战西线，急遣大将吕珍猛攻安丰欲吞并大宋韩林儿。朱元璋不顾刘基劝阻亲率徐达常遇春北救安丰，接出小明王，红巾正统尽归朱明！',
      eff: '张吴攻打红巾引发江淮混战，或红巾军奋起保卫安丰。',
      choices: [
        C('张士诚偷袭安丰抢夺中原', '史实 · 引发朱张彻底决裂', true, 'war:zhang_wu:red_turban:0|buff:red_turban:安丰死战:16:18:1.06:0:190', 0.70),
        C('红巾军与朱元璋结盟共抗东西', '架空 · 义军合流横扫江淮', false, 'ally:red_turban:zhu_ming|gold_months:red_turban:2.5', 0.30),
      ],
    },
    {
      id: 'v39_ym_15_buyur_lake', y: 1388, m: 4, d: 315, maxY: 1400, art: 'cavalry', actor: 'zhu_ming', target: 'yuan', req: 'v39_ym_09_dadu_fall',
      title: '捕鱼儿海奇袭 · 蓝玉踏破北元王庭', head: '十五万明军趁大风沙驰奔贝尔湖，一举俘获北元宗室七万众', date: '洪武二十一年4月',
      body: '大将军蓝玉统十五万明军穿越瀚海大漠，乘漫天沙尘突袭捕鱼儿海（贝尔湖）北元大营，斩太尉蛮子、俘获玉玺与宗室数万，彻底终结元朝复辟中原之念！',
      eff: '大明铁骑大胜漠北，永固北方长城边防。',
      choices: [
        C('蓝玉乘风沙千里奇袭捕鱼儿海', '史实 · 大明军威震彻漠北', true, 'war:zhu_ming:yuan:0|buff:zhu_ming:捕鱼儿海大捷:26:12:1.18:0:230', 0.76),
        C('沿长城建九边重镇转攻为守', '架空 · 固边省费长治久安', false, 'gold_months:zhu_ming:3.5|buff:zhu_ming:大明九边:10:26:1.04:0:250', 0.24),
      ],
    },
    {
      id: 'v39_ym_16_tibet_pazhu', y: 1373, m: 3, d: 260, maxY: 1392, art: 'peace', actor: 'tibet_1360', target: 'zhu_ming',
      title: '帕竹政权遣使入明 · 茶马互市', head: '大司徒绛曲坚赞后人遣使应天受封灌顶国师，川藏茶马贸易大兴', date: '洪武六年3月',
      body: '吐蕃帕竹政权取代萨迦掌管前后藏，主动遣使赴南京朝贡，大明颁行茶马司制度以川茶换藏马，既强明军战马又富雪域民生。',
      eff: '帕竹与大明茶马互市结盟双赢。',
      choices: [
        C('遣使南京通茶马互市', '史实 · 藏汉交好各得其利', true, 'ally:tibet_1360:zhu_ming|gold_months:tibet_1360:3|gold_months:zhu_ming:2.5', 0.78),
        C('独霸青藏商道自主经营', '架空 · 高原自守积蓄战马', false, 'buff:tibet_1360:高原骏马:16:16:1.10:0:200', 0.22),
      ],
    },
    {
      id: 'v39_ym_17_daiviet_hohu', y: 1377, m: 5, d: 285, maxY: 1398, art: 'war', actor: 'daiviet_1360', target: 'zhu_ming',
      title: '大越陈朝中衰 · 权臣胡季犛变法', head: '陈朝连年与占城苦战耗尽国力，权臣胡季犛推行纸钞与新军改革', date: '公元1377年5月',
      body: '大越陈朝外受占城袭扰、内遭财政困窘，外戚重臣胡季犛锐意改革田制兵制，使交趾呈现短暂中兴抑或引发政局震荡。',
      eff: '大越推行新政增强军备，或奉明朝正朔保持边境安宁。',
      choices: [
        C('遣使大明睦邻并整饬内政', '史实 · 获明太祖列为不征之国', true, 'pact:daiviet_1360:zhu_ming:10|gold_months:daiviet_1360:3', 0.72),
        C('胡季犛激进扩军图谋四方', '架空 · 安南强军跃跃欲试', false, 'buff:daiviet_1360:安南锐师:18:14:1.08:14:210', 0.28),
      ],
    },
    {
      id: 'v39_ym_18_ming_firearms', y: 1375, m: 8, d: 280, maxY: 1398, art: 'gun', actor: 'zhu_ming', target: null, req: 'v39_ym_08_hongwu_founding',
      title: '火龙出水与洪武火铳大列装', head: '兵仗局量产手铳碗口铳与火炮，大明成为世界最早普及火器帝国', date: '洪武八年8月',
      body: '朱元璋在军中大规模编配手铳、盏口将军炮与《火龙经》火箭，每百户常配十铳，为日后神机营横扫大漠奠定决定性火力优势！',
      eff: '大明陆海火器攻城与野战威力大增。',
      choices: [
        C('兵仗局广铸铜铁火铳配发全军', '史实 · 领先世界开启火器纪元', true, 'buff:zhu_ming:洪武火器:20:14:1.04:20:260|gold_months:zhu_ming:-2', 0.78),
        C('专注战马重甲稳固传统骑兵', '架空 · 铁骑冲阵成本更低', false, 'buff:zhu_ming:淮西铁骑:18:10:1.14:0:220', 0.22),
      ],
    },
    {
      id: 'v39_ym_19_yunnan_fu', y: 1381, m: 9, d: 300, maxY: 1398, art: 'cavalry', actor: 'zhu_ming', target: 'yuan', req: 'v39_ym_10_mingxia_conquest',
      title: '傅友德沐英平云南 · 镇守西南三百年', head: '三十万明军奇袭白石江破十万梁王军，沐英世镇滇中开创西南新局', date: '洪武十四年9月',
      body: '元梁王把匝剌瓦尔密仍据守云南不服，朱元璋遣傅友德、蓝玉、沐英统三十万雄师雾夜渡白石江一举克昆明、大理，留沐英世守云南，西南永固！',
      eff: '大明攻克西南并增强全国兵源补给。',
      choices: [
        C('傅友德沐英三十万大军平滇', '史实 · 西南全境归入大明版图', true, 'war:zhu_ming:yuan:0|buff:zhu_ming:平定西南:20:14:1.10:0:220', 0.78),
        C('遣王祎怀柔招抚梁王归顺', '架空 · 和平羁縻免动大军', false, 'gold_months:zhu_ming:3|buff:zhu_ming:西南怀柔:8:14:1.04:0:200', 0.22),
      ],
    },
    {
      id: 'v39_ym_20_yongle_dawn', y: 1390, m: 4, d: 340, maxY: 1410, art: 'river', actor: 'zhu_ming', target: null, req: 'v39_ym_18_ming_firearms',
      title: '天下初定 · 大明宝船与盛世前夜', head: '江南造船工坊林立、北平雄镇边塞，大明准备迈向永乐大航海时代', date: '洪武二十三年4月',
      body: '历经三十年铁血征战与精心治理，大明仓廪充实、人口回升、工匠技艺冠绝天下，龙江宝船厂即将迎来下西洋的恢弘时代！',
      eff: '大明全面跃升经济、海军与全球威望。',
      choices: [
        C('兴建龙江船厂与重镇备战盛世', '史实 · 蓄力永乐宝船七下西洋', true, 'gold_months:zhu_ming:4|buff:zhu_ming:日月重光:18:18:1.10:28:280', 0.80),
        C('深耕内陆农桑轻徭薄赋三十年', '架空 · 藏富于民国力绵长', false, 'gold_months:zhu_ming:6|buff:zhu_ming:洪武安民:10:20:1.04:0:260', 0.20),
      ],
    },
  ]),

  // ==================== 5. thirty_years_1618 (20 events) ====================
  ...buildScenarioChain('thirty_years_1618', ART, [
    {
      id: 'v39_ty_01_white_mountain', y: 1620, m: 11, d: 30, maxY: 1630, art: 'war', actor: 'habsburg', target: 'bohemia',
      title: '白山战役 · 冬王梦碎布拉格', head: '蒂利统率天主教同盟联军直扑布拉格城外白山，两小时决胜波希米亚', date: '1620年11月',
      body: '哈布斯堡皇帝斐迪南二世联合巴伐利亚马克西米利安与西班牙军团大举反攻，蒂利元帅于白山高地一举击溃波希米亚新教军，腓特烈五世仓皇出逃！',
      eff: '奥巴联军强攻波希米亚，或新教同盟坚守布拉格奇迹翻盘。',
      choices: [
        C('蒂利铁军总攻白山收复波希米亚', '史实 · 天主教同盟赢得首阶段大胜', true, 'war:habsburg:bohemia:0|war:bavaria:bohemia:0|buff:habsburg:白山大捷:22:12:1.10:0:210', 0.74),
        C('波希米亚联合贝特伦死守布拉格', '架空 · 新教联军顶住帝国猛攻', false, 'buff:bohemia:布拉格铁壁:18:24:1.06:0:210', 0.26),
      ],
    },
    {
      id: 'v39_ty_02_dutch_truce_end', y: 1621, m: 4, d: 48, maxY: 1632, art: 'river', actor: 'spain', target: 'netherlands',
      title: '十二年停战期满 · 布雷达与海上马车夫', head: '西班牙斯皮诺拉重燃低地战火，荷兰联省舰队反攻大西洋', date: '1621年4月',
      body: '西班牙与荷兰的十二年停战协定届满！马德里鹰派奥利瓦雷斯决心彻底制服低地叛省，斯皮诺拉挥师围攻布雷达，而荷兰西印度公司舰队直扑白银船队！',
      eff: '西荷全面开战，或双方续签商约避开消耗战。',
      choices: [
        C('斯皮诺拉挥师重开八十年战争', '史实 · 欧陆与海洋双线燃起战火', true, 'war:spain:netherlands:0|buff:spain:佛兰德大方阵:18:12:1.06:16:200', 0.74),
        C('续签商业停战专心经略德意志', '架空 · 马德里集中兵力支援维也纳', false, 'pact:spain:netherlands:6|gold_months:spain:3.5', 0.26),
      ],
    },
    {
      id: 'v39_ty_03_wallenstein_army', y: 1625, m: 4, d: 90, maxY: 1636, art: 'cavalry', actor: 'habsburg', target: 'denmark_1618', req: 'v39_ty_01_white_mountain',
      title: '以战养战 · 华伦斯坦帝国军崛起', head: '军事金融奇才华伦斯坦自筹十万铁军，令皇帝摆脱对诸侯的依赖', date: '1625年4月',
      body: '丹麦国王克里斯蒂安四世挥师南下干涉德意志，波希米亚巨富华伦斯坦向皇帝立下军令状：无需国库一分军饷，以战养战打造十万帝国常备雄师！',
      eff: '奥地利与丹麦开战并获得华伦斯坦恐怖扩军红利。',
      choices: [
        C('拜华伦斯坦为帝国大元帅迎战丹麦', '史实 · 十万帝国军横扫北德意志', true, 'war:denmark_1618:habsburg:0|buff:habsburg:华伦斯坦军团:24:14:1.12:0:230|gold_months:habsburg:3', 0.76),
        C('仍倚重巴伐利亚蒂利稳健防守', '架空 · 防止权臣坐大稳住诸侯', false, 'ally:habsburg:bavaria|buff:bavaria:天主教铁军:16:18:1.06:0:200', 0.24),
      ],
    },
    {
      id: 'v39_ty_04_richelieu_power', y: 1624, m: 8, d: 75, maxY: 1638, art: 'peace', actor: 'france', target: 'spain',
      title: '红衣主教黎塞留掌政 · 国家利益至上', head: '打破宗教阵营桎梏，天主教法兰西暗中资助新教列强绞杀哈布斯堡', date: '1624年8月',
      body: '阿尔芒·黎塞留出任法兰西首席大臣，提出震撼欧洲的「国家利益高于教派」原则：对内削平贵族私兵、对外重金资助瑞典与荷兰从四面撕裂哈布斯堡包围网！',
      eff: '法兰西全面强化财政、外交与军事准备。',
      choices: [
        C('黎塞留推行国家利益大战略', '史实 · 重金资助瑞典荷兰牵制奥西', true, 'gold_months:france:3.5|gold_months:sweden:3|buff:france:红衣主教大略:14:16:1.08:16:250', 0.78),
        C('恪守天主教信仰与西班牙和解', '架空 · 天主教两大王权握手言和', false, 'pact:france:spain:8|gold_months:france:4', 0.22),
      ],
    },
    {
      id: 'v39_ty_05_lubeck_peace', y: 1629, m: 5, d: 130, maxY: 1640, art: 'peace', actor: 'denmark_1618', target: 'habsburg', req: 'v39_ty_03_wallenstein_army',
      title: '吕贝克和约 · 丹麦退出德意志', head: '连败于德绍桥与卢特尔后，克里斯蒂安四世签下体面和约保住本土', date: '1629年5月',
      body: '帝国军已长驱直入日德兰半岛，华伦斯坦为防瑞典介入主动向丹麦抛出宽大条件：只要丹麦退出德意志事务，悉数归还失地！',
      eff: '奥丹停战或丹麦联合瑞典决战波罗的海。',
      choices: [
        C('签署吕贝克和约体面退出战局', '史实 · 保全丹麦-挪威王国元气', true, 'peace:denmark_1618:habsburg|pact:denmark_1618:habsburg:6|gold_months:denmark_1618:2.5', 0.70),
        C('倾皇家海军联手瑞典决战波美拉尼亚', '架空 · 北欧双雄合击帝国北疆', false, 'ally:denmark_1618:sweden|buff:denmark_1618:北欧海权:14:14:1.06:24:200', 0.30),
      ],
    },
    {
      id: 'v39_ty_06_gustavus_lands', y: 1630, m: 7, d: 155, maxY: 1642, art: 'gun', actor: 'sweden', target: 'habsburg', req: 'v39_ty_04_richelieu_power',
      title: '北方雄狮登陆 · 古斯塔夫二世横扫全欧', head: '轻型野战团炮与线性齐射颠覆西班牙大方阵，现代军事革命降临', date: '1630年7月',
      body: '结束波瑞战事后，瑞典国王古斯塔夫二世率领装备轻型青铜团炮、高射速滑膛枪与铁血纪律的精锐跨海登陆波美拉尼亚，以「新教守护者」之名直刺帝国心脏！',
      eff: '瑞典对奥地利全面宣战并引爆现代步炮协同革命。',
      choices: [
        C('古斯塔夫亲率雄狮军团挥师南下', '史实 · 步炮协同革新碾压旧式方阵', true, 'war:sweden:habsburg:0|war:sweden:bavaria:0|buff:sweden:北方雄狮:28:14:1.16:18:250', 0.80),
        C('仅据守波罗的海沿岸收取海贸重税', '架空 · 稳坐北欧海权霸主宝座', false, 'gold_months:sweden:4|buff:sweden:波罗的海之湖:10:16:1.04:28:220', 0.20),
      ],
    },
    {
      id: 'v39_ty_07_breitenfeld', y: 1631, m: 9, d: 185, maxY: 1643, art: 'gun', actor: 'sweden', target: 'bavaria', req: 'v39_ty_06_gustavus_lands',
      title: '布赖滕费尔德大捷 · 线性战术完胜大方阵', head: '莱比锡城外旷世会战，古斯塔夫火炮齐射粉碎蒂利百年不败神话', date: '1631年9月',
      body: '萨克森被迫倒向瑞典，莱比锡城外布赖滕费尔德决战爆发！瑞典灵活的纵横阵线与三倍射速野战炮彻底轰碎了沉重的天主教大方阵，全欧军事学说一夜改写！',
      eff: '瑞萨同盟大破巴伐利亚与帝国军，声威震撼维也纳。',
      choices: [
        C('瑞萨联手以步炮齐射碾压大方阵', '史实 · 新教阵营反败为胜横扫南德', true, 'ally:sweden:saxony_1618|buff:sweden:布赖滕费尔德:24:12:1.12:0:220', 0.76),
        C('蒂利老将抢占高地重炮反击', '架空 · 天主教老牌方阵守住阵线', false, 'buff:bavaria:老帅铁阵:20:20:1.06:0:200', 0.24),
      ],
    },
    {
      id: 'v39_ty_08_lutzen_battle', y: 1632, m: 11, d: 215, maxY: 1645, art: 'war', actor: 'sweden', target: 'habsburg', req: 'v39_ty_07_breitenfeld',
      title: '吕岑浓雾血战 · 雄狮陨落与大宰相撑局', head: '华伦斯坦复出决战古斯塔夫，瑞典虽胜却痛失雄主，奥克森谢纳力挽狂澜', date: '1632年11月',
      body: '漫天大雾笼罩吕岑战场，瑞典铁骑与华伦斯坦、帕彭海姆血战整日。古斯塔夫二世率骑兵突阵不幸中弹陨落，然瑞军在悲愤中击退帝国军，大宰相奥克森谢纳稳住全局！',
      eff: '瑞典陷入阵痛却激起复仇战意，或古斯塔夫奇迹幸存直逼维也纳。',
      choices: [
        C('奥克森谢纳接掌军政率瑞军血战', '史实 · 瑞典帝国延续欧陆霸业', true, 'buff:sweden:吕岑复仇:22:16:1.10:0:220|gold_months:sweden:2.5', 0.72),
        C('华伦斯坦趁雾反推夺回中德主动', '架空 · 帝国大元帅乘势逆转战局', false, 'buff:habsburg:吕岑逆转:22:16:1.10:0:210', 0.28),
      ],
    },
    {
      id: 'v39_ty_09_nordlingen_france', y: 1635, m: 5, d: 250, maxY: 1648, art: 'austerlitz', actor: 'france', target: 'spain', req: 'v39_ty_08_lutzen_battle',
      title: '诺德林根之变 · 法兰西正式全面参战', head: '西班牙与奥地利联手重创瑞军，黎塞留掀桌宣战将战争推向全欧大决战', date: '1635年5月',
      body: '诺德林根会战后瑞典一度告急，眼看哈布斯堡即将一统中欧，红衣主教黎塞留果断令法兰西王国向西班牙与奥地利全面宣战，宗教战争彻底化作波旁与哈布斯堡的欧陆霸权总决战！',
      eff: '法西奥全面爆发全欧大战，法瑞结盟夹击帝国。',
      choices: [
        C('法兰西全面对西班牙奥地利宣战', '史实 · 法瑞夹击重塑欧洲格局', true, 'war:france:spain:0|war:france:habsburg:0|ally:france:sweden|buff:france:波旁雄师:24:14:1.12:18:240', 0.78),
        C('仅加倍金援瑞典维持代理人战争', '架空 · 保存法兰西本土精锐', false, 'gold_months:france:-2.5|gold_months:sweden:5|buff:sweden:法金铁军:18:14:1.08:0:220', 0.22),
      ],
    },
    {
      id: 'v39_ty_10_rocroi_conde', y: 1643, m: 5, d: 300, maxY: 1652, art: 'cavalry', actor: 'france', target: 'spain', req: 'v39_ty_09_nordlingen_france',
      title: '罗克鲁瓦奇迹 · 终结西班牙大方阵神话', head: '二十一岁大孔代率法国铁骑炮火粉碎西班牙老牌精锐，法兰西加冕欧陆第一', date: '1643年5月',
      body: '西班牙佛兰德精锐越境直逼法国北部要塞罗克鲁瓦。年仅二十一岁的大孔代亲王以闪电两翼骑兵横扫敌骑，继而调集全军野炮近距轰击孤立无援的西班牙大方阵，宣告西班牙百年陆权霸业终结！',
      eff: '法兰西战力飙升并重创西班牙陆军威望。',
      choices: [
        C('大孔代两翼铁骑加近距炮火破方阵', '史实 · 法兰西称霸欧洲大陆百年', true, 'buff:france:罗克鲁瓦大捷:26:14:1.14:0:240|buff:spain:大方阵落幕:-14:-10:0.94:0:200', 0.76),
        C('西班牙大方阵死战突围守住佛兰德', '架空 · 百年铁阵续写不败传奇', false, 'buff:spain:黄金大方阵:20:22:1.04:0:210', 0.24),
      ],
    },
    {
      id: 'v39_ty_11_polish_hussars', y: 1621, m: 9, d: 55, maxY: 1638, art: 'cavalry', actor: 'poland_1618', target: 'ottoman',
      title: '霍京血战 · 波兰翼骑兵力拒奥斯曼大军', head: '老帅霍德凯维奇以三万翼骑兵与哥萨克硬抗苏丹十五万奥斯曼大军', date: '1621年9月',
      body: '奥斯曼苏丹奥斯曼二世亲统十五万大军北扑波兰-立陶宛。联邦大盖特曼霍德凯维奇筑垒德涅斯特河岸，以翼骑兵反冲锋粉碎苏丹三十次猛攻，捍卫东欧门户！',
      eff: '波奥爆发东欧大战，翼骑兵攻防大涨，或双方缔结德涅斯特和约。',
      choices: [
        C('波兰翼骑兵死守霍京反击苏丹', '史实 · 铸就东欧防线不朽威名', true, 'war:ottoman:poland_1618:0|buff:poland_1618:翼骑兵铁壁:22:22:1.12:0:220', 0.70),
        C('签署霍京边境和约共维黑海商路', '架空 · 免于东欧大消耗战', false, 'peace:ottoman:poland_1618|pact:ottoman:poland_1618:7|gold_months:poland_1618:2.5', 0.30),
      ],
    },
    {
      id: 'v39_ty_12_dutch_silver_fleet', y: 1628, m: 9, d: 120, maxY: 1642, art: 'river', actor: 'netherlands', target: 'spain', req: 'v39_ty_02_dutch_truce_end',
      title: '马坦萨斯湾奇袭 · 夺取西班牙白银船队', head: '荷兰提督皮特·海因一战截获全数美洲白银，让联省国库瞬间翻倍', date: '1628年9月',
      body: '荷兰海上奇兵皮特·海因在古巴外海全歼西班牙年度宝藏船队，缴获一千一百余万荷兰盾巨额金银，令马德里军饷断绝、荷兰一举反攻斯海尔托亨博斯！',
      eff: '荷兰获得巨额白银军费并重创西班牙国库。',
      choices: [
        C('白银尽充军饷发动大反攻', '史实 · 海上马车夫财力冠绝全欧', true, 'gold_months:netherlands:5|gold_months:spain:-2.5|buff:netherlands:海权金库:14:14:1.06:28:220', 0.76),
        C('分红东印度公司扩张全球商贸', '架空 · 铸就跨洋商业帝国', false, 'gold_months:netherlands:6|buff:netherlands:全球商团:6:12:1.04:22:240', 0.24),
      ],
    },
    {
      id: 'v39_ty_13_brandenburg_elector', y: 1640, m: 12, d: 275, maxY: 1655, art: 'cavalry', actor: 'brandenburg_1618', target: null,
      title: '大选侯即位 · 普鲁士常备军诞生', head: '腓特烈·威廉目睹领土惨遭蹂躏，痛定思痛锻造铁纪常备陆军', date: '1640年12月',
      body: '三十年战争中勃兰登堡沦为列强过境的焦土。年仅二十岁的大选侯即位后励精图治，创设消费税与中央军务署，打造出日后震撼欧洲的普鲁士军魂雏形！',
      eff: '勃兰登堡-普鲁士陆军战力与财政大幅跃升。',
      choices: [
        C('创设常备陆军与中央军务署', '史实 · 普鲁士百年崛起起点', true, 'buff:brandenburg_1618:大选侯新军:22:18:1.10:0:260|gold_months:brandenburg_1618:3', 0.78),
        C('大兴波罗的海贸易与柯尼斯堡港', '架空 · 打造北欧商业海权', false, 'gold_months:brandenburg_1618:4.5|buff:brandenburg_1618:波罗的海商港:8:12:1.04:24:220', 0.22),
      ],
    },
    {
      id: 'v39_ty_14_russia_smolensk', y: 1632, m: 10, d: 205, maxY: 1646, art: 'siege', actor: 'russia_1618', target: 'poland_1618',
      title: '斯摩棱斯克战争 · 俄军新制兵团出击', head: '罗曼诺夫沙皇整编欧式火枪骑兵团，趁联邦换代反攻西陲名城', date: '1632年10月',
      body: '经历混乱时代十余年休养，俄罗斯沙皇国已练成首批欧式「新制步骑团」，舍因大军携重炮直扑斯摩棱斯克，与波兰新王瓦迪斯瓦夫四世展开东欧决战！',
      eff: '俄波爆发西陲攻城战，或双方和平定界专心发展。',
      choices: [
        C('新制步骑团猛攻斯摩棱斯克', '史实 · 俄罗斯开启近代化军事转型', true, 'war:russia_1618:poland_1618:0|buff:russia_1618:新制火枪团:18:12:1.06:0:200', 0.68),
        C('与波兰缔结波利亚诺夫卡永久和约', '架空 · 东欧和平共拓西伯利亚', false, 'pact:russia_1618:poland_1618:8|gold_months:russia_1618:3.5', 0.32),
      ],
    },
    {
      id: 'v39_ty_15_england_fleet', y: 1637, m: 10, d: 265, maxY: 1652, art: 'river', actor: 'england_1618', target: 'netherlands',
      title: '海上君主号下水 · 英伦海权觉醒', head: '百门巨炮三层战列舰震撼北海，英格兰与荷兰展开北海霸权暗战', date: '1637年10月',
      body: '英国建造空前宏伟的「海上君主号」百炮战列舰，克伦威尔新模范军与海军革新亦渐成气候，不列颠正迈向未来海洋帝国之路。',
      eff: '英格兰海军与工业大幅提升。',
      choices: [
        C('大建重型战列舰队宣示北海主权', '史实 · 奠定皇家海军三层巨舰传统', true, 'buff:england_1618:海上君主舰:12:14:1.04:32:250|gold_months:england_1618:2.5', 0.74),
        C('渡海介入德意志大陆新教战事', '架空 · 英军登陆莱茵河支援盟友', false, 'ally:england_1618:netherlands|buff:england_1618:大陆远征军:18:12:1.08:16:210', 0.26),
      ],
    },
    {
      id: 'v39_ty_16_venice_adriatic', y: 1626, m: 6, d: 105, maxY: 1645, art: 'river', actor: 'venice_1618', target: 'ottoman',
      title: '亚得里亚海盾牌 · 威尼斯军械库总动员', head: '流水线战船工厂日产一舰，威尼斯联合教皇与意邦护卫地中海商道', date: '1626年6月',
      body: '面对西班牙陆上压力与奥斯曼地中海舰队威胁，威尼斯军械库开足马力打造加莱亚斯重炮战船，以海权维系千年商都尊严。',
      eff: '威尼斯强化海军与商业收入。',
      choices: [
        C('扩建军械库联结意邦稳固地中海', '史实 · 亚得里亚海运繁荣不绝', true, 'ally:venice_1618:papal_1618|gold_months:venice_1618:3.5|buff:venice_1618:军械库舰队:10:16:1.04:26:230', 0.74),
        C('出击爱琴海与奥斯曼争夺岛链', '架空 · 提前引爆克里特海战', false, 'war:venice_1618:ottoman:0|buff:venice_1618:爱琴海远征:14:10:1.06:30:200', 0.26),
      ],
    },
    {
      id: 'v39_ty_17_ottoman_murad', y: 1635, m: 8, d: 255, maxY: 1648, art: 'siege', actor: 'ottoman', target: 'habsburg',
      title: '铁腕苏丹穆拉德四世中兴', head: '肃清耶尼切里兵变、亲征重夺巴格达，奥斯曼战鼓再震多瑙河', date: '1635年8月',
      body: '少年即位的穆拉德四世以雷霆手段整顿腐败与军纪，帝国财政扭亏为盈、火炮与新军战力大复。趁维也纳深陷西欧大战，苏丹将目光投向匈牙利！',
      eff: '奥斯曼全面中兴，可选北伐维也纳或稳固近东财赋。',
      choices: [
        C('整军经武稳固欧亚商贸与巴尔干', '史实 · 帝国迎来十七世纪强盛中兴', true, 'gold_months:ottoman:4|buff:ottoman:苏丹中兴:18:16:1.08:16:240', 0.68),
        C('趁奥地利苦战瑞典奇袭维也纳', '架空 · 提前五十年兵临多瑙河名城', false, 'war:ottoman:habsburg:0|buff:ottoman:新月西征:24:10:1.12:0:210', 0.32),
      ],
    },
    {
      id: 'v39_ty_18_saxony_prague_peace', y: 1635, m: 5, d: 245, maxY: 1648, art: 'peace', actor: 'saxony_1618', target: 'habsburg', req: 'v39_ty_07_breitenfeld',
      title: '布拉格和约 · 萨克森的艰难转身', head: '德意志饱经十七年兵燹，萨克森选侯试图与皇帝议和恢复帝国和平', date: '1635年5月',
      body: '面对德意志人口锐减、田园荒芜的惨象，萨克森选侯约翰·格奥尔格与皇帝在布拉格谈判和解，力图保境安民。',
      eff: '萨克森与奥地利议和休养，或继续追随瑞典血战到底。',
      choices: [
        C('签署布拉格和约保境安民', '史实 · 暂息萨克森战火恢复民生', true, 'peace:saxony_1618:habsburg|pact:saxony_1618:habsburg:6|gold_months:saxony_1618:3', 0.70),
        C('坚守新教同盟协同法瑞进击', '架空 · 德意志新教军团继续征战', false, 'ally:saxony_1618:sweden|buff:saxony_1618:德累斯顿铁军:16:14:1.08:0:200', 0.30),
      ],
    },
    {
      id: 'v39_ty_19_swiss_independence', y: 1646, m: 10, d: 325, maxY: 1656, art: 'peace', actor: 'switzerland_1618', target: 'habsburg',
      title: '韦特施泰因出使明斯特 · 瑞士永久中立', head: '全欧战火纷飞唯独阿尔卑斯安宁如故，瑞士借和会赢得完全独立地位', date: '1646年10月',
      body: '巴塞尔市长韦特施泰因亲赴明斯特和会据理力争，令神圣罗马帝国与全欧列强正式承认瑞士联邦独立主权与中立金融地位。',
      eff: '瑞士财政、守御与外交声望跃升。',
      choices: [
        C('在和会上锁定瑞士独立与永久中立', '史实 · 奠定数百年和平富裕根基', true, 'pact:switzerland_1618:habsburg:10|gold_months:switzerland_1618:4|buff:switzerland_1618:阿尔卑斯中立:8:24:1.04:0:260', 0.80),
        C('扩编雇佣方阵干预莱茵河争霸', '架空 · 瑞士长矛重现欧洲沙场', false, 'buff:switzerland_1618:长矛劲旅:22:18:1.10:0:210', 0.20),
      ],
    },
    {
      id: 'v39_ty_20_westphalia_peace', y: 1648, m: 10, d: 350, maxY: 1660, art: 'peace', actor: 'france', target: 'habsburg', req: 'v39_ty_10_rocroi_conde',
      title: '威斯特伐利亚和约 · 近代主权国家诞生', head: '三十年浩劫落幕，主权平等与欧陆均势体系正式确立', date: '1648年10月',
      body: '明斯特与奥斯纳布吕克钟声齐鸣！法瑞赢得广袤战略领地，荷兰与瑞士获完全独立，神圣罗马帝国诸侯拥有外交主权，近代国际法体系由此诞生！',
      eff: '欧洲迎来战后重建红利，或波旁继续扩张直指全欧霸权。',
      choices: [
        C('缔结威斯特伐利亚主权新秩序', '史实 · 息兵重建开启近代国际体系', true, 'peace:france:habsburg|peace:sweden:habsburg|gold_months:france:4.5|gold_months:sweden:4', 0.76),
        C('拒绝止步挥师直取维也纳一统西欧', '架空 · 太阳王前夜提前引爆欧陆大战', false, 'buff:france:霸权总攻:24:12:1.12:16:240', 0.24),
      ],
    },
  ]),

  // ==================== 6. seven_years_1756 (20 events) ====================
  ...buildScenarioChain('seven_years_1756', ART, [
    {
      id: 'v39_sy_01_pirna_saxony', y: 1756, m: 10, d: 18, maxY: 1764, art: 'austerlitz', actor: 'prussia', target: 'poland_saxony',
      title: '先发制人奇袭萨克森 · 皮尔纳受降', head: '腓特烈大帝抢在反普联军合围前闪击德累斯顿，收编萨克森兵库', date: '1756年10月',
      body: '获知法奥俄密谋瓜分普鲁士后，腓特烈二世果断不宣而战突入萨克森，于洛博西茨击退奥军援兵，迫使皮尔纳萨克森军全军投降，夺占富饶易北河基地！',
      eff: '普鲁士猛攻波兰-萨克森并强化开局突击。',
      choices: [
        C('闪击德累斯顿抢占易北河先手', '史实 · 打破敌军合围时间表', true, 'war:prussia:poland_saxony:0|buff:prussia:先发制人:22:10:1.14:0:210|gold_months:prussia:2.5', 0.78),
        C('稳守西里西亚边境静待法奥进攻', '架空 · 保全外交颜面打防御战', false, 'buff:prussia:西里西亚铁壁:10:22:1.04:0:200', 0.22),
      ],
    },
    {
      id: 'v39_sy_02_rossbach', y: 1757, m: 11, d: 55, maxY: 1765, art: 'cavalry', actor: 'prussia', target: 'france', req: 'v39_sy_01_pirna_saxony',
      title: '罗斯巴赫奇迹 · 塞德里茨铁骑半日破法军', head: '二万二千普军以斜行机动加骑兵奇袭，不到两小时击溃四万法德联军', date: '1757年11月',
      body: '法军苏比斯亲王企图迂回普军侧翼，却不知正中腓特烈下怀！普军依托丘陵隐蔽转进，塞德里茨三十八个骑兵中队如雷霆扑下，普军仅伤亡五百即大破法军一万！',
      eff: '普鲁士野战威望与突击飙升，震撼巴黎凡尔赛。',
      choices: [
        C('塞德里茨重骑配合斜行阵破法', '史实 · 欧洲战史最完美闪电机动战', true, 'war:prussia:france:0|buff:prussia:罗斯巴赫神威:28:12:1.16:0:210', 0.78),
        C('法军谨慎列阵依托炮兵稳扎稳打', '架空 · 避免冒进消耗普军有限兵力', false, 'buff:france:稳健线列:16:18:1.04:0:200', 0.22),
      ],
    },
    {
      id: 'v39_sy_03_leuthen', y: 1757, m: 12, d: 72, maxY: 1765, art: 'austerlitz', actor: 'prussia', target: 'austria', req: 'v39_sy_02_rossbach',
      title: '洛伊滕大捷 · 军事史上斜行阵法巅峰', head: '短短一月疾驰三百公里，三万六千普军斜行卷击粉碎六万六千奥军', date: '1757年12月',
      body: '刚破法军，腓特烈马不停蹄急行军回救西里西亚！在冰天雪地的洛伊滕，普军利用起伏地形将主力隐蔽集中于奥军脆弱左翼，从侧面层层卷击，拿破仑赞其为「机动与决断的杰作」！',
      eff: '普鲁士爆发绝世战力重创奥军主力。',
      choices: [
        C('严冬急行军以斜行阵卷击洛伊滕', '史实 · 收复西里西亚令全欧敬畏', true, 'buff:prussia:洛伊滕杰作:28:14:1.16:0:220|buff:austria:洛伊滕震动:-10:-10:0.95:0:170', 0.76),
        C('道恩元帅坚壁布雷斯劳拖垮普军', '架空 · 奥地利以稳制快化险为夷', false, 'buff:austria:道恩稳守:12:24:1.04:0:210', 0.24),
      ],
    },
    {
      id: 'v39_sy_04_pitt_subsidies', y: 1758, m: 4, d: 95, maxY: 1766, art: 'peace', actor: 'britain', target: 'prussia',
      title: '英普条约 · 老皮特巨额金援与全球海战', head: '威廉·皮特宣告「在德意志赢取美洲」，英国每年向普鲁士提供海量黄金', date: '1758年4月',
      body: '英国战时首相老皮特洞悉大战略精髓：以皇家海军封锁并夺取法国全球殖民地，同时源源不断向腓特烈大帝输送黄金军费，将法兰西死死拖在德意志战场！',
      eff: '英普结盟共享巨额军费与全球贸易红利。',
      choices: [
        C('签署英普金援条约联手制法', '史实 · 黄金配铁血铸就大英霸业', true, 'ally:britain:prussia|gold_months:prussia:5|gold_months:britain:3|buff:britain:全球海战大略:14:14:1.06:28:240', 0.80),
        C('英军亲自大规模登陆汉诺威决战', '架空 · 不列颠红衫军正面出击欧陆', false, 'buff:britain:红衫远征军:20:14:1.10:16:210', 0.20),
      ],
    },
    {
      id: 'v39_sy_05_quiberon_bay', y: 1759, m: 11, d: 155, maxY: 1768, art: 'river', actor: 'britain', target: 'france', req: 'v39_sy_04_pitt_subsidies',
      title: '基伯龙湾风暴海战 · 奇迹之年', head: '霍克上将冒飓风礁石奇袭法国大西洋舰队，彻底粉碎法军登陆英伦图谋', date: '1759年11月',
      body: '1759年被称为大不列颠「奇迹之年」：魁北克、明登、拉各斯捷报频传，霍克提督更在狂风巨浪的基伯龙湾追歼法国舰队，皇家海军自此称霸大洋一百五十年！',
      eff: '大不列颠海军达到顶峰并重创法国海权。',
      choices: [
        C('霍克冒风暴猛攻基伯龙湾', '史实 · 彻底锁死法国大西洋港口', true, 'buff:britain:奇迹之年海权:18:16:1.06:36:250|buff:france:海权受挫:-8:-8:0.96:-20:190', 0.78),
        C('法军舰队依托布雷斯特炮台死守', '架空 · 保存实力打破交持久海战', false, 'buff:france:大西洋破交:10:14:1.04:22:210', 0.22),
      ],
    },
    {
      id: 'v39_sy_06_kunersdorf', y: 1759, m: 8, d: 140, maxY: 1767, art: 'borodino', actor: 'russia', target: 'prussia', req: 'v39_sy_03_leuthen',
      title: '库纳斯多夫血战 · 俄奥联军痛击腓特烈', head: '萨尔特科夫与劳顿依托砂丘炮火顽强顶住猛攻，普鲁士遭遇最惨烈重创', date: '1759年8月',
      body: '奥得河畔库纳斯多夫，俄军官兵以惊人韧性硬扛普军精锐步兵冲击，奥地利猛将劳顿更在关键时刻率重骑侧击，腓特烈险些丧命，柏林门户大开！',
      eff: '俄奥反攻势头大盛，普鲁士陷入绝境考验。',
      choices: [
        C('俄奥协同以重炮和劳顿铁骑反扑', '史实 · 普鲁士濒临亡国边缘', true, 'buff:russia:库纳斯多夫大捷:24:18:1.08:0:220|buff:austria:劳顿奇功:20:14:1.10:0:210', 0.74),
        C('腓特烈见好就收及时止攻保全精锐', '架空 · 普军避免惨重伤亡稳住奥得河', false, 'buff:prussia:奥得河稳退:14:20:1.08:0:200', 0.26),
      ],
    },
    {
      id: 'v39_sy_07_berlin_raid', y: 1760, m: 10, d: 185, maxY: 1769, art: 'cavalry', actor: 'russia', target: 'prussia', req: 'v39_sy_06_kunersdorf',
      title: '俄奥联军奇袭柏林 · 普鲁士至暗时刻', head: '哥萨克与奥地利轻骑一度占领普鲁士首都柏林四日，勒索军费焚毁兵工厂', date: '1760年10月',
      body: '当腓特烈转战西里西亚之际，俄军托特莱本与奥军拉西趁虚突入柏林！尽管四日后闻普王回师便即撤离，普鲁士国库与军工已逼近极限。',
      eff: '俄奥掠获军费、普鲁士爆发背水死战的铁血意志。',
      choices: [
        C('哥萨克突袭柏林震慑全欧', '史实 · 考验普鲁士最后钢铁神经', true, 'gold_months:russia:3|gold_months:prussia:-2|buff:prussia:背水卫国:20:22:1.10:0:210', 0.72),
        C('齐滕老将及时回防首都外围阻击', '架空 · 保全柏林兵工厂完好无损', false, 'buff:prussia:齐滕护都:18:22:1.12:0:200', 0.28),
      ],
    },
    {
      id: 'v39_sy_08_bourbon_pact', y: 1761, m: 8, d: 215, maxY: 1770, art: 'river', actor: 'spain_1756', target: 'britain', req: 'v39_sy_05_quiberon_bay',
      title: '波旁家族盟约 · 西班牙加入对英海战', head: '卡洛斯三世忧惧大英独霸海洋，法西联合舰队重燃大西洋与伊比利亚战火', date: '1761年8月',
      body: '英国在北美与加勒比横扫法属殖民地，西班牙国王卡洛斯三世决心与法国缔结第三次《波旁家族盟约》，联合海军对抗英国，并施压英国传统盟友葡萄牙！',
      eff: '法西结盟对英葡开战，全球海战规模再升级。',
      choices: [
        C('缔结波旁家族盟约宣战大不列颠', '史实 · 法西联合挑战皇家海军', true, 'ally:france:spain_1756|war:spain_1756:britain:0|war:spain_1756:portugal_1756:0|buff:spain_1756:波旁联合舰队:16:12:1.06:24:210', 0.72),
        C('保持中立充当欧陆调停者坐收商利', '架空 · 避免失去哈瓦那与马尼拉', false, 'gold_months:spain_1756:4.5|pact:spain_1756:britain:8', 0.28),
      ],
    },
    {
      id: 'v39_sy_09_miracle_brandenburg', y: 1762, m: 1, d: 240, maxY: 1772, art: 'peace', actor: 'russia', target: 'prussia', req: 'v39_sy_07_berlin_raid',
      title: '勃兰登堡奇迹 · 圣彼得堡和约', head: '俄国女皇伊丽莎白逝世，崇拜腓特烈的新沙皇即刻停战退还东普鲁士', date: '1762年1月',
      body: '山穷水尽的腓特烈大帝已准备服毒殉国之际，圣彼得堡传来惊天巨变：俄皇更迭，新朝立刻终止对普战争并无条件归还东普鲁士，瑞典亦随即退出，反普包围网土崩瓦解！',
      eff: '俄普停战缔约普鲁士绝地逢生，或俄军坚持打完最后一击。',
      choices: [
        C('圣彼得堡媾和缔造勃兰登堡奇迹', '史实 · 普鲁士死里逃生反攻奥地利', true, 'peace:russia:prussia|peace:sweden:prussia|pact:russia:prussia:8|buff:prussia:勃兰登堡奇迹:26:18:1.14:0:240', 0.74),
        C('俄国元老院力主继续进击柏林', '架空 · 苏沃洛夫领军终结普鲁士', false, 'buff:russia:决战柏林:24:12:1.12:0:220', 0.26),
      ],
    },
    {
      id: 'v39_sy_10_portugal_pombal', y: 1762, m: 5, d: 255, maxY: 1772, art: 'siege', actor: 'portugal_1756', target: 'spain_1756', req: 'v39_sy_08_bourbon_pact',
      title: '奇妙战争 · 蓬巴尔侯爵与英葡焦土抗西', head: '面对法西联军入侵，葡萄牙以山地坚壁清野与英军协防零伤亡拖垮敌师', date: '1762年5月',
      body: '西法四万大军企图闪击里斯本，蓬巴尔侯爵与利珀伯爵动员全民坚壁清野，把山地险道化为敌军补给噩梦，几乎未打大会战便迫使入侵者饥疲撤退！',
      eff: '葡萄牙防御大涨并与英国铁盟。',
      choices: [
        C('行山地焦土与英军协防里斯本', '史实 · 以弱胜强挫败法西入侵', true, 'ally:portugal_1756:britain|buff:portugal_1756:伊比利亚铁壁:14:26:1.06:16:220', 0.76),
        C('被迫屈服关闭里斯本对英港口', '架空 · 退出海权争霸换取陆上和平', false, 'peace:spain_1756:portugal_1756|gold_months:portugal_1756:2.5', 0.24),
      ],
    },
    {
      id: 'v39_sy_11_suvorov_rise', y: 1761, m: 9, d: 220, maxY: 1775, art: 'cavalry', actor: 'russia', target: null,
      title: '青年苏沃洛夫崛起 · 俄军战术革新', head: '鲁缅采夫与苏沃洛夫在七年战争洗礼中锻造纵队刺刀冲击绝技', date: '1761年9月',
      body: '历经与普鲁士精锐的血火锤炼，俄罗斯陆军涌现鲁缅采夫与常胜军神苏沃洛夫等一代名将，俄国正式迈入欧洲头号陆军强国之列。',
      eff: '俄罗斯陆军攻防与士气全面提升。',
      choices: [
        C('全面推广鲁缅采夫与苏沃洛夫操典', '史实 · 打造横扫欧亚的沙俄铁军', true, 'buff:russia:常胜军魂:20:16:1.10:0:250', 0.78),
        C('大兴波罗的海造船厂强化海军', '架空 · 俄国双翼并进争霸北洋', false, 'buff:russia:彼得海魂:10:12:1.04:28:230', 0.22),
      ],
    },
    {
      id: 'v39_sy_12_maria_theresa_reform', y: 1758, m: 7, d: 110, maxY: 1772, art: 'peace', actor: 'austria', target: null,
      title: '特蕾莎改革 · 奥地利炮兵与军校新制', head: '列支敦士登公爵铸造全欧最强轻量化野战炮，特蕾莎军校培育新一代军官', date: '1758年7月',
      body: '玛丽亚·特蕾莎女皇打破封建割据，推行中央税制并重资打造全欧精度最高的奥地利炮兵体系，令哈布斯堡王朝焕发新生！',
      eff: '奥地利财政与炮兵攻城能力跃升。',
      choices: [
        C('重金革新炮兵与中央税政', '史实 · 铸就全欧第一炮兵与稳固财政', true, 'gold_months:austria:3.5|buff:austria:特蕾莎炮兵:18:18:1.06:0:250', 0.78),
        C('加倍补贴巴伐利亚与萨克森盟友', '架空 · 打造德意志南方铁盟', false, 'ally:austria:bavaria_1756|gold_months:bavaria_1756:3|buff:austria:帝国盟主:14:16:1.04:0:210', 0.22),
      ],
    },
    {
      id: 'v39_sy_13_choiseul_navy', y: 1761, m: 10, d: 225, maxY: 1775, art: 'river', actor: 'france', target: 'britain', req: 'v39_sy_05_quiberon_bay',
      title: '舒瓦瑟尔重建法国海军 · 蓄力复仇', head: '巴黎民众捐献战列舰，法兰西开启七十四门巨舰标准化复兴计划', date: '1761年10月',
      body: '痛定思痛的法国首席大臣舒瓦瑟尔号召全国省市捐资造船，并革新炮兵与海军设计，为日后在大西洋挑战大不列颠埋下火种。',
      eff: '法兰西海军与工业产能强力复苏。',
      choices: [
        C('全国捐舰推进74门战列舰复兴', '史实 · 重建波旁远洋海军实力', true, 'gold_months:france:3|buff:france:波旁复兴舰队:14:12:1.06:28:240', 0.76),
        C('放弃海权将全部预算投入陆军', '架空 · 专攻莱茵与低地大陆霸权', false, 'buff:france:大陆铁军:22:14:1.10:0:220', 0.24),
      ],
    },
    {
      id: 'v39_sy_14_ottoman_neutrality', y: 1759, m: 5, d: 130, maxY: 1772, art: 'peace', actor: 'ottoman_1756', target: 'prussia',
      title: '腓特烈密使赴君堡 · 奥斯曼战略抉择', head: '普鲁士重金游说苏丹夹击奥俄，贤明大维齐尔拉格普帕夏审慎权衡', date: '1759年5月',
      body: '苦战奥俄的腓特烈大帝屡遣密使赴君士坦丁堡，力劝奥斯曼帝国趁维也纳与圣彼得堡精锐西调之际出兵匈牙利与黑海。',
      eff: '奥斯曼维持和平坐收商贸红利，或铁骑西征奇袭奥俄后背。',
      choices: [
        C('采拉格普之谏保境安民休养国力', '史实 · 避免过早卷入欧陆混战', true, 'gold_months:ottoman_1756:4|pact:ottoman_1756:prussia:6|buff:ottoman_1756:贤相治世:8:18:1.04:12:230', 0.66),
        C('响应普鲁士之约北伐多瑙河与黑海', '架空 · 突袭奥俄侧翼改写七年战争', false, 'war:ottoman_1756:austria:0|war:ottoman_1756:russia:0|buff:ottoman_1756:多瑙河奇袭:22:10:1.10:14:210', 0.34),
      ],
    },
    {
      id: 'v39_sy_15_denmark_armed_neutral', y: 1758, m: 6, d: 105, maxY: 1772, art: 'river', actor: 'denmark_1756', target: 'sweden',
      title: '伯恩斯托夫北欧武装中立 · 海贸暴富', head: '丹麦与荷兰严守中立承接欧陆转口航运，哥本哈根商船满载而归', date: '1758年6月',
      body: '当欧陆列强焦头烂额之际，丹麦名相伯恩斯托夫巧妙周旋英法俄之间，高举武装中立大旗大发航运贸易财。',
      eff: '丹麦与荷兰财政海军稳步增长。',
      choices: [
        C('高举北欧武装中立大兴远洋商运', '史实 · 哥本哈根迎来黄金贸易期', true, 'gold_months:denmark_1756:4.5|pact:denmark_1756:sweden:8|buff:denmark_1756:武装中立:8:16:1.04:20:240', 0.78),
        C('乘瑞典兵困波美拉尼亚收复斯科讷', '架空 · 北欧宿敌再燃战火', false, 'war:denmark_1756:sweden:0|buff:denmark_1756:收复斯科讷:18:10:1.08:18:190', 0.22),
      ],
    },
    {
      id: 'v39_sy_16_sardinia_alpine', y: 1759, m: 3, d: 120, maxY: 1774, art: 'siege', actor: 'sardinia_1756', target: 'naples_1756',
      title: '亚平宁均衡 · 撒丁与那不勒斯开明革新', head: '意大利诸邦远离中欧焦土，博吉诺与塔努奇推行启蒙法治与海港建设', date: '1759年3月',
      body: '因法奥历史性结盟，意大利百年来首次免沦为欧洲列强战场。撒丁与两西西里趁机大修海港、兴办炮兵学院与启蒙改革。',
      eff: '撒丁与两西西里共享和平发展红利。',
      choices: [
        C('亚平宁诸邦互保共兴地中海贸易', '史实 · 启蒙时代意大利经济繁荣', true, 'ally:sardinia_1756:naples_1756|gold_months:sardinia_1756:3.5|gold_months:naples_1756:3.5', 0.76),
        C('撒丁军备南向谋求亚平宁主导权', '架空 · 提前开启意大利统一角逐', false, 'war:sardinia_1756:naples_1756:0|buff:sardinia_1756:皮埃蒙特雄师:18:12:1.08:12:200', 0.24),
      ],
    },
    {
      id: 'v39_sy_17_netherlands_trade', y: 1759, m: 7, d: 135, maxY: 1774, art: 'peace', actor: 'netherlands_1756', target: 'britain',
      title: '阿姆斯特丹金融中心 · 战争债券狂潮', head: '列强争相赴荷兰举债筹措军费，联省银行家稳坐欧洲资本核心', date: '1759年7月',
      body: '七年战争耗资数亿银元，英国、奥地利与法国无不依赖阿姆斯特丹资本市场发行战争国债，荷兰虽陆军低调却稳握全欧金融命脉。',
      eff: '荷兰财政大增并强化海军护航。',
      choices: [
        C('稳守中立放贷列强坐收金融巨利', '史实 · 阿姆斯特丹稳居欧洲金库', true, 'gold_months:netherlands_1756:5|buff:netherlands_1756:金融霸权:6:14:1.04:18:240', 0.76),
        C('联合法国抗议英国海上搜查权', '架空 · 提前引爆第四次英荷海战', false, 'war:netherlands_1756:britain:0|buff:netherlands_1756:北海反击:14:12:1.06:28:200', 0.24),
      ],
    },
    {
      id: 'v39_sy_18_hubertusburg', y: 1763, m: 2, d: 280, maxY: 1775, art: 'peace', actor: 'prussia', target: 'austria', req: 'v39_sy_09_miracle_brandenburg',
      title: '胡贝图斯堡和约 · 普鲁士跻身欧洲五大强权', head: '普奥归还占领地并确认西里西亚永归普鲁士，德意志双雄并立格局成型', date: '1763年2月',
      body: '血战七载，普鲁士以弹丸小邦硬扛三大帝国岿然不倒，永久保住工业富饶的西里西亚，从此与英法奥俄并称「欧洲五大列强」！',
      eff: '普奥停战各自步入启蒙建设，或普鲁士乘胜彻底压倒奥地利。',
      choices: [
        C('签署胡贝图斯堡和约确立列强地位', '史实 · 腓特烈大帝威名冠绝全欧', true, 'peace:prussia:austria|peace:prussia:poland_saxony|gold_months:prussia:4.5|buff:prussia:欧陆五大列强:18:18:1.10:0:260', 0.76),
        C('拒绝媾和乘俄退兵直扑维也纳', '架空 · 提前百年强推德意志统一', false, 'buff:prussia:德意志铁血:24:12:1.14:0:230', 0.24),
      ],
    },
    {
      id: 'v39_sy_19_paris_treaty_1763', y: 1763, m: 2, d: 285, maxY: 1775, art: 'river', actor: 'britain', target: 'france', req: 'v39_sy_05_quiberon_bay',
      title: '巴黎和约 · 日不落大英第一帝国诞生', head: '法国退出北美与印度争霸，大不列颠登顶全球海洋与殖民霸主', date: '1763年2月',
      body: '《巴黎和约》墨迹未干，英国囊括加拿大、密西西比河东岸与印度主导权，全球海洋航道尽悬米字旗！',
      eff: '大英帝国迎来工业革命前夜的空前国库与海权红利。',
      choices: [
        C('缔结巴黎和约收割全球海贸红利', '史实 · 开启大英百年海洋霸权', true, 'peace:britain:france|peace:britain:spain_1756|gold_months:britain:5|buff:britain:日不落海权:16:16:1.06:34:280', 0.78),
        C('继续封锁法国海岸彻底摧毁波旁', '架空 · 皇家海军扩大全面海战', false, 'buff:britain:无敌舰队:16:12:1.06:36:230', 0.22),
      ],
    },
    {
      id: 'v39_sy_20_enlightenment_age', y: 1765, m: 5, d: 330, maxY: 1780, art: 'peace', actor: 'prussia', target: null, req: 'v39_sy_18_hubertusburg',
      title: '启蒙专制与马铃薯新政 · 欧陆复苏', head: '战后普奥俄竞相推行法治、农业革新与兵工学院，欧洲国力跃上新台阶', date: '1765年5月',
      body: '腓特烈大帝在无忧宫推行义务教育、马铃薯推广与司法独立，彻底消除饥荒，将普鲁士铸就为高效精密的近代国家典范。',
      eff: '普鲁士全面跃升经济、科技与综合国力。',
      choices: [
        C('推行启蒙法治与土豆强农新政', '史实 · 藏富于民夯实百年强基', true, 'gold_months:prussia:4.5|buff:prussia:无忧宫治世:14:20:1.08:0:260', 0.80),
        C('扩编重骑与炮兵准备瓜分东欧', '架空 · 普军保持高度战备随时出击', false, 'buff:prussia:常备铁骑:24:14:1.12:0:230', 0.20),
      ],
    },
  ]),

  // ==================== 7. victorian_1836 (20 events) ====================
  ...buildScenarioChain('victorian_1836', ART, [
    {
      id: 'v39_vc_01_queen_victoria', y: 1837, m: 6, d: 25, maxY: 1850, art: 'peace', actor: 'britain', target: null,
      title: '维多利亚女王登基 · 日不落黄金纪元', head: '十八岁女王加冕威斯敏斯特，蒸汽铁路与纺织钢铁引领全球工业浪潮', date: '1837年6月',
      body: '年轻的维多利亚女王登基，帕麦斯顿与皮尔先后掌舵内阁，英国煤炭钢铁产量占全球一半以上，铁甲蒸汽舰队巡弋五大洋！',
      eff: '大英帝国迎来空前工业、财政与海军红利。',
      choices: [
        C('开启维多利亚自由贸易与蒸汽强国', '史实 · 坐稳世界工厂与七海霸主', true, 'gold_months:britain:5|buff:britain:维多利亚盛世:14:16:1.08:30:280', 0.80),
        C('推行帝国关税特惠优先武装殖民军', '架空 · 强化全球陆海直接控制', false, 'buff:britain:帝国红衫铁军:22:16:1.08:22:240', 0.20),
      ],
    },
    {
      id: 'v39_vc_02_oriental_crisis', y: 1839, m: 6, d: 60, maxY: 1852, art: 'siege', actor: 'egypt', target: 'ottoman',
      title: '内齐布战役 · 埃及阿里直逼君堡', head: '易卜拉欣帕夏再破奥斯曼主力，列强干预东方危机一触即发', date: '1839年6月',
      body: '埃及现代化新军在易卜拉欣帕夏率领下大破奥斯曼帝国军，连奥斯曼海军都整支倒戈亚历山大！英俄奥普急忙联手出面干预，以免奥斯曼顷刻解体。',
      eff: '埃及阿里王朝突击大涨，或英奥介入迫使埃及退守尼罗河。',
      choices: [
        C('易卜拉欣乘胜进逼安纳托利亚', '架空倾向 · 埃及现代雄师挑战苏丹', true, 'war:egypt:ottoman:0|buff:egypt:内齐布大捷:24:12:1.12:20:210', 0.62),
        C('接受伦敦公约获埃及世袭统治权', '史实 · 息兵保住埃及现代化硕果', false, 'peace:egypt:ottoman|pact:egypt:ottoman:8|gold_months:egypt:3.5', 0.38),
      ],
    },
    {
      id: 'v39_vc_03_humen_opium', y: 1839, m: 6, d: 65, maxY: 1852, art: 'river', actor: 'qing', target: 'britain',
      title: '虎门销烟 · 东方千年大变局', head: '钦差大臣林则徐虎门当众销毁两万箱鸦片，英军蒸汽铁甲舰东来叩关', date: '道光十九年6月',
      body: '白银外流、兵民疲敝，道光帝派林则徐赴粤禁烟并整修虎门炮台。英国议会以微弱票数通过派舰远征，古老天朝迎来近代最猛烈的文明撞击！',
      eff: '中英爆发鸦片海战，或大清借林则徐魏源早启师夷长技革新。',
      choices: [
        C('虎门销烟严阵迎战英国舰队', '史实 · 林则徐关天培誓死卫海', true, 'war:britain:qing:0|buff:qing:虎门义愤:14:22:1.04:12:220', 0.70),
        C('采魏源策重金购舰仿造洋炮革新', '架空 · 提前三十年开启洋务自强', false, 'gold_months:qing:-2.5|buff:qing:师夷长技:18:18:1.06:24:260', 0.30),
      ],
    },
    {
      id: 'v39_vc_04_mexican_american', y: 1846, m: 4, d: 135, maxY: 1860, art: 'war', actor: 'usa', target: 'mexico_1836',
      title: '昭昭天命 · 美墨战争与西进太平洋', head: '美军沿格兰德河与韦拉克鲁斯两路推进，直指加利福尼亚与两洋霸权', date: '1846年4月',
      body: '得克萨斯并入联邦引爆美墨边界烽火，温菲尔德·斯科特两栖登陆直取墨西哥城，美利坚即将成为横跨大西洋与太平洋的大陆超级强国！',
      eff: '美墨全面开战，或双方和平划界共兴北美铁路。',
      choices: [
        C('斯科特两栖突击打通太平洋海岸', '史实 · 美国跃升两洋大陆强国', true, 'war:usa:mexico_1836:0|buff:usa:昭昭天命:22:12:1.14:16:220', 0.76),
        C('以巨额购地金和平谈判西岸边界', '架空 · 避免北美流血加速建设', false, 'gold_months:usa:-3|gold_months:mexico_1836:4|pact:usa:mexico_1836:8', 0.24),
      ],
    },
    {
      id: 'v39_vc_05_zollverein_prussia', y: 1840, m: 5, d: 80, maxY: 1858, art: 'peace', actor: 'prussia', target: 'austria',
      title: '德意志关税同盟与铁路网 · 普鲁士起飞', head: '统一市场、克虏伯钢厂与军用铁路网令普鲁士工业反超奥地利', date: '1840年5月',
      body: '普鲁士借关税同盟将德意志诸邦经济紧密捆绑，克虏伯后膛钢炮与德雷泽针发枪相继定型，老毛奇更将铁路时刻表融入总参谋部动员体系！',
      eff: '普鲁士工业、科研与陆军机动全面飙升。',
      choices: [
        C('大兴克虏伯兵工与军用铁路网', '史实 · 铸就铁血统一物质基石', true, 'gold_months:prussia:4|buff:prussia:克虏伯铁路:22:16:1.14:0:260', 0.80),
        C('与奥地利和平划分德意志势力圈', '架空 · 双头鹰和平共治中欧', false, 'ally:prussia:austria|gold_months:prussia:3.5', 0.20),
      ],
    },
    {
      id: 'v39_vc_06_revolutions_1848', y: 1848, m: 3, d: 155, maxY: 1862, art: 'borodino', actor: 'france', target: 'austria',
      title: '1848 民族之春 · 席卷全欧的革命浪潮', head: '巴黎、维也纳、柏林、米兰相继风起云涌，梅特涅旧体系轰然崩塌', date: '1848年3月',
      body: '自由主义与民族统一思潮一夜席卷欧洲大陆！拿破仑三世在法兰西崛起，意大利撒丁出兵伦巴第，梅特涅流亡海外，旧维也纳体系彻底改写！',
      eff: '法国与意大利获得革新动员，奥地利面临严峻考验。',
      choices: [
        C('高举民族革新大旗重塑欧陆格局', '史实 · 第二帝国与意德统一序幕拉开', true, 'buff:france:民族浪潮:18:14:1.10:12:220|buff:italy_1836:统一复兴:20:14:1.10:0:220', 0.74),
        C('俄奥联手铁腕镇压稳固神圣同盟', '架空 · 欧洲宪兵延缓旧秩序瓦解', false, 'ally:russia:austria|buff:austria:拉德茨基铁腕:18:22:1.06:0:210', 0.26),
      ],
    },
    {
      id: 'v39_vc_07_crimean_war', y: 1853, m: 10, d: 205, maxY: 1868, art: 'siege', actor: 'russia', target: 'ottoman', req: 'v39_vc_06_revolutions_1848',
      title: '克里米亚战争 · 塞瓦斯托波尔铁血围城', head: '纳希莫夫锡诺普全歼土舰，英法蒸汽铁甲舰队驰援黑海直扑克里米亚', date: '1853年10月',
      body: '沙皇尼古拉一世企图南下博斯普鲁斯海峡，英法深恐俄国独霸地中海迅速组成联军登陆克里米亚！膛线步枪、战地电报与蒸汽铁甲舰宣告近代机械化战争诞生！',
      eff: '英法土联手抗俄决战黑海，或俄奥达成密约和平瓜分巴尔干。',
      choices: [
        C('英法联军驰援奥斯曼决战黑海', '史实 · 终结沙俄欧洲宪兵霸权', true, 'war:russia:ottoman:0|war:britain:russia:0|war:france:russia:0|ally:britain:france|buff:britain:黑海蒸汽舰队:16:14:1.06:26:220', 0.74),
        C('俄国暂缓南进转向远东与中亚开拓', '架空 · 避开英法直面冲突', false, 'pact:russia:ottoman:8|gold_months:russia:3.5|buff:russia:远东开拓:14:14:1.10:0:220', 0.26),
      ],
    },
    {
      id: 'v39_vc_08_black_ships_japan', y: 1853, m: 7, d: 200, maxY: 1872, art: 'river', actor: 'japan', target: 'usa',
      title: '黑船来航与明治维新 · 东亚工业惊雷', head: '佩里蒸汽铁舰震撼浦贺港，日本果断废藩置县富国强兵跃升近代强权', date: '嘉永六年7月',
      body: '美国佩里舰队黑烟滚滚驶入江户湾，彻底惊醒沉睡两百年的列岛。岛津齐彬、胜海舟与维新志士推行文明开化、殖产兴业与近代海军建设，东亚力量天平剧烈倾斜！',
      eff: '日本工业、科研与近代海军爆发式跃升。',
      choices: [
        C('开国维新殖产兴业打造近代海陆军', '史实 · 三十年跃升世界列强', true, 'gold_months:japan:4|buff:japan:明治维新:22:16:1.12:30:280', 0.80),
        C('尊王攘夷闭关死守江户海岸炮台', '架空 · 武士道顽抗黑船代价高昂', false, 'buff:japan:攘夷决死:14:22:1.04:0:200', 0.20),
      ],
    },
    {
      id: 'v39_vc_09_italian_unification', y: 1859, m: 4, d: 235, maxY: 1874, art: 'war', actor: 'italy_1836', target: 'austria', req: 'v39_vc_06_revolutions_1848',
      title: '加富尔外交与红衫军 · 意大利统一', head: '撒丁联法在索尔费里诺破奥，加里波第千人红衫军席卷南意', date: '1859年4月',
      body: '外交奇才加富尔与拿破仑三世密约夹击奥地利，民族英雄加里波第更率千名红衫志愿兵跨海登陆西西里，千年分裂的亚平宁半岛重归统一王国！',
      eff: '意法联军攻奥推动亚平宁统一。',
      choices: [
        C('联法击奥红衫军南北会师统一', '史实 · 意大利王国巍然屹立', true, 'war:italy_1836:austria:0|ally:italy_1836:france|buff:italy_1836:红衫军统一:24:14:1.14:16:230', 0.78),
        C('稳步推进关税同盟和平联邦化', '架空 · 避免流血渐进整合', false, 'gold_months:italy_1836:4|buff:italy_1836:亚平宁商会:10:16:1.06:16:220', 0.22),
      ],
    },
    {
      id: 'v39_vc_10_us_railroad_boom', y: 1862, m: 7, d: 265, maxY: 1880, art: 'peace', actor: 'usa', target: null, req: 'v39_vc_04_mexican_american',
      title: '横贯大陆太平洋铁路 · 新大陆工业巨头', head: '钢铁动脉联通纽约旧金山，北美产能与人口双双迈向全球之巅', date: '1862年7月',
      body: '《太平洋铁路法案》与《宅地法》引爆人类史上最大规模的工业与拓荒狂潮，钢铁、石油与电气革命令美利坚工业总产值直追大英！',
      eff: '美国工业、财政与动员速度全面飙升。',
      choices: [
        C('全力贯通横贯大陆铁路与重工网', '史实 · 崛起为新大陆超级工业强权', true, 'gold_months:usa:5|buff:usa:太平洋大铁路:18:18:1.14:22:280', 0.80),
        C('大建铁甲舰队提前推行门罗海权', '架空 · 掌控西半球两洋制海权', false, 'buff:usa:两洋铁甲舰:14:14:1.06:34:250', 0.20),
      ],
    },
    {
      id: 'v39_vc_11_german_unification', y: 1866, m: 6, d: 295, maxY: 1882, art: 'austerlitz', actor: 'prussia', target: 'austria', req: 'v39_vc_05_zollverein_prussia',
      title: '铁血宰相俾斯麦 · 萨多瓦七周决战', head: '老毛奇三路分进合击以针发枪击溃奥军，德意志帝国呼之欲出', date: '1866年6月',
      body: '俾斯麦断言「当代重大问题只能由铁与血解决」！普鲁士铁路快速投送三路集团军于波希米亚萨多瓦合围奥军，短短七周确立小德意志统一主导权！',
      eff: '普奥爆发七周决战，普鲁士火力与机动登峰造极。',
      choices: [
        C('老毛奇三路合击萨多瓦定德意志', '史实 · 德意志铁血帝国崛起中欧', true, 'war:prussia:austria:0|buff:prussia:铁血合围:28:14:1.16:0:250', 0.78),
        C('奥地利联合南德诸邦发起先制反攻', '架空 · 大德意志方案重现一线生机', false, 'buff:austria:帝国大反攻:22:18:1.08:0:220', 0.22),
      ],
    },
    {
      id: 'v39_vc_12_suez_canal_1869', y: 1869, m: 11, d: 325, maxY: 1886, art: 'river', actor: 'egypt', target: 'britain',
      title: '苏伊士运河通航 · 欧亚海运大动脉', head: '红海与地中海一线贯通，亚欧航程缩短万里重塑全球地缘版图', date: '1869年11月',
      body: '历时十载开凿的苏伊士运河盛大通航！欧亚巨轮无需再绕行好望角，开罗与伦敦围绕运河控制权的金融与海权博弈骤然升温。',
      eff: '埃及与大英获得巨额海贸税源与跨洋投送提速。',
      choices: [
        C('开放国际通航共享欧亚巨额关税', '史实 · 全球航运效率空前飞跃', true, 'gold_months:egypt:4.5|gold_months:britain:4|buff:britain:苏伊士生命线:12:14:1.08:26:240', 0.74),
        C('埃及国有化运河重兵固守西奈', '架空 · 尼罗河强国独掌欧亚咽喉', false, 'gold_months:egypt:5.5|buff:egypt:运河铁卫:16:22:1.06:22:230', 0.26),
      ],
    },
    {
      id: 'v39_vc_13_qing_self_strengthening', y: 1861, m: 8, d: 260, maxY: 1882, art: 'gun', actor: 'qing', target: null, req: 'v39_vc_03_humen_opium',
      title: '自强洋务运动 · 江南制造局与北洋水师', head: '曾国藩左宗棠创办兵工厂、船政局并收复新疆，大清迎来同光中兴', date: '咸丰十一年8月',
      body: '痛定思痛的洋务大臣兴办江南制造总局、福州船政局与汉阳铁厂，左宗棠抬棺西征一举收复新疆一百六十万平方公里山河，东方巨龙奋力追赶蒸汽时代！',
      eff: '大清工业、科技与新式陆海军大幅跃升。',
      choices: [
        C('全力兴办洋务船政与左宗棠西征', '史实 · 同光中兴扭转颓势', true, 'gold_months:qing:3.5|buff:qing:同光洋务:20:20:1.08:24:260', 0.78),
        C('彻底行君主立宪全面工业变革', '架空 · 东方工业巨无霸提前苏醒', false, 'buff:qing:大清维新:24:22:1.12:26:280', 0.22),
      ],
    },
    {
      id: 'v39_vc_14_russia_serf_emancipation', y: 1861, m: 3, d: 255, maxY: 1882, art: 'winter', actor: 'russia', target: null, req: 'v39_vc_07_crimean_war',
      title: '亚历山大二世废除农奴制 · 俄国大改革', head: '克里米亚败绩催生农奴解放与铁路军制革新，俄国工业加速起飞', date: '1861年3月',
      body: '「与其等农奴从下面推翻，不如由上面解放！」亚历山大二世签署解放宣言，实行普遍义务兵役制与西伯利亚大铁路规划，沙俄焕发新生！',
      eff: '俄罗斯人力、工业与财政长期增强。',
      choices: [
        C('解放农奴推行义务兵役与大铁路', '史实 · 释放欧亚巨熊工业潜能', true, 'gold_months:russia:4|buff:russia:大改革时代:18:18:1.10:12:260', 0.78),
        C('专注中亚与高加索铁骑拓边', '架空 · 大博弈步步紧逼印度河', false, 'buff:russia:中亚大博弈:22:12:1.14:0:220', 0.22),
      ],
    },
    {
      id: 'v39_vc_15_sikh_punjab', y: 1845, m: 12, d: 130, maxY: 1860, art: 'war', actor: 'sikh_1836', target: 'britain',
      title: '旁遮普雄狮的考验 · 英锡战争', head: '欧式操练的卡尔萨大军与东印度公司精兵决战萨特莱杰河畔', date: '1845年12月',
      body: '兰吉特·辛格打造的锡克帝国拥有南亚最强炮兵与纪律铁军，却面临大英东印度公司步步蚕食，旁遮普迎来决定南亚次大陆命运的硬仗！',
      eff: '英锡激战旁遮普，或锡克以强军迫英承认自治缓冲。',
      choices: [
        C('卡尔萨铁军血战萨特莱杰河', '史实 · 令英军付惨重代价的强敌', true, 'war:sikh_1836:britain:0|buff:sikh_1836:旁遮普雄狮:22:20:1.08:0:210', 0.68),
        C('整肃宫廷联结阿富汗结成高原防线', '架空 · 西北铁盟令英军止步', false, 'gold_months:sikh_1836:3|buff:sikh_1836:西北防线:16:24:1.06:0:220', 0.32),
      ],
    },
    {
      id: 'v39_vc_16_brazil_pedro_golden', y: 1850, m: 9, d: 175, maxY: 1875, art: 'river', actor: 'brazil_1836', target: 'argentina_1836',
      title: '佩德罗二世盛世 · 南美铁甲舰与咖啡经济', head: '巴西修建南美首批铁路与蒸汽船队，成为西半球最稳固强国之一', date: '1850年9月',
      body: '贤君佩德罗二世亲政后国内安定繁荣，毛阿子爵兴办银行、造船厂与铁路，卡希亚斯公爵与塔曼达雷提督更练出南美第一海陆雄师！',
      eff: '巴西财政与海军强盛，可选和平发展或角逐拉普拉塔霸权。',
      choices: [
        C('大兴毛阿工业铁路与南大西洋海军', '史实 · 巴西帝国步入黄金半世纪', true, 'gold_months:brazil_1836:4.5|buff:brazil_1836:佩德罗盛世:14:16:1.06:24:250', 0.74),
        C('介入拉普拉塔流域争雄阿根廷', '架空 · 南美双雄提前决战巴拉那河', false, 'war:brazil_1836:argentina_1836:0|buff:brazil_1836:巴拉那铁甲舰:20:12:1.08:26:200', 0.26),
      ],
    },
    {
      id: 'v39_vc_17_persia_kabir', y: 1848, m: 10, d: 165, maxY: 1868, art: 'peace', actor: 'persia_1836', target: 'russia',
      title: '阿米尔·卡比尔维新 · 德黑兰自强', head: '伊朗近代伟大首相创办理工学院、常备新军与近代邮政，抵抗英俄夹击', date: '1848年10月',
      body: '身处英俄「大博弈」夹缝的波斯迎来杰出改革家阿米尔·卡比尔，若沙阿力排宫廷守旧掣肘支持其变法，波斯有望重现安息萨珊之强盛！',
      eff: '波斯国库、科研与陆军大幅跃升。',
      choices: [
        C('力挺阿米尔·卡比尔彻底现代化变法', '史实倾向 · 波斯成为中东独立强国', true, 'gold_months:persia_1836:3.5|buff:persia_1836:德黑兰维新:18:20:1.08:0:250', 0.74),
        C('出兵赫拉特重宣波斯历史威权', '架空 · 东进高原引爆边疆冲突', false, 'buff:persia_1836:高原远征:20:12:1.10:0:200', 0.26),
      ],
    },
    {
      id: 'v39_vc_18_siam_mongkut', y: 1851, m: 4, d: 185, maxY: 1875, art: 'peace', actor: 'siam_1836', target: 'britain',
      title: '蒙固王与朱拉隆功变法 · 暹罗独立奇迹', head: '巧借英法殖民缓冲与现代教育税政，成为东南亚唯一免遭殖民的主权王国', date: '1851年4月',
      body: '暹罗蒙固王精通天文与英语外交，审慎开放曼谷商埠、聘请多国顾问整顿海关陆军，在英缅与法印支之间走出惊人独立现代化之路！',
      eff: '暹罗保持和平并大幅增长财政与防卫能力。',
      choices: [
        C('行平衡外交与近代革新保住主权', '史实 · 成为东南亚独立灯塔', true, 'pact:siam_1836:britain:8|gold_months:siam_1836:4|buff:siam_1836:暹罗自强:12:20:1.06:14:250', 0.78),
        C('举兵抗击殖民扩张统一中南半岛', '架空 · 东南亚民族联军奋起一战', false, 'buff:siam_1836:湄南铁骑:20:16:1.08:0:210', 0.22),
      ],
    },
    {
      id: 'v39_vc_19_ethiopia_adwa_prelude', y: 1855, m: 2, d: 215, maxY: 1882, art: 'siege', actor: 'africa_ethiopia', target: 'italy_1836',
      title: '埃塞俄比亚统一与高原火炮工坊', head: '特沃德罗斯二世终结诸侯时代并铸造巨炮，为阿杜瓦独立传奇奠基', date: '1855年2月',
      body: '东非高原群雄归心，埃塞俄比亚统帅集中中央军权、引进近代步枪并依托崇山峻岭练兵，令殖民列强在非洲之角寸步难行！',
      eff: '埃塞俄比亚高原战力与凝聚力大增。',
      choices: [
        C('统一中央军权铸造高原步炮新军', '史实 · 非洲独立尊严永不屈服', true, 'buff:africa_ethiopia:高原雄狮:20:24:1.08:0:250|gold_months:africa_ethiopia:3', 0.78),
        C('联合红海商埠广购欧洲近代枪炮', '架空 · 快速弥合装备代差', false, 'gold_months:africa_ethiopia:-1.5|buff:africa_ethiopia:近代洋枪营:24:18:1.08:0:230', 0.22),
      ],
    },
    {
      id: 'v39_vc_20_second_industrial_rev', y: 1871, m: 1, d: 340, maxY: 1892, art: 'jutland', actor: 'britain', target: null, req: 'v39_vc_01_queen_victoria',
      title: '第二次工业革命 · 电力钢铁与无畏舰曙光', head: '贝塞麦炼钢法、内燃机、海底电缆与全钢战列舰重塑全球霸权天平', date: '1871年1月',
      body: '从蒸汽迈入钢铁与电力纪元！全球大工业竞赛进入白热化，英、德、美、法、俄、日、清各大列强围绕能源、铁路与远洋舰队展开新一轮世纪角逐！',
      eff: '大英与世界工业强国迈入钢铁电气新时代。',
      choices: [
        C('引领全钢战列舰与全球电缆金融网', '史实 · 维多利亚帝国再攀巅峰', true, 'gold_months:britain:5|buff:britain:钢铁电气纪:20:20:1.10:34:280', 0.80),
        C('放宽自治领自治组建联邦共荣体', '架空 · 大英联邦永续动员潜力', false, 'gold_months:britain:6|buff:britain:大英联邦:16:22:1.08:26:280', 0.20),
      ],
    },
  ]),
];
