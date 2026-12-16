// 长平至河外、马邑至西域。史源及时间精度见 docs/HISTORY_WEI_HAN_652.md。
export function reviseWeiHan(roster, events) {
  const z = roster.zhanguo_260bce, h = roster.hanwu_133bce
  const named = (arr,name) => {
    const p = arr.find(a => a.name===name)
    if(!p) throw Error('名册缺少 '+name)
    return p
  }
  const update = (arr,name,fields) => Object.assign(named(arr,name),fields)
  const unknown = {ageEvidence:'unknown'}
  const representative = (row,group,name,reason) => {
    Object.assign(row.founder,{name,surname:'',given:name,title:'诸部代表',ageEvidence:'collective',relationNote:reason})
    // 同一合并势力不构造统治整个区域的王族世系。
    row.families = row.families.filter(f=>!f.isRuling && f.surname!==group)
  }
  Object.assign(z[4].founder,unknown,{relationNote:'魏昭王之子，信陵君的异母兄。生年待考。',deathYear:-243})
  update(z[4].successors,'魏增',{...unknown,earliestYear:-243,deathYear:-228})
  update(z[4].successors,'魏假',{...unknown,earliestYear:-228})
  update(z[4].notables,'魏无忌',{...unknown,deathYear:-243,relationNote:'封信陵君。与魏王同父，窃符与合纵取决于本局。'})
  update(z[4].notables,'晋鄙',{...unknown,deathYear:-257})
  update(z[4].notables,'朱亥',{...unknown,title:'大梁隐士',relationNote:'侯嬴所识的大梁屠者，后助魏无忌夺军。'})
  function addNotable(row,name,title,role,relationNote,age,years={}) {
    if(row.notables.some(p=>p.name===name))return
    row.notables.push({name,surname:name.slice(0,1),given:name.slice(1),title,role,relationNote,
      gender:0,age,...unknown,traits:[],military:70,administrative:70,diplomatic:70,charisma:70,...years})
  }
  addNotable(z[4],'侯嬴','夷门监者','Diplomat','信陵君礼遇的夷门监者，后为窃符献策。',67,{deathYear:-257})
  addNotable(h[0],'王恢','将屯将军','WarCommander','大行王恢倡议设伏。',45,{deathYear:-133})
  addNotable(h[0],'李息','材官将军','WarCommander','马邑诸将之一，后与卫青出兵河南地。',37)
  addNotable(h[0],'路博德','伏波将军','WarCommander','元鼎五年由桂阳出兵。',42,{earliestYear:-112})
  // 王龁先攻赵，之后秦才以白起为上将。
  const wang = named(z[0].notables,'王龁')
  z[0].notables = [wang,...z[0].notables.filter(p=>p!==wang)]
  update(z[0].notables,'白起',{...unknown,deathYear:-257})
  update(z[1].notables,'赵括',{...unknown,relationNote:'马服君赵奢之子。是否接替廉颇取决于本局。'})
  representative(z[7],'挛鞮','匈奴诸部','诸部合并呈现，不以冒顿家系倒推长平时的在位者。')
  representative(z[8],'驺','百越诸部','百越分处多地，未置统一越王。')
  representative(z[9],'西羌','羌戎诸部','以西陲诸部合并参演，首领姓名未定。')
  for(const i of [7,8,9]) z[i].successors = []
  z[7].notables = []
  z[8].notables = z[8].notables.filter(p=>p.name==='译吁宋')
  if(z[8].notables.length) update(z[8].notables,'译吁宋',{...unknown,earliestYear:-219,relationNote:'西瓯君长，秦军南下时期出场。'})
  z[9].notables = []
  // 不把后来反秦的田儋、齐王假排成齐王建的连续继承人。
  z[2].successors = z[2].successors.filter(p=>!['田假','田儋'].includes(p.name))
  for(const i of [0,1,2,3,5,6]) Object.assign(z[i].founder,unknown)
  Object.assign(h[0].founder,{birthYear:-156,ageEvidence:'year',deathYear:-87})
  update(h[0].notables,'韩安国',{...unknown,role:'WarCommander',title:'护军将军',relationNote:'以御史大夫领护军，马邑诸将受节制。'})
  const han = named(h[0].notables,'韩安国')
  h[0].notables = [han,...h[0].notables.filter(p=>p!==han)]
  update(h[0].notables,'李广',{...unknown,title:'骁骑将军',relationNote:'以卫尉参加马邑行动。'})
  update(h[0].notables,'卫青',{...unknown,earliestYear:-129,title:'车骑将军',relationNote:'按《汉书·武帝纪》元光六年领兵出上谷，未预授大司马。'})
  update(h[0].notables,'张骞',{...unknown,earliestYear:-126,title:'太中大夫',relationNote:'自西域归汉后入列，尚未封博望侯。'})
  update(h[0].notables,'桑弘羊',{...unknown,earliestYear:-119,title:'财政官员',relationNote:'在盐铁议政时期进入财政人才名册。'})
  update(h[0].notables,'杨仆',{...unknown,earliestYear:-112,title:'楼船将军',relationNote:'元鼎五年分道出兵南越。'})
  Object.assign(h[1].founder,unknown,{deathYear:-126})
  const yi=update(h[1].notables,'伊稚斜',{...unknown,accessionTitle:'单于',relationNote:'军臣单于之弟。军臣去世后与太子于单争立。'})
  h[1].successors=[{...yi,role:'Successor',earliestYear:-126}]
  update(h[1].notables,'赵信',{...unknown,earliestYear:-123,title:'自次王',relationNote:'汉军出塞后归匈奴。'})
  for(const i of [2,3,4,5,6])Object.assign(h[i].founder,unknown)
  Object.assign(h[3].founder,{relationNote:'越繇王丑与东越王余善并处。剧本将两方合为闽越。'})
  if(!h[3].notables.some(p=>p.name==='驺余善'))h[3].notables.push({
    name:'驺余善',surname:'驺',given:'余善',title:'东越王',role:'Diplomat',gender:0,age:35,...unknown,
    relationNote:'与越繇王并立。本局以同一方的交涉人呈现，非越繇王臣属。',traits:[],
    military:72,administrative:70,diplomatic:74,charisma:72
  })
  representative(h[7],'安归','西域诸国','疏勒、龟兹、于阗、楼兰等分立，合并参演。楼兰王安归并非此时的西域共主。')
  const byId=new Map(events.map(v=>[v.id,v])), add=[]
  const war=(specId,otherSpecId)=>({type:'atWar',specId,otherSpecId})
  const alive=specId=>({type:'nationAlive',specId})
  const peace=(specId,otherSpecId)=>({type:'atPeace',specId,otherSpecId})
  const city=(specId,name)=>({type:'controlsCity',specId,keywords:[name],minMatches:1})
  function revise(id,year,month,actor,target,title,headline,body,options,conditions=[],prior,override={}) {
    const original=byId.get(id)
    if(!original && id!=='v652_hw_mayi')throw Error('缺少事件 '+id)
    const v = {
      id,scenarioIds:[year < -200?'zhanguo_260bce':'hanwu_133bce'],
      triggerYear:year,triggerMonth:month,minDay:1,maxYear:year,
      title,headline,dateLabel:'公元前'+(-year)+'年',body,
      effectSummary:options[0][1]+'。另一选择可'+options[1][1]+'。',
      illustration:year===-260?'scroll_changping_260bce':'scroll_silkroad_peace',
      actorSpecId:actor,...(target ? {targetSpecId:target} : {}),conditions,
      ...(prior ? {requiresEvent:prior,requiresHistoricalChoice:true}:{}),
      choices:options.map(([title,summary,effectCode],i)=>({
        title,subtitle:(i?'推演 · ':'史实 · ')+summary,isHistorical:i===0,effectCode,aiWeight:i===0?0.75:0.25
      })),...override
    }
    if(original){for(const key of Object.keys(original))delete original[key];Object.assign(original,v)}
    else add.push(v)
  }
  const change='changping_260bce', enclose='changping_starve_260bce', order='handan_rescue_257bce'
  const tally='xinlingjun_qiefu_257bce', relief='handan_siege_relief_257bce'
  const recall='v39_zg_xunling_coalition', coalition='five_states_hezhong_247bce'
  const front=[war('qin','zhao')], siege=[...front,city('zhao','邯郸'),peace('wei','zhao')]
  revise(change,-260,7,'zhao','qin','长平换将 · 廉颇去留','王龁攻赵，赵军坚壁，赵王听闻秦人独畏赵括',
    '廉颇屡战不利，改守营垒。秦人散布消息，声称只怕赵括。赵王是否临阵换将？',
    [['改用赵括','改由赵括领兵，秦方有机会暗换主将','morale:zhao:3'],['留任廉颇','继续固守，打断白起合围的原有进程','fortify:zhao:3']],front)
  revise(enclose,-260,9,'qin','zhao','长平断粮 · 白起合围','赵括替廉颇出战，秦军暗中改由白起统率',
    '秦军佯退，赵军追击后与营垒分离。秦军若能截断粮道，战局将转入围困。赵军仍可固守待援。',
    [['截断粮道','削弱赵军士气并加强秦军攻势','buff:qin:长平合围:18:6:1.08:0:90|morale:zhao:-12'],['收兵整理阵地','巩固秦军阵线，暂停追击','fortify:qin:3']],front,change)
  revise(order,-257,3,'wei','qin','邯郸告急 · 晋鄙驻邺','秦围赵都，赵国通过平原君向魏国求援',
    '魏安釐王已令晋鄙率军救赵。秦又派人威胁魏国。平原君的求援书接连送到大梁，魏军是否继续前行？',
    [['令晋鄙驻邺观望','暂缓接战，信陵君另谋救赵','fortify:wei:1'],['撤回魏军','放弃出援，结束窃符支线','gold:wei:200']],siege,enclose)
  revise(tally,-257,7,'wei','qin','窃符救赵 · 侯嬴献计','晋鄙按兵，信陵君求计于夷门守者侯嬴',
    '侯嬴建议请如姬从魏王处取出兵符，再由朱亥陪同前往邺地。晋鄙手中有重兵，单凭符节能否接掌，尚无把握。',
    [['依计取符，朱亥同行','由魏无忌接掌援军，魏秦直接交战','war:wei:qin:0|morale:wei:5'],['遵王命留驻','让晋鄙继续按兵，停止出援','fortify:wei:2']],siege,order)
  revise(relief,-257,12,'chu','qin','邯郸解围 · 春申君赴援','魏军已经出援，楚国是否与赵、魏合力解围',
    '平原君在楚争取外援。魏无忌已率军赴赵，黄歇若也北上，秦军将面对来自城内外的压力。',
    [['黄歇率楚军赴援','楚军参战，缓解赵都压力','war:chu:qin:0|morale:zhao:12|fortify:zhao:3'],['楚军留守','让魏赵自行应对秦军','fortify:chu:2']],
    [...siege,war('wei','qin'),peace('chu','zhao'),peace('wei','chu')],tally)
  revise(recall,-247,2,'wei','qin','魏国告急 · 召还信陵君','秦军攻魏，魏王遣使赴赵迎回魏无忌',
    '窃符之后，魏无忌客居赵国。魏国屡受秦军威胁，毛公、薛公劝他以宗国为重。魏王是否重新授予兵权？',
    [['授上将军印','由魏无忌联络诸侯','morale:wei:6'],['另择主将','保卫大梁，放弃此次合纵','fortify:wei:3']],
    [city('wei','大梁'),peace('wei','zhao')],tally)
  revise(coalition,-247,4,'wei','qin','合纵出兵 · 诸侯相救','信陵君遣使求援，诸侯军向魏国集结',
    '魏无忌获授兵权。史书记下五国军队会合，本局按魏、赵、韩、楚、燕组织援军。各国相互交战时不能按此集结。',
    [['诸侯出兵','五方各自对秦参战，不结永久同盟','war:wei:qin:0|war:zhao:qin:0|war:han:qin:0|war:chu:qin:0|war:yan:qin:0'],['魏军自行防御','结束合纵，增筑魏国防线','fortify:wei:4']],
    ['wei','zhao','han','chu','yan'].flatMap((a,i,list)=>[alive(a),...list.slice(i+1).map(b=>peace(a,b))]),recall)
  revise('hezhong_hanguguan_247bce',-247,5,'wei','qin','河外之战 · 追至函谷关','联军迎战蒙骜，战场由魏境推向秦关',
    '五国军队已经会合。史载联军在河外击退秦军，追至函谷关，秦军闭关。是否追击由本局决定。',
    [['乘势追至关前','提振魏军士气，削弱秦军攻势','morale:wei:10|morale:qin:-8'],['见好即收','整顿联军并巩固魏境','fortify:wei:3']],
    ['wei','zhao','han','chu','yan'].map(a=>war(a,'qin')),coalition)
  const mayi='v652_hw_mayi', north='hw133_wei_qing_henan', west='hw133_huo_qubing_hexi'
  const china='han_133', steppe='xiongnu_133'
  const frontier=[war(china,steppe)]
  revise(mayi,-133,6,china,steppe,'马邑之谋 · 和亲何去何从','王恢主张设伏，韩安国领护军，军臣单于已经入塞',
    '汉廷以边市为饵。军臣单于见沿途牲畜无人照管，又从被俘者口中获悉埋伏，遂率部退去。汉匈是否就此走向公开冲突？',
    [['放弃和亲，转入边境对抗','伏击未成，汉匈关系破裂','war:han_133:xiongnu_133:0|morale:han_133:-3'],['保住边市，另遣使者','延续交涉，暂停这条出塞路线','pact:han_133:xiongnu_133:3|gold:han_133:100']], [peace(china,steppe)])
  revise(north,-127,3,china,steppe,'卫青收河南地 · 筑朔方','汉廷拟由云中出兵，夺回黄河以南的河套地区',
    '卫青与李息奉命西进。朝中争论是否耗费人力筑城运粮，主父偃等主张以河为塞。出兵与筑城都要付出代价。',
    [['出兵河南，经营朔方','加强北部守备，支出军费','fortify:han_133:3|gold_months:han_133:-1|morale:han_133:8'],['据旧塞休整','积蓄军费，暂停后续远征','gold:han_133:250']],frontier,mayi)
  revise(west,-121,5,china,steppe,'河西出击 · 霍去病西进','霍去病分春、夏两次出征，河西诸部局势动摇',
    '匈奴在河西受挫，浑邪王等开始谋求出路。经营河西需要驻军与补给，后来分置诸郡仍需时日。',
    [['向河西进军','加强出征部队，消耗军费','buff:han_133:河西远征:16:4:1.08:0:120|gold_months:han_133:-1'],['停在旧塞','加强现有防线，不继续北进','fortify:han_133:4']],frontier,north)
  revise('v3885_hw_mobei_campaign',-119,6,china,steppe,'漠北之役 · 卫霍分道','卫青与霍去病将分道出塞，汉廷须筹集军马和粮草',
    '卫青由定襄、霍去病由代郡出发。史载两军远入漠北，战马损耗甚多。若休养边郡，便可留存军力。',
    [['卫霍分道北进','加强攻势并支出两个月军费','buff:han_133:漠北远征:20:4:1.14:0:210|gold_months:han_133:-2'],['依托边塞休整','增强城防','fortify:han_133:3']],frontier,west)
  revise('hw133_zhang_qian_silkroad',-119,8,china,'wusun_133','张骞再使西域 · 联络乌孙','汉廷拟请乌孙东归故地，昆莫还要权衡诸部意见',
    '张骞建议以财物和婚姻争取乌孙。乌孙内部意见不一，未答应立即东迁夹击匈奴。双方得以互遣使者，副使也前往中亚各地。',
    [['遣张骞出使','拓展往来，乌孙保留独立决定权','gold:han_133:180|gold:wusun_133:120|stability:han_133:3'],['暂缓遣使','留存使团开支','gold:han_133:300']],
    [alive('wusun_133'),peace(china,'wusun_133')],west)
  revise('hw133_nanyue_campaign',-112,10,china,'nanyue_133','南越政变 · 汉廷议出师','吕嘉反对内属，杀南越王兴和王太后，另立建德',
    '汉使遇害，先遣军覆没。路博德、杨仆受命分道南下，约会番禺。史载次年汉军才攻入番禺，出兵能否平定南越仍看本局。',
    [['命两军分道南下','对南越开战，番禺归属由战局决定','war:han_133:nanyue_133:0|morale:han_133:8'],['再遣使交涉','暂缓进军，节省开支','gold:han_133:180']],[city('nanyue_133','番禺')])
  revise('hw133_luntai_edict',-89,6,china,null,'轮台之议 · 是否继续屯田','桑弘羊等请增设轮台屯田，朝廷须权衡转运和民力',
    '轮台远在西域，增派戍卒需要沿途接济。刘彻拒绝这次屯田请求，转而要求地方重农、减轻负担并维持边备。',
    [['驳回增屯，重视农事','减轻民力负担，提升安定','stability:han_133:12|gold:han_133:350'],['采纳增屯建议','支出军费，加强边防','gold_months:han_133:-2|fortify:han_133:4']])
  const salt=byId.get('v3885_hw_salt_iron_monopoly')
  Object.assign(salt,{title:'盐铁之议 · 筹措边费',headline:'连年用兵，朝廷议由官府经营盐铁',body:'盐铁收入关系到边郡军费，也牵动盐户与冶户的生计。孔仅、东郭咸阳等参与经营，桑弘羊参与财政筹划。此处只决定盐铁政策。',effectSummary:'选择官营增加收入，或减轻商户负担。',dateLabel:'公元前119年',maxYear:-119})
  Object.assign(salt.choices[0],{title:'由官府经营盐铁',subtitle:'史实 · 增加收入以补边费'})
  delete salt.requiresEvent
  // 益州与朝鲜各有政治背景，不因另一场未发生的征伐而一并消失。
  const dian=byId.get('v3885_hw_dian_yizhou'), joseon=byId.get('v3885_hw_wiman_joseon')
  for(const v of [dian,joseon]){delete v.requiresEvent;v.dateLabel='公元前'+(-v.triggerYear)+'年';v.maxYear=v.triggerYear}
  Object.assign(dian,{headline:'汉使要求滇王入朝，滇池地区面临新的政治选择',body:'汉军兵临滇池，滇王归附。汉廷设置益州郡，赐王印，仍让滇王治理原有部众。游戏以附属关系体现这种安排。'})
  Object.assign(joseon,{triggerYear:-109,maxYear:-109,title:'朝鲜争端 · 王险城之役',dateLabel:'公元前109年',headline:'汉使与朝鲜发生冲突，汉廷决定是否出兵',body:'涉何出使引起冲突，朝鲜随后攻杀涉何。汉廷命杨仆、荀彘分道进兵，围攻持续到次年。王险城是否失守由本局战况决定。',effectSummary:'汉廷可以与朝鲜开战，或尝试交涉。'})
  Object.assign(joseon.choices[0],{subtitle:'史实 · 出兵朝鲜，尚未占领王险城'})
  return add
}
