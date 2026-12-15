// Source notes and save ID mapping are in docs/HISTORY_CRISIS_632.md.
export function reviseCrisis(v23) {
  const byId=new Map(v23.map(x=>[x.id,x]))
  const us='usa_1962', su='ussr_1962', cu='cuba_1962'
  const first='v39_cb_u2_photos_excomm', announce='cb1962_quarantine_blockade'
  const active='cb1962_quarantine_in_force', talks='cb1962_black_saturday_deal'
  const sea='v39_cb_black_saturday_arkhipov', reply='cb1962_public_response'
  const added=[]
  function patch(id, date, actor, target, prev, title, headline, body, effectSummary, normal, other) {
    const [triggerYear,triggerMonth,triggerDay,minDay]=date
    const item=byId.get(id) ?? {id,scenarioIds:['cuban_1962']}
    if(!byId.has(id)) added.push(item)
    const choices=[normal,other].filter(Boolean).map(([title,subtitle,effectCode],i)=>({
      title,subtitle:(i?'改写 · ':'史实 · ')+subtitle,isHistorical:i===0,effectCode,aiWeight:i?0.22:other?0.78:1
    }))
    Object.assign(item,{triggerYear,triggerMonth,triggerDay,minDay,maxYear:triggerYear,
      title,headline,dateLabel:triggerYear+'年'+triggerMonth+'月'+triggerDay+'日',body,effectSummary,
      illustration:'scroll_cuban_1962',actorSpecId:actor,targetSpecId:target,choices,
      conditions:[{type:'nationAlive',specId:actor},{type:'nationAlive',specId:target}],
      obsoleteIf:[{type:'nationDead',specId:target}]})
    if(prev) Object.assign(item,{requiresEvent:prev,requiresHistoricalChoice:true})
    if(actor===us||actor===su) {
      item.requireAtPeace=[us,su]
      if(triggerYear===1962) item.conditions.push({type:'atPeace',specId:us,otherSpecId:cu},{type:'nationAlive',specId:cu})
    }
    byId.set(id,item)
  }
  patch(first,[1962,10,16,0],us,cu,null,'白宫收到侦察照片','肯尼迪召集顾问，商议古巴局势',
    '10 月 14 日拍摄的照片经分析后送到白宫。肯尼迪今天听取汇报，顾问们讨论交涉、隔离等不同方案。美国尚未公开宣布决定。',
    '继续磋商可保留公开交涉的机会。若在此刻开战，后续隔离和秘谈都将中止。',
    ['暂不公开，继续磋商','召集顾问评估情况','tension:5'],['立即与古巴开战','美古进入战争状态','war:usa_1962:cuba_1962|tension:30'])
  patch(announce,[1962,10,22,6],us,cu,first,'肯尼迪发表电视讲话','美国向公众说明危机，宣布将实行海上隔离',
    '白宫准备公布侦察结果，要求苏联撤走部署在古巴的导弹。宣布决定与实际执行之间，还有交涉的时间。',
    '宣布隔离会使双方关系紧张。放弃隔离则停止这条事件线。',
    ['宣布海上隔离','暂不直接交战','tension:9'],['只通过联合国交涉','取消海上隔离','tension:-3'])
  patch(active,[1962,10,24,8],us,cu,announce,'海上隔离生效','此前宣布的隔离措施开始执行',
    '美国已将生效时间通知苏联。部分苏联船只改变航向，美苏两国仍在通过外交渠道传递消息。',
    '对峙继续，双方仍可谈判。',['执行隔离并保持接触','局势依旧紧张','tension:5'],['暂停执行','中止隔离，等待会谈','tension:-5'])
  patch(sea,[1962,10,27,11],su,us,active,'黑色星期六 · 海上险情','古巴附近的海上对峙没有演变成直接交火',
    '苏联潜艇 B-59 在与外界联系困难的情况下浮出水面。有关艇内讨论的细节来自事后回忆，不能据此断定当时有一场正式表决。',
    '海上险情单独记入史册，外交解决仍待磋商。',['记录险情，暂不公开','海上局势仍然紧张','tension:2'],
    ['提议联合通报','尝试缓和局势，不代替当日密谈','tension:-2'])
  patch(talks,[1962,10,27,11],us,su,active,'黑色星期六 · 华盛顿密谈','罗伯特·肯尼迪与苏联大使多勃雷宁会面',
    '一架美机在古巴上空被击落。美国司法部长与苏联大使秘密会谈，传递美国不入侵古巴的保证，并私下谈及日后从土耳其撤走导弹。苏联尚未公开答复。',
    '继续谈判，等待莫斯科答复。拒绝接触则不会出现次日的和解。',
    ['私下传递保证','保留公开解决的空间','tension:-5'],['拒绝这一安排','双方维持对峙','tension:12'])
  patch(reply,[1962,10,28,12],su,us,talks,'莫斯科公开回应','赫鲁晓夫通过广播向肯尼迪答复',
    '苏联宣布愿意拆除并运回部署在古巴的导弹。美方不入侵古巴的保证是公开安排的一部分。落实撤除、核查和解除隔离仍需时间。',
    '接受方案降低紧张度，海上隔离不会在当天自动解除。',
    ['接受安排并落实撤除','危机开始缓和','tension:-19|stability:ussr_1962:4|stability:usa_1962:4'],['坚持原有部署','拒绝撤除，维持对峙','tension:12'])
  patch('cb1962_lift_quarantine',[1962,11,20,35],us,cu,reply,'美国解除海上隔离','撤除工作取得进展，白宫决定结束隔离',
    '距莫斯科公开答复已过去三周多。白宫收到进一步保证，确认可以撤销海上隔离。',
    '隔离告一段落，紧张度下降。',['解除海上隔离','结束海上对峙','tension:-6'],['暂缓解除','局势仍不明朗','tension:4'])
  patch('cb1963_direct_link',[1963,6,20,247],us,su,reply,'美苏签署直通通信协议','日内瓦达成建立直通通信线路的谅解备忘录',
    '危机期间，译电和转递消息占用了宝贵的时间。双方商定在华盛顿与莫斯科之间建立直接文字通信线路。最初的方式是电传。',
    '建立直接通信，降低局势误判的风险。',['签署协议','同意建设线路','tension:-5'],['沿用原有渠道','暂不建设专线','stability:usa_1962:1'])
  patch('v3885_cb_hotline_test_ban',[1963,8,5,293],us,su,reply,'莫斯科签署部分禁试条约','美、苏、英三国签署条约',
    '条约禁止在大气层、外层空间和水下进行核武器试验。条约在 10 月 10 日生效。直通通信协议是另一份文件。',
    '签署后国际紧张度下降。',['签署部分禁试条约','缓和三国关系','tension:-8'],['暂缓签署','延长谈判','tension:4'])
  patch('cb1962_sino_indian_border',[1962,10,20,4],'prc_1962','india_1962',null,'中印边境冲突扩大','中印边境东段与西段发生大规模战斗',
    '边界争议和此前的对峙持续升级。中印双方对边界线的主张不同，外交接触尚未解决争议。',
    '边境战事与加勒比海的谈判各自发展。',['进入交战','中印交战','war:prc_1962:india_1962|tension:4'],['继续谈判','暂不交战','tension:-2'])
  patch('cb1962_de_gaulle_independent_europe',[1964,1,27,468],'france_1962','prc_1962',null,'中法建交公报','巴黎和北京同时公布建立外交关系的决定',
    '两国政府商定建立外交关系，并在三个月内任命大使。法国的外交选择为两国带来新的接触渠道。',
    '两国关系缓和，不自动缔结军事同盟。',['公布建交公报','互派大使','tension:-3'],['推迟公报','继续磋商','stability:france_1962:1'])
  const treaty=byId.get('v39_cb_degaulle_force_de_frappe')
  Object.assign(treaty,{title:'爱丽舍条约 · 法德合作',headline:'戴高乐和阿登纳在巴黎签署条约',
    body:'两国同意定期磋商，推动外交、国防、教育及青年交流方面的合作。',effectSummary:'合作增强两国发展，协商机制本身不改变交战关系。'})
  Object.assign(treaty.choices[0],{title:'签署合作条约',subtitle:'史实 · 加强定期协商与交流',effectCode:'ic:france_1962:2|ic:wger_1962:2|tension:-2'})
  Object.assign(treaty.choices[1],{title:'暂缓签署',subtitle:'改写 · 优先国内建设',effectCode:'ic:france_1962:2'})
  v23.push(...added)
  // Resolve the sea incident first, then present the independent diplomatic decision on the same date.
  const a=v23.indexOf(byId.get(sea)), b=v23.indexOf(byId.get(talks))
  if(a>b) [v23[a],v23[b]]=[v23[b],v23[a]]
}
