// Reviewed records and calendar conventions are in docs/HISTORY_DATES_642.md.
// Preserve event IDs for saves. New stages have their own decision and date.
export function reviseDates(roster, all, pack) {
  const scene = 'victorian_1836'
  const setup = pack.scenarios.find(x => x.id === scene)
  const court = id => {
    const index = setup.nations.findIndex(n => n.id === id)
    const row = roster[scene].find(s => s.nationIndex === index)
    if (!row || row.founder.name !== setup.nations[index].rulerName) throw new Error('Court mismatch ' + id)
    return row
  }
  const india = setup.nations.find(n => n.id === 'britain').anchors.find(a => a.provinceName === '加尔各答')
  Object.assign(india, {lon:88.36, lat:22.57})
  const house = (row,surname,given) => {
    Object.assign(row.founder,{surname,given})
    Object.assign(row.families.find(f => f.isRuling),{surname,label:surname+'家族'})
  }
  const uk = court('britain')
  house(uk,'汉诺威','威廉')
  Object.assign(uk.founder,{birthYear:1765,birthMonth:8,birthDay:21,age:70,title:'联合王国国王'})
  Object.assign(uk.successors[0],{name:'维多利亚',surname:'汉诺威',given:'维多利亚',gender:1,
    accessionName:'维多利亚女王',title:'肯特的维多利亚公主',accessionTitle:'联合王国女王',age:16,birthYear:1819,birthMonth:5,birthDay:24,
    relationNote:'威廉四世的侄女，肯特公爵爱德华之女'})
  const update = (row,name,fields) => {
    const person = row.notables.find(n => n.name === name)
    if (!person) throw new Error('Missing official ' + name)
    Object.assign(person,fields)
  }
  update(uk,'亨利·帕麦斯顿',{birthYear:1784,birthMonth:10,birthDay:20,age:51,title:'外交大臣'})
  update(uk,'阿瑟·威灵顿',{birthYear:1769,birthMonth:5,birthDay:1,age:66,title:'威灵顿公爵'})
  const ru = court('russia')
  house(ru,'罗曼诺夫','尼古拉')
  Object.assign(ru.founder,{title:'俄国皇帝',age:39,birthYear:1796,birthMonth:7,birthDay:6})
  Object.assign(ru.successors[0],{name:'亚历山大',accessionName:'亚历山大二世',given:'亚历山大',surname:'罗曼诺夫',
    title:'俄国皇储',accessionTitle:'俄国皇帝',age:17,birthYear:1818,birthMonth:4,birthDay:29,relationNote:'尼古拉一世之子'})
  // Ratings are gameplay parameters. Do not transfer a minister's name, titles or traits to a successor.
  function heir(name,surname,given,title,year,note,fields={}) {
    return {name,surname,given,title,age:Math.max(0,1836-year),birthYear:year,gender:0,role:'Successor',
      relationNote:note,traits:[],military:65,administrative:70,diplomatic:70,charisma:65,...fields}
  }
  const au = court('austria')
  house(au,'哈布斯堡-洛林','斐迪南')
  au.successors = [heir('弗朗茨·约瑟夫','哈布斯堡-洛林','弗朗茨·约瑟夫','奥地利皇帝',1830,
    '斐迪南一世的侄子，父亲弗朗茨·卡尔放弃继承权',
    {age:5,birthMonth:8,birthDay:18,earliestYear:1848,accessionName:'弗朗茨·约瑟夫一世'})]
  const pr = court('prussia')
  house(pr,'霍亨索伦','腓特烈·威廉')
  pr.successors = [
    heir('腓特烈·威廉王储','霍亨索伦','腓特烈·威廉','普鲁士国王',1795,'腓特烈·威廉三世之子',
      {age:40,birthMonth:10,birthDay:15,accessionName:'腓特烈·威廉四世'}),
    heir('威廉亲王','霍亨索伦','威廉','普鲁士国王',1797,'腓特烈·威廉四世之弟',
      {age:38,birthMonth:3,birthDay:22,earliestYear:1861,accessionName:'威廉一世'})]
  const jp = court('japan')
  jp.successors = [
    heir('德川家庆','德川','家庆','第十二代将军',1793,'德川家齐之子'),
    heir('德川家定','德川','家定','第十三代将军',1824,'德川家庆之子',{earliestYear:1853})]
  const pt = court('portugal')
  house(pt,'布拉干萨','玛丽亚')
  pt.successors = [heir('佩德罗五世','布拉干萨','佩德罗','葡萄牙国王',1837,'玛丽亚二世之子',
    {earliestYear:1853,birthMonth:9,birthDay:16})]
  court('sikh_1836').successors = [heir('卡拉克·辛格','辛格','卡拉克','旁遮普君主',1801,
    '兰吉特·辛格长子',{age:34,birthMonth:2,birthDay:9,deathYear:1840})]
  for (const [row,label] of [[jp,'世子'],[pr,'普鲁士王储'],[au,'奥地利大公'],[court('sikh_1836'),'旁遮普王储']]) {
    const first=row.successors[0]
    first.accessionTitle=first.title
    first.title=label
  }
  const qing = court('qing')
  update(qing,'林则徐',{title:'江苏巡抚',birthYear:1785,birthMonth:8,birthDay:30,age:50,relationNote:'道光年间任江苏巡抚，后赴广东查禁鸦片'})
  update(qing,'魏源',{title:'经世学者'})
  update(qing,'曾国藩',{title:'翰林院庶吉士',birthYear:1811,earliestYear:1838,relationNote:'道光十八年中进士，此后入翰林院'})
  update(qing,'左宗棠',{title:'湖南巡抚幕僚',birthYear:1812,earliestYear:1852,relationNote:'入湖南巡抚幕府参与政务'})

  const byId = new Map(all.map(e=>[e.id,e]))
  const added = []
  function edit(id,year,month,day,title,headline,body,summary,options,extra={}) {
    let ev=byId.get(id)
    if(!ev) {
      if(!id.startsWith('v642_vc_')) throw new Error('Missing '+id)
      ev={id,scenarioIds:[scene],minDay:1,illustration:'scroll_silkroad_peace'}
      added.push(ev)
      byId.set(id,ev)
    }
    const dateLabel=year+' 年 '+month+' 月'+(day?' '+day+' 日':'')
    Object.assign(ev,{triggerYear:year,triggerMonth:month,maxYear:year,dateLabel,title,headline,body,
      effectSummary:summary,choices:options.map(([title,subtitle,effectCode],i)=>({
        title,subtitle,effectCode,isHistorical:i===0,aiWeight:options.length===1?1:i===0?0.7:0.3
      })),...extra})
    if(day) ev.triggerDay=day
    else delete ev.triggerDay
    return ev
  }
  const after=requiresEvent=>({requiresEvent,requiresHistoricalChoice:true})
  const alive=specId=>({type:'nationAlive',specId})
  const war=(specId,otherSpecId)=>({type:'atWar',specId,otherSpecId})
  const queen='v39_vc_01_queen_victoria'
  edit(queen,1837,6,20,'维多利亚即位','威廉四世去世，十八岁的侄女继承王位',
    '王位传到肯特公爵之女维多利亚手中。她即位时年满十八岁，无须由母亲摄政。加冕典礼在次年举行。',
    '王位交接后，由新君与内阁确定施政方向。',[
      ['由维多利亚继位','新君与内阁继续合作','stability:britain:4'],
      ['另议王位归属','暂缓交接，政局动荡','stability:britain:-5']])
  const humen='v39_vc_03_humen_opium'
  edit(humen,1839,6,3,'虎门销烟','林则徐在广东虎门主持公开销烟',
    '清廷查禁鸦片，收缴的鸦片在虎门海滩分批销毁。中英围绕禁烟、赔偿与通商发生争执，两国还在交涉。',
    '禁烟影响民心与外交关系，当日不发动战争。',[
      ['在虎门公开销烟','处置收缴的鸦片，加剧外交争执','stability:qing:3|tension:5'],
      ['暂缓销毁，先行交涉','继续扣存，留待商议','gold_months:qing:-0.5|tension:-2']])
  edit('v642_vc_pearl_estuary',1840,6,null,'英军封锁珠江口','英国远征军抵达中国近海',
    '虎门销烟后，英国决定派出远征军。舰队抵达珠江口，封锁与交涉成为眼前的抉择。',
    '英国若执行封锁，中英进入战争。',[
      ['封锁珠江口','中英交战','war:britain:qing:0'],
      ['撤回封锁要求','双方保持交涉','tension:-5']],
    {actorSpecId:'britain',targetSpecId:'qing',requireAtPeace:['britain','qing'],...after(humen)})
  const perry='v39_vc_08_black_ships_japan'
  edit(perry,1853,7,8,'黑船来航','佩里率美国舰队抵达浦贺外海',
    '美方要求递交国书。幕府面对的是如何接待来使和答复通商要求，此时尚未签约。','接收国书会开启次年交涉。',[
      ['接受国书，留待复议','保留谈判渠道','tension:3'],
      ['拒绝接收国书','中断此次交涉','tension:9']],{requireAtPeace:['japan','usa']})
  edit('v642_vc_kanagawa',1854,3,31,'神奈川条约','日美代表在神奈川议定和亲条款',
    '协定涉及下田、箱馆两港的补给和遇险船员救助。它没有一次开放全部贸易，更不等于明治维新。','缔约改善关系，拒签则继续交涉。',[
      ['签订日美和亲条约','两国关系缓和','tension:-5|gold_months:japan:0.5'],
      ['暂不签约','维持原有港口限制','tension:6']],
    {actorSpecId:'japan',targetSpecId:'usa',requireAtPeace:['japan','usa'],...after(perry)})
  const rail = 'v39_vc_10_us_railroad_boom'
  const bill = edit(rail,1862,7,1,'太平洋铁路法','美国以土地与融资支持东西铁路建设',
    '法案为铁路和电报建设提供支持。签署法案只是起点，线路尚未贯通。','动用财政启动工程，收益要等到竣工。',[
      ['批准铁路法案','先期投入建设','gold_months:usa:-1|ic:usa:2'],
      ['推迟拨款','暂不启动工程','stability:usa:1']])
  delete bill.requiresEvent
  edit('v642_vc_promontory',1869,5,10,'太平洋铁路接轨','两条铁路在犹他领地的普罗蒙特里峰相接',
    '中央太平洋铁路与联合太平洋铁路在此接轨，东西间的长途运输由此改变。','铁路建设完成后改善运输。',[
      ['安排跨线联运','接轨后运力提高','gold_months:usa:2|buff:usa:铁路联运:0:0:1.08:0:280'],
      ['分段经营','两家公司分别安排运输','gold_months:usa:1']],
    {actorSpecId:'usa',...after(rail)})
  edit('v39_vc_12_suez_canal_1869',1869,11,17,'苏伊士运河通航','地中海和红海之间开辟新航路',
    '新航道缩短了欧洲与南亚间的海路。运河公司负责经营，通航带来的利益如何分配仍有争议。','通航带来贸易收入，双方也可另议收费。',[
      ['开放国际通航','航运与商贸增长','gold_months:egypt:2|gold_months:britain:1.5'],
      ['重订收费办法','增加当地收入，外交关系趋紧','gold_months:egypt:3|tension:3']])
  const office = edit('v39_vc_13_qing_self_strengthening',1861,1,20,'总理各国事务衙门设立','清廷设立办理对外事务的专门机构',
    '清廷任命奕䜣等办理对外交涉。各地后来兴办的工厂和船政机构尚需逐步筹建。','选择集中办理或沿用各省交涉。',[
      ['设立总理衙门','统一协调交涉','stability:qing:3|tension:-2'],
      ['仍由各省分办','保留地方办理权限','gold_months:qing:0.5']])
  delete office.requiresEvent
  edit('v642_vc_alexander',1855,3,2,'俄国皇位交接','俄国皇位面临交接',
    '史实中，俄国旧历二月十八日尼古拉一世去世，皇位传至其子亚历山大。新君此时尚未颁布解放农奴的宣言。',
    '接受交接可继续推进改革。改走其他路线时，后续宣言不会照常出现。',[
      ['亚历山大继位','确认新的在位君主','stability:russia:1'],
      ['保留旧君，另议继承安排','改写继位经过，宫廷争议加剧','stability:russia:-4']],{actorSpecId:'russia'})
  edit('v39_vc_14_russia_serf_emancipation',1861,3,3,'解放农奴宣言','亚历山大二世签署改革文件',
    '俄国旧历二月十九日，宣言赋予农奴人身自由。土地份额和赎买问题仍需在各地落实。','改革改变社会关系，后续落实仍需支出。',[
      ['签署宣言和配套法令','推行改革并负担过渡开支','stability:russia:5|gold_months:russia:-1'],
      ['推迟颁布','社会矛盾持续','stability:russia:-4']],after('v642_vc_alexander'))
  const berlin = edit('v3885_cb_berlin_reassurance',1963,6,26,'肯尼迪访问西柏林','美国总统在舍讷贝格市政厅前发表演说',
    '柏林墙已把城市分隔。肯尼迪在西柏林公开表达支持，并未在当天缔结新的军事同盟。','公开表态影响民心，私下磋商则缓和紧张。',[
      ['在市政厅前演说','西柏林获得公开支持','morale:wger_1962:8|tension:2'],
      ['改为闭门磋商','降低对峙程度','tension:-3']],{actorSpecId:'usa_1962',targetSpecId:'wger_1962',requireAtPeace:['usa_1962','ussr_1962']})
  delete berlin.requiresEvent
  const train=edit('v3885_cb_tokyo_revival_1964',1964,10,1,'东海道新干线开通','东京与新大阪之间开始高速铁路运营',
    '东海道新干线在东京奥运会开幕前投入运营。线路连接两大都市圈，改变沿线出行。','开行新车增加运输能力。',[
      ['按期开行','改善运输与商贸','gold_months:japan_1962:1.5|ic:japan_1962:2'],
      ['推迟正式营业','延长试运营','gold_months:japan_1962:-0.5']])
  delete train.targetSpecId
  delete train.obsoleteIf
  for (const id of ['yalta_conference_1945','v39_e44_14_yalta_conference']) {
    const parties=id==='v39_e44_14_yalta_conference'?['uk','ussr','usa']:['uk','ussr']
    const meeting=edit(id,1945,2,4,'雅尔塔会议开幕','美、英、苏三国首脑在克里米亚会谈',
      '会议从二月四日持续到十一日。代表团讨论德国战后的占领安排、波兰问题和联合国筹建。开幕当日并未完成全部议程。',
      parties.length===3 ? '三国仍然共同对德作战。' : '美国以会谈参与方出现，本局只结算仍在对德作战的英国和苏联。',[
        ['协调战后安排','维持三方合作',parties.map(p=>'war_support:'+p+':4').join('|')],
        ['搁置争议议题','分歧暂未解决','tension:6']],
      {conditions:parties.flatMap(id=>[alive(id),war(id,'germany')])})
    delete meeting.requiresEvent
  }
  edit('v181_free_france_resistance_1941',1940,6,18,'戴高乐的六月十八日号召','戴高乐从伦敦呼吁继续抵抗',
    '法军正面临严重挫折，戴高乐通过英国广播公司发表讲话，号召愿意继续抵抗的人与他联系。自由法国的组织随后逐步发展。',
    '公开号召影响抵抗意愿。',[
      ['播出号召','鼓舞继续抵抗的人们','morale:france:10|war_support:france:8'],
      ['暂不公开广播','先联络海外人员','gold_months:france:-0.5']],
    {conditions:[alive('uk'),war('france','germany'),war('uk','germany'),
      {type:'anyOf',children:[{type:'controlsCity',specId:'germany',keywords:['巴黎','里尔','鲁昂'],minMatches:1},
        {type:'armyNearCity',specId:'germany',keywords:['巴黎'],maxHops:2}]}]})
  edit('v3879_fp1870_siege_of_paris',1870,9,19,'巴黎围城开始','巴黎与外界的交通受到威胁',
    '色当之战后，巴黎在九月四日成立国防政府。九月十九日，包围巴黎的战事进入新阶段。','围城须有普方部队接近，且巴黎仍在法方手中。',[
      ['维持巴黎防务','支付守城开支','buff:france_1870:巴黎守卫战:0:14:1.0:0:130|gold_months:france_1870:-1'],
      ['尽早议和','双方停止交战','peace:france_1870:prussia_1870']],
    {conditions:[{type:'controlsCity',specId:'france_1870',keywords:['巴黎'],minMatches:1},
      {type:'armyNearCity',specId:'prussia_1870',keywords:['巴黎'],maxHops:1}]})
  return added
}
