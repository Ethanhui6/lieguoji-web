/**
 * 《列国纪》v39.1.3 历史事件大扩容 Part 2A（60 条多分支因果链历史事件，覆盖北洋军阀混战 1920、巴巴罗萨 1941、太平洋风云 1941，每部 20 条）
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
  mukden: 'event_mukden_1931',
  marco: 'event_marco_polo_1937',
  songhu: 'scroll_songhu_1937',
  taierzhuang: 'scroll_taierzhuang_1938',
  changsha: 'scroll_changsha_1939',
  hundred: 'scroll_hundred_regiments',
  xian: 'event_xian_1936',
  peace: 'scroll_silkroad_peace',
  barbarossa: 'event_barbarossa_1941',
  moscow: 'event_moscow_winter',
  stalingrad: 'scroll_stalingrad_1942',
  kursk: 'scroll_kursk_1943',
  alamein: 'scroll_el_alamein_1942',
  britain: 'scroll_britain_1940',
  bagration: 'scroll_bagration_1944',
  pearl: 'event_pearl_harbor_1941',
  singapore: 'scroll_singapore_1942',
  midway: 'event_midway_1942',
  leyte: 'scroll_leyte_1944',
  august: 'event_august_storm_1945',
  marne: 'scroll_marne_1914',
  tannenberg: 'scroll_tannenberg_1914',
  verdun: 'scroll_verdun_1916',
  jutland: 'scroll_jutland_1916',
};

export const EVENTS_PART_2A = [
  // ==================== 8. warlords_1920 (20 events) ====================
  ...buildScenarioChain('warlords_1920', ART, [
    {
      id: 'v39_wl_01_zhili_anhui', y: 1920, m: 7, d: 10, maxY: 1926, art: 'marne', actor: 'zhili', target: 'anhui',
      title: '直皖战争 · 涿州会战', head: '曹锟吴佩孚联合奉系夹击京畿，皖系边防军顷刻溃散', date: '1920年7月',
      body: '直系将领吴佩孚自衡阳撤防北上，通电讨伐徐树铮与安福系。奉军张作霖入关助直，直奉联军两路夹攻涿州、杨村，皖系主力五日内土崩瓦解。',
      eff: '直奉联合对皖系全面开战并提升突击力，或段祺瑞屈尊和谈分权。',
      choices: [
        C('直奉联手击溃皖系边防军', '史实 · 直系入主北京控制中央', true, 'ally:zhili:fengtian|war:zhili:anhui:0|buff:zhili:洛阳练兵:18:10:1.10:0:200', 0.78),
        C('暂缓兵戎召京津和平会议', '架空 · 北洋内部妥协分赃', false, 'pact:zhili:anhui:5|gold_months:zhili:2.5', 0.22),
      ],
    },
    {
      id: 'v39_wl_02_yuegui_war', y: 1920, m: 8, d: 24, maxY: 1926, art: 'changsha', actor: 'kmt_gz', target: 'guangxi_1920',
      title: '粤军回师 · 驱逐旧桂系', head: '陈炯明率粤军自漳州西返，克复广州重建护法军政府', date: '1920年8月',
      body: '旧桂系陆荣廷盘踞两广排挤孙中山。援闽粤军趁桂军兵疲粮尽之机誓师回粤，连克潮汕惠州直入珠江三角洲，孙中山重返广州筹建非常大总统府。',
      eff: '广州护法政权猛攻旧桂系收复广东，或以联省自治折冲停火。',
      choices: [
        C('挥师回粤驱逐桂系军阀', '史实 · 广州成为国民革命策源地', true, 'war:kmt_gz:guangxi_1920:0|buff:kmt_gz:回师广东:16:12:1.10:0:210', 0.76),
        C('与桂系划江停火整顿财政', '架空 · 先固闽粤税源再图北伐', false, 'peace:kmt_gz:guangxi_1920|gold_months:kmt_gz:3', 0.24),
      ],
    },
    {
      id: 'v39_wl_03_shanxi_baojing', y: 1920, m: 10, d: 40, maxY: 1928, art: 'peace', actor: 'shanxi_1920', target: null,
      title: '保境安民 · 阎锡山六政三事', head: '山西避开中原混战，兴办太原兵工厂与村本政治', date: '1920年10月',
      body: '阎锡山坐镇表里山河，力推水利、种树、蚕桑与太原兵工厂建设，令晋省在军阀混战乱世中独享数年安宁并积累起强悍山地守军。',
      eff: '山西产能、财政与山地防御稳步增强，或主动出娘子关逐鹿中原。',
      choices: [
        C('保境安民深挖太原工业底蕴', '史实 · 晋绥成为北方稳固堡垒', true, 'ic:shanxi_1920:3|gold_months:shanxi_1920:3|buff:shanxi_1920:表里山河:0:18:1.0:0:260', 0.74),
        C('厉兵秣马准备东出冀豫', '架空 · 提前介入中原霸权角逐', false, 'buff:shanxi_1920:晋军东出:14:6:1.08:0:200', 0.26),
      ],
    },
    {
      id: 'v39_wl_04_sichuan_fangqu', y: 1921, m: 3, d: 65, maxY: 1928, art: 'taierzhuang', actor: 'sichuan_1920', target: 'yunnan_1920',
      title: '川人治川 · 靖国滇军退兵', head: '刘湘杨森联合各路川军，逐出客军开启防区制时代', date: '1921年3月',
      body: '护国护法之后滇黔客军久驻巴蜀引发川人强烈反弹。川军诸将暂抛前嫌联手驱逐客军，随即在天府之国划定防区自收田赋。',
      eff: '川军对滇军开战争夺西南主导权，或川滇联防共御北洋南侵。',
      choices: [
        C('发起川人治川战役驱逐客军', '史实 · 巴蜀自成体系却内斗不止', true, 'war:sichuan_1920:yunnan_1920:0|buff:sichuan_1920:川军勇悍:14:10:1.06:0:200', 0.68),
        C('川滇结成西南护法联军', '架空 · 西南诸省摒弃内耗共图大局', false, 'ally:sichuan_1920:yunnan_1920|gold_months:sichuan_1920:2', 0.32),
      ],
    },
    {
      id: 'v39_wl_05_outer_mongolia_1921', y: 1921, m: 7, d: 88, maxY: 1928, art: 'tannenberg', actor: 'rsfsr_1920', target: 'mongolia_1920',
      title: '库伦风云 · 苏俄红军南下', head: '白俄残部盘踞库伦，苏俄协助蒙古人民革命军进驻草原', date: '1921年7月',
      body: '恩琴白俄骑兵在库伦肆虐后，苏俄远东共和国部队配合苏赫巴托尔武装进占外蒙首府，草原地缘格局就此倒向莫斯科。',
      eff: '苏俄与蒙古结盟并扩大远东影响，或北洋强硬增援察绥边防。',
      choices: [
        C('进驻库伦扶持蒙古亲苏政权', '史实 · 远东缓冲带彻底成型', true, 'ally:rsfsr_1920:mongolia_1920|buff:mongolia_1920:草原新军:12:12:1.10:0:220|tension:8', 0.74),
        C('仅清剿白俄残部撤回西伯利亚', '架空 · 收缩战线集中精力恢复内政', false, 'gold_months:rsfsr_1920:3|pact:rsfsr_1920:mongolia_1920:6', 0.26),
      ],
    },
    {
      id: 'v39_wl_06_fengtian_arsenal', y: 1921, m: 9, d: 105, maxY: 1929, art: 'mukden', actor: 'fengtian', target: null,
      title: '东三省兵工厂 · 奉军近代化', head: '张作霖延聘中外技师扩建沈阳兵工厂，重炮与战机初具规模', date: '1921年9月',
      body: '奉系依托东北丰沛矿产与粮仓，斥巨资打造亚洲规模居首的东三省兵工厂，自产迫击炮、重野炮乃至组建东北海空军，跃居全国火力最强派系。',
      eff: '奉系工业与火炮战力大幅跃升，或将资金转投金融银行稳固奉票。',
      choices: [
        C('全力扩建沈阳兵工厂与东北空军', '史实 · 奉军重炮火力冠绝北洋', true, 'ic:fengtian:4|buff:fengtian:奉系重炮:18:10:1.05:10:260|gold_months:fengtian:-1.5', 0.76),
        C('先稳东三省官银号奉票信用', '架空 · 夯实财政后劲避免通胀', false, 'gold_months:fengtian:4.5|ic:fengtian:2', 0.24),
      ],
    },
    {
      id: 'v39_wl_07_first_zhifeng', y: 1922, m: 4, d: 130, maxY: 1929, art: 'verdun', actor: 'fengtian', target: 'zhili', req: 'v39_wl_01_zhili_anhui',
      title: '第一次直奉战争 · 长辛店决战', head: '直奉分赃破裂大军对决京津，吴佩孚迂回侧击大破奉军', date: '1922年4月',
      body: '张作霖不满直系独揽内阁，亲率十二万奉军入关分三路进攻。吴佩孚以奇兵绕袭长辛店侧后，奉军新兵溃退山海关外，直系跃登北洋巅峰。',
      eff: '直奉全面开战，直军获野战奇袭锐气，或奉军稳扎稳打拒守山海关。',
      choices: [
        C('奉军入关决战长辛店与马厂', '史实 · 直军大胜奉军退保关外', true, 'war:fengtian:zhili:0|buff:zhili:洛阳常胜军:20:14:1.10:0:220|tension:10', 0.76),
        C('张作霖固守关东静待直系内讧', '架空 · 避免首战失利保存精锐', false, 'pact:fengtian:zhili:4|buff:fengtian:关外整军:8:16:1.04:0:220', 0.24),
      ],
    },
    {
      id: 'v39_wl_08_june_16_canton', y: 1922, m: 6, d: 150, maxY: 1928, art: 'xian', actor: 'kmt_gz', target: null, req: 'v39_wl_02_yuegui_war',
      title: '永丰舰蒙难 · 粤局剧变', head: '陈炯明主张联省自治炮轰观音山，孙中山登舰突围重整革命', date: '1922年6月',
      body: '北伐方略与联省自治路线彻底决裂，粤军兵变围攻总统府。孙中山登永丰舰坚持五十余日后赴沪，痛感必须创建真正效忠革命的党军。',
      eff: '广州阵营短暂震荡后加速联俄容共与建军改革，或双方妥协共治广东。',
      choices: [
        C('痛定思痛改组党务筹建革命新军', '史实 · 催生黄埔军校与国民革命军', true, 'buff:kmt_gz:改组新生:16:10:1.08:0:240|gold_months:kmt_gz:-1', 0.78),
        C('与陈炯明折冲实行广东联省自治', '架空 · 缓和内部裂痕保住东南财赋', false, 'gold_months:kmt_gz:3.5|ic:kmt_gz:2', 0.22),
      ],
    },
    {
      id: 'v39_wl_09_northwest_ma', y: 1922, m: 11, d: 175, maxY: 1930, art: 'changsha', actor: 'ma_1920', target: 'xinjiang_1920',
      title: '河西走廊 · 西北骑兵整编', head: '马家军巩固甘青宁防务，杨增新铁腕保境新疆', date: '1922年11月',
      body: '甘青宁诸马借助回汉骑兵牢牢控扼河西通道，而新疆督军杨增新严防外力渗透，西北大地在军阀混战之外维持着微妙平衡。',
      eff: '马家军提升骑兵机动与补给韧性，或联合新疆共筑西北屏障。',
      choices: [
        C('扩编甘青骑兵师控制河西商道', '史实 · 马家骑兵纵横西北高原', true, 'buff:ma_1920:河西铁骑:14:10:1.18:0:240|gold_months:ma_1920:2', 0.70),
        C('甘新缔约互保丝路安宁', '架空 · 西北军政协同抵御外患', false, 'ally:ma_1920:xinjiang_1920|gold_months:xinjiang_1920:2.5', 0.30),
      ],
    },
    {
      id: 'v39_wl_10_caokun_bribery', y: 1923, m: 10, d: 210, maxY: 1930, art: 'peace', actor: 'zhili', target: 'fengtian', req: 'v39_wl_07_first_zhifeng',
      title: '曹锟贿选 · 反直三角同盟', head: '五千银元一票丑闻震动全国，奉皖粤三方暗结反直同盟', date: '1923年10月',
      body: '直系首脑曹锟重金收买国会议员登上大总统宝座，舆论哗然。张作霖、段祺瑞与广州革命政府达成反直默契，直系陷入四面楚歌。',
      eff: '奉系与广州结成战略默契并削弱直系民望，或吴佩孚力谏节制收敛锋芒。',
      choices: [
        C('曹锟登台激化全国反直风暴', '史实 · 反直三角同盟合流围直', true, 'ally:fengtian:anhui|gold_months:zhili:-2|buff:fengtian:雪耻复仇:16:10:1.08:0:220|tension:10', 0.74),
        C('吴佩孚整肃直系吏治安抚各省', '架空 · 延缓直系众叛亲离之势', false, 'buff:zhili:整肃纪纲:8:14:1.0:0:220|gold_months:zhili:2', 0.26),
      ],
    },
    {
      id: 'v39_wl_11_whampoa_academy', y: 1924, m: 5, d: 245, maxY: 1932, art: 'taierzhuang', actor: 'kmt_gz', target: null, req: 'v39_wl_08_june_16_canton',
      title: '黄埔建校 · 革命铁军初成', head: '长洲岛陆军军官学校开学，苏俄军械与教官驰援广东', date: '1924年5月',
      body: '孙中山亲临黄埔岛主持开学典礼，国共合作培养首批革命骨干军官。教导团配备苏援步枪与政治工作制度，战斗力远超旧式军阀部队。',
      eff: '广州革命政府获得精锐教导团与工业军援，或偏重地方商团妥协。',
      choices: [
        C('全力建校扩编黄埔教导团', '史实 · 奠定东征北伐常胜根基', true, 'buff:kmt_gz:黄埔铁军:24:16:1.14:0:300|ic:kmt_gz:3|ally:kmt_gz:rsfsr_1920', 0.80),
        C('调和商团缓进改制节省军费', '架空 · 维持珠三角商业税收繁荣', false, 'gold_months:kmt_gz:4|buff:kmt_gz:商团协防:8:10:1.04:0:200', 0.20),
      ],
    },
    {
      id: 'v39_wl_12_jiangzhe_war', y: 1924, m: 9, d: 270, maxY: 1931, art: 'songhu', actor: 'anhui', target: 'zhili', req: 'v39_wl_10_caokun_bribery',
      title: '齐卢江浙大战 · 淞沪炮声', head: '江苏齐燮元与浙江卢永祥争夺上海税关，引爆第二次直奉总决战', date: '1924年9月',
      body: '皖系残存重镇浙江督军卢永祥与直系江苏督军齐燮元在太湖、淞沪展开四十日血战，成为直奉两强再度全面碰撞的导火索。',
      eff: '皖直在江南重燃战火，牵动华北直奉主力对决，或东南商界斡旋保境。',
      choices: [
        C('淞沪决战引燃全国大混战', '史实 · 奉军乘隙南下直扑山海关', true, 'war:anhui:zhili:0|war:fengtian:zhili:0|tension:14', 0.76),
        C('沪宁浙绅商出资促成江浙停火', '架空 · 保全江南财赋免遭兵燹', false, 'peace:anhui:zhili|gold_months:anhui:2.5|gold_months:zhili:2.5', 0.24),
      ],
    },
    {
      id: 'v39_wl_13_second_zhifeng_coup', y: 1924, m: 10, d: 290, maxY: 1932, art: 'mukden', actor: 'fengtian', target: 'zhili', req: 'v39_wl_12_jiangzhe_war',
      title: '北京政变 · 冯玉祥倒戈', head: '直奉激战山海关之际冯玉祥回师北京，直系霸权轰然倒塌', date: '1924年10月',
      body: '山海关九门口炮火连天之时，直军第三军总司令冯玉祥秘密回师京城软禁曹锟，并将溥仪逐出紫禁城。吴佩孚腹背受敌仓皇海路南撤，奉系兵临京津。',
      eff: '奉军全线反推获重炮突击优势并重创直系，或吴佩孚提前察觉稳住后路。',
      choices: [
        C('内外夹击直系夺取京津畿辅', '史实 · 奉系入主华北执掌大局', true, 'buff:fengtian:关东雄师:22:12:1.12:0:240|cede:zhili:fengtian:2|gold_months:zhili:-3', 0.78),
        C('吴佩孚严防热河回师挫败倒戈', '架空 · 直系苦守山海关僵持不下', false, 'buff:zhili:铁血止颓:16:18:1.06:0:220', 0.22),
      ],
    },
    {
      id: 'v39_wl_14_eastern_expedition', y: 1925, m: 2, d: 320, maxY: 1933, art: 'taierzhuang', actor: 'kmt_gz', target: 'guangxi_1920', req: 'v39_wl_11_whampoa_academy',
      title: '两次东征 · 统一广东革命根据地', head: '黄埔学生军棉湖大捷攻克惠州天险，两广联手誓师北伐', date: '1925年2月',
      body: '国民革命军以黄埔教导团为先锋发起东征，棉湖一战以少胜多，随即与新桂系李宗仁、白崇禧达成合作，彻底统一两广后方。',
      eff: '广州与广西结成革命北伐联盟并强化攻城能力，或继续消耗于两广摩擦。',
      choices: [
        C('东征定粤并促成两广统一合作', '史实 · 国民政府稳固华南大本营', true, 'ally:kmt_gz:guangxi_1920|buff:kmt_gz:棉湖军魂:20:14:1.10:0:240|gold_months:kmt_gz:3', 0.78),
        C('强行吞并两广各路地方杂牌', '架空 · 中央集权却引发地方剧烈反抗', false, 'war:kmt_gz:guangxi_1920:0|buff:kmt_gz:铁腕清乡:14:8:1.06:0:200', 0.22),
      ],
    },
    {
      id: 'v39_wl_15_may_30_movement', y: 1925, m: 5, d: 345, maxY: 1933, art: 'marco', actor: 'kmt_gz', target: 'japan_1920',
      title: '五卅怒潮 · 省港大罢工', head: '上海南京路惨案引爆反帝风暴，全国民族觉醒席卷南北', date: '1925年5月',
      body: '外资纱厂镇压工潮引发南京路血案，全国大中城市罢工罢课罢市，省港大罢工令英日远东航运蒙受重创，国民革命声势一日千里。',
      eff: '广州革命政府声望与动员暴涨、日本远东财政受损，或维持通商稳妥周旋。',
      choices: [
        C('声援全国反帝爱国浪潮扩军备战', '史实 · 革命号召力遍及长江流域', true, 'buff:kmt_gz:民气可用:16:14:1.08:0:240|gold_months:japan_1920:-2|tension:10', 0.76),
        C('以外交交涉为主维持珠江口外贸', '架空 · 保全关税收入但错失民心红利', false, 'gold_months:kmt_gz:3.5|pact:kmt_gz:colonial_south_1920:4', 0.24),
      ],
    },
    {
      id: 'v39_wl_16_guo_songling_revolt', y: 1925, m: 11, d: 380, maxY: 1933, art: 'mukden', actor: 'fengtian', target: 'japan_1920', req: 'v39_wl_13_second_zhifeng_coup',
      title: '郭松龄反奉 · 巨流河雪战', head: '奉军精锐将领滦州倒戈直逼沈阳，关东军暗中阻截助张作霖脱险', date: '1925年11月',
      body: '少壮派名将郭松龄率七万精锐反奉东进，连破山海关锦州直逼沈阳。危急关头日本关东军封锁南满铁路沿线，奉系黑吉骑兵于巨流河反扑平叛。',
      eff: '奉系平叛保住关东但欠下日本更重政治债，或郭松龄入主沈阳革新东北。',
      choices: [
        C('借南满铁路掣肘平定巨流河兵变', '史实 · 张作霖保住奉系却元气大伤', true, 'gold_months:fengtian:-2.5|buff:fengtian:黑吉铁骑:12:14:1.08:0:200|pact:fengtian:japan_1920:4', 0.72),
        C('少壮派革新东北拒斥外力干涉', '架空 · 奉系壮士断腕转向民族自立', false, 'ic:fengtian:3|buff:fengtian:东北革新:18:12:1.10:0:240|tension:12', 0.28),
      ],
    },
    {
      id: 'v39_wl_17_northern_expedition', y: 1926, m: 7, d: 420, maxY: 1934, art: 'changsha', actor: 'kmt_gz', target: 'zhili', req: 'v39_wl_14_eastern_expedition',
      title: '誓师北伐 · 汀泗桥贺胜桥大捷', head: '国民革命军分三路北进两湖，铁军连克天险兵临武汉三镇', date: '1926年7月',
      body: '国民革命军誓师北伐，叶挺独立团与第四军勇克汀泗桥、贺胜桥击溃吴佩孚主力，短短数月便将青天白日旗插上武昌蛇山与长江中下游。',
      eff: '国民革命军全面攻伐直系并获得铁军突击锐气，或先取福建江西稳步推进。',
      choices: [
        C('挥师两湖直取武汉三镇', '史实 · 铁军威震天下直系主力覆灭', true, 'war:kmt_gz:zhili:0|buff:kmt_gz:北伐铁军:28:14:1.18:0:280|tension:14', 0.80),
        C('先定闽赣浙稳扎稳打东线', '架空 · 避开武汉坚城转取东南富庶区', false, 'war:kmt_gz:anhui:0|gold_months:kmt_gz:3|buff:kmt_gz:东路稳进:16:12:1.10:0:240', 0.20),
      ],
    },
    {
      id: 'v39_wl_18_jinan_incident', y: 1928, m: 5, d: 480, maxY: 1935, art: 'marco', actor: 'japan_1920', target: 'kmt_gz', req: 'v39_wl_17_northern_expedition',
      title: '山东出兵 · 济南惨案', head: '日军借护侨之名进占济南阻挠北伐，中日积怨彻底公开化', date: '1928年5月',
      body: '北伐军势如破竹攻入济南之际，日本田中内阁强行派遣第六师团登陆青岛西进济南，炮击城防制造五三惨案，企图阻断中国统一进程。',
      eff: '日本武力挑衅华北紧张骤升，或北伐军绕道渡河直取平津完成北伐。',
      choices: [
        C('强硬干涉山东试探北伐军底线', '史实 · 激起全中国抗日救亡暗涌', true, 'buff:japan_1920:山海增兵:16:10:1.06:12:220|tension:18|gold_months:kmt_gz:-1.5', 0.72),
        C('维持中立避免过早与华全面决裂', '架空 · 暂缓武装干涉保住对华贸易', false, 'gold_months:japan_1920:3.5|pact:japan_1920:kmt_gz:4', 0.28),
      ],
    },
    {
      id: 'v39_wl_19_huanggutun_1928', y: 1928, m: 6, d: 510, maxY: 1935, art: 'mukden', actor: 'japan_1920', target: 'fengtian', req: 'v39_wl_18_jinan_incident',
      title: '皇姑屯惊雷 · 少帅主政东北', head: '关东军参谋暗埋烈药炸毁专列，张学良秘密返奉稳定大局', date: '1928年6月',
      body: '张作霖撤离北京乘专列返沈，途经皇姑屯铁道桥遭关东军预埋炸药伏击重伤殒命。张学良秘不发丧化装潜回沈阳，顶住日方威逼筹划东北易帜。',
      eff: '东北与日本关系彻底破裂、张学良整军备战，或奉日私下密约换取喘息。',
      choices: [
        C('激进少壮派制造皇姑屯事变', '史实 · 少帅矢志易帜抗日', true, 'buff:fengtian:国恨家仇:18:16:1.08:0:260|tension:16', 0.76),
        C('东京约束关东军改以经济渗透', '架空 · 延缓东北剧烈武装冲突', false, 'gold_months:japan_1920:3|pact:japan_1920:fengtian:5', 0.24),
      ],
    },
    {
      id: 'v39_wl_20_northeast_flag_change', y: 1928, m: 12, d: 540, maxY: 1936, art: 'peace', actor: 'fengtian', target: 'kmt_gz', req: 'v39_wl_19_huanggutun_1928',
      title: '东北易帜 · 民国形式统一', head: '东三省改悬青天白日满地红旗，北洋军阀时代正式落幕', date: '1928年12月',
      body: '张学良力排日本威胁，通电宣布东北三省与热河服从国民政府，改易旗帜。历经十余年混战的中华大地迎来形式统一，却也埋下中原大战与外患伏笔。',
      eff: '奉系与国民政府结盟休兵并提升国力，或奉系据关东自立门户继续割据。',
      choices: [
        C('宣布东北易帜共御外侮', '史实 · 结束北洋割据迈入新局', true, 'peace:fengtian:kmt_gz|ally:fengtian:kmt_gz|gold_months:kmt_gz:4|gold_months:fengtian:3', 0.78),
        C('保境关东自立维持东北自主', '架空 · 保持奉系独立外交与军权', false, 'ic:fengtian:3|buff:fengtian:关东自主:16:16:1.06:0:260', 0.22),
      ],
    },
  ]),

  // ==================== 9. barbarossa_1941 (20 events) ====================
  ...buildScenarioChain('barbarossa_1941', ART, [
    {
      id: 'v39_bb_01_operation_barbarossa', y: 1941, m: 6, d: 2, maxY: 1945, art: 'barbarossa', actor: 'germany', target: 'ussr',
      title: '巴巴罗萨行动 · 拂晓铁钳', head: '三百万轴心大军分三路集团军群横渡布格河，苏德战争全面爆发', date: '1941年6月22日',
      body: '凌晨三时十五分，从波罗的海到黑海的数千门火炮同时咆哮。德军北方、中央、南方三大集团军群协同四个装甲集群高速穿插，德国空军首日即摧毁大量前线机场。',
      eff: '德军与罗马尼亚、匈牙利、芬兰全面进攻苏联并获得开战装甲奇袭锐气，或采取谨慎梯次推进。',
      choices: [
        C('启动全面闪击直指列宁格勒、莫斯科与基辅', '史实 · 人类史上最大规模陆战爆发', true, 'war:germany:ussr:0|war:romania:ussr:0|war:finland:ussr:0|buff:germany:巴巴罗萨奇袭:32:10:1.22:0:140|tension:25', 0.85),
        C('分阶段稳固波罗的海与乌克兰翼侧', '架空 · 降低装甲纵深损耗稳步推进', false, 'war:germany:ussr:0|buff:germany:稳步穿插:18:16:1.10:0:180', 0.15),
      ],
    },
    {
      id: 'v39_bb_02_minsk_bialystok', y: 1941, m: 6, d: 14, maxY: 1945, art: 'barbarossa', actor: 'germany', target: 'ussr', req: 'v39_bb_01_operation_barbarossa',
      title: '比亚韦斯托克—明斯克大合围', head: '古德里安与霍特两大装甲群在明斯克会师，合围苏联西方面军', date: '1941年6月29日',
      body: '中央集团军群左右两翼装甲钳形攻势六日突进三百公里，在白俄罗斯森林与沼泽间完成巨型双层合围，打通直扑斯摩棱斯克的大陆桥。',
      eff: '德军强化装甲围歼势头并削弱苏军边境防线，或稳固交通线清剿残敌。',
      choices: [
        C('高速闭环合围直扑斯摩棱斯克', '史实 · 中央集团军群横扫白俄罗斯', true, 'buff:germany:装甲铁钳:24:8:1.18:0:120|gold_months:ussr:-2', 0.78),
        C('严密清剿后方游击隐患再图东进', '架空 · 保障铁路换轨与油料补给畅通', false, 'buff:germany:铁路整备:12:14:1.06:0:160', 0.22),
      ],
    },
    {
      id: 'v39_bb_03_ural_evacuation', y: 1941, m: 7, d: 24, maxY: 1946, art: 'stalingrad', actor: 'ussr', target: 'germany', req: 'v39_bb_01_operation_barbarossa',
      title: '乌拉尔大迁厂 · 钢铁长城', head: '千余座军工厂拆解装车东迁西伯利亚，露天雪地里重燃炼钢炉火', date: '1941年7月',
      body: '苏联国防委员会下令将西部工业重镇的机床、车床与技工连夜装上东行列车，在乌拉尔与伏尔加河后方迅速重建起日夜不息的T-34与火炮产线。',
      eff: '苏联付出短期国库代价换取工业产能巨幅跃升与防线韧性，或就地动员民兵死守。',
      choices: [
        C('不惜代价组织千厂东迁乌拉尔', '史实 · 奠定苏军反攻工业绝对优势', true, 'ic:ussr:6|gold_months:ussr:-3|buff:ussr:乌拉尔钢铁:10:18:1.0:0:280', 0.84),
        C('就地扩编红军民兵师死守西部城市', '架空 · 短期强化防御却丧失后方工业潜力', false, 'buff:ussr:西部死守:8:24:1.0:0:180', 0.16),
      ],
    },
    {
      id: 'v39_bb_04_smolensk_delay', y: 1941, m: 7, d: 38, maxY: 1945, art: 'stalingrad', actor: 'ussr', target: 'germany', req: 'v39_bb_02_minsk_bialystok',
      title: '斯摩棱斯克血战 · 叶利尼亚反击', head: '铁木辛哥与朱可夫拼死迟滞中央集团军群两个月，喀秋莎火箭炮首战扬威', date: '1941年7月',
      body: '苏军在斯摩棱斯克外围与叶利尼亚突出部发动惨烈反冲击，首次投入BM-13喀秋莎火箭炮，成功将德军进攻莫斯科的时间表硬生生拖延至深秋。',
      eff: '苏军获得喀秋莎火力与顽强防御加成，或主动后撤保存预备队至维亚济马。',
      choices: [
        C('坚决反击叶利尼亚迟滞德军中路', '史实 · 为莫斯科防御赢得宝贵两个月', true, 'buff:ussr:喀秋莎齐射:18:22:1.04:0:160', 0.76),
        C('放弃斯摩棱斯克直退莫扎伊斯克防线', '架空 · 保存有生力量在莫斯科门前决战', false, 'buff:ussr:纵深设防:6:28:1.0:0:200', 0.24),
      ],
    },
    {
      id: 'v39_bb_05_kiev_or_moscow', y: 1941, m: 8, d: 58, maxY: 1945, art: 'barbarossa', actor: 'germany', target: 'ussr', req: 'v39_bb_04_smolensk_delay',
      title: '第34号指令 · 南下基辅还是直取莫斯科', head: '德军统帅部爆发世纪战略分歧：古德里安南下合围基辅抑或直扑克里姆林宫', date: '1941年8月21日',
      body: '第聂伯河畔庞大的苏联西南方面军威胁着中央集团军群南翼。希特勒严令第二装甲集群南下协同南方集团军群围歼基辅并夺取乌克兰粮仓，博克与古德里安却主张趁夏直取莫斯科。',
      eff: '史实南下基辅重创苏军南翼并夺取粮仓矿产，或架空孤注一掷趁夏直扑莫斯科。',
      choices: [
        C('执行第34号指令南下围歼基辅', '史实 · 创史上最大合围却耽误秋季进军莫斯科', true, 'buff:germany:基辅大合围:28:12:1.12:0:130|gold_months:germany:3.5|ic:germany:2', 0.72),
        C('力排众议命令装甲群全速直取莫斯科', '架空 · 趁干爽秋阳抢攻莫斯科但南翼承压', false, 'buff:germany:直取莫斯科:34:4:1.24:0:110', 0.28),
      ],
    },
    {
      id: 'v39_bb_06_leningrad_siege', y: 1941, m: 9, d: 78, maxY: 1946, art: 'moscow', actor: 'ussr', target: 'germany', req: 'v39_bb_01_operation_barbarossa',
      title: '列宁格勒900天 · 生命之路', head: '德芬联军切断陆路交通，涅瓦河畔军民依托拉多加湖冰面死守孤城', date: '1941年9月',
      body: '北方集团军群兵临普尔科沃高地，芬兰军队逼近卡累利阿旧界。朱可夫临危受命稳住城防，市民拆毁栅栏构筑反坦克壕，冬季更在冰封的拉多加湖开辟生命之路。',
      eff: '苏联北方防线韧性与炮兵防御大增，或抽调波罗的海舰队主力增援中路。',
      choices: [
        C('死守列宁格勒并开辟拉多加冰上补给', '史实 · 钉死北方集团军群三年之久', true, 'buff:ussr:列宁格勒铁壁:10:32:1.0:12:280', 0.80),
        C('收缩外围防线保存野战步兵师', '架空 · 减少冰封孤城损耗转保沃尔霍夫', false, 'buff:ussr:沃尔霍夫机动:14:16:1.08:0:200', 0.20),
      ],
    },
    {
      id: 'v39_bb_07_atlantic_charter_lendlease', y: 1941, m: 9, d: 92, maxY: 1946, art: 'britain', actor: 'uk', target: 'ussr',
      title: '北极护航队 · 英苏同盟军援', head: '丘吉尔力主援苏，飓风战机、马蒂尔达坦克经摩尔曼斯克破冰抵苏', date: '1941年9月',
      body: '英苏签署莫斯科议定书，皇家海军顶着德军U艇与轰炸机封锁开辟PQ北极航线，将海量铝材、卡车、坦克与航空燃油送抵苏联前线。',
      eff: '英苏同盟加深、苏联获工业财政军援且英国提升护航制海力，或英军优先增兵北非。',
      choices: [
        C('全力组织北极护航队援苏抗德', '史实 · 反法西斯同盟血脉相连', true, 'ally:uk:ussr|ic:ussr:3|gold_months:ussr:3|buff:uk:北极护航:6:12:1.04:22:220', 0.80),
        C('将主力装备优先投向地中海与北非', '架空 · 加速击溃北非轴心军团', false, 'buff:uk:沙漠铁拳:20:14:1.10:18:220', 0.20),
      ],
    },
    {
      id: 'v39_bb_08_operation_typhoon', y: 1941, m: 10, d: 105, maxY: 1945, art: 'barbarossa', actor: 'germany', target: 'ussr', req: 'v39_bb_05_kiev_or_moscow',
      title: '台风行动 · 兵临莫斯科城下', head: '德军集结三个装甲集群猛攻维亚济马与布良斯克，前锋抵近希姆基', date: '1941年10月2日',
      body: '德军调回主力发动决战「台风行动」，在维亚济马重创苏军防线。然而秋雨泥泞与接踵而至的零下三十度寒潮迅速吞噬了缺乏防冻油与冬装的装甲纵队。',
      eff: '德军发起倾国总攻莫斯科，或就地转入严冬筑垒防线静待来春。',
      choices: [
        C('全军压上发动台风总攻莫斯科', '史实 · 攻至城郊却精疲力竭陷入严寒', true, 'buff:germany:台风总攻:26:4:1.12:0:90|gold_months:germany:-2', 0.74),
        C('趁泥泞来临前在维亚济马转入冬防', '架空 · 保存装甲力量避免莫斯科惨败', false, 'buff:germany:越冬防线:8:24:0.96:0:180', 0.26),
      ],
    },
    {
      id: 'v39_bb_09_red_square_parade', y: 1941, m: 11, d: 135, maxY: 1946, art: 'moscow', actor: 'ussr', target: 'germany', req: 'v39_bb_08_operation_typhoon',
      title: '红场大阅兵 · 莫斯科冬季大反攻', head: '风雪中受阅部队径直开赴前线，西伯利亚生力军雪夜反推德军百余公里', date: '1941年11月7日',
      body: '德军距克里姆林宫仅数十公里之际，莫斯科红场照常举行十月革命阅兵。随后远东调回的西伯利亚滑雪师冒着严寒发动雷霆反击，彻底击碎德军不可战胜的神话。',
      eff: '苏联获严寒反攻与全军士气飙升，或稳步消耗待春季再行全面推进。',
      choices: [
        C('红场誓师发起莫斯科冬季大反攻', '史实 · 将中央集团军群逐退百余公里', true, 'buff:ussr:莫斯科反攻:28:24:1.16:0:180|gold_months:ussr:2', 0.84),
        C('巩固莫斯科近郊筑垒消耗德军锐气', '架空 · 稳健守势降低红军冬季减员', false, 'buff:ussr:红场坚壁:12:30:1.04:0:220', 0.16),
      ],
    },
    {
      id: 'v39_bb_10_crusader_north_africa', y: 1941, m: 11, d: 148, maxY: 1945, art: 'alamein', actor: 'uk', target: 'italy',
      title: '十字军行动 · 托布鲁克解围', head: '英军第八集团军沙漠反击隆美尔与意军，打通昔兰尼加走廊', date: '1941年11月',
      body: '英国第八集团军在利比亚荒漠发动大规模装甲反攻，顶住隆美尔非洲军的凌厉反穿插，成功解除托布鲁克长达八个月的铁壁围困。',
      eff: '英军在地中海与北非战线强化陆海攻势，或固守埃及静候美军参战。',
      choices: [
        C('发起十字军行动解围托布鲁克', '史实 · 牵制德意大量空海补给线', true, 'war:uk:italy:0|buff:uk:沙漠十字军:18:14:1.12:16:180', 0.74),
        C('收缩至阿拉曼构筑纵深雷区', '架空 · 诱敌深入再行决战', false, 'buff:uk:阿拉曼雷阵:8:26:1.0:14:220', 0.26),
      ],
    },
    {
      id: 'v39_bb_11_case_blue_caucasus', y: 1942, m: 6, d: 210, maxY: 1946, art: 'stalingrad', actor: 'germany', target: 'ussr', req: 'v39_bb_09_red_square_parade',
      title: '蓝色方案 · 剑指伏尔加与巴库油田', head: '德军重整南方集团军群直扑顿河大弯曲，兵分两路瞄准斯大林格勒与高加索', date: '1942年6月28日',
      body: '经历莫斯科寒冬后，德军集中全部残余装甲精华投入南翼发起「蓝色方案」，试图切断苏联伏尔加河动脉并夺取高加索巴库油田以解燃料之渴。',
      eff: '德军南方装甲突击再度飙升，或全军集中单一目标先克伏尔加。',
      choices: [
        C('兵分两路同时强攻斯大林格勒与高加索', '史实 · 战线拉得过长侧翼暴露给仆从军', true, 'buff:germany:蓝色方案:26:8:1.16:0:140|tension:10', 0.70),
        C('集中全部装甲群先克伏尔加河再南下', '架空 · 兵力集中避免双线透支', false, 'buff:germany:顿河铁拳:22:16:1.10:0:180', 0.30),
      ],
    },
    {
      id: 'v39_bb_12_order_227', y: 1942, m: 7, d: 235, maxY: 1946, art: 'stalingrad', actor: 'ussr', target: 'germany', req: 'v39_bb_11_case_blue_caucasus',
      title: '第227号命令 · 一步也不许后退', head: '伏尔加河后已无退路，红军在断壁残垣间展开寸土必争的巷战', date: '1942年7月28日',
      body: '面对顿河草原的大溃退，苏联最高统帅部颁布著名的第227号命令。第六十二集团军背水死守斯大林格勒每一座粮仓、拖拉机厂与马马耶夫岗。',
      eff: '苏军获得极高城防韧性与巷战防御加成，或依托伏尔加东岸重炮远程消耗。',
      choices: [
        C('颁布第227号命令死守伏尔加西岸', '史实 · 拖垮德军第六集团军全部锐气', true, 'buff:ussr:一步不退:14:36:1.0:0:220', 0.84),
        C('保存建制退守伏尔加东岸伺机渡河', '架空 · 减少巷战伤亡但失去桥头堡', false, 'buff:ussr:东岸蓄锐:18:18:1.06:0:200', 0.16),
      ],
    },
    {
      id: 'v39_bb_13_operation_uranus', y: 1942, m: 11, d: 280, maxY: 1946, art: 'stalingrad', actor: 'ussr', target: 'romania', req: 'v39_bb_12_order_227',
      title: '天王星行动 · 斯大林格勒大合围', head: '红军百万铁流击穿罗马尼亚仆从军两翼，将保卢斯第六集团军死锁铁桶', date: '1942年11月19日',
      body: '大雪纷飞的黎明，三千五百门红军大炮撕裂顿河与卡尔梅克草原防线。西南方面军与斯大林格勒方面军四日内于卡拉奇会师，三十万轴心精锐陷入绝境。',
      eff: '苏军发动二战转折点大反攻、重创罗马尼亚与德国南翼，或转为稳妥挤压突出部。',
      choices: [
        C('双钳合围顿河与伏尔加全歼敌重兵', '史实 · 东线战略主动权彻底易手苏联', true, 'buff:ussr:天王星铁钳:32:18:1.18:0:200|gold_months:germany:-3|gold_months:romania:-3', 0.85),
        C('稳步压缩德军战线防止曼施坦因解围', '架空 · 减缓反攻节奏换取更低战损', false, 'buff:ussr:稳健合围:20:24:1.08:0:220', 0.15),
      ],
    },
    {
      id: 'v39_bb_14_total_war_speech', y: 1943, m: 2, d: 325, maxY: 1947, art: 'kursk', actor: 'germany', target: 'ussr', req: 'v39_bb_13_operation_uranus',
      title: '总体战动员 · 虎豹重坦下线', head: '斯大林格勒惨败后柏林全面转入战时总体经济，施佩尔扩产重型装甲', date: '1943年2月',
      body: '在第六集团军覆灭的巨大震动下，德国军备部长施佩尔全面整合欧陆工业产能，虎式、豹式重型坦克与Fw-190战斗机产量创下战争峰值。',
      eff: '德国工业产能与装甲火炮战力回升，或收缩战线集中防空保卫鲁尔工业区。',
      choices: [
        C('宣布总体战全力暴产虎豹重型装甲', '史实 · 支撑德军发起哈尔科夫反击与库尔斯克决战', true, 'ic:germany:5|buff:germany:虎豹铁甲:24:18:1.06:0:220|gold_months:germany:-2', 0.78),
        C('优先强化本土高炮与截击机防空网', '架空 · 抵御盟军昼夜战略轰炸', false, 'ic:germany:3|buff:germany:本土防空:8:28:1.0:0:260', 0.22),
      ],
    },
    {
      id: 'v39_bb_15_kursk_citadel', y: 1943, m: 7, d: 370, maxY: 1947, art: 'kursk', actor: 'germany', target: 'ussr', req: 'v39_bb_14_total_war_speech',
      title: '堡垒行动 · 库尔斯克钢铁大碰撞', head: '人类史上最大规模坦克会战在普罗霍罗夫卡打响，千辆钢兽烈焰蔽日', date: '1943年7月5日',
      body: '德军集结最后两支完整装甲集群南北夹击库尔斯克突出部，迎头撞上苏军早已构筑的三百公里纵深反坦克雷区与预备队草原方面军。',
      eff: '德苏爆发装甲总决战，苏军纵深防反威势惊人，或德军放弃堡垒转入弹性防御。',
      choices: [
        C('发起堡垒行动决战库尔斯克突出部', '史实 · 德军装甲脊梁折断再无战略进攻之力', true, 'buff:germany:堡垒铁流:26:8:1.10:0:90|buff:ussr:库尔斯克铁壁:24:28:1.10:0:180', 0.74),
        C('采纳曼施坦因弹性反击方案以逸待劳', '架空 · 保存装甲预备队依托第聂伯河反击', false, 'buff:germany:弹性反击:18:24:1.12:0:180', 0.26),
      ],
    },
    {
      id: 'v39_bb_16_italy_armistice_1943', y: 1943, m: 9, d: 405, maxY: 1947, art: 'alamein', actor: 'italy', target: 'germany',
      title: '西西里登陆与意大利停战', head: '巴多格里奥宣布退出轴心，德军闪电南下解除意军武装建立古斯塔夫防线', date: '1943年9月8日',
      body: '英美盟军横渡地中海登陆西西里与萨勒诺，意大利王国哗变倒戈。凯塞林迅速控制罗马以北并依托亚平宁险峻山地死守南线。',
      eff: '意大利与英国停战并削弱轴心南翼，或墨索里尼残部依托北方重工业死战。',
      choices: [
        C('意大利王国宣布停战退出轴心阵营', '史实 · 轴心集团南翼骤然崩塌', true, 'peace:italy:uk|peace:italy:ussr|buff:germany:古斯塔夫防线:8:24:1.0:0:200', 0.78),
        C('全力动员北方军团与德军联合死守亚平宁', '架空 · 延迟盟军北进阿尔卑斯山脉', false, 'buff:italy:亚平宁死守:14:22:1.04:12:200', 0.22),
      ],
    },
    {
      id: 'v39_bb_17_dnieper_crossing', y: 1943, m: 11, d: 440, maxY: 1947, art: 'bagration', actor: 'ussr', target: 'germany', req: 'v39_bb_15_kursk_citadel',
      title: '强渡第聂伯河 · 光复基辅', head: '红军百万大军搭浮桥强渡东方壁垒，瓦图京装甲群闪电解放乌克兰首府', date: '1943年11月6日',
      body: '德军妄图依托第聂伯河宽阔水面筑起永久「东方壁垒」。红军四个方面军昼夜强渡建立数十处桥头堡，巧妙声东击西收复基辅。',
      eff: '苏军全面突破东方壁垒加速解放乌克兰，或休整补给线待冬季冰封渡河。',
      choices: [
        C('全线强渡第聂伯河一举光复基辅', '史实 · 东方壁垒彻底土崩瓦解', true, 'buff:ussr:强渡第聂伯:28:14:1.16:0:180|gold_months:ussr:3', 0.80),
        C('等待河面封冻再发起大规模渡河', '架空 · 降低渡河伤亡但放慢推进步伐', false, 'buff:ussr:冰封渡河:18:20:1.06:0:200', 0.20),
      ],
    },
    {
      id: 'v39_bb_18_operation_bagration_bb', y: 1944, m: 6, d: 500, maxY: 1948, art: 'bagration', actor: 'ussr', target: 'germany', req: 'v39_bb_17_dnieper_crossing',
      title: '巴格拉季昂行动 · 中央集团军群覆灭', head: '巴巴罗萨三周年之际红军大纵深铁流横扫白俄罗斯，直逼维斯瓦河', date: '1944年6月22日',
      body: '苏军成功隐蔽百万集结动向，在白俄罗斯沼泽铺设圆木道路突入德军纵深，两个月内彻底粉碎德国中央集团军群二十八个师。',
      eff: '苏军大纵深机械化攻势势如破竹直扑波兰，或先扫荡巴尔干油田切德能源。',
      choices: [
        C('发动巴格拉季昂大纵深总攻白俄罗斯', '史实 · 德军东线心脏彻底粉碎', true, 'buff:ussr:巴格拉季昂铁流:36:16:1.22:0:200|gold_months:germany:-4', 0.84),
        C('主攻方向优先转向罗马尼亚普洛耶什蒂油田', '架空 · 先断德军燃料命脉再攻华沙', false, 'war:ussr:romania:0|buff:ussr:巴尔干铁拳:24:14:1.14:0:200', 0.16),
      ],
    },
    {
      id: 'v39_bb_19_romania_finland_exit', y: 1944, m: 8, d: 535, maxY: 1948, art: 'peace', actor: 'romania', target: 'germany', req: 'v39_bb_18_operation_bagration_bb',
      title: '布加勒斯特倒戈与芬兰停战', head: '雅西—基什尼奥夫战役击碎南翼，罗马尼亚与芬兰相继退出轴心', date: '1944年8月23日',
      body: '红军突入巴尔干腹地之际，罗马尼亚国王米哈伊一世逮捕安东内斯库并宣布对德宣战，普洛耶什蒂油田瞬间易手；北方芬兰亦与苏联缔结莫斯科停战协定。',
      eff: '罗马尼亚反戈、芬兰休战，德军彻底失去天然石油供应，或德军抢先接管油田。',
      choices: [
        C('罗马尼亚倒戈对德宣战、芬兰退出战争', '史实 · 德国轴心盟友体系全面解体', true, 'peace:romania:ussr|war:romania:germany:0|peace:finland:ussr|gold_months:germany:-3.5', 0.80),
        C('罗马尼亚与匈牙利死守喀尔巴阡防线', '架空 · 拖延红军进入中欧多瑙河平原', false, 'buff:romania:喀尔巴阡坚壁:12:24:1.0:0:180', 0.20),
      ],
    },
    {
      id: 'v39_bb_20_sweden_turkey_pressure', y: 1944, m: 10, d: 565, maxY: 1948, art: 'peace', actor: 'turkey_1941', target: 'germany',
      title: '铬矿与铁矿断供 · 中立国转向', head: '土耳其停止对德出口铬矿，瑞典收紧基律纳铁矿航运，柏林孤立无援', date: '1944年10月',
      body: '眼见盟军东西夹击大局已定，原本维持经济往来的欧洲中立国纷纷切断对德国军工至关重要的铬矿与高品位铁矿供应，为战后秩序站队。',
      eff: '土耳其与瑞典倒向盟国经济圈、德军军工受损，或维持谨慎中立坐收两面红利。',
      choices: [
        C('全面切断对德战略矿产供应向盟国靠拢', '史实 · 加速第三帝国军工体系崩溃', true, 'ic:germany:-3|gold_months:turkey_1941:3|gold_months:sweden_1941:3', 0.78),
        C('继续高价出口战略矿石赚取黄金储备', '架空 · 短期暴富却招致盟军严厉制裁', false, 'gold_months:turkey_1941:4.5|gold_months:germany:2', 0.22),
      ],
    },
  ]),

  // ==================== 10. pacific_1941 (20 events) ====================
  ...buildScenarioChain('pacific_1941', ART, [
    {
      id: 'v39_pf_01_pearl_harbor', y: 1941, m: 12, d: 2, maxY: 1945, art: 'pearl', actor: 'japan', target: 'usa',
      title: '虎！虎！虎！ · 偷袭珍珠港', head: '南云忠一第一航空舰队六艘航母三百五十架战机奇袭瓦胡岛，太平洋战争爆发', date: '1941年12月7日',
      body: '面对美国石油禁运与赫尔备忘录，联合舰队大将山本五十六孤注一掷奇袭珍珠港战列舰泊地，同日日军大举南下马来亚、香港与菲律宾，亚太全面燃起战火。',
      eff: '日本全面对美英荷开战并获得半年机动舰队绝对锋芒，或跳过美国仅南下夺取荷印。',
      choices: [
        C('启动Z作战奇袭珍珠港并横扫东南亚', '史实 · 日军开战半年所向披靡却唤醒美国巨兽', true, 'war:japan:usa:0|war:japan:malaya_uk:0|war:japan:dutch_ei:0|buff:japan:第一航空舰队:24:10:1.16:36:160|tension:30', 0.85),
        C('避开美国直取荷印油田试探美方孤立主义', '架空 · 暂缓对美开战专攻南洋资源区', false, 'war:japan:dutch_ei:0|war:japan:malaya_uk:0|buff:japan:南进精锐:18:12:1.10:22:180', 0.15),
      ],
    },
    {
      id: 'v39_pf_02_force_z_sunk', y: 1941, m: 12, d: 8, maxY: 1945, art: 'singapore', actor: 'japan', target: 'malaya_uk', req: 'v39_pf_01_pearl_harbor',
      title: '马来海战 · 威尔士亲王号沉没', head: '日军岸基鱼雷机群击沉英国远东Z舰队两艘主力舰，大英帝国东方制海权倾覆', date: '1941年12月10日',
      body: '缺乏空中掩护的英国战列舰威尔士亲王号与反击号在关丹海域遭日军陆攻机连续雷击沉没，宣告巨舰大炮时代终结、航空制海时代正式来临。',
      eff: '日本夺取南海绝对制海权加速马来亚登陆，或英军及时撤回舰队保存新加坡炮台。',
      choices: [
        C('岸基雷击机集群强袭英国Z舰队', '史实 · 彻底扫清南下新加坡海上屏障', true, 'buff:japan:航空制海:12:8:1.06:28:180|gold_months:malaya_uk:-2.5', 0.80),
        C('英军舰队抢在雷击前撤返锡兰保存实力', '架空 · 延缓日军东南亚两栖登陆进程', false, 'buff:malaya_uk:舰队保全:8:18:1.04:20:180', 0.20),
      ],
    },
    {
      id: 'v39_pf_03_singapore_fall', y: 1942, m: 2, d: 35, maxY: 1946, art: 'singapore', actor: 'japan', target: 'malaya_uk', req: 'v39_pf_02_force_z_sunk',
      title: '新加坡陷落 · 银轮部队奇袭', head: '山下奉文率日军骑自行车疾穿马来密林强渡柔佛海峡，八万英联邦守军投降', date: '1942年2月15日',
      body: '号称东方直布罗陀的新加坡巨炮皆朝向海面，后方水源却被轻装疾进的日军切断。帕西瓦尔被迫高举白旗，成为大英帝国军事史上最惨痛的投降。',
      eff: '日军攻破马来亚夺取橡胶锡矿重地并获攻城锐气，或英军焦土死守消耗日军弹药。',
      choices: [
        C('强渡柔佛海峡一举攻克新加坡要塞', '史实 · 控制马六甲海峡与丰富橡胶产区', true, 'buff:japan:马来虎锋:22:10:1.16:14:160|gold_months:japan:4|ic:japan:2', 0.80),
        C('英澳守军背水死守海峡水源设施', '架空 · 以惨重代价拖住日军两个月', false, 'buff:malaya_uk:狮城死战:10:26:1.0:10:180', 0.20),
      ],
    },
    {
      id: 'v39_pf_04_java_sea_oil', y: 1942, m: 3, d: 52, maxY: 1946, art: 'singapore', actor: 'japan', target: 'dutch_ei', req: 'v39_pf_03_singapore_fall',
      title: '爪哇海海战 · 夺取南洋油库', head: 'ABDA盟军联合舰队覆灭于爪哇海，日军占领巨港与巴厘巴板油田', date: '1942年3月',
      body: '日军重巡洋舰凭借九三式氧气鱼雷击溃荷美英澳联合舰队，伞兵突击巨港炼油厂，日本终于拿到梦寐以求的石油与橡胶战略基地。',
      eff: '日本工业与燃油补给大幅缓解，或荷军彻底炸毁油井令日军陷入长期修复泥潭。',
      choices: [
        C('伞兵强夺巨港油田保障帝国战争命脉', '史实 · 缓解燃油危机支撑太平洋战局', true, 'ic:japan:4|gold_months:japan:4|buff:japan:南洋油库:8:8:1.06:16:220', 0.78),
        C('荷印守军彻底爆破炼油厂与港口设施', '架空 · 沉重打击日本石油开采速度', false, 'gold_months:japan:-2|buff:dutch_ei:焦土抵抗:10:20:1.0:10:180', 0.22),
      ],
    },
    {
      id: 'v39_pf_05_changsha_third_victory', y: 1942, m: 1, d: 22, maxY: 1946, art: 'changsha', actor: 'roc', target: 'japan',
      title: '第三次长沙大捷 · 盟军首胜', head: '薛岳布下天炉战法诱敌深入长沙城下，痛击阿南惟几第十一军', date: '1942年1月',
      body: '就在太平洋各处盟军节节败退之际，中国第九战区于湘北长沙依托岳麓山炮兵与天炉战法反包围日军，取得珍珠港事变后同盟国首场辉煌陆战大捷。',
      eff: '中国军民士气与防御韧性大涨、获盟国物资援助，或转入大后方长期整训。',
      choices: [
        C('实施天炉战法反包围长沙来犯日军', '史实 · 极大振奋全球反法西斯阵营士气', true, 'buff:roc:天炉大捷:20:26:1.06:0:220|ally:roc:usa|gold_months:roc:3', 0.84),
        C('避敌锋芒退守衡阳湘西保存主力', '架空 · 减少一线部队伤亡但士气受挫', false, 'buff:roc:湘西整补:8:18:1.0:0:200', 0.16),
      ],
    },
    {
      id: 'v39_pf_06_burma_expeditionary', y: 1942, m: 4, d: 68, maxY: 1946, art: 'changsha', actor: 'roc', target: 'japan', req: 'v39_pf_03_singapore_fall',
      title: '中国远征军入缅 · 仁安羌大捷', head: '十万精锐出征滇缅公路，孙立人新三十八师奇袭仁安羌解救七千英军', date: '1942年4月',
      body: '为保卫抗战唯一陆路国际补给线滇缅公路，中国远征军跨过怒江驰援缅甸。新三十八师以一团兵力击溃数倍日军救出被围英军，扬威异域。',
      eff: '中英美滇缅联防强化、远征军获丛林精锐锐气，或专注守备怒江东岸天险。',
      choices: [
        C('远征军出境驰援缅甸力战仁安羌', '史实 · 赢得盟军敬重并为日后反攻奠基', true, 'ally:roc:burma_uk|buff:roc:远征雄师:22:16:1.10:0:200', 0.78),
        C('立足怒江高黎贡山深挖坚固防线', '架空 · 避开野人山惨重非战减员', false, 'buff:roc:怒江天险:8:28:1.0:0:240', 0.22),
      ],
    },
    {
      id: 'v39_pf_07_doolittle_raid', y: 1942, m: 4, d: 78, maxY: 1946, art: 'midway', actor: 'usa', target: 'japan', req: 'v39_pf_01_pearl_harbor',
      title: '杜立特空袭东京 · 震撼帝国本土', head: '大黄蜂号航母放飞B-25中型轰炸机长途奔袭东京，迫使日本仓促东进中途岛', date: '1942年4月18日',
      body: '十六架B-25轰炸机顶着风浪从航母甲板超载起飞，低空掠过东京湾投下复仇炸弹并飞往中国浙江迫降。空袭震碎东京本土绝对安全神话，直接催生中途岛冒险计划。',
      eff: '美军士气与航空突击大振、动摇日军战略判断，或保留航母专心护航澳大利亚航线。',
      choices: [
        C('实施杜立特奇袭震撼东京中枢', '史实 · 极大鼓舞美国民众并诱敌出击中途岛', true, 'buff:usa:杜立特奇袭:16:10:1.06:24:180|tension:8', 0.82),
        C('将大黄蜂号直调南太平洋增援珊瑚海', '架空 · 强化澳洲航线防御却放缓反击士气', false, 'buff:usa:南太护航:10:18:1.04:22:200', 0.18),
      ],
    },
    {
      id: 'v39_pf_08_coral_sea_port_moresby', y: 1942, m: 5, d: 95, maxY: 1946, art: 'midway', actor: 'usa', target: 'japan', req: 'v39_pf_07_doolittle_raid',
      title: '珊瑚海海战 · 首场航母超视距决战', head: '美澳联合舰队挫败莫尔兹比港登陆企图，双方战舰全程未见彼此一面', date: '1942年5月',
      body: '历史上首次完全由舰载机在百里之外决胜的海战爆发于珊瑚海。美军虽损列克星敦号，却重创翔鹤瑞鹤两艘主力航母，成功守住澳大利亚门户。',
      eff: '美澳同盟加固、挫败日军南进澳新势头，或日军增派陆战队强行翻越科科达小道。',
      choices: [
        C('航母特混舰队决战珊瑚海保卫澳洲', '史实 · 削弱联合舰队中途岛可用航母数', true, 'ally:usa:australia_ng|buff:australia_ng:澳新屏障:16:22:1.04:16:200|gold_months:japan:-2', 0.80),
        C('避免航母决战改以潜艇袭扰日军运输船', '架空 · 保留列克星敦号但莫尔兹比港告急', false, 'buff:usa:潜艇破交:10:12:1.06:20:220', 0.20),
      ],
    },
    {
      id: 'v39_pf_09_midway_miracle', y: 1942, m: 6, d: 115, maxY: 1946, art: 'midway', actor: 'usa', target: 'japan', req: 'v39_pf_08_coral_sea_port_moresby',
      title: '中途岛命运五分钟 · 联合舰队折戟', head: '破译JN-25密电伏击成功，无畏式俯冲轰炸机五分钟内焚毁日军四艘主力航母', date: '1942年6月4日',
      body: '尼米兹凭密电情报抢先设伏中途岛东北。当南云机动部队忙于换装鱼雷弹药之际，企业号与约克城号俯冲机群如天降神兵，赤城、加贺、苍龙、飞龙悉数化为火海。',
      eff: '美军彻底逆转太平洋制海权并获强劲反攻势头、重创日军财力，或日军审慎侦察避开埋伏。',
      choices: [
        C('依托密电情报伏击中途岛一战定乾坤', '史实 · 太平洋战争决定性转折点', true, 'buff:usa:中途岛凯歌:24:16:1.12:40:240|gold_months:japan:-4', 0.84),
        C('日军加强二阶段侦察识破美军航母埋伏', '架空 · 联合舰队保全主力延续海上拉锯', false, 'buff:japan:机动舰队犹存:16:14:1.08:30:200', 0.16),
      ],
    },
    {
      id: 'v39_pf_10_guadalcanal_hell', y: 1942, m: 8, d: 145, maxY: 1946, art: 'midway', actor: 'usa', target: 'japan', req: 'v39_pf_09_midway_miracle',
      title: '瓜达尔卡纳尔绞肉机 · 仙人掌航空队', head: '美军陆战队抢占亨德森机场，海陆空三栖血战半年耗干日军老练飞行员', date: '1942年8月',
      body: '围绕所罗门群岛一处简陋土跑道，美日海军在铁底湾展开七次惨烈夜战，陆军在热带雨林血战血岭。最终东京快车补给枯竭，日军被迫撤离。',
      eff: '美军两栖陆战与夜间海战能力大增，或稳步修建南太基地暂缓强登。',
      choices: [
        C('抢占亨德森机场打响南太消耗反攻', '史实 · 彻底磨尽日军海航精英飞行员', true, 'buff:usa:瓜岛铁拳:24:18:1.10:26:220', 0.80),
        C('先夺新几内亚外岛逐步挤压拉包尔', '架空 · 降低铁底湾巡洋舰损失放缓节奏', false, 'buff:usa:稳步岛链:14:20:1.06:22:220', 0.20),
      ],
    },
    {
      id: 'v39_pf_11_arsenal_of_democracy_pacific', y: 1943, m: 1, d: 195, maxY: 1947, art: 'leyte', actor: 'usa', target: null,
      title: '埃塞克斯航母下饺子 · 民主兵工厂爆发', head: '美国船厂月下舰队航母与护航航母，工业洪水彻底淹没日本岛国产能', date: '1943年1月',
      body: '随着美国战时工业全面转入满负荷运转，大批埃塞克斯级主力航母、地狱猫战斗机与自由轮源源不断涌入太平洋，美日装备差距迅速拉大至十比一。',
      eff: '美国工业产能、海军规模与财政全面井喷，或分流更多工业支援欧洲与中华战区。',
      choices: [
        C('全力扩建太平洋快速航母特混舰队', '史实 · 以绝对钢铁洪流碾碎岛链防线', true, 'ic:usa:6|gold_months:usa:4|buff:usa:快速航母群:22:16:1.14:38:280', 0.82),
        C('加大驼峰航线对华对印空运军援', '架空 · 全面武装亚陆盟军发起大陆反攻', false, 'ic:usa:3|ic:roc:3|gold_months:roc:4|gold_months:india_uk:3', 0.18),
      ],
    },
    {
      id: 'v39_pf_12_yamamoto_intercept', y: 1943, m: 4, d: 230, maxY: 1947, art: 'midway', actor: 'usa', target: 'japan', req: 'v39_pf_10_guadalcanal_hell',
      title: '复仇行动 · 击落山本五十六座机', head: 'P-38闪电战机千里奔袭布干维尔上空，联合舰队灵魂人物魂断密林', date: '1943年4月18日',
      body: '美军再次截获日军密码电报，掌握山本五十六视察前线的精确时刻表。十六架远程P-38战机掠海飞行数百英里精准伏击，重创日军海军统帅中枢。',
      eff: '日本海军统帅威望受挫、美军航空截击大振，或为保全密码破译机密放弃斩首。',
      choices: [
        C('执行复仇行动千里狙杀联合舰队司令', '史实 · 沉重打击日本军心与海军决策', true, 'buff:usa:长空猎鹰:16:10:1.06:24:200|gold_months:japan:-2', 0.80),
        C('严守密电破译来源留待更大海战伏击', '架空 · 密电优势延续更久', false, 'buff:usa:情报先机:12:16:1.08:26:240', 0.20),
      ],
    },
    {
      id: 'v39_pf_13_yanan_counter_mopping', y: 1943, m: 9, d: 280, maxY: 1947, art: 'hundred', actor: 'cpc_1941', target: 'japan',
      title: '敌后大生产与局部反攻', head: '八路军新四军顶住铁壁合围扫荡，于华北华中展开广袤游击反攻', date: '1943年9月',
      body: '面对日军华北方面军残酷的囚笼政策与治安强化运动，敌后抗日根据地开展大生产运动与地道战、地雷战，牢牢牵制数十万日伪军兵力，并率先转入局部反攻。',
      eff: '敌后抗日力量防御、补给与游击袭扰全面增强，或集中主力发起破袭交通线战役。',
      choices: [
        C('坚持大生产与敌后游击局部反攻', '史实 · 解放区日益壮大牵制侵华主力', true, 'buff:cpc_1941:敌后铁流:22:28:1.12:0:280|gold_months:cpc_1941:3', 0.82),
        C('集中主力强攻华北铁路干线据点', '架空 · 短期重创日军补给却面临激烈反扑', false, 'buff:cpc_1941:铁路破袭:28:12:1.14:0:200|gold_months:japan:-2', 0.18),
      ],
    },
    {
      id: 'v39_pf_14_island_hopping_gilberts', y: 1943, m: 11, d: 315, maxY: 1947, art: 'leyte', actor: 'usa', target: 'japan', req: 'v39_pf_11_arsenal_of_democracy_pacific',
      title: '中太平洋跳岛 · 塔拉瓦与马绍尔强登', head: '美军越过日军坚固孤岛直取关键航空基地，岛链防御网支离破碎', date: '1943年11月',
      body: '尼米兹与麦克阿瑟展开中太与西南太双轴跳岛战术，以绝对海空优势跳过特鲁克、拉包尔等重兵孤岛使其自生自灭，锋芒直指马里亚纳内圈防线。',
      eff: '美军两栖登陆与攻城推进提速，或采取逐岛彻底清剿的保守打法。',
      choices: [
        C('坚持越岛蛙跳直扑马里亚纳核心圈', '史实 · 极大缩短通向日本本土的战争进程', true, 'buff:usa:蛙跳铁拳:28:14:1.18:32:240', 0.84),
        C('逐岛清剿特鲁克与拉包尔确保后方无虞', '架空 · 后勤绝对安全却延长战事一年', false, 'buff:usa:稳妥清礁:16:22:1.04:24:240', 0.16),
      ],
    },
    {
      id: 'v39_pf_15_ichigo_offensive', y: 1944, m: 4, d: 365, maxY: 1948, art: 'taierzhuang', actor: 'japan', target: 'roc',
      title: '一号作战 · 豫湘桂决战与衡阳血战', head: '日军孤注一掷动用五十万兵力打通大陆交通线，方先觉孤军死守衡阳四十七天', date: '1944年4月',
      body: '海上航线频遭美潜艇绞杀之际，日军发动侵华史上最大规模「一号作战」企图打通平汉粤汉铁路并摧毁在华美军机场。中国军民于衡阳等城拼死血战，耗干日军最后锐气。',
      eff: '日军在华发起最后猛攻但后勤枯竭，中国守军激发出惨烈守城斗志。',
      choices: [
        C('孤注一掷发动豫湘桂一号作战', '史实 · 虽暂通走廊却透支全部侵华国力', true, 'buff:japan:一号孤注:24:6:1.10:0:120|buff:roc:衡阳铁骨:12:24:1.0:0:200|gold_months:japan:-3', 0.78),
        C('放弃大陆扩张收缩兵力回防本土与南洋', '架空 · 保存日本精锐应对美军两栖反攻', false, 'buff:japan:本土固守:10:26:1.0:18:240', 0.22),
      ],
    },
    {
      id: 'v39_pf_16_imphal_kohima', y: 1944, m: 5, d: 385, maxY: 1948, art: 'singapore', actor: 'india_uk', target: 'japan', req: 'v39_pf_06_burma_expeditionary',
      title: '英帕尔—科希马决战 · 白骨街道', head: '英印军依托空投防箱死守阿萨姆门户，日军第十五军雨季断粮全线溃败', date: '1944年5月',
      body: '牟田口廉也妄图翻越印缅崇山峻岭直取英帕尔，结果在英印空运补给铁壁与季风雨季中陷入断粮泥潭，数万日军惨死在泥泞的白骨街道，英印与中国驻印军顺势反攻缅甸。',
      eff: '英印与缅甸防线转守为攻重创日军西南翼，或严守阿萨姆静待欧洲战事结束。',
      choices: [
        C('空运固守英帕尔随即全面反攻缅甸', '史实 · 打通中印史迪威公路重创日军', true, 'buff:india_uk:英帕尔大捷:24:22:1.10:0:220|buff:burma_uk:反攻缅甸:20:14:1.10:0:200', 0.82),
        C('仅守住印缅边境隘口避免雨季出击', '架空 · 保存英印部队兵力降低丛林减员', false, 'buff:india_uk:阿萨姆坚壁:10:26:1.0:0:220', 0.18),
      ],
    },
    {
      id: 'v39_pf_17_philippine_sea_saipan', y: 1944, m: 6, d: 410, maxY: 1948, art: 'leyte', actor: 'usa', target: 'japan', req: 'v39_pf_14_island_hopping_gilberts',
      title: '马里亚纳射火鸡 · 攻克塞班岛', head: '第五舰队击落三百余架日军舰载机，B-29超级堡垒轰炸机正式将东京纳入航程', date: '1944年6月19日',
      body: '美日航母在菲律宾海爆发史上最大航母空战，美军F6F地狱猫配合无线电近炸引信将日军重组航母航空队一举歼灭。随着塞班岛陷落，东条内阁垮台。',
      eff: '美军建立战略轰炸日本本土的基地、重创日军产能，或先绕袭台湾海峡。',
      choices: [
        C('强夺塞班修建B-29战略轰炸基地', '史实 · 日本本土工业区暴露于烈焰之下', true, 'buff:usa:马里亚纳制空:26:16:1.12:38:240|ic:japan:-3', 0.84),
        C('主力转攻台湾切断日本南洋生命线', '架空 · 直接截断海运走廊加速资源窒息', false, 'buff:usa:海峡锁喉:22:14:1.12:34:240|gold_months:japan:-3.5', 0.16),
      ],
    },
    {
      id: 'v39_pf_18_leyte_gulf', y: 1944, m: 10, d: 460, maxY: 1948, art: 'leyte', actor: 'usa', target: 'japan', req: 'v39_pf_17_philippine_sea_saipan',
      title: '莱特湾海战 · 帝国海军终章', head: '人类史上规模最宏大海上决战在菲律宾群岛打响，武藏号沉没、联合舰队全军覆没', date: '1944年10月23日',
      body: '麦克阿瑟兑现「我回来了」誓言重返菲律宾。联合舰队孤注一掷启动捷一号作战，在苏里高海峡、锡布延海与萨马岛外海拼尽最后家底，主力舰群几乎全灭。',
      eff: '美军彻底粉碎联合舰队并光复菲律宾门户，或日军栗田舰队冒险突入莱特湾玉石俱焚。',
      choices: [
        C('三路合围莱特湾彻底终结联合舰队', '史实 · 太平洋此后完全化为盟军内海', true, 'buff:usa:重返菲律宾:30:16:1.14:42:240|gold_months:japan:-4', 0.84),
        C('栗田舰队不顾损失强冲莱特湾登陆场', '架空 · 重创美军运输船团延缓登陆进程', false, 'buff:japan:决死突入:24:8:1.08:26:140|gold_months:usa:-2.5', 0.16),
      ],
    },
    {
      id: 'v39_pf_19_okinawa_iwojima', y: 1945, m: 3, d: 520, maxY: 1949, art: 'leyte', actor: 'usa', target: 'japan', req: 'v39_pf_18_leyte_gulf',
      title: '硫磺岛与冲绳血战 · 本土门户洞开', head: '折钵山升起星条旗，大和号特攻沉没于东海，日本本土面临最后决战', date: '1945年3月',
      body: '美军付出惨烈代价相继攻占硫磺岛与冲绳，日本最后战列舰大和号在无空中掩护下沉没。随着曼哈顿工程进入倒计时，远东战局走向终局。',
      eff: '美军攻抵九州门户并推进核威慑工程，或转为海空彻底封锁迫降。',
      choices: [
        C('强攻冲绳岛并加速终极战略武器部署', '史实 · 彻底击溃日本外围海空防线', true, 'buff:usa:冲绳决胜:30:16:1.14:36:220|nuke:usa:1', 0.80),
        C('以绝对海空封锁与水雷窒息日本列岛', '架空 · 避免残酷登陆伤亡迫使东京屈服', false, 'buff:usa:饥饿封锁:14:22:1.04:40:260|gold_months:japan:-4.5', 0.20),
      ],
    },
    {
      id: 'v39_pf_20_august_storm_pf', y: 1945, m: 8, d: 560, maxY: 1949, art: 'august', actor: 'ussr_east_1941', target: 'manchukuo_1941', req: 'v39_pf_19_okinawa_iwojima',
      title: '八月风暴 · 红军百万铁流横扫关东军', head: '苏联履行雅尔塔承诺对日宣战，三路方面军翻越大兴安岭闪电摧毁伪满防线', date: '1945年8月9日',
      body: '在欧战胜利整整三个月后，华西列夫斯基统率一百五十万久经沙场的红军精锐分三路突入中国东北，配以美军战略轰炸与中国军民全线大反攻，彻底敲响日本帝国丧钟。',
      eff: '苏联远东全面对日及伪满开战并获装甲风暴锐气，或维持苏日中立条约观望。',
      choices: [
        C('发动八月风暴横扫伪满洲国与关东军', '史实 · 十余日彻底终结第二次世界大战', true, 'war:ussr_east_1941:japan:0|war:ussr_east_1941:manchukuo_1941:0|buff:ussr_east_1941:八月风暴:38:18:1.26:0:200|buff:roc:全面大反攻:26:16:1.14:0:200', 0.88),
        C('维持苏日中立条约集中精力重建欧洲', '架空 · 美中两军独自承担对日最后决战', false, 'gold_months:ussr_east_1941:4|pact:ussr_east_1941:japan:6', 0.12),
      ],
    },
  ]),
];
