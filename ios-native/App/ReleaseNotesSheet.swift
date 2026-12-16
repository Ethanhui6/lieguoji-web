import SwiftUI

// 42.8.2 · 行军变速平顺，接战和改令沿弯道收步
// 【操作更顺手】军令连续到达时，部队按画面节奏向前走。降速或暂停后不再带着快进时的惯性，军标和点选位置同步移动。
// 【问题修复】部队刚过弯就接战或折返时，会沿走过的路收步，减少突然横穿弯道的情况。推演速度和战斗结算保持原样。

// 42.8.1 · 军牌避开邻军并可直接点选，近看山水保留地名
// 【操作更顺手】兵力数字会避开邻军，缩放时尽量留在原来一侧。点单支军队或舰队的数字可查看详情，点驻军合计可查看各队。
// 【新玩法与大改动】放大地图仍能看清已有的山川地名。普通势力图和地形图上，山顶随视野逐渐显出小三角标记。

// 42.8.0 · 近看湖岸和城镇时少画屏外岸线，保留转角与建筑朝向
// 【流畅与不卡顿】放大地图查看城池、山脚和河口时，视野外的湖岸和海岸少做无用绘制。朝向一致的建筑共用已摆好的位置。

// 42.7.9 · 捏合和反向拖动优先补齐眼前地形，保留完整底图
// 【流畅与不卡顿】使用精细地形包时，先补齐视野中心。快速拖回或连续变焦后，刚离开屏幕的地形会让出加载顺序。
// 【问题修复】放大过程中，清晰区域和临时底图不再叠在一起变深。换地图或重装地形包后，旧画面不会混进新地图。

// 42.7.8 · 战场墨迹沿前线更新，多州换色分批收尾不反复重画
// 【流畅与不卡顿】局部交战时，战场墨迹只更新受影响的地块和边缘。多州先后完成易主时，剩余州的颜色继续自然铺开。

// 42.7.7 · 减少开窗时反复布局，国情和排行先保留可用的首屏
// 【流畅与不卡顿】打开国情时，先用当前局势显示要点，转场结束后再读取整份详情。国力榜先显示可点选的总分，避免抽屉移动时连续替换两次榜单。
// 【操作更顺手】开页时就能搜索、重试或切换分类，缺少总分时会直接读取完整排行。

// 42.7.6 · 页面切换可打断，图表跟随抽屉平稳展开
// 【操作更顺手】在国情、军队和州郡详情间前进或返回时，先显示主要信息。连续切页时，上一个页面的动画不会抢先展开新页详情。
// 【流畅与不卡顿】柱形图等抽屉就位后再从底部升起，数字和点按位置保持固定。开启“减少动态效果”时直接显示完整图表。

// 42.7.5 · 重开国情、州郡、军队和排行时复用已读详情
// 【流畅与不卡顿】反复查看同一份国情、州郡、军令和排行时，内容没变就复用已读结果。重新打开国力榜时，当前局势仍相同就直接显示上次读完的图表，后台继续核对。
// 【问题修复】即使游戏日期没变，编辑后的资料仍会重新读取。换局和收到内存警告时，清空暂留的详情。

// 42.7.4 · 合并推演与界面请求，换局时丢弃上局的地图刷新
// 【流畅与不卡顿】推演一步或操作后已经刷新地图时，先前排队的同一批更新会自动取消，减少主界面的重复工作。
// 【问题修复】快速切换存档、重新进入地图或连续操作时，上个画面的刷新不会再干扰新地图。

// 42.7.3 · 地图忙时优先跟手，自动镜头恢复后平稳落定
// 【流畅与不卡顿】地图来不及显示下一帧时，自动定位、惯性滑行和战况动效会减少重复绘制。短暂停顿后，自动镜头分步移向目标，避免突然跳过一大段路。
// 【操作更顺手】拖动和捏合仍优先跟随手指。打开“减少动态效果”时，主动定位继续直接到达。

// 42.7.2 · 打开全屏面板时，省去看不见的行军动画
// 【流畅与不卡顿】全屏页面或高抽屉遮住地图后，推演照常继续，收起时直接显示最新军队位置，不再追放积压的行军路线。半屏时仍能看见队伍行进。
// 【问题修复】从全屏详情定位部队时，跟随最新位置，避免镜头回到开窗前的地点。

// 42.7.1 · 按屏幕可见范围绘制地形，减少缩放时的无效工作
// 【流畅与不卡顿】竖屏或分屏浏览大地图时，从远景开始就只绘制可能进入视野的地形块。地图边缘的河流和跨区地形仍然保留。

// 42.7.0 · 减少途中反复换防，区分退路受阻、断粮与被围
// 【新玩法与大改动】边防军连续接到换防令时，会先核对沿途和原防区。仍有必要的守备行程更容易走完，紧急回援与玩家命令依旧优先。
// 【问题修复】撤到失守城镇却找不到返程路线时，军队详情会说明原因。单独显示余粮和被围情况，复查倒计时不再反复记成新命令。

// 42.6.9 · 跨区定位先拉远再落定，手指可随时接管
// 【流畅与不卡顿】远距离定位会按视野调整移动和缩放，在目标处平稳停下。跨区时及时补上进入画面的战况与地名。
// 【操作更顺手】拖动地图时自动巡览会让开，松手后再等十二秒。开启“减少动态效果”时直接定位。
// 【问题修复】暂停后松手，领土、军牌和地名立即跟上当前局势。

// 42.6.8 · 缩远也能看清围城、突破和退却
// 【新玩法与大改动】远看战场，优先标出突破、围城和退却，其他交锋分散到各处。拉近后可看剩余城防、退却方向和同地战果。
// 【操作更顺手】临时战报到期前轻轻淡出。暂停、减少动态效果和高负荷时保留清楚的静态提示。
// 【问题修复】滤掉位置无效的战况，避免无关战报突然出现在地图正中。

// 42.6.7 · 近看地形少画屏幕外的部分，静止军牌保留原位
// 【流畅与不卡顿】放大地图或沿山脊拖动时，减少绘制屏幕外的陆地、河流和地貌。近景仍按当前倍率和季节绘制。
// 【操作更顺手】镜头和兵情没变时，军牌保留位置和点选范围。部队移动、换防或兵力变化时及时更新。

// 42.6.6 · 放大时响应手势，导出等待最新画面
// 【流畅与不卡顿】连续拖动、放大地图时，等待画面的过程中还能接收操作。松手后按最后的位置绘制。
// 【问题修复】导出地图时先收起按钮和浮动提示，等当前镜头画好再分享。点按可取消，转屏或换局后不会沿用之前的画面。

// 42.6.5 · 先看面板主要信息，迁都后跟随当前都城
// 【流畅与不卡顿】打开国情、州郡和军队时先显示主要信息，等抽屉展开再补齐下方内容。舰队整编时省去出航目的地排序。
// 【问题修复】国家概览与都城定位跟随迁都。治国总台读不到财政时可以重试，未读到的工业政策不再显示成均衡。

// 42.6.4 · 打开国力榜先看当日总分，读取中可以搜索与点选
// 【操作更顺手】打开国力排行时，资料齐全就能先看当日总分、搜索国名或点开国家，工业、军事和科技明细随后补齐。
// 【问题修复】排行读取失败时保留已有结果并提供重试。切换对局、回到旧日期或改国名后，点排名会核对国家身份。

// 42.6.3 · 剧本图鉴逐国看人物与史事，补入波兰和土耳其的六位人物
// 【操作更顺手】在剧本图鉴点开一个势力，就能看到它的名臣、继任人选和相关事件。收起后可以接着看下一国。
// 【新玩法与大改动】1962 年剧本为波兰和土耳其各补两名在任官员和一名继任人选。两位继任者到各自的历史日期后才有机会接任。
// 【问题修复】图鉴中的执政者姓名、头衔和能力与开局名册保持一致。1936 年和 1939 年的意大利会同时列出国王与首相。

// 42.6.2 · 继位抉择交代来由，中印边境停火跟随本局经过
// 【新玩法与大改动】英俄继位和中印边境事件补充了人物关系、双方立场和选择后果。1962 年剧本新开的史实局，十月事件引起的原有双边战事会在十一月二十二日停火，并写入编年史。
// 【问题修复】选择谈判、后来重新开战或第三方加入后，不会被原定的边境停火打断。旧存档维持原有局势。

// 42.6.1 · 人物可查本局经历，继位认准本人
// 【新玩法与大改动】在国家的人物页展开履历，可以分开看史料和本人参与的本局大事。已核实的事件保留最近八次选择，标明由谁决定、沿史实还是改写。
// 【问题修复】继任者改名后仍能按本人接任。已经身故、改投别国或失去记录的人，不会被同名者冒替。没有出生记录的人也不会按游戏年龄推算出生年份。

// 42.6.0 · 小州有了独立入口，定位圈对准实际城标
// 【操作更顺手】在耶路撒冷、沂蒙根据地等州的详情和快捷页，可以直接进入旁边的小州。返回时保留原来的页面和抽屉高度。
// 【问题修复】修正特拉维夫等地放大后定位圈偏离城标的问题。行军、编辑和长按指令仍以原来的地图位置为准。

// 42.5.9 · 进军看得清去处，减少原地受令和途中误调
// 【操作更顺手】军队详情直接列出本段去处和预计路程。接到调度令时能看到集结、赶赴港口或回撤的具体原因，改道后不再沿用上一道军令的说法。
// 【问题修复】修复部分军队已经在赶往目标城池，却被误判为没有出发又中途改派的问题。已在城内的部队接防时，也不必再向脚下行军一次。

// 42.5.8 · 松手滑行更自然，缩放跟住指尖，国情可逐层返回
// 【操作更顺手】直接从地图打开国情，进入详情后也能从左缘右滑退回上一层。滑到一半向回拖即可取消，横屏调侧栏宽度时也不会误退。
// 【流畅与不卡顿】地图松手后的滑行距离更稳定，双击放大时会跟住手指点的位置。再触碰地图即可停下。
// 【问题修复】修复旋转屏幕或快速切换国家后，上一个页面偶尔会让当前返回按钮失效的问题。

// 42.5.7 · 看清城防、突破与退向，易主动画结束后停止重绘
// 【流畅与不卡顿】城池易主的旗帜和回放涟漪结束后不再让静止地图一直重画。
// 【操作更顺手】近看围城能读到剩余城防，观战会优先留意城防更低的城市。确认突破时，战报会优先显示。
// 【操作更顺手】退却中的部队按眼前这段路线显示方向，转动地图时箭头跟着转。方向不明确时只写退却。
// 【问题修复】切换回放或加载另一局时及时收起上一段占旗提示。

// 42.5.6 · 高倍缩放减负，恢复超清地物与历代关址
// 【流畅与不卡顿】拉近并平移地图时，海面装饰、地貌细节和驿道只画视野附近的部分。
// 【新玩法与大改动】近看历史地图可见山口与关址。有限定年代的关所随年份出现和退出，回放时也跟随当年的地图。
// 【问题修复】修复超清地图缺少草木、田地和岸边芦苇的问题。地物会避开河面与进城道路。

// 42.5.5 · 缩放时少挤军牌，点开逐支选军
// 【流畅与不卡顿】缩放时城名与兵力牌互相让位更快，密集地区减少重复计算。
// 【操作更顺手】缩远时，同国同州相邻的驻军可以合看兵力。点合计牌能逐支查看，放大后仍保留选中。
// 【操作更顺手】同处多支军旅时，按国分列陆军人数和舰船总数。交战、行军和已选部队仍独立显示。

// 42.5.4 · 面板按需读取与多日推演中及时开窗
// 【流畅与不卡顿】本机一次连续推演多天时，打开详情可以在当天结算后先查看，再继续推演。国情和州郡优先读取眼前的内容，切页时减少重复等待。
// 【操作更顺手】国情资料跨日返回时会标出读取时间，查排行榜和军队时减少重复整理。
// 【问题修复】修复松手和点按后旧页面刷新再次触发、快切州郡时旧资料可能混入新页面的问题。

// 42.5.3 · 页边跟手返回、侧栏避让与图册连续缩放
// 【操作更顺手】竖屏打开下一级页面后，可从左边缘右滑返回，往回拖就能取消。拉宽侧栏松手后，镜头会让开被挡住的城。
// 【操作更顺手】大字号下返回按钮能换行显示。开启减弱动态效果后，图例和消息提示会减少滑动与弹跳。
// 【流畅与不卡顿】地图上大批军队同时行进时，减少了沿途反复计算地面颜色的次数。
// 【问题修复】修复区域图册双指缩放后接着单指拖动，地图会多挪一段的情况。上下滚动列表时，也更不容易误触返回。

// 42.5.2 · 密集战场着色与焦点军牌避让
// 【流畅与不卡顿】大批部队同时行军和城池易主时，减少重复的地面着色与兵力文字绘制准备，保留战场细节。
// 【操作更顺手】选中和交战部队的兵力牌遇到城名会在附近另找空位，不挤走城名，不改变点选位置。

// 42.5.1 · 北条家督、将军空位与甲午议和
// 【新玩法与大改动】日本战国加入永禄之变、富田的将军任命和北条传位。甲午补上平壤、马关开议、公车上书和戊戌政变，后续剧情会看战局和你的选择。
// 【问题修复】校正北条父子、波兰总统和军方职务。法国内阁换届会同步人物和实际官位，关原合战画作不再用于早年的任命。

// 42.5.0 · 沿海城址、湖岸通行与汉武高清开局
// 【操作更顺手】日本战国的饭盛山、古巴的哈瓦那和欧洲的哥本哈根等城更贴近原址，沿海都城避开水面，放大查看和点选更准确。
// 【问题修复】修复汉武剧本在六万格地图上可能因湖边州城无路可走而无法开局的问题。旧档沿用原来的州界和城址。

// 42.4.9 · 行军节奏、军令复核与到达预估
// 【新玩法与大改动】陆军按兵种、地貌和补给行进。部队接近守地时优先走完最后一段，遇到急令仍可转向。行程按剩余路段和关口逐段估算。
// 【问题修复】修复军速调到 200% 至 300% 时多档相同、急弯原路折返，以及原目标已中立仍沿旧命令进军的问题。

// 42.4.8 · 关烟仍见交锋，多日战果分清去向
// 【新玩法与大改动】战场增加交锋、围城、突破、退却和全灭提示。关掉烟雾或减弱动态效果时，仍能看清哪里正在打。
// 【流畅与不卡顿】视野外的战火和箭线减少不必要的绘制。多支部队在同处交战，战果会合并显示。
// 【问题修复】修复加速时漏掉短暂战果的问题，减少把合编、撤销或旧记录误报为阵亡的情况。

// 42.4.7 · 静止时歇帧与手势唤醒
// 【流畅与不卡顿】手指停在地图上、暂停后留有战斗画面或主界面地图移到边界时，减少反复绘制同一个画面。重新拖动立即跟随，松手后重新绘清细节。
// 【问题修复】修正流畅度显示遗漏四分之一秒以上卡顿的问题。切到后台或主动停下的时间不计入卡顿。

// 42.4.6 · 开窗优先读取与侧栏响应
// 【流畅与不卡顿】切换国家和州郡时优先读取眼前页面，离开上一页会撤销多余的预读。翻页声和落印声在后台准备，减少第一次打开页面时的等待。
// 【操作更顺手】国情页先列出已知的疆域、人口、兵力和国库。开启系统减弱动态效果后，横屏侧栏可直接切换，不再来回滑动和回弹。

// 42.4.5 · 桌面视角连续推拉与城镇缩放
// 【流畅与不卡顿】双指拉近或拉远时，地名和战场标记跟着地面一起倾斜，城镇建筑分批更新，减少连续缩放时反复排布。
// 【操作更顺手】松手和转动地图时重新核对城名位置，选中的城和周围地名继续互相避让。

// 42.4.4 · 春秋救宋与五代更替分步推演，校正长平和马邑当事人
// 【新玩法与大改动】晋是否救宋、齐秦是否会师、楚军是否退去可以分别决定。五代的吴唐、晋汉周更替会核对在位者和之前的选择。
// 【新玩法与大改动】战国从长平换将到窃符救赵逐步推进。马邑可以继续交涉，张骞出使乌孙也不再直接结成军事同盟。
// 【操作更顺手】国君、官员、候选人和族谱会区分确切年龄、约数、生年待考和局内年龄。修改年龄时能看到用途说明。
// 【问题修复】纠正春秋使臣误任财官、长平开局主将错位，以及卫青、张骞和杨仆提前出场。已故或离任的人物不会继续替这些事件作决定。

// 42.4.3 · 补绘欧洲边界，修正维斯岛、台北与朝鲜半岛
// 【新玩法与大改动】1914 年欧洲地图补入部分北非、北大西洋及高加索地区。1944 年南斯拉夫游击队以维斯岛为据点，三座大陆城市按当时占领情况调整。
// 【操作更顺手】剧本预览会注明政区参考年份和合并范围。两部 1941 年亚太剧本的台北落在陆地上。
// 【问题修复】2025 年平壤不再被划给韩国。俄国皇位交接可以另选走向，相关改革也会随之改变。

// 42.4.2 · 修正都城偏移和欧洲高清地图边缘读档
// 【操作更顺手】伦敦、华沙、延安等七城尽量贴近原址，城标和可走到的陆地位置更一致。
// 【问题修复】修正陈郢的归属与斯德哥尔摩临水坐标。欧洲高清地图最东侧的格子存档后仍能正确读回。

// 42.4.1 · 核对继位、条约与通车日期，分开虎门销烟和次年战事
// 【新玩法与大改动】虎门销烟、黑船来航、美国铁路立法各有独立后续。维多利亚从公主继位，俄国改革会核对实际在位者。
// 【问题修复】校正七国继位次序及加尔各答位置，拆开雅尔塔开幕和会后结果。明显跨年代或战区的配图改用双方色彩图案。

// 42.4.0 · 史册保留当时的选择、未如期发生的原因和交接记录
// 【操作更顺手】史册能看到哪一天由谁选了哪一项，哪些人物因此离任或接任。待决定的事件排在前面，往事可以按决定时间回看。
// 【问题修复】保留未按期发生的原因。连续点选、切换世界或年记滚动后，已记下的决定依然可查。旧档缺失的选择人保持未知。

// 42.3.9 · 楚汉分封、半岛战事与欧洲各国转向
// 【新玩法与大改动】诸侯就国后，田荣起事、项羽入齐、刘邦东进各有前因。英布可以拒绝转向，吴芮受封须等汉帝即位。
// 【问题修复】1812 年区分结盟、派出辅助军和直接交战。萨拉曼卡与进抵马德里分开，普奥和北欧各国依战况决定是否参战。

// 42.3.8 · 范阳起兵、两京得失与灵武即位
// 【新玩法与大改动】天宝十四载从范阳起兵当日开始。郭子仪与封常清先后接命，马嵬、灵武和两京收复都要看实际战况。
// 【问题修复】安庆绪、史思明和史朝义按前任和在场情况交接。另将六条地区推演与有据可查的历史记录分开。

// 42.3.7 · 国共合作、战区调动和移驻重庆按局势推进
// 【新玩法与大改动】1931 年能否达成合作会影响七七事变后的改编与作战。1937 年开局增加移驻重庆的选择，南京、徐州、武汉、枣宜和湘西各看当地战况。
// 【问题修复】持续交战时不再重复增派开战兵力。拒绝改编或已经停战，相关作战不会照搬原来的结果。

// 42.3.6 · 当事人离任或失去城池后，相关剧情跟着改变
// 【新玩法与大改动】讲演、谈判和继位要看当事人是否仍在场。肯尼迪离任后，他的电视讲话不会照常出现，其他地区的争端仍可独立发展。
// 【问题修复】事件选项会按实际变化显示行军速度、增援和合作效果，原速不再标成加速。

// 42.3.5 · 1812 年的摄政、首相与王位继承
// 【新玩法与大改动】1812 年开局能分清英国、葡萄牙和瑞典的在位君主、主持政务的人和继承人。
// 【问题修复】根据出生年月校正九位君主和二十条继承记录。拿破仑之子此时只有一岁，尚未出生的人不会提前入场。

// 42.3.4 · 任职不改变出身，储位与亲缘分别记录
// 【问题修复】外姓名臣、客卿和另行登场的继任者不会再被随意编入其他家族，或因任职而成为家主。
// 【操作更顺手】摄政、养子和储位不再自动记成亲生父子。保留旧存档已经记下的家庭关系。

// 42.3.3 · 各国按实际战局参战，修复边城点选
// 【新玩法与大改动】日本战国与近代战局按实际参战方展开，盟友和附属国不再一同开战。指挥官会依当前交战对象调整目标。
// 【问题修复】1937 年先协作再改编。修复陈郢在标准地图上点到邻国的问题。

// 42.3.2 · 拒绝参战后保留选择，旧事件加成生效
// 【问题修复】朝鲜、十字军等剧本会检查此前的决定与交战关系。拒绝参战后读档，后续战事不会照旧触发。
// 【操作更顺手】旧事件的增益数值与持续时间能正常显示并生效，合并全典中内容相同的史事。

// 42.3.1 · 人物任职与城址原点对照
// 【问题修复】校正跨国重复任职、过早登场和无名占位，补入有据可查的继任者与名臣。
// 【操作更顺手】新开区域地图上，已核对的城址若与可点选位置相差三公里以上，地理志会显示两处坐标和距离。

// 42.3.0 · 近代中国的任职、合作与战局
// 【新玩法与大改动】改编、合作宣言与持久战讲演分别发生，拒绝改编会改变后续。平型关和忻口按战况分别判定。
// 【问题修复】修正林森、蒋中正和朝鲜宪宗等人物的职务，移除开局提前出现的编制，合并重复的湘西会战。

// 42.2.9 · 古巴危机逐日交涉与改写
// 【新玩法与大改动】从白宫收到照片到莫斯科公开答复，宣布隔离、生效、密谈和解除各有日期。拒绝谈判后会保留分歧。
// 【问题修复】直通通信协议与部分禁试条约各自发生，法德合作不再重复结算。

// 42.2.8 · 欧洲政局按任期交接
// 【问题修复】法国总统和总理分列，西班牙按选举与代职交接，芬兰总司令在就任总统前保留军职。
// 【操作更顺手】欧洲地图标明边界的参考年份与资料空白。

// 42.2.7 · 校正日本战国三十段史事与人物交接，增加近畿详览
// 【新玩法与大改动】桶狭间可出击或留守，影响今川家接班人和松平家的去向。本能寺事变按在位人物与选择处理，三法师不会在出生前登场。
// 【问题修复】长筱归回 1575 年，本能寺归回 1582 年，姊川等重复战事拆清前因和后果。日本舆图增加近畿入口。

// 42.2.6 · 按开局日期区分条约、对峙与参战
// 【新玩法与大改动】邦交总览分清防务协定、协助、中立和争端。1914 年各国分日参战，1939 年英法是否响应也要看波兰局势和你的选择。
// 【问题修复】改正冷战剧本里的条约成员。经济伙伴、驻军所在国和提供援助的国家不会因此全部开战。

// 42.2.5 · 史事按日推进，记住分支抉择，区分推演与史料
// 【新玩法与大改动】写明日期的史事按剧本日历推进。开局以前发生的事只作背景，亲自决定后，后续事件会检查你选过的走向。
// 【问题修复】当代世界的未来剧情标明为推演。选择其他走向后，号外不再照搬默认结果。

// 42.2.4 · 幼主、摄政与城址
// 【问题修复】幼主和高龄人物保留实际年龄。1836 年西班牙女王、巴西皇帝与摄政各归其位，嬴政和伊达政宗不会在出生前继位。
// 【操作更顺手】新德里等都城更贴近原址。查看日本战国等密集城镇时，城名会避开周围据点和选中圈。

// 42.2.3 · 剧本地图看山势，点地标查看细部
// 【操作更顺手】剧本馆的地理图按当地高程绘出山影。竖屏全图有空位时，可以直接点下方地标，放大查看海峡、岛屿和城镇周边。
// 【问题修复】修正汉武大帝剧本在 6 万格地图上可能无法开局的问题。湖边城镇会沿本州已有的陆路选址，避免落进水里。
// 【问题修复】修正欧洲地图把波罗的海部分海岸画成湖岸的问题。切换剧本后会清除上张地图的拖动和缩放状态。

// 42.2.2 · 拖图与巡航调帧
// 【流畅与不卡顿】大战中连续拖图时，画面会根据手机负载调整刷新速度，松手后逐步恢复。高倍速观战优先响应手势，保留你设置的帧率上限和省电选择。

// 42.2.1 · 自动保存与恢复
// 【流畅与不卡顿】读档后再次自动保存，能沿用已经核实的地图数据，减少大地图反复保存时的等待。
// 【问题修复】保存中途换局时，旧进度不会盖掉新局的备份。如果存档缺页或外置地图不符，会保留可读备份，必要时把完整地图随进度一起保存。

// 42.2.0 · 高倍拖图时的城镇道路
// 【流畅与不卡顿】放大到 13 倍以上查看城镇时，拖动地图可以先看新位置，城门道路和码头衔接会在准备好后补上。快速换区会停掉上一处的绘制任务。

// 42.1.9 · 临水城镇、地图工坊和自建副本
// 【操作更顺手】武汉、上海、香港、新加坡和威尼斯等地的城镇会沿实测岸线布置。轻点或长按可见的城门和栈桥就能选中本城，减少点到对岸的情况。
// 【问题修复】修正伊斯坦布尔附近海岸被画成湖岸的问题。保存自建副本会带上地形和州界，导入失败时保留原画布和撤销记录。

// 42.1.8 · 山川与水系标注
// 【操作更顺手】缩远看秦岭、青藏高原和阿尔卑斯山，放大再看河流、湖泊与海峡。沿河的字会随河道转向，短河段放不下时改为横排。
// 【问题修复】山河名称给国名、城名和军牌让位。切换剧本会清掉上张地图的标注，镜头停下后也能看到新地名。

// 42.1.7 · 州郡地名志
// 【新玩法与大改动】点开州郡就能查附近的山河、城镇、关隘和港湾。查江户也能找到东京，现代地名会单独注明。
// 【问题修复】相邻的城不再随意共用古今名称。资料不足时保留剧本里的原名。

// 42.1.6 · 剧本据点与开局城址
// 【操作更顺手】在剧本详览里放大地图，就能点选都城附近的据点，查看城名和靠岸位置。势力图也能放大看清小国。
// 【问题修复】修正日本战国、欧洲等剧本里部分城镇的位置。开局时，更多都城能落在原址附近。一战欧洲图补上了北欧和东部部分地区的归属。

// 42.1.5 · 历史地图取景与地形
// 【操作更顺手】历史新局开场和复位时，镜头会把各方都城一起收入画面。缩远时军标会变小，方便看清海岸和岛屿。切换剧本后，镜头不会沿用上一局的缩放。
// 【操作更顺手】在剧本详览中找到一座城，再切到势力图就能对照附近的地盘。直接切回地理图，还会保留刚才的放大倍数。
// 【问题修复】放大看海峡时，点水面不再自动跳到对岸的州郡。新地图的山影按当地地形绘制，避免装过旧地貌包后山脊和海岸对不上。

// 42.1.4 · 剧本馆和开局地图
// 【新玩法与大改动】38 部历史剧本分用七张地理底图。日本战国能看到北海道和濑户内海，欧洲向西展开到冰岛，太平洋战区延伸到夏威夷，世界图补齐两极。
// 【操作更顺手】在剧本馆点开大图，可以切换地理和势力，放大查看海岸、湖岛与都城，再从图上直接开局。
// 【问题修复】历史新局的山川、岸线、州界和地名按同一张图定位。换剧本或重开时更新预览，旧存档保留原来的地图。

// 42.1.3 · 应用与行宫共用下方读取的 release_notes.json。
// 【问题修复】补全九一八剧本珠江口真实香港城址并保持清晰海港体量，放开临水极窄城池二次舒展兜底，并扩充十版全精雕、真实地理与零系统弹窗联合巡览验收。
/// 更新志只在来源变动时整理。下载进度、键盘输入和展开收起都不触发版本排序。
enum ReleaseLedger {
    private struct BundledEntry: Decodable {
        let version: String
        let build: Int?
        let lines: [String]
    }

    /// 历代更新记录（最新版本在前）；首次访问时从内置 `Catalog/release_notes.json` 一次性解码缓存。
    private static let bundled: [BundledEntry] = loadBundledNotes()
    static let notes: [(version: String, lines: [String])] = bundled.map { ($0.version, $0.lines) }
    private static let builds = Dictionary(bundled.compactMap { item in
        item.build.map { (item.version, $0) }
    }, uniquingKeysWith: { first, _ in first })

    private static func loadBundledNotes() -> [BundledEntry] {
        let url = Bundle.main.url(forResource: "release_notes", withExtension: "json", subdirectory: "Catalog")
            ?? Bundle.main.url(forResource: "release_notes", withExtension: "json")
        guard let url,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([BundledEntry].self, from: data) else {
            return []
        }
        return decoded
    }

    /// 语义版本号比较（a > b 返回正数，忽略前导 v）。
    static func compareSemver(_ a: String, _ b: String) -> Int {
        func parts(_ raw: String) -> [Int] {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let stripped = clean.hasPrefix("v") || clean.hasPrefix("V") ? String(clean.dropFirst()) : clean
            return stripped.split(separator: ".").map { Int($0) ?? 0 }
        }
        let pa = parts(a), pb = parts(b)
        let n = max(pa.count, pb.count)
        for i in 0..<n {
            let va = i < pa.count ? pa[i] : 0
            let vb = i < pb.count ? pb[i] : 0
            if va != vb { return va > vb ? 1 : -1 }
        }
        return 0
    }

    static func merge(local: [(version: String, lines: [String])], cloud: [CloudChangelogEntry]) -> [CloudChangelogEntry] {
        var byVersion = [String: CloudChangelogEntry]()
        for item in cloud where !item.lines.isEmpty {
            let v = item.version.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = v.first == "v" || v.first == "V" ? String(v.dropFirst()) : v
            guard !key.isEmpty else { continue }
            byVersion[key] = CloudChangelogEntry(version: key, build: item.build, date: item.date, lines: item.lines)
        }
        for item in local where !item.lines.isEmpty {
            let other = byVersion[item.version]
            byVersion[item.version] = CloudChangelogEntry(version: item.version, build: builds[item.version] ?? other?.build, date: other?.date, lines: item.lines)
        }
        let ranked = byVersion.values.map { entry in
            (entry, entry.version.split(separator: ".").map { Int($0) ?? 0 })
        }
        return ranked.sorted { a, b in
            a.1 == b.1 ? a.0.version > b.0.version : b.1.lexicographicallyPrecedes(a.1)
        }.map { $0.0 }
    }

    static func visibleCount(_ items: [CloudChangelogEntry], installed: String) -> Int {
        let start = items.firstIndex(where: { $0.version == installed }) ?? 0
        return min(items.count, start + 10)
    }
}

struct ReleaseNotesSheet: View {
    static var notes: [(version: String, lines: [String])] { ReleaseLedger.notes }
    static func compareSemver(_ a: String, _ b: String) -> Int { ReleaseLedger.compareSemver(a, b) }

    @State private var showArchive = false
    @State private var keyword = ""
    @State private var allNotes = [CloudChangelogEntry]()
    @State private var remote = [CloudChangelogEntry]()
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let isSearching = !trimmed.isEmpty
        let filtered: [CloudChangelogEntry] = isSearching
            ? allNotes.filter { note in
                note.version.localizedCaseInsensitiveContains(trimmed)
                    || note.lines.contains { $0.localizedCaseInsensitiveContains(trimmed) }
            }
            : allNotes
        let limit = ReleaseLedger.visibleCount(allNotes, installed: OnlinePlatform.currentVersionString)
        let visible = (isSearching || showArchive) ? filtered : Array(filtered.prefix(limit))
        let hiddenCount = isSearching ? 0 : max(0, filtered.count - visible.count)
        let currentVer = OnlinePlatform.currentVersionString
        let hasExactCurrent = allNotes.contains { $0.version == currentVer }

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                SheetHeader(title: "本版新增与更新内容", subtitle: AppVersion.text, seal: "记")

                LedgerSearch(prompt: "搜版本号或更新内容", query: $keyword, count: filtered.count)
                if !isSearching, !showArchive, let first = visible.first, let last = visible.last {
                    Text("v\(last.version) 至 v\(first.version) · 共 \(visible.count) 版")
                        .font(Theme.caption).foregroundStyle(Theme.ink2).padding(.horizontal, Theme.Layout.pageInset)
                }

                if isSearching {
                    Text(filtered.isEmpty ? "未找到包含「\(trimmed)」的版本记录" : "共检索到 \(filtered.count) 个相关版本")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                        .padding(.horizontal, 18)
                }

                ForEach(visible) { note in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 8) {
                            Text("v" + note.version).font(Theme.kai(19)).foregroundStyle(Theme.tealInk)
                            if let build = note.build {
                                Text("构建 \(build)").font(Theme.caption).foregroundStyle(Theme.ink2)
                            }
                            if Self.compareSemver(note.version, currentVer) > 0 {
                                PaperTag(text: "云端新版", color: Theme.tealInk, size: 10)
                            } else if note.version == currentVer || (!hasExactCurrent && note.version == Self.notes.first?.version) {
                                PaperTag(text: "当前版本", color: Theme.tealInk, size: 10)
                            }
                            Spacer()
                            if let d = note.date, !d.isEmpty {
                                Text(d).font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit()
                            }
                        }
                        ForEach(Array(note.lines.enumerated()), id: \.offset) { _, line in
                            HStack(alignment: .top, spacing: 7) {
                                Text("·").font(Theme.body).foregroundStyle(Theme.tealInk.opacity(0.7))
                                Text(line)
                                    .font(Theme.body)
                                    .foregroundStyle(Theme.ink)
                                    .lineSpacing(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Theme.paper2.opacity(0.86), in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.ink.opacity(0.13), lineWidth: 0.8))
                    .padding(.horizontal, 16)
                }

                if !isSearching && filtered.count > limit {
                    Button {
                        GameFeel.shared.tap()
                        withAnimation(reduced ? nil : Motion.panel) { showArchive.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Text(showArchive ? "收起更早历史版本" : "展开更早历史版本（共 \(hiddenCount) 版）")
                                .font(Theme.body)
                            InkIcon(glyph: .chevronDown, size: 13, weight: 1.7)
                                .rotationEffect(.degrees(showArchive ? 180 : 0))
                        }
                        .foregroundStyle(Theme.tealInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Theme.tealInk.opacity(0.08), in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.tealInk.opacity(0.28), lineWidth: 0.8))
                    }
                    .buttonStyle(PressStyle())
                    .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 32)
        }
        .onReceive(OnlinePlatform.shared.$cloudChangelog) { snapshot in
            if remote != snapshot { remote = snapshot }
        }
        .task(id: remote) {
            let cloud = remote
            let next = await Task.detached(priority: .userInitiated) {
                ReleaseLedger.merge(local: ReleaseLedger.notes, cloud: cloud)
            }.value
            if !Task.isCancelled { allNotes = next }
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollContentBackground(.hidden)
        .ignoresSafeArea(.container, edges: .bottom)
    }
}
