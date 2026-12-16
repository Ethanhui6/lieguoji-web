import assert from 'node:assert/strict'

// 这些剧本由 Swift 提供开局国家表。此处仅修官方人物和事件，保留原事件 ID。
// 职位、日期及证据精度见 docs/HISTORY_CABINETS_652.md。四维数值仅供模拟。
export function reviseCabinets(roster, all, pack) {
  const nation = (scene, index, expected) => {
    const row = roster[scene].find(x => x.nationIndex === index)
    assert(row && expected.includes(row.founder.name), 'Unexpected nation '+scene+'/'+index)
    return row
  }
  const oldPerson = (row,name) => {
    const p = [...row.notables,...row.successors,row.founder].find(p=>p.name===name)
    assert(p, 'Missing original person '+name)
    return p
  }
  const profile = (start,name,title,role,birth,relationNote,prior) => {
    const [given,surname] = name.includes('·') ? name.split(/·(?=[^·]+$)/)
      : [name.slice(name.startsWith('李')?1:2),name.slice(0,name.startsWith('李')?1:2)]
    const p={gender:0,military:56,administrative:80,diplomatic:82,charisma:76,traits:[], ...prior,
      name,surname,given,title,role,relationNote}
    if (birth) {
      const [birthYear,birthMonth,birthDay] = Array.isArray(birth)?birth:[birth]
      const [year,m,d] = start
      Object.assign(p,{birthYear,age:year-birthYear,ageEvidence:'year'})
      if(birthMonth) {
        Object.assign(p,{birthMonth,birthDay})
        if(m*100+d<birthMonth*100+birthDay) p.age--
        delete p.ageEvidence
      }
    } else Object.assign(p,{age:prior?.age??40,ageEvidence:'unknown'})
    return p
  }
  // 职位分配按名册次序进行。部长先于外交或财政候选人，不能被自动补缺抢占。
  function place(row,...people) {
    const names = new Set(people.map(p=>p.name))
    row.notables = [...people,...row.notables.filter(p=>!names.has(p.name))]
  }
  const fr14=nation('ww1_1914',4,['雷蒙·普恩加莱']), aug=[1914,8,1]
  const clemenceau=profile(aug,'乔治·克列孟梭','瓦尔省参议员','Diplomat',1841,
    '参议员，1917 年 11 月才再度组阁',oldPerson(fr14,'乔治·克列孟梭'))
  const millerand=oldPerson(fr14,'亚历山大·米勒兰')
  fr14.successors=[
    {...profile(aug,'保罗·德沙内尔','法兰西共和国总统','Successor',[1855,2,13],'1920 年 2 月接替普恩加莱'),earliestYear:1920},
    {...profile(aug,millerand.name,'法兰西共和国总统','Successor',1859,'1920 年 9 月接替德沙内尔',millerand),earliestYear:1920}
  ]
  place(fr14,profile(aug,'勒内·维维亚尼','总理兼外交部长','Chancellor',1863,
    '1914 年 6 月组阁，8 月初交出外交部职务'),clemenceau)

  const fr36=nation('ww2_eve_1936',3,['阿尔贝·勒布伦']), jan=[1936,1,1]
  place(fr36,profile(jan,'皮埃尔·赖伐尔','法国总理','Chancellor',[1883,6,28],'1936 年 1 月开局主持内阁'),
    profile(jan,'阿尔贝·萨罗','参议员','Diplomat',1872,'前总理，1936 年 1 月下旬再次组阁'),
    profile(jan,'莱昂·布鲁姆','众议员','Diplomat',1872,'人民阵线领袖，1936 年 6 月组阁'))
  const fr39=nation('ww2_europe_1939',3,['阿尔贝·勒布伦']), sep=[1939,9,1]
  place(fr39,profile(sep,'爱德华·达拉第','法国总理兼国防与战争部长','Chancellor',[1884,6,18],
    '1938 年 4 月组阁，1939 年 9 月开战时任总理'))

  const president='伊格纳齐·莫希齐茨基', general='爱德华·希米格维'
  const prime36='马里安·曾德拉姆-科希恰乌科夫斯基', prime39='费利齐安·斯瓦沃伊-斯克瓦德科夫斯基'
  for(const [scene,start] of [['ww2_eve_1936',jan],['ww2_europe_1939',sep]]) {
    const pl=nation(scene,4,[general,president]), early=start===jan
    const rydz=oldPerson(pl,general), sikorski=oldPerson(pl,'瓦迪斯瓦夫·西科尔斯基')
    pl.founder=profile(start,president,'波兰共和国总统','Ruler',[1867,12,1],'1926 年就任，1933 年连任')
    pl.successors=[{...profile(start,'瓦迪斯瓦夫·拉奇凯维奇','波兰共和国总统','Successor',1885,
      '1939 年 9 月 30 日在国外就任总统'),earliestYear:1939}]
    const premier=profile(start,prime39,early?'陆军将领':'波兰总理兼内务部长',early?'WarCommander':'Chancellor',1885,
      '1936 年 5 月 15 日起主持内阁')
    const current=early?[profile(start,prime36,'波兰总理','Chancellor',1892,'1935 年 10 月至 1936 年 5 月组阁')]:[]
    place(pl,...current,profile(start,general,early?'武装力量总监':'波兰元帅兼武装力量总司令',
      'WarCommander',[1886,3,11],early?'1935 年任总监，1936 年 11 月才获元帅军衔':'战争爆发时负责军事指挥',rydz),
      premier,{...profile(start,sikorski.name,'波兰将领','WarCommander',1881,
        '1939 年 9 月底出任流亡政府总理，未任共和国总统',sikorski),earliestYear:1939})
    const family=pl.families.find(f=>f.isRuling)
    if(family) family.surname=pl.founder.surname
  }
  const jp31=nation('china_1931',3,['裕仁'])
  place(jp31,profile([1931,9,18],'若槻礼次郎','内阁总理大臣','Chancellor',[1866,3,21],
    '第二次若槻内阁，1931 年 4 月至 12 月在任'),
    {...oldPerson(jp31,'本庄繁'),role:'WarCommander',title:'关东军司令官',relationNote:'九一八事变时指挥关东军'})

  const opening=[1894,7,25], qing=nation('jiawu_1894',0,['爱新觉罗·载湉']), japan=nation('jiawu_1894',1,['睦仁'])
  function envoy(row,person) {
    const i=row.notables.findIndex(p=>p.name===person.name)
    if(i<0) row.notables.push(person)
    else row.notables[i]=person
  }
  envoy(qing,profile(opening,'李经方','前出使日本大臣','Diplomat',null,'曾出使日本，1895 年参与马关议和'))
  envoy(japan,profile(opening,'陆奥宗光','外务大臣','Diplomat',1844,'与伊藤博文同为马关议和的日方全权代表'))
  Object.assign(oldPerson(qing,'左宝贵'),{relationNote:'奉军将领，在平壤负责北部防务'})
  Object.assign(oldPerson(qing,'邓世昌'),{relationNote:'北洋海军致远舰管带'})
  Object.assign(oldPerson(japan,'山县有朋'),{title:'陆军大将',relationNote:'1894 年秋出任第一军司令官'})
  Object.assign(oldPerson(japan,'大山岩'),{title:'陆军大臣',relationNote:'1894 年秋出任第二军司令官'})

  const q='qing_1894', j='japan_1894', r='russia_1894'
  const war={type:'atWar',specId:q,otherSpecId:j}, peace={...war,type:'atPeace'}
  const alive=specId=>({type:'nationAlive',specId})
  const extra=[]
  function original(id) {
    const e=all.find(x=>x.id===id)
    assert.deepEqual(e?.scenarioIds,['jiawu_1894'],'Missing original '+id)
    return e
  }
  function date(year,month,day) {
    return {triggerYear:year,triggerMonth:month,triggerDay:day,maxYear:year,
      dateLabel:year+' 年 '+month+' 月 '+day+' 日'}
  }
  function options(a,b) {
    return [a,b].map(([title,subtitle,effectCode],i)=>({title,subtitle:(i?'改写 · ':'史实路线 · ')+subtitle,
      isHistorical:i===0,effectCode,aiWeight:i?0.28:0.72}))
  }
  function insert(id,when,text,choices,flags) {
    const prev=all.find(e=>e.id===id)
    const [title,headline,body,effectSummary]=text
    const row={id,scenarioIds:['jiawu_1894'],minDay:1,...date(...when),title,headline,body,effectSummary,
      illustration:prev?.illustration??'scroll_silkroad_peace',actorSpecId:q,targetSpecId:null,choices,...flags}
    if(prev) {
      assert.deepEqual(prev.scenarioIds,row.scenarioIds)
      Object.assign(prev,row)
    } else extra.push(row)
  }
  const yellow='jw1894_yellow_sea_battle', yalu='jw1894_pyongyang_yalu_front'
  const weihai='jw1894_weihaiwei_last_stand', treaty='v3885_jw_shimonoseki_taiwan'
  const reform='jw1894_wuxu_modernization'
  insert('jw650_pyongyang_1894',[1894,9,15],[
    '平壤城北的防守','左宝贵守北面，清军须决定各部如何互援',
    '日军从数路进攻平壤。左宝贵所部负责北面的玄武门、牡丹台一线。各军能否守住城外阵地，关系到清军退路。历史上清军当夜撤出平壤。',
    '收拢余部会损失士气，调援则从国库拨款。'],
    options(['收拢各部向北转移','保存余部，士气下滑','morale:'+q+':-5|morale:'+j+':3'],
      ['拨款调援城北','耗费军费，增援守军','gold_months:'+q+':-1|fortify:'+q+':2']),
    {targetSpecId:j,conditions:[war,alive('joseon_1894')]})
  Object.assign(original(yellow),{maxYear:1894,title:'黄海大东沟海战',
    headline:'丁汝昌与伊东祐亨所率舰队在大东沟外海相遇',
    body:'北洋海军完成护送任务后，在鸭绿江口外海与日本联合舰队相遇。史实中邓世昌指挥的致远舰在冲向日舰时沉没。海战过后，北洋海军面临修舰和守港的两难。'})
  Object.assign(original(yalu),date(1894,10,24),{title:'鸭绿江防线与辽东沿岸',
    headline:'日军第一军向鸭绿江推进，第二军准备在辽东沿海登陆',
    body:'平壤战事过去一个多月，日军第一军试图越过鸭绿江。第二军另从海路进逼辽东。日本方面须决定是否同时动用两路兵力，清军仍有机会守住辽东各地。'})
  const lushun=original('v3885_jw_lushun_defense')
  Object.assign(lushun,date(1894,11,21),{conditions:[war,...original(yalu).conditions.slice(1)],
    body:'日军第二军在辽东沿岸登陆后，先后进逼金州、旅顺口。史实中旅顺口于十一月二十一日失守，北洋海军失去重要修船基地。此时守军仍须决定是固守船坞还是退守内地。'})
  Object.assign(original('v3885_jw_liaodong_winter_front'),{maxYear:1895,conditions:[war],
    title:'辽东冬战 · 海城攻守',headline:'清军在辽南筹划反攻，海城成为争夺焦点',
    body:'日军在上一年十二月攻占海城。此后清军多次组织反攻，战事延续到春季。朝廷眼下须在增兵辽南与守卫山海关之间分配兵力。'})
  original(weihai).maxYear=1895

  // 谈判筹备和签约共用既有威海卫前置。筹备的两种方案都可能继续交涉，
  // 不给早已越过三月的存档强加一个从未记录过的新事件。
  insert('jw650_shimonoseki_talks',[1895,3,20],[
    '春帆楼开议','李鸿章、李经方与伊藤博文、陆奥宗光在马关会晤',
    '清方先前派出的使臣因全权证书问题未能开议。三月二十日，双方代表在马关春帆楼正式会谈。清方提出先行停战，赔款及割地条件此时仍待交涉。',
    '选择争取停战或加强后方防备。两条路线都保留后续签约决定。'],
    options(['先争取停战','维持交涉，缓和局势','tension:-3|stability:'+q+':2'],
      ['边谈边筹防务','拨款加强防备','gold_months:'+q+':-1|fortify:'+q+':2']),
    {targetSpecId:j,requiresEvent:weihai,conditions:[war]})
  const shimonoseki=original(treaty)
  Object.assign(shimonoseki,{title:'马关条约的签署',headline:'双方议定条款，清廷面临签约抉择',
    body:'四月十七日，李鸿章、李经方与伊藤博文、陆奥宗光签署《马关条约》。条款涉及辽东半岛、台湾、澎湖及赔款等。列强随后对辽东问题的干预尚未发生。'})
  shimonoseki.choices.find(c=>c.isHistorical).title='签订和约，赔款休兵'
  insert('jw650_petition_1895',[1895,5,2],[
    '公车上书','进京应试的举人联名反对和约',
    '马关签约的消息传入京城。康有为等人联络各省举人，提出拒绝批准和约、整军与变法等主张。各地呈文陆续递交，朝廷是否采纳仍未决定。',
    '陈情会牵动朝局，不会立即撤回和约或建立新军。'],
    options(['联名陈述时务','朝野争论加剧','stability:'+q+':-2|morale:'+q+':2'],
      ['暂缓议论','缓解朝中分歧','stability:'+q+':2']),
    {requiresEvent:treaty,requiresHistoricalChoice:true,conditions:[peace]})
  const secret=original('v3885_jw_li_lobanov_treaty')
  Object.assign(secret,date(1896,6,3),{targetSpecId:q,conditions:[alive(q),alive(j)],requiresHistoricalChoice:true,
    body:'李鸿章在莫斯科与俄国外交、财政大臣议约。俄方寻求在中国东北修筑铁路的权利，清政府则希望得到对日安全保障。签约后如何勘测、修筑和经营铁路，仍需另行交涉。',
    effectSummary:'接受中俄合作并推动铁路建设，或拒绝让出路权。'})

  // 戊戌诏书有独立的国内前提。在甲午改写路线中不把公车上书强充为既成事实。
  Object.assign(original(reform),date(1898,6,11),{targetSpecId:null,obsoleteIf:[],
    title:'光绪颁布明定国是诏',headline:'朝廷决定是否以诏书推行新政',
    body:'光绪帝在六月十一日颁布《明定国是诏》。新政涉及教育、实业和政务。京师大学堂的筹办与各地执行新政都需要经费，也会遭遇朝中阻力。',
    effectSummary:'立即推行新政会增加开支、推动实业，暂缓则可稳定朝局。',
    choices:options(['诏令各省推行新政','拨款兴学，推动实业','gold_months:'+q+':-1|ic:'+q+':4|stability:'+q+':-3'],
      ['暂缓全面改制','维持朝局','stability:'+q+':3'])})
  insert('jw650_wuxu_coup',[1898,9,21],[
    '戊戌政变','新政推行百余日，宫廷权力冲突加剧',
    '九月二十一日，慈禧太后重新训政，光绪帝受到幽禁。多数新政措施随后撤销，京师大学堂得以保留。政变与先前的变法诏书分属不同阶段。',
    '撤回部分新政将削弱实业收益，维持改革则需承受进一步动荡。'],
    options(['收回部分新政','实业受挫，朝局震荡','ic:'+q+':-2|stability:'+q+':-4'],
      ['保留新政机构','继续拨款，承受阻力','gold_months:'+q+':-1|stability:'+q+':-6']),
    {requiresEvent:reform,requiresHistoricalChoice:true,conditions:[alive(q)]})
  return extra
}
