# 日本战国和近代中国剧本校订

42.2.7（626）处理日本战国，42.3.0（629）处理近代中国。以 622 安装包内的事件为起点，保留旧档引用的标识。事件编号末尾的数字不能用来推算日期。判定日期用结构化年月日，史料只精确到年或月时，不在文字中补具体日子。

- [校订脚本](../asset-pipeline/history-theaters-632.mjs)对 626、629 分阶段生效。脚本只更新解码后的对象，主树的编译器负责写入两个发行目录和清单。
- [数据测试](../asset-pipeline/history-theaters-632.test.mjs)直接读取官方包，在内存中验证构建号、生效范围、重复运行、重新编码及摘要、事件先后、互斥、条件与分支。命令为 `node --test asset-pipeline/history-theaters-632.test.mjs`。
- 626 校订 30 条。629 校订 75 个旧事件标识，分为民国危局 42、全面抗战 14、解放战争 10、鸦片战争 4、甲午 3。其中驼峰航线与湘西会战两条同时供亚洲 1941 使用。还校订亚洲 1941 的两个湘西会战别名，三份旧记录只显示和结算一次。另增三条跨 1931、1937 剧本的共同事件，合计 78 个标识。其中[延安讲演](https://dangshi.people.com.cn/n/2013/1202/c85037-23714592.html)按 1938 年 5 月 26 日开始判定，开局和武汉易手均不提前授予持久战效果。数量以原始事件对象计，兼容别名计入，不能据此把七组别名当成十四件史事。
- 战费、士气、安定和效果持续时间属于游戏平衡参数。史料提供时间、人物和事件关系，不能由这些游戏数值反推历史伤亡、财政或兵力。偏离历史后由玩家的选择和局势决定剧情，文中的史实回顾不等于本局已经发生。

## 日本战国

沿用本剧本永禄三年五月十九日的开局口径，全表显示日本旧历。年号旁的年份用于定位，月日不换算成公历。三方原用元龟三年十二月二十二日，不能一边写旧历月日一边把年份改成西历 1573。年份有据但具体月份没有核实时，保留年度窗口，由当年开始判定。暂未逐年复刻日本旧历的闰月和大小月。

| 史事与修订 | 资料及使用范围 |
|---|---|
| 1560 年桶狭间先检查今川与织田交战。留守清洲不会因本事件使今川义元退场，也不接续既定的清洲同盟。1561 年小田原之围与第四次川中岛分开。把单骑交锋写作传说。 | [岐阜市历代城主](https://www.city.gifu.lg.jp/kankoubunka/kankou/1013051/1005097/1034742/1034737.html)、[小田原市的氏政记载](https://www.city.odawara.kanagawa.jp/encycl/neohojo5/009/)、[长野市川中岛遗址](https://www.city.nagano.nagano.jp/n150800/contents/p002956.html)、[冈崎市历史资料](https://www.city.okazaki.lg.jp/_res/projects/default_project/_page_/001/002/895/jigyojisseki-2022.pdf#page=13) |
| 把 1562 年提前演出的长筱改为 1563 年小牧山迁居。同年毛利在出云进攻白鹿城。1566 年岛津家督交替，未提前对大友开战。 | [小牧市年表](https://www.city.komaki.aichi.jp/admin/soshiki/kyoiku/komakiyama01/1/1/1/1/rekishi/5413.html)、[松江市白鹿城史料](https://www.city.matsue.lg.jp/material/files/group/34/chosa_colmn49.pdf#page=2)、[鹿儿岛市岛津义久史料](https://www.city.kagoshima.lg.jp/kikakuzaisei/kikaku/seisaku-s/shise/shokai/shishi/documents/2012510163446.pdf#page=94) |
| 美浓由 1562 年改到 1567 年。斋藤据守时可争城，织田实控稻叶山或岐阜后才有城下经营。斋藤灭亡不再让经营消失。1568 年奉足利义昭入京。 | [岐阜市城市史](https://www.city.gifu.lg.jp/info/syoukai/1006141/1006147.html)、[京都市历史年表](https://www2.city.kyoto.lg.jp/html/somu/rekishi/fm/nenpyou/toshi_nenpyo.html) |
| 1570 年四月金崎撤退与六月二十八日姊川分开。前者支付撤兵开支，后者要求织田同时与浅井、朝仓交战。九月志贺之阵与次年比睿山相接，不在 1570 年让武田、毛利凭空结盟。 | [滋贺县近江史料](https://www.pref.shiga.lg.jp/file/attachment/5161509.pdf#page=29)、[长滨市姊川记载](https://www.city.nagahama.lg.jp/0000013149.html) |
| 1572 年武田西进之后才有三方原。长筱由 1568 年改到 1575 年五月二十一日，武田一方是胜赖。避免把射击方式和精确数量写成定论。手取川由 1572 年改到 1577 年。 | [滨松市三方原资料](https://www.city.hamamatsu.shizuoka.jp/documents/133742/04dai2shou01.pdf#page=20)、[新城市长筱和设乐原](https://www.city.shinshiro.lg.jp/kanko/meisyo/nagashino-shitaragah.html)、[新城市战役日期](https://www.city.shinshiro.lg.jp/shisei/koho-kocho/koho/backnumber/2025/8.files/2025.8ALL.pdf#page=4)、[白山市手取川史料](https://www.city.hakusan.lg.jp/_res/projects/default_project/_page_/001/002/820/talk1.pdf#page=8) |
| 首次木津川口改至 1576 年。1578 年九月二十八日堺港检阅支付费用，十一月六日才判第二次海战。高城之围在先，耳川于十一月十二日另判。两条线均检查前件选择及当时是否仍在交战。 | [今治市能岛村上氏史料](https://www.city.imabari.ehime.jp/bunka/bunkazai/hozon_nosima/siryo.pdf#page=32)、[奈良文化财研究所收录的若江遗址报告](https://sitereports.nabunken.go.jp/files/attach/50/50183/30472_1_%E8%8B%A5%E6%B1%9F%E9%81%BA%E8%B7%A1%E7%99%BA%E6%8E%98%E8%AA%BF%E6%9F%BB%E5%A0%B1%E5%91%8A%E6%9B%B8%EF%BC%A9%E9%81%BA%E6%A7%8B%E7%B7%A8.pdf#page=123)、[宫崎县高城资料](https://www.pref.miyazaki.lg.jp/documents/82466/bunkyo_r040303_01kyoikuiinkai.pdf#page=41)、[鹿儿岛县《日州耳川合战日帐》](https://www.pref.kagoshima.jp/ab23/reimeikan/josetsu/theme/chusei/kyushu/kgs02_s4_2.html) |
| 本能寺由 1574 年改到 1582 年六月二日。信长与信忠同日身亡。若选提前发现叛谋，六月十三日的山崎、1583 年贱岳及其后依赖秀吉掌权的剧情不自动续演。 | [京都市明智光秀与山崎](https://www2.city.kyoto.lg.jp/somu/rekishi/fm/ishibumi/html/ya063.html)、[岐阜市信忠及清洲会议](https://www.city.gifu.lg.jp/kankoubunka/kankou/1013051/1005097/1034742/1034737.html)、[长滨市贱岳资料](https://www.city.nagahama.lg.jp/cmsfiles/contents/0000001/1238/R7rekimachikeikaku_1_compressed-cleaned.pdf#page=20) |
| 政宗不再于 1570 年便称雄奥羽。1584 年十月家督交接不指定日。1589 年摺上原对手改为芦名，不用佐竹代替宣战。1590 年小田原与 1600 年旧历九月十五日关原分别判定。 | [仙台市博物馆政宗年表](https://www.city.sendai.jp/museum/shuzohin/shuzohin/shuzohin-21.html)、[山形大学对政宗家督日期的考证](https://www.yamagata-u.ac.jp/jp/information/press/20230706/01-2-2-2-2-21/)、[小田原市年表](https://www.city.odawara.kanagawa.jp/kanko/hojo/p09347.html)、[岐阜县关原遗址](https://www.pref.gifu.lg.jp/page/366371.html) |

本剧本没有独立的芦名、羽柴和明智势力。摺上原只处理伊达一方的变化。贱岳、小田原沿用织田旧部代表秀吉一方，正文说明这种抽象。没有把人物继位、攻占城市和掌握天下视为同一件事。

## 近代中国

| 史事与修订 | 资料及使用范围 |
|---|---|
| 虎门归到 1841 年二月二十六日，三元里在五月另计。1842 年日本的政策调整不再引用尚未传入日本的《海国图志》。南京条约用八月二十九日。 | [外交部虎门记录](https://www.fmprc.gov.cn/ziliao_674904/historytoday_674971/200302/t20030226_7948999.shtml)、[日本国立国会图书馆对外船政策](https://www.ndl.go.jp/nichiran/s1/s1_4.html)、[外交部南京条约日期](https://www.fmprc.gov.cn/ziliao_674904/historytoday_674971/200308/t20030829_7949137.shtml) |
| 丰岛海战与正式宣战分开叙述。1895 年四月十七日议和后，四月二十三日才可能触发三国干涉。拒绝议和不再接续干涉还辽。 | [外交部《马关条约》](https://www.fmprc.gov.cn/diaoyudao/chn/flfg/gjty/201510/t20151009_8560614.htm)、[外交部三国干涉还辽](https://www.mfa.gov.cn/web/ziliao_674904/historytoday_674971/200304/t20030423_9284552.shtml) |
| 伪满洲国建立归到 1932 年三月，保留原先的东北实际控制限制。东北抗联改编归到 1936 年二月。一二·九运动归到 1935 年。 | [吉林省地方志](https://dfz.jl.gov.cn/jgdg/201701/t20170106_5218987.html)、[抗战大事记](https://www.mva.gov.cn/sy/zt/krzzsl75zn/kzdsj/202009/t20200901_41903.html)、[中国共产党一百年大事记](https://www.mem.gov.cn/xw/ztzl/2021/dsxxjy/xxfd/202106/t20210628_390140.shtml) |
| 山海关、热河、喜峰口、古北口分属不同阶段。塘沽停战不直接割地。察哈尔同盟军五月成立，七月收复多伦。红格尔图在先，百灵庙在后。 | [密云区口述史](https://www.bjmy.gov.cn/stmy/zjmy/szzz/202506/P020250901606369065749.pdf#page=13)、[古北口大事记](https://www.bjmy.gov.cn/stmy/zjmy/szzz/202307/P020231219413292408428.pdf#page=73)、[同盟军成立](https://www.forestry.gov.cn/lyj/1/dszl/20260526/672353.html)、[新华社多伦报道](https://www.mod.gov.cn/gfbw/gfjy_index/16396852.html)、[河北省政协绥远资料](https://www.hebzx.gov.cn/system/2021/03/29/030084909.shtml) |
| 两部中国剧本各保留一次九月二十五日平型关，纠正第一二九师误记。另一条改为十月十三日的忻口。必须有对日战事，且日方控制华北相关城市或部队已接近晋北，忻口还要晋绥一方仍控制太原或忻口。 | [国家档案局平型关档案](https://www.saac.gov.cn/zt/2014-08/25/content_63875.htm)、[平型关大捷纪念馆](https://m.ccdi.gov.cn/content/3c/2f/5247.html)、[忻口战役遗址](https://www.minge.gov.cn/n1/2025/1124/c415172-40610264.html) |
| 四行仓库与金山卫检查淞沪前置。移驻重庆按 1937 年十一月二十日处理，不在金山卫另发工业收益。南京守城检查控制方和日军位置。青岛一月的事件不再直接处理厦门。 | [上海市四行仓库资料](https://www.shio.gov.cn/TrueCMS/shxwbgs/ywts/content/4a3c5bfb-01cb-47a3-8fa6-303aae75ca36.htm)、[重庆地方志移驻日期](https://dfz.cq.gov.cn/fzyd/qk/202512/P020251225378338009878.pdf#page=48)、[南京市史料](https://dsb.nanjing.gov.cn/xxcb/201311/t20131105_2084215.html)、[青岛地方记录](https://www.qingdaonews.com/content/2015-07/15/content_11155625.htm)、[厦门五月战事](https://www.sport.gov.cn/n14471/n14506/n14532/c25613227/content.html) |
| 万家岭与武汉易手分开。第一次长沙会战不再一次叙述三次战果。滇缅公路通车归到 1938 年底。驼峰航线不提前处理滇西后续反攻。1941 年香港战事不提前部署翌年入缅的远征军。湘西会战归到 1945 年四月。 | [万家岭战斗档案](https://www.saac.gov.cn/zt/2014-09/05/content_65505_15.htm)、[长沙会战档案](https://www.saac.gov.cn/zt/2014-09/09/content_65796.htm)、[云南省滇缅公路档案](https://www.ynxc.gov.cn/html/2025/ztxc_0819/3029129.html)、[广东省驼峰航线档案](https://www.da.gd.gov.cn/portal_home/wap/detail/8183)、[香港抗战记录](https://www.mod.gov.cn/gfbw/spbb_214126/tbtj/16404514.html)、[湘西会战纪念园](https://www.hunan.gov.cn/hnszf/c101485/202108/t20210830_20411490.html) |
| 1947 年撤离延安、孟良崮、渡黄河、进大别山分别记录。土改文件的通过和公布分开，金圆券发行与十一月的危机相接，和谈归到 1949 年四月。 | [解放战争时期大事记](https://www.ccdi.gov.cn/special/jdybzn/yaowen_jdybn/202106/t20210628_244895.html)、[解放战争简史](https://www.sport.gov.cn/n4/n133/n136/c321731/content_4.html)、[台州地方志货币史料](https://tzsz.zjtz.gov.cn/art/2019/2/13/art_1229206664_54281701.html) |

七组旧记录是塘沽、一二·九、百灵庙、移驻重庆、第一次长沙会战、百团大战与湘西会战。每组共享日期和结果，两条记录彼此互斥，任一条已经发生，另一条就不能再生效。两部不同的中国剧本不共享已发生记录。地图地点守卫使用实际城名、控制方和相邻州距离，无法恒等于史实战线。没有匹配地点时应保留偏离，避免在没有对应战事的局里宣布胜负。

### 从停止内战到公开合作

1. 1936 年十二月十二日的[西安事变](https://gxt.hunan.gov.cn/gxt/syzt/dsxxjy/dsydyy/dsdsj/202103/t20210329_15076528.html)开启协商。史实分支结算停战，文中交代二十五日和平解决。这一步不再自动缔结各方同盟或发放 1937 年的政治加成。
2. 1937 年七月七日为[卢沟桥事变](https://hbzx.gov.cn/49/2014-09-15/5874.html)。1937 剧本启动时已用 `UnitedFront.form(... silent: true)` 建立通行与补给协作。632 起，七月开局只登记南京方面与日方的实际战事，协作不会让地方势力与日方及所有附属政权自动交战。因此七七事件的两条分支均不再重复调用会播报“正式结成”的 `united_front`。1931 剧本从此前局势发展而来，七七史实分支才启用本局战场协作。1937 年开局的自动议和限制先适用于南京方面，红军选择改编后才加入相应限制。1931 年起局的七七史实分支仍使用联合参战。两部剧本的限制均持续至 1945 年，手动干预和一方消亡仍服从引擎规则。
3. 八月二十五日为[红军改编命令](https://www.zgjssw.gov.cn/jintian/202104/t20210428_7067165.shtml)，在任一七七事件发生、三方存续、国共和平且南京方面与日方交战时触发。此处以改编作为陕北方面在游戏里参加对日战局的节点，实际各部队先后开赴不同战场。新事件 `china_red_army_reorganization_1937` 调动既有部队，不凭此增编另一批兵力。暂缓改编会阻断按史实出现的宣言与平型关战斗。
4. 九月二十二日由**国民党中央通讯社**发表宣言，蒋介石在二十三日发表谈话。前后两日见[《中国共产党一百年大事记》1937 年条](https://www.12371.cn/2021/06/28/ARTI1624828749818652.shtml)。新事件 `china_cooperation_declaration_1937` 以二十二日为日期，次日谈话作为史实回顾。它要求八月接受改编，并复查三方及交战状态。公开宣言才授予政治加成。暂缓公开不撤销已有的军事协作，不自动阻断已完成改编的部队赴晋。

### 开局简报

- 1840 年六月初已过[虎门销烟](https://sfj.gz.gov.cn/sjfzx/jdky/content/post_8125548.html)近一年。甲午开局是[七月二十五日的丰岛海战](https://www.yantian.gov.cn/ytdayszxxw/lsjt/content/post_11735557.html)，[大东沟之战](https://www.fmprc.gov.cn/web/ziliao_674904/historytoday_674971/200309/t20030917_9284644.shtml)在九月十七日。
- 1927 年四月初区分[武汉国民政府和新近进入沪宁的北伐军](https://www.jzjjw.gov.cn/sitesources/jzjjw/page_pc/ztzl/dsxxyd/xxyd/articlec1a3459a4d8a4218810cde1961212764.html)。1931 年九月十八日从[柳条湖和北大营](https://zgjssw.gov.cn/jintian/202104/t20210428_7067189.shtml)叙起，中央苏区不再标作延安。1937 年开局明确区分战场协同与九月公开合作。1946 年六月二十六日从[中原解放区遭到进攻](https://www.ccdi.gov.cn/special/jdybzn/yaowen_jdybn/202106/t20210628_244895.html)入手。
- 古巴危机开局为 1962 年十月十六日。按[白宫当日会议记录](https://history.state.gov/historicaldocuments/frus1961-63v11/d18)和[美国国务院史学办公室年表](https://history.state.gov/milestones/1961-1968/cuban-missile-crisis)，开局时肯尼迪已经听取简报，尚未公开讲话或实施海上隔离。[华盛顿与莫斯科的直通线路](https://history.state.gov/historicaldocuments/frus1964-68v19/d155)到 1963 年才建立。

[Swift 测试](../ios-native/Core/Tests/LieguojiCoreTests/HistoryTheaters632Tests.swift)使用真实剧本生成器，把日历拨到具体日期并隔离无关事件，覆盖临日前后、改变交战状态、拒绝改编、战场位置及目录互斥。此方法不能证明连续数年的自动推演必然复现史实。人物离任、存档恢复和画面仍要另行验收。
