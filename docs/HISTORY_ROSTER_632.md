# 历史人物名册和空缺清单

本表对应构建 630 的官方人物包。以 622 的 `8d1b80bb` 为基线，逐项比较 38 个剧本、537 行势力，改动涉及 150 行。首领、名臣和继任队列合计从 2,941 个位置变成 2,922 个位置。同一人在两个职位上只应生成一个人物，因此职位数量不能当作人数。

| 检查项 | 622 | 630 |
|---|---:|---:|
| 没有名臣记录的势力 | 61 | 53 |
| 没有继任记录的势力 | 113 | 100 |
| 两项都缺的势力 | 59 | 48 |
| 首领标成 44 岁且没有生年依据的势力 | 91 | 68 |
| 带生年的记录 | 0 | 158 |
| 带最早入场年的名臣记录 | 0 | 16 |

调查覆盖每一行的结构、重名、代称、日期先后和缺项。表中“修订”仅说明这行有修改，保留的资料仍需逐人核对。日期仅有年份时按年差估算，古代有虚岁、周岁和历法差异。个别无生年人物如赵括和虞卿使用推演年龄，能力、特性均为游戏数值。排队年份是最早可接续的年，不能证明该人一定在这年接任，也不等同于生效日。年度资料不用于宣称某月某日必然发生了人事变动。身份不明时保留空位，禁止把“某将旧部”“某人先辈”当成一个人的名字。

## 改动和查证依据

### 623　年龄、摄政和秦国继承

- 1836 年元旦的伊莎贝拉二世是 5 岁，佩德罗二世是 10 岁。分别标明王太后和帝国摄政，去掉把摄政者当继承人的条目。参见[西班牙宫廷年代资料](https://www.cervantesvirtual.com/portales/reyes_y_reinas_espana_contemporanea/maria_cristina_biografia/)、[西班牙众议院](https://www.congreso.es/es/cem/regen)、[巴西国家图书馆合作资料](https://brasilianafotografica.bn.gov.br/?p=3098)和[葡萄牙议会](https://www.parlamento.pt/Parlamento/Paginas/Percursos-D-Maria-II.aspx)。
- 维多利亚、玛丽亚·特蕾莎、伊丽莎白·彼得罗芙娜分别对照[英国王室年表](https://www.royal.uk/timeline-queen-victoria-and-prince-albert)、[哈布斯堡家族人物志](https://www.habsburger.net/en/persons/habsburg-emperor/maria-theresa)、[俄罗斯总统图书馆](https://www.prlib.ru/node/619854)。1941 年 6 月贝当已满 85 岁，曼纳海姆已满 74 岁，参见[法国国防部记忆之路](https://www.cheminsdememoire.gouv.fr/fr/search?page=88)和[芬兰历任总统](https://www.presidentti.fi/niinisto/edelliset-presidentit/edelliset-presidentit/)。
- 秦国按嬴柱、嬴子楚、嬴政顺序。嬴政生于前 259 年，前 247 年继位，次年为元年。前 260 年开局不提前生成他，不给秦王加后世年号。参见[《咸阳市志》人物卷](https://dfz.shaanxi.gov.cn/zslm/fzzlk/xbsxsxz/xbsxz/xys_16200/201405/P020240923610952878171.pdf#page=77)和[《秦都区志》大事记](https://dfz.shaanxi.gov.cn/zslm/fzzlk/xbsxsxz/xbsxz/xys_16200/201405/P020240923610537178923.pdf#page=42)。

### 626　日本战国人物

- 剔除 1555 年已故的朝仓宗滴和无姓名的太原雪斋门徒。竹中半兵卫留在美浓，从 1562 年开始可用。九鬼嘉隆只保留伊势一方。任职转移仍须看当局形势。[福井市资料](https://www.city.fukui.lg.jp/kankou/kankou/spot/p021608_d/fil/akechileaflet.pdf)、[垂井町资料](https://www.town.tarui.lg.jp/uploaded/attachment/4301.pdf)、[鸟羽市九鬼嘉隆资料](https://www.city.toba.mie.jp/material/files/group/70/yoshitakagaiyou.pdf)和[《日本大百科全书》相关词条](https://kotobank.jp/word/%E4%B9%9D%E9%AC%BC%E5%98%89%E9%9A%86-55048)可供复核。
- 伊达政宗生于 1567 年，1584 年接家督。织田信忠和三法师织田秀信各有独立的出生和接续年份。桶狭间、岛津家督和足利家按各自人物处理。可查[仙台市博物馆](https://www.city.sendai.jp/museum/shuzohin/shuzohin/shuzohin-21.html)、[岐阜市织田氏资料](https://www.city.gifu.lg.jp/kankoubunka/kankou/1013051/1005097/1034742/1034737.html)、[今川氏真人名规范库](https://id.ndl.go.jp/auth/ndlna/032804624)、[岛津义久资料](https://kotobank.jp/word/%E5%B3%B6%E6%B4%A5%E7%BE%A9%E4%B9%85-75150)和[京都市足利义昭资料](https://www2.city.kyoto.lg.jp/somu/rekishi/fm/fmindex/jinbutsu/j_0108.html)。
- 明智光秀生年有争议，1528 年仅作估龄。黑田官兵卫按 1575 年谒见信长处理。片仓景纲不在幼年入职。鲑延秀纲归属最上氏的年份有 1581 和 1583 两说，取较晚记载。参见[福知山市光秀年表](https://www.city.fukuchiyama.lg.jp/uploaded/attachment/39936.pdf)、[姬路市资料](https://www.city.himeji.lg.jp/kanko/cmsfiles/contents/0000005/5242/kanbei_web.pdf)、[片仓景纲人名规范库](https://id.ndl.go.jp/auth/ndlna/00626413)、[新庄市资料](https://www.city.shinjo.yamagata.jp/s012/190/020/01.1syou.pdf)和[真室川町资料](https://www.town.mamurogawa.yamagata.jp/material/files/group/2/4gatu.pdf)。

### 627　欧洲政府首脑和国家元首

- 1936 年元旦的法国元首是勒布伦，总理为赖伐尔。1939 年元首仍为勒布伦。参见[法国总统府](https://www.elysee.fr/albert-lebrun)、[国民议会两次大战之间的政局](https://www2.assemblee-nationale.fr/decouvrir-l-assemblee/juniors/histoire/1918-1945-de-l-entre-deux-guerres-a-l-effondrement-de-la-iiie-republique)和[萨罗内阁资料](https://www.assemblee-nationale.fr/gouv_parl/fiches_personnalites/Sarraut.asp)。
- 西班牙元旦总统为阿尔卡拉-萨莫拉，4 月有代总统，5 月阿萨尼亚接任。参见[西班牙众议院](https://www.congreso.es/en/web/guest/cem/iirepesp)及[政府历任首相表](https://www.lamoncloa.gob.es/presidente/presidentes-desde-1823/Paginas/index.aspx)。1944 年 6 月芬兰总统仍是吕蒂，曼纳海姆在总司令席位，8 月接任总统时沿用同一个人。参见[芬兰总统府](https://www.presidentti.fi/niinisto/en/presidency/election-of-the-president/index.html)。
- 瑞士按剧本开局年份填写联邦主席，军事总司令置于名臣。联邦主席为委员会中的年度主持人，游戏尚未完整实现逐年轮换制度。对照[瑞士政府说明](https://www.admin.ch/fr/presidence-confederation-fonction)、[联邦议会年表](https://www.parlament.ch/centers/documents/de/gedenkblatt-42-legislatur.PDF#page=62)、[历任主席表](https://www.archontology.org/nations/switzerland/00_1901_2000_s.php)和[提契诺历任主席](https://www.eda.admin.ch/it/il-quinto-presidente-ticinese-della-confederazione)。荷兰和卢森堡年龄参照[荷兰王室](https://www.royal-house.nl/topics/history/kings-and-queens/queen-emma-1858-1934)和[卢森堡大公家族](https://monarchie.lu/en/luxembourg-monarchy/former-sovereigns/hrh-grand-duchess-charlotte)。

### 629　东亚开局、近代中国和兼任

- 1840 年朝鲜宪宗名李烉，纯元王后摄政。李昪为此局 1849 年的继任人。与五代局中复姓李的徐知诰同名，不是同一个人。参见[《宪宗实录》记录的名讳](https://sillok.history.go.kr/popup/print.do?gubun=chn&id=kxa_200005)、[阴历七月十八的记载](https://sillok.history.go.kr/id/wxa_200004)、[公历日期对照](https://en.wikipedia.org/wiki/Heonjong_of_Joseon)、韩国民族文化大百科的[纯元王后](https://encykorea.aks.ac.kr/Article/E0031924)及[哲宗](https://encykorea.aks.ac.kr/Article/E0056172)。
- 清朝奕詝、溥仪分别对照[故宫博物院咸丰皇帝](https://www.dpm.org.cn/court/lineage/226247.html)和[宣统皇帝](https://www.dpm.org.cn/court/lineage/226255.html)。日本历代参见[宫内厅年表](https://www.kunaicho.go.jp/kunaicho/kunaicho/kunaicho-nenpyo.html)、[明治神宫](https://www.meijijingu.or.jp/goitsuwa/)和[明仁履历](https://www.kunaicho.go.jp/joko/pages/about/history/history01.html)。暹罗王生年见[泰国大学图书馆](https://library.ssru.ac.th/en/news/view/s20096401)。
- 俄国君主对照总统图书馆的[尼古拉一世](https://www.prlib.ru/history/619361)、[亚历山大二世](https://www.prlib.ru/history/619206)、[亚历山大三世](https://www.prlib.ru/history/619083)和[尼古拉二世](https://www.prlib.ru/history/619250)。甲午法国人物参见[卡西米尔-佩里埃](https://www.elysee.fr/jean-casimir-perier)、[迪皮伊内阁](https://www.assemblee-nationale.fr/gouv_parl/fiches_personnalites/Charles-Dupuy.asp)和[福尔继任](https://www.elysee.fr/felix-faure)。
- 1927 年 4 月 1 日尚未到南京国民政府成立日，张作霖亦未就任陆海军大元帅。郭松龄已故。刘湘部已改编为第二十一军，潘文华此处只标师长，未预授年末职务。参见[南京市政府沿革](https://www.nanjing.gov.cn/zjnj/lsyg/202609/t20260930_5920372.html)、[国社科张作霖资料](https://www.nopss.gov.cn/n1/2017/0626/c383527-29363601.html)、[郭松龄史料](https://mzj.sh.gov.cn/lnb-wh/20240411/33de569a1d4447ad918dad7e7198398a.html)、[第二十一军资料](https://www.bjcc.gov.cn/article/300009904.html)和[重庆地方志](https://dfz.cq.gov.cn/zqlswh/rwby_417819/202406/t20240604_13261787.html)。
- 1931 年 9 月 18 日不能先授 11 月的中华苏维埃职务。1937 年 7 月 7 日以林森为国民政府主席，蒋中正兼行政和军事职务，继任队列至 1943 年才开放。对照[1931 年中央苏区资料](https://www.court.gov.cn/xinshidai/xiangqing/310941.html)、[福州人物志](https://www.fuzhou.gov.cn/zgfzzt/zjrc/mdfc/mdrj/200508/t20050816_129460.htm)、[林森史料](https://www.fjtb.gov.cn/focus/201309/201310/t20131025_5095619.html)、[毛泽东生平](https://sdaj.hunan.gov.cn/sdaj/wszt/xxsl/xxrw/200607/t20060701_1977834.html)和[蒋中正馆藏说明](https://collections.nmth.gov.tw/CollectionContent.aspx?a=132&rno=2004.028.4391)。
- 七七开局不用当年稍后才成立的战区、八路军、新四军及陕甘宁边区职衔，暂未查明的精确番号改用当时身份。伪蒙古军政府按嘉卜寺处理，城心仅为定位参考。参见[战区编组](https://www.yantian.gov.cn/ytdayszxxw/lsjt/content/post_11735376.html)、[八路军改编](https://www.mod.gov.cn/gfbw/gfjy_index/16390944.html)、[陕甘宁沿革](https://qhrd.gov.cn/gzdt/ztzl/zxzt/srdxxjy/xxzl_343/202109/t20210906_184157.html)、[内蒙古地方志](https://www.nmgdswx.org.cn/shuzishizhi/nianjian/neimengguniajian/2015juan/27/2020/16378.html)和[张家口失守日期](https://www.yantian.gov.cn/ytdayszxxw/lsjt/content/post_11735323.html)。新疆删去已故张培元，毛泽民到 1938 年起才可出现。参见[塔城史料](https://xjtc.gov.cn/upload/history/main/_local/3/16/f6/43babfd0d8b670084f7e4967d52_0e886a88_bfa963.pdf#page=109)和[新疆档案馆](https://www.xjaa.gov.cn/content/21/507.html)。
- 1941 年 12 月 1 日的麦克阿瑟尚未获授五星军衔，尼米兹尚未接管太平洋舰队。哈尔西和斯普鲁恩斯不再同时入职两方。参见[美国陆军史中心](https://history.army.mil/Research/Reference-Topics/5-Star/macarthur/)、[美国海军史资料](https://www.history.navy.mil/content/history/nhhc/today-in-history/december-31.html)和[罗斯福图书馆](https://www.fdrlibrary.org/fdr-biography)。斯大林生年取出生登记考证，见[南京大学研究资料](https://ptextold.nju.edu.cn/b5/20/c12146a242976/page.htm)。

### 630　非同时代人物、无名代称和跨国重复

- 长平不再提前任用蒙恬、李斯、王翦。免相的魏冉及已故赵奢退出名册，补赵括、虞卿。汉武剧本推迟霍去病登场，刘弗陵须等到出生并达到接续年份。参见[《咸阳市志》](https://dfz.shaanxi.gov.cn/zslm/fzzlk/xbsxsxz/xbsxz/xys_16200/201405/P020240923610952878171.pdf#page=74)、[长平战事](https://jw.beijing.gov.cn/language/ywsh/201606/t20160623_1056389.html)、[《史记·平原君虞卿列传》](https://zh.wikisource.org/wiki/史記/卷076)、[张掖市史志办](https://www.zhangye.gov.cn/szb/dzdt/gjzy/202007/t20200728_463477.html)及[《汉代雄风》](https://dfz.shaanxi.gov.cn/zslm/fzzlk/dqcs/201706/P020240924681697197239.pdf#page=194)。
- 赤壁开局曹操任丞相，孙权任讨虏将军，刘备任左将军。剔除郭嘉和太史慈，诸葛亮不带后来的丞相头衔，庞统、法正、黄忠、魏延按可考的归附或随军时间进入。吴、蜀后人按生年及即位年份接续。参见[《三国志》卷十四](https://zh.wikisource.org/wiki/三國志/卷14)、[卷三十三](https://zh.wikisource.org/wiki/三國志/卷33)、[卷三十六](https://zh.wikisource.org/wiki/三國志/卷36)、[卷三十七](https://zh.wikisource.org/wiki/三國志/卷37)、[卷四十八](https://zh.wikisource.org/wiki/三國志/卷48)、[《建康实录》卷一](https://zh.wikisource.org/wiki/建康實錄/卷01)、[浙江档案资料](https://zjdy.zjdafw.gov.cn/art/2012/9/12/art_25_24813.html)及[诸葛亮履历](https://xs.wxfy.gov.cn/article/detail/2022/05/id/6668107.shtml)。
- 李隆基按 685 年生估龄。李愬在 755 年尚未出生，依 817 年任事资料开放。五代的徐知诰在当时尚未使用李昪之名，同一人物兼任时复用。明清同名的多铎只留一人，李定国只归张献忠。参见[陕西省志](https://dfz.shaanxi.gov.cn/zslm/fzzlk/xbsxsz/szdylpdf/201404/P020240923621682037125.pdf#page=122)、[唐代帝王年表](https://rzzx.gov.cn/pdf/jrl/6.pdf#page=34)、[李愬入蔡州记载](https://www.zmdsjw.gov.cn/2020/0920/46202.html)、[南京历史沿革](https://www.nanjing.gov.cn/zzb/njgl/csgk/lsyg/202509/t20250919_5653028.html)与[开平市图书馆](https://www.kaiping.gov.cn/kpswhgdlytyj/kptsg/mrhc/gd1840nq/content/post_2331762.html)。
- 1870 年改正多位君主的默认年龄及被截断的家族名，补俄国、荷兰和丹麦内阁成员，补多国继任。参考[巴伐利亚宫殿管理局](https://www.schloesser.bayern.de/deutsch/service/infomat/screen-pdf/ludwig_engl.pdf#page=2)、[弗朗茨·约瑟夫一世](https://www.habsburger.net/en/persons/habsburg-emperor/franz-joseph-i)、[比利时王室](https://www.monarchie.be/fr/famille-royale/histoire-de-la-monarchie/le-roi-albert-i)、[荷兰王室](https://www.royal-house.nl/topics/history/kings-and-queens/king-willem-iii-1817-1890)、[瑞典王室](https://www.kungahuset.se/english/royal-house/the-bernadotte-dynasty/oskar-ii)、[丹麦王室](https://www.kongehuset.dk/monarkiet-i-danmark/tidligere-konger/frederik-8/)、[戈尔恰科夫履历](https://www.prlib.ru/node/619314)、[荷兰内阁](https://www.parlement.com/kabinet-van-bossefock-1868-1871)和[丹麦内阁](https://stm.dk/regeringen/regeringer-siden-1848/regeringen-holstein-holsteinborg/)。
- 1950 年巴西去掉阿根廷的庇隆，南斯拉夫去掉埃及的纳赛尔，波兰去掉东德的乌布利希，西德去掉意大利的德加斯佩里。补巴基斯坦总督纳齐姆丁，1951 年后才接任总理。参见[巴西历任总统](https://www.ibge.gov.br/biblioteca/visualizacao/livros/liv22601.pdf#page=46)、巴基斯坦国民议会的[总督](https://na.gov.pk/en/gov_list.php)与[总理](https://na.gov.pk/en/priminister_list.php/index.php)表、[德国历任总理](https://www.bundeskanzler.de/bk-de/kanzleramt/bundeskanzler-seit-1949)和[艾哈德生平](https://www.hdg.de/lemo/biografie/ludwig-erhard/)。
- 1962 年补副总统约翰逊、外务大臣大平正芳、内阁总理利马等人的当时职务。继任队列按年份限制。参见[美国参议院](https://www.senate.gov/about/officers-staff/vice-presidents.htm)、[英国政府](https://www.gov.uk/government/history/past-prime-ministers/alec-douglas-home)、[法国总统府](https://www.elysee.fr/georges-pompidou)、[印度历任总理](https://www.pmindia.gov.in/en/former-prime-ministers/)、[池田内阁](https://www.kantei.go.jp/jp/rekidainaikaku/059.html)、[佐藤内阁](https://www.kantei.go.jp/jp/rekidainaikaku/061.html)、[巴西外交部](https://www.gov.br/funag/pt-br/chdd/historia-diplomatica/ministros-de-estado-das-relacoes-exteriores/hermes-lima)、[古拉特出生日期异说](https://www.biblioteca.presidencia.gov.br/presidencia/ex-presidentes/joao-goulart/biografia)和[澳大利亚国家档案馆](https://www.naa.gov.au/explore-collection/australias-prime-ministers/harold-holt/fast-facts)。

## 仍待查证的边界

- 当代剧本沿用 25 个集体机构或职位的设计。不同政权都可能设外交部长，不能凭职位同名合并为一个人。1914 年罗马尼亚、保加利亚的斐迪南一世，1836 年普鲁士、荷兰的威廉一世均为不同人物。
- 755 年剧本的七方没有安禄山单列势力，不能直接把安禄山放进唐军作为忠臣。秦、汉及边疆小势力有族群和地域的概括，缺乏可靠姓名的岗位仍待查证。表内排队顺序仅收录有资料的部分人选，未覆盖全部摄政、代理和内阁变动。
- 开局时，如果重臣姓氏在该势力的家族表中找不到，现有分配逻辑会按名单次序把他编入其他世家，甚至编入王族。该归属不能作为血缘证据。后续应把政治派系和真实亲属分开记录，并同时检查婚姻、继任、选举和改朝换代。直接清空所属家族会让现有的家族成员和继承检查失去依据，本批保留原有分配方式。
- 历史名臣名册不决定军队归属、事件胜负和地图边界。核验旧存档、延后入场和开局写入使用 `HistoryRoster632Tests` 和 `HistoryRosterContent632Tests`，真实画面与设备表现应另行验收。

## 537 行逐项台账

索引从 0 起。名臣数字包含延后入场者，空项写“待考”。“44 岁待核”表示该行首领沿用了常见的默认数值且无生年，不能据此断言年龄错误。逐行对照按势力索引匹配，计入姓名、头衔、时点、继任顺序、家族与职务变化。

| 剧本 | 索引 | 开局人物或机构 | 名臣 | 继任 | 状态 |
|---|---:|---|---:|---:|---|
| zhanguo_260bce | 0 | 嬴稷 | 7（分年 3） | 3 | 修订 |
| zhanguo_260bce | 1 | 赵丹 | 6 | 2 | 修订 |
| zhanguo_260bce | 2 | 田建 | 3 | 2 | 沿用 |
| zhanguo_260bce | 3 | 熊完 | 3 | 2 | 沿用 |
| zhanguo_260bce | 4 | 魏圉 | 3 | 2 | 沿用，44 岁待核 |
| zhanguo_260bce | 5 | 韩然 | 3 | 1 | 沿用 |
| zhanguo_260bce | 6 | 燕武成王 | 3 | 1 | 沿用 |
| zhanguo_260bce | 7 | 匈奴诸部单于 | 待考 | 2 | 修订 |
| zhanguo_260bce | 8 | 摇 | 2 | 2 | 沿用 |
| zhanguo_260bce | 9 | 研 | 待考 | 2 | 修订 |
| sanguo_208 | 0 | 曹操 | 12 | 2 | 修订 |
| sanguo_208 | 1 | 孙权 | 10 | 3 | 修订 |
| sanguo_208 | 2 | 刘备 | 8（分年 4） | 1 | 修订 |
| sanguo_208 | 3 | 刘璋 | 4 | 1 | 沿用 |
| sanguo_208 | 4 | 马腾 | 2 | 2 | 沿用 |
| sanguo_208 | 5 | 张鲁 | 2 | 1 | 沿用 |
| sanguo_208 | 6 | 公孙康 | 2 | 1 | 沿用 |
| sanguo_208 | 7 | 步度根 | 2 | 1 | 沿用 |
| sanguo_208 | 8 | 士燮 | 2 | 1 | 沿用 |
| tang_755 | 0 | 李隆基 | 12（分年 1） | 3 | 修订 |
| tang_755 | 1 | 赤松德赞 | 2 | 2 | 修订 |
| tang_755 | 2 | 磨延啜 | 2 | 2 | 沿用 |
| tang_755 | 3 | 阁罗凤 | 2 | 1 | 沿用 |
| tang_755 | 4 | 大钦茂 | 2 | 2 | 沿用 |
| tang_755 | 5 | 金宪英 | 2 | 1 | 沿用 |
| tang_755 | 6 | 阿布·贾法尔·曼苏尔 | 2 | 2 | 沿用 |
| song_jin_1142 | 0 | 完颜亶 | 4 | 2 | 沿用 |
| song_jin_1142 | 1 | 赵构 | 10 | 2 | 沿用 |
| song_jin_1142 | 2 | 李仁孝 | 2 | 1 | 沿用 |
| song_jin_1142 | 3 | 段正严 | 2 | 2 | 沿用 |
| song_jin_1142 | 4 | 合不勒汗 | 5 | 3 | 沿用 |
| song_jin_1142 | 5 | 王楷 | 2 | 2 | 沿用 |
| song_jin_1142 | 6 | 萨迦贡噶宁波 | 2 | 2 | 沿用 |
| song_jin_1142 | 7 | 李天祚 | 2 | 1 | 沿用 |
| sengoku_1560 | 0 | 织田信长 | 7（分年 2） | 3 | 修订 |
| sengoku_1560 | 1 | 今川义元 | 2 | 1 | 修订 |
| sengoku_1560 | 2 | 武田信玄 | 5 | 1 | 修订 |
| sengoku_1560 | 3 | 长尾景虎 | 3 | 1 | 修订 |
| sengoku_1560 | 4 | 北条氏康 | 2 | 2 | 修订 |
| sengoku_1560 | 5 | 毛利元就 | 3 | 2 | 修订 |
| sengoku_1560 | 6 | 三好长庆 | 2 | 2 | 沿用 |
| sengoku_1560 | 7 | 岛津贵久 | 3 | 2 | 修订 |
| sengoku_1560 | 8 | 大友宗麟 | 2 | 1 | 修订 |
| sengoku_1560 | 9 | 伊达晴宗 | 2（分年 1） | 2 | 修订 |
| sengoku_1560 | 10 | 长宗我部国亲 | 2 | 1 | 沿用 |
| sengoku_1560 | 11 | 朝仓义景 | 1 | 1 | 修订 |
| sengoku_1560 | 12 | 斋藤义龙 | 2（分年 1） | 1 | 修订 |
| sengoku_1560 | 13 | 龙造寺隆信 | 2 | 2 | 沿用 |
| sengoku_1560 | 14 | 松平元康 | 3 | 1 | 修订 |
| sengoku_1560 | 15 | 足利义辉 | 2 | 1 | 修订 |
| sengoku_1560 | 16 | 浅井长政 | 2 | 待考 | 修订 |
| sengoku_1560 | 17 | 六角义贤 | 2 | 1 | 沿用 |
| sengoku_1560 | 18 | 北畠具教 | 2（分年 1） | 1 | 修订 |
| sengoku_1560 | 19 | 尼子晴久 | 2 | 1 | 沿用 |
| sengoku_1560 | 20 | 宇喜多直家 | 2 | 1 | 修订 |
| sengoku_1560 | 21 | 佐竹义昭 | 2 | 1 | 沿用 |
| sengoku_1560 | 22 | 最上义守 | 2（分年 1） | 1 | 修订 |
| sengoku_1560 | 23 | 南部晴政 | 2 | 1 | 沿用 |
| napoleon_1812 | 0 | 拿破仑·波拿巴 | 10 | 3 | 沿用 |
| napoleon_1812 | 1 | 亚历山大一世 | 4 | 2 | 沿用 |
| napoleon_1812 | 2 | 乔治四世 | 6 | 2 | 沿用 |
| napoleon_1812 | 3 | 弗朗茨一世 | 3 | 2 | 沿用，44 岁待核 |
| napoleon_1812 | 4 | 腓特烈·威廉三世 | 5 | 2 | 沿用 |
| napoleon_1812 | 5 | 加的斯摄政团 | 2 | 1 | 沿用 |
| napoleon_1812 | 6 | 若昂六世 | 2 | 1 | 沿用 |
| napoleon_1812 | 7 | 马哈茂德二世 | 2 | 1 | 沿用 |
| napoleon_1812 | 8 | 卡尔十四世·贝尔纳多特 | 2 | 1 | 沿用 |
| napoleon_1812 | 9 | 弗雷德里克六世 | 2 | 1 | 沿用，44 岁待核 |
| ww1_1914 | 0 | 威廉二世 | 8 | 2 | 沿用 |
| ww1_1914 | 1 | 弗朗茨·约瑟夫一世 | 3 | 1 | 沿用 |
| ww1_1914 | 2 | 穆罕默德五世 | 4 | 2 | 沿用 |
| ww1_1914 | 3 | 乔治五世 | 6 | 2 | 沿用 |
| ww1_1914 | 4 | 雷蒙·普恩加莱 | 6 | 2 | 沿用 |
| ww1_1914 | 5 | 尼古拉二世 | 4 | 2 | 沿用 |
| ww1_1914 | 6 | 维托里奥·埃马努埃莱三世 | 3 | 1 | 沿用，44 岁待核 |
| ww1_1914 | 7 | 彼得一世 | 2 | 1 | 沿用 |
| ww1_1914 | 8 | 阿尔贝一世 | 2 | 1 | 沿用 |
| ww1_1914 | 9 | 威廉明娜 | 2 | 1 | 修订 |
| ww1_1914 | 10 | 玛丽-阿德莱德 | 1 | 1 | 沿用 |
| ww1_1914 | 11 | 阿图尔·霍夫曼 | 1 | 待考 | 修订 |
| ww1_1914 | 12 | 阿方索十三世 | 2 | 1 | 沿用 |
| ww1_1914 | 13 | 曼努埃尔·德·阿里亚加 | 1 | 1 | 沿用 |
| ww1_1914 | 14 | 古斯塔夫五世 | 1 | 1 | 沿用 |
| ww1_1914 | 15 | 哈康七世 | 1 | 1 | 沿用 |
| ww1_1914 | 16 | 克里斯蒂安十世 | 1 | 1 | 沿用，44 岁待核 |
| ww1_1914 | 17 | 卡罗尔一世 | 2 | 1 | 沿用 |
| ww1_1914 | 18 | 斐迪南一世 | 1 | 1 | 沿用 |
| ww1_1914 | 19 | 康斯坦丁一世 | 2 | 1 | 沿用 |
| china_1931 | 0 | 蒋中正 | 11 | 1 | 修订 |
| china_1931 | 1 | 张学良 | 4 | 1 | 修订 |
| china_1931 | 2 | 毛泽东 | 10 | 1 | 修订 |
| china_1931 | 3 | 裕仁 | 6 | 1 | 修订 |
| china_1931 | 4 | 阎锡山 | 2 | 1 | 修订 |
| china_1931 | 5 | 李宗仁 | 1 | 1 | 沿用 |
| china_1931 | 6 | 刘湘 | 1 | 待考 | 修订 |
| china_1931 | 7 | 马鸿宾 | 1 | 1 | 沿用 |
| china_1931 | 8 | 金树仁 | 2 | 1 | 沿用 |
| china_1931 | 9 | 约瑟夫·斯大林 | 1 | 1 | 修订 |
| china_1931 | 10 | 曾格勒廷·吉格吉德扎布 | 1 | 1 | 沿用 |
| china_1931 | 11 | 土登嘉措 | 1 | 1 | 沿用 |
| china_1931 | 12 | 龙云 | 1 | 1 | 沿用 |
| china_1931 | 13 | 威林登勋爵 | 1 | 1 | 沿用 |
| china_1931 | 14 | 皮埃尔·帕斯基耶 | 1 | 1 | 沿用 |
| ww2_europe_1939 | 0 | 阿道夫·希特勒 | 11 | 3 | 沿用 |
| ww2_europe_1939 | 1 | 约瑟夫·斯大林 | 9 | 3 | 修订 |
| ww2_europe_1939 | 2 | 乔治六世 | 7 | 1 | 沿用 |
| ww2_europe_1939 | 3 | 阿尔贝·勒布伦 | 4 | 待考 | 修订 |
| ww2_europe_1939 | 4 | 爱德华·希米格维 | 2 | 1 | 沿用 |
| ww2_europe_1939 | 5 | 维托里奥·埃马努埃莱三世 | 5 | 1 | 沿用 |
| ww2_europe_1939 | 6 | 弗朗西斯科·佛朗哥 | 2 | 1 | 沿用 |
| ww2_europe_1939 | 7 | 屈厄斯蒂·卡利奥 | 3 | 2 | 沿用 |
| ww2_europe_1939 | 8 | 古斯塔夫五世 | 3 | 1 | 沿用 |
| ww2_europe_1939 | 9 | 哈康七世 | 2 | 1 | 沿用 |
| ww2_europe_1939 | 10 | 威廉明娜 | 2 | 1 | 修订 |
| ww2_europe_1939 | 11 | 卡罗尔二世 | 2 | 2 | 沿用 |
| ww2_europe_1939 | 12 | 霍尔蒂·米克洛什 | 2 | 1 | 沿用 |
| ww2_europe_1939 | 13 | 保罗亲王 | 2 | 1 | 沿用 |
| ww2_europe_1939 | 14 | 乔治二世 | 3 | 1 | 沿用 |
| ww2_europe_1939 | 15 | 伊斯梅特·伊纳尼 | 2 | 1 | 沿用 |
| ww2_europe_1939 | 16 | 利奥波德三世 | 2 | 1 | 沿用 |
| ww2_europe_1939 | 17 | 夏洛特女大公 | 1 | 1 | 修订 |
| ww2_europe_1939 | 18 | 菲利普·埃特 | 1 | 1 | 修订 |
| ww2_europe_1939 | 19 | 克里斯蒂安十世 | 1 | 1 | 沿用 |
| ww2_europe_1939 | 20 | 安东尼奥·萨拉查 | 1 | 1 | 沿用 |
| ww2_europe_1939 | 21 | 埃蒙·德瓦莱拉 | 1 | 1 | 沿用 |
| ww2_europe_1939 | 22 | 鲍里斯三世 | 1 | 1 | 沿用 |
| ww2_europe_1939 | 23 | 约瑟夫·蒂索 | 1 | 1 | 沿用 |
| ww2_europe_1939 | 24 | 安塔纳斯·斯梅托纳 | 1 | 1 | 沿用 |
| ww2_europe_1939 | 25 | 卡尔利斯·乌尔马尼斯 | 1 | 1 | 沿用 |
| ww2_europe_1939 | 26 | 康斯坦丁·帕茨 | 1 | 1 | 沿用 |
| ww2_asia_1941 | 0 | 林森 | 8 | 4 | 修订 |
| ww2_asia_1941 | 1 | 毛泽东 | 8 | 3 | 修订 |
| ww2_asia_1941 | 2 | 裕仁 | 9 | 1 | 修订 |
| ww2_asia_1941 | 3 | 爱新觉罗·溥仪 | 3 | 1 | 修订 |
| ww2_asia_1941 | 4 | 约瑟夫·斯大林 | 2 | 2 | 修订 |
| ww2_asia_1941 | 5 | 罗伯特·布鲁克-波帕姆 | 2 | 1 | 修订 |
| ww2_asia_1941 | 6 | 让·德古 | 2 | 1 | 沿用 |
| ww2_asia_1941 | 7 | 道格拉斯·麦克阿瑟 | 1 | 1 | 修订 |
| ww2_asia_1941 | 8 | 銮披汶·颂堪 | 2 | 1 | 沿用，44 岁待核 |
| ww2_asia_1941 | 9 | 亚瑟·帕西瓦尔 | 1 | 1 | 沿用 |
| ww2_asia_1941 | 10 | 海因·特·波尔滕 | 1 | 1 | 沿用 |
| ww2_asia_1941 | 11 | 霍尔洛·乔巴山 | 1 | 1 | 沿用 |
| ww2_asia_1941 | 12 | 富兰克林·罗斯福 | 3 | 1 | 修订 |
| coldwar_1950 | 0 | 哈里·杜鲁门 | 5 | 4 | 修订 |
| coldwar_1950 | 1 | 约瑟夫·斯大林 | 4 | 4 | 修订 |
| coldwar_1950 | 2 | 毛泽东 | 7 | 2 | 修订 |
| coldwar_1950 | 3 | 乔治六世 | 4 | 1 | 沿用 |
| coldwar_1950 | 4 | 樊尚·奥里奥尔 | 3 | 2 | 沿用 |
| coldwar_1950 | 5 | 康拉德·阿登纳 | 2 | 3 | 修订 |
| coldwar_1950 | 6 | 博莱斯瓦夫·贝鲁特 | 1 | 1 | 修订 |
| coldwar_1950 | 7 | 贾瓦哈拉尔·尼赫鲁 | 3 | 2 | 修订 |
| coldwar_1950 | 8 | 裕仁 | 4 | 1 | 修订 |
| coldwar_1950 | 9 | 约瑟普·布罗兹·铁托 | 2 | 待考 | 修订 |
| coldwar_1950 | 10 | 尤里科·加斯帕尔·杜特拉 | 1 | 2 | 修订 |
| coldwar_1950 | 11 | 罗伯特·孟席斯 | 2 | 1 | 修订 |
| coldwar_1950 | 12 | 路易·圣洛朗 | 1 | 1 | 沿用 |
| coldwar_1950 | 13 | 米格尔·阿莱曼 | 待考 | 1 | 沿用 |
| coldwar_1950 | 14 | 阿尔契德·加斯贝利 | 1 | 1 | 沿用 |
| coldwar_1950 | 15 | 弗朗西斯科·佛朗哥 | 1 | 1 | 沿用 |
| coldwar_1950 | 16 | 杰拉勒·拜亚尔 | 1 | 1 | 沿用 |
| coldwar_1950 | 17 | 法鲁克一世 | 1 | 1 | 沿用 |
| coldwar_1950 | 18 | 穆罕默德-礼萨·巴列维 | 1 | 待考 | 沿用 |
| coldwar_1950 | 19 | 伊本·沙特 | 1 | 1 | 沿用 |
| coldwar_1950 | 20 | 利亚格特·阿里·汗 | 1 | 1 | 修订 |
| coldwar_1950 | 21 | 苏加诺 | 1 | 1 | 沿用 |
| coldwar_1950 | 22 | 金日成 | 1 | 待考 | 沿用 |
| coldwar_1950 | 23 | 李承晚 | 1 | 待考 | 沿用 |
| coldwar_1950 | 24 | 胡志明 | 1 | 1 | 沿用 |
| coldwar_1950 | 25 | 胡安·庇隆 | 1 | 待考 | 沿用 |
| coldwar_1950 | 26 | 丹尼尔·马兰 | 1 | 待考 | 沿用 |
| coldwar_1950 | 27 | 威廉·皮克 | 1 | 1 | 沿用 |
| ww2_eve_1936 | 0 | 阿道夫·希特勒 | 11 | 3 | 沿用 |
| ww2_eve_1936 | 1 | 约瑟夫·斯大林 | 9 | 3 | 修订 |
| ww2_eve_1936 | 2 | 乔治五世 | 5 | 1 | 沿用 |
| ww2_eve_1936 | 3 | 阿尔贝·勒布伦 | 3 | 待考 | 修订 |
| ww2_eve_1936 | 4 | 爱德华·希米格维 | 2 | 1 | 沿用 |
| ww2_eve_1936 | 5 | 维托里奥·埃马努埃莱三世 | 5 | 1 | 沿用 |
| ww2_eve_1936 | 6 | 尼塞托·阿尔卡拉-萨莫拉 | 3 | 2 | 修订 |
| ww2_eve_1936 | 7 | 佩尔·埃温德·斯温胡武德 | 3 | 2 | 沿用 |
| ww2_eve_1936 | 8 | 古斯塔夫五世 | 3 | 1 | 沿用 |
| ww2_eve_1936 | 9 | 哈康七世 | 2 | 1 | 沿用 |
| ww2_eve_1936 | 10 | 威廉明娜 | 2 | 1 | 修订 |
| ww2_eve_1936 | 11 | 卡罗尔二世 | 2 | 2 | 沿用 |
| ww2_eve_1936 | 12 | 霍尔蒂·米克洛什 | 2 | 1 | 沿用 |
| ww2_eve_1936 | 13 | 保罗亲王 | 2 | 1 | 沿用 |
| ww2_eve_1936 | 14 | 乔治二世 | 3 | 1 | 沿用 |
| ww2_eve_1936 | 15 | 穆斯塔法·凯末尔 | 2 | 1 | 沿用 |
| ww2_eve_1936 | 16 | 利奥波德三世 | 2 | 1 | 沿用 |
| ww2_eve_1936 | 17 | 夏洛特女大公 | 1 | 1 | 修订 |
| ww2_eve_1936 | 18 | 阿尔贝特·迈耶 | 1 | 2 | 修订 |
| ww2_eve_1936 | 19 | 克里斯蒂安十世 | 1 | 1 | 沿用 |
| ww2_eve_1936 | 20 | 安东尼奥·萨拉查 | 1 | 1 | 沿用 |
| ww2_eve_1936 | 21 | 埃蒙·德瓦莱拉 | 1 | 1 | 沿用 |
| ww2_eve_1936 | 22 | 鲍里斯三世 | 1 | 1 | 沿用 |
| ww2_eve_1936 | 23 | 库尔特·许士尼格 | 1 | 1 | 沿用 |
| ww2_eve_1936 | 24 | 爱德华·贝奈斯 | 2 | 1 | 沿用 |
| ww2_eve_1936 | 25 | 安塔纳斯·斯梅托纳 | 1 | 1 | 沿用 |
| ww2_eve_1936 | 26 | 卡尔利斯·乌尔马尼斯 | 1 | 1 | 沿用 |
| ww2_eve_1936 | 27 | 康斯坦丁·帕茨 | 1 | 1 | 沿用 |
| rome_218bce | 0 | 普布利乌斯·西庇阿 | 5 | 待考 | 沿用 |
| rome_218bce | 1 | 汉尼拔·巴卡 | 5 | 待考 | 沿用 |
| rome_218bce | 2 | 腓力五世 | 1 | 待考 | 沿用，44 岁待核 |
| rome_218bce | 3 | 安条克三世 | 2 | 待考 | 沿用 |
| rome_218bce | 4 | 托勒密四世 | 1 | 待考 | 沿用 |
| rome_218bce | 5 | 阿尼奥罗斯特斯 | 待考 | 待考 | 沿用，44 岁待核 |
| rome_218bce | 6 | 因迪比利斯 | 待考 | 待考 | 沿用，44 岁待核 |
| rome_218bce | 7 | 马西尼萨 | 待考 | 待考 | 沿用，44 岁待核 |
| rome_218bce | 8 | 阿塔罗斯一世 | 待考 | 待考 | 沿用，44 岁待核 |
| rome_218bce | 9 | 阿尔萨息一世 | 待考 | 待考 | 沿用，44 岁待核 |
| crusades_1187 | 0 | 萨拉丁 | 5 | 待考 | 沿用 |
| crusades_1187 | 1 | 居伊·德·吕西尼昂 | 3 | 待考 | 沿用，44 岁待核 |
| crusades_1187 | 2 | 伊萨克二世 | 待考 | 待考 | 沿用，44 岁待核 |
| crusades_1187 | 3 | 基利杰阿尔斯兰二世 | 待考 | 待考 | 沿用，44 岁待核 |
| crusades_1187 | 4 | 腓特烈·巴巴罗萨 | 1 | 1 | 沿用 |
| crusades_1187 | 5 | 腓力二世·奥古斯都 | 待考 | 待考 | 沿用，44 岁待核 |
| crusades_1187 | 6 | 亨利二世 | 3 | 1 | 沿用 |
| crusades_1187 | 7 | 奥里奥·马斯特罗皮耶罗 | 1 | 1 | 沿用 |
| crusades_1187 | 8 | 威廉二世 | 待考 | 待考 | 沿用，44 岁待核 |
| crusades_1187 | 9 | 贝拉三世 | 待考 | 待考 | 沿用，44 岁待核 |
| ming_qing_1644 | 0 | 爱新觉罗·多尔衮 | 6 | 1 | 修订 |
| ming_qing_1644 | 1 | 李自成 | 5 | 待考 | 沿用 |
| ming_qing_1644 | 2 | 朱由崧 | 5 | 待考 | 修订 |
| ming_qing_1644 | 3 | 张献忠 | 2 | 待考 | 修订，44 岁待核 |
| ming_qing_1644 | 4 | 郑芝龙 | 2 | 1 | 沿用 |
| ming_qing_1644 | 5 | 巴图尔浑台吉 | 待考 | 待考 | 沿用，44 岁待核 |
| ming_qing_1644 | 6 | 固始汗 | 待考 | 待考 | 沿用，44 岁待核 |
| ming_qing_1644 | 7 | 土谢图汗 | 待考 | 待考 | 沿用，44 岁待核 |
| ming_qing_1644 | 8 | 朝鲜仁祖 | 待考 | 待考 | 沿用，44 岁待核 |
| europe_1870 | 0 | 威廉一世 | 4 | 待考 | 修订 |
| europe_1870 | 1 | 路德维希二世 | 待考 | 待考 | 修订 |
| europe_1870 | 2 | 拿破仑三世 | 4 | 待考 | 修订 |
| europe_1870 | 3 | 维多利亚女王 | 2 | 1 | 修订 |
| europe_1870 | 4 | 弗朗茨·约瑟夫一世 | 待考 | 待考 | 修订 |
| europe_1870 | 5 | 亚历山大二世 | 1 | 1 | 修订 |
| europe_1870 | 6 | 维托里奥·埃马努埃莱二世 | 1 | 待考 | 修订 |
| europe_1870 | 7 | 阿卜杜勒-阿齐兹一世 | 待考 | 待考 | 修订，44 岁待核 |
| europe_1870 | 8 | 胡安·普里姆 | 待考 | 待考 | 沿用，44 岁待核 |
| europe_1870 | 9 | 利奥波德二世 | 待考 | 1 | 修订 |
| europe_1870 | 10 | 威廉三世 | 1 | 1 | 修订 |
| europe_1870 | 11 | 雅各布·杜布斯 | 待考 | 待考 | 沿用，44 岁待核 |
| europe_1870 | 12 | 卡尔十五世 | 待考 | 1 | 修订 |
| europe_1870 | 13 | 克里斯蒂安九世 | 1 | 1 | 修订 |
| chunqiu_632bce | 0 | 姬重耳 | 4 | 待考 | 沿用 |
| chunqiu_632bce | 1 | 熊恽 | 3 | 待考 | 沿用 |
| chunqiu_632bce | 2 | 姜潘 | 1 | 待考 | 沿用，44 岁待核 |
| chunqiu_632bce | 3 | 嬴任好 | 3 | 待考 | 沿用 |
| chunqiu_632bce | 4 | 子王臣 | 待考 | 待考 | 沿用，44 岁待核 |
| chunqiu_632bce | 5 | 姬捷 | 待考 | 待考 | 沿用，44 岁待核 |
| chunqiu_632bce | 6 | 姬申 | 待考 | 待考 | 沿用，44 岁待核 |
| chunqiu_632bce | 7 | 姬庄 | 待考 | 待考 | 沿用，44 岁待核 |
| chunqiu_632bce | 8 | 姬去齐 | 待考 | 待考 | 修订，44 岁待核 |
| chunqiu_632bce | 9 | 姒无壬 | 待考 | 待考 | 修订，44 岁待核 |
| hanwu_133bce | 0 | 刘彻 | 7（分年 1） | 1 | 修订 |
| hanwu_133bce | 1 | 军臣 | 3 | 待考 | 沿用 |
| hanwu_133bce | 2 | 赵眜 | 1 | 待考 | 沿用，44 岁待核 |
| hanwu_133bce | 3 | 驺丑 | 待考 | 待考 | 沿用，44 岁待核 |
| hanwu_133bce | 4 | 尝羌 | 待考 | 待考 | 沿用，44 岁待核 |
| hanwu_133bce | 5 | 卫右渠 | 待考 | 待考 | 沿用，44 岁待核 |
| hanwu_133bce | 6 | 猎骄靡 | 待考 | 待考 | 沿用，44 岁待核 |
| hanwu_133bce | 7 | 安归 | 待考 | 待考 | 沿用，44 岁待核 |
| wudai_936 | 0 | 石敬瑭 | 4 | 待考 | 沿用，44 岁待核 |
| wudai_936 | 1 | 耶律德光 | 2 | 待考 | 修订 |
| wudai_936 | 2 | 杨溥 | 3 | 1 | 修订 |
| wudai_936 | 3 | 孟昶 | 待考 | 待考 | 沿用，44 岁待核 |
| wudai_936 | 4 | 钱元瓘 | 1 | 待考 | 沿用，44 岁待核 |
| wudai_936 | 5 | 马希范 | 待考 | 待考 | 沿用，44 岁待核 |
| wudai_936 | 6 | 刘龑 | 待考 | 待考 | 沿用，44 岁待核 |
| wudai_936 | 7 | 王继鹏 | 待考 | 待考 | 沿用，44 岁待核 |
| wudai_936 | 8 | 高从诲 | 待考 | 待考 | 沿用，44 岁待核 |
| wudai_936 | 9 | 李彝殷 | 待考 | 待考 | 沿用，44 岁待核 |
| opium_1840 | 0 | 爱新觉罗·旻宁 | 7 | 1 | 修订 |
| opium_1840 | 1 | 维多利亚 | 5 | 1 | 修订 |
| opium_1840 | 2 | 德川家庆 | 1 | 待考 | 沿用，44 岁待核 |
| opium_1840 | 3 | 李烉 | 1 | 1 | 修订 |
| opium_1840 | 4 | 尼古拉一世 | 1 | 1 | 修订 |
| opium_1840 | 5 | 阮福晈 | 待考 | 待考 | 沿用，44 岁待核 |
| opium_1840 | 6 | 拉玛三世 | 待考 | 待考 | 沿用，44 岁待核 |
| opium_1840 | 7 | 沙耶瓦底王 | 待考 | 待考 | 沿用，44 岁待核 |
| jiawu_1894 | 0 | 爱新觉罗·载湉 | 8 | 1 | 修订 |
| jiawu_1894 | 1 | 睦仁 | 8 | 1 | 修订 |
| jiawu_1894 | 2 | 李熙 | 2 | 待考 | 沿用，44 岁待核 |
| jiawu_1894 | 3 | 亚历山大三世 | 2 | 1 | 修订 |
| jiawu_1894 | 4 | 维多利亚 | 2 | 1 | 修订 |
| jiawu_1894 | 5 | 让·卡西米尔-佩里埃 | 1 | 1 | 修订 |
| jiawu_1894 | 6 | 朱拉隆功 | 待考 | 待考 | 修订 |
| beifa_1927 | 0 | 蒋中正 | 6 | 待考 | 修订 |
| beifa_1927 | 1 | 张作霖 | 3 | 1 | 修订 |
| beifa_1927 | 2 | 张宗昌 | 1 | 待考 | 沿用，44 岁待核 |
| beifa_1927 | 3 | 阎锡山 | 1 | 待考 | 沿用，44 岁待核 |
| beifa_1927 | 4 | 冯玉祥 | 2 | 待考 | 沿用，44 岁待核 |
| beifa_1927 | 5 | 李宗仁 | 1 | 待考 | 沿用，44 岁待核 |
| beifa_1927 | 6 | 刘湘 | 1 | 待考 | 修订 |
| beifa_1927 | 7 | 龙云 | 待考 | 待考 | 沿用，44 岁待核 |
| beifa_1927 | 8 | 杨增新 | 待考 | 待考 | 沿用，44 岁待核 |
| liberation_1946 | 0 | 毛泽东 | 11 | 待考 | 修订 |
| liberation_1946 | 1 | 蒋中正 | 9 | 待考 | 修订 |
| liberation_1946 | 2 | 达札·阿旺松绕 | 待考 | 待考 | 沿用，44 岁待核 |
| liberation_1946 | 3 | 约瑟夫·斯大林 | 2 | 待考 | 修订 |
| liberation_1946 | 4 | 霍尔洛·乔巴山 | 待考 | 待考 | 沿用，44 岁待核 |
| liberation_1946 | 5 | 杨慕琦 | 待考 | 待考 | 沿用，44 岁待核 |
| cuban_1962 | 0 | 约翰·肯尼迪 | 6 | 1 | 修订 |
| cuban_1962 | 1 | 尼基塔·赫鲁晓夫 | 3 | 待考 | 沿用 |
| cuban_1962 | 2 | 毛泽东 | 5 | 待考 | 修订 |
| cuban_1962 | 3 | 菲德尔·卡斯特罗 | 2 | 待考 | 沿用 |
| cuban_1962 | 4 | 哈罗德·麦克米伦 | 2 | 1 | 修订 |
| cuban_1962 | 5 | 夏尔·戴高乐 | 1 | 1 | 修订 |
| cuban_1962 | 6 | 康拉德·阿登纳 | 1 | 1 | 修订 |
| cuban_1962 | 7 | 瓦迪斯瓦夫·哥穆尔卡 | 待考 | 待考 | 沿用，44 岁待核 |
| cuban_1962 | 8 | 贾瓦哈拉尔·尼赫鲁 | 1 | 1 | 修订 |
| cuban_1962 | 9 | 池田勇人 | 1 | 1 | 修订 |
| cuban_1962 | 10 | 加麦尔·阿卜杜勒·纳赛尔 | 待考 | 待考 | 沿用，44 岁待核 |
| cuban_1962 | 11 | 伊斯梅特·伊纳尼 | 待考 | 待考 | 沿用，44 岁待核 |
| cuban_1962 | 12 | 若昂·古拉特 | 1 | 待考 | 修订 |
| cuban_1962 | 13 | 罗伯特·孟席斯 | 1 | 1 | 修订 |
| china_1937 | 0 | 林森 | 15 | 1 | 修订 |
| china_1937 | 1 | 毛泽东 | 10 | 1 | 修订 |
| china_1937 | 2 | 裕仁 | 13 | 1 | 修订 |
| china_1937 | 3 | 爱新觉罗·溥仪 | 3 | 1 | 沿用 |
| china_1937 | 4 | 德穆楚克栋鲁普 | 1 | 1 | 修订 |
| china_1937 | 5 | 阎锡山 | 4 | 1 | 修订 |
| china_1937 | 6 | 韩复榘 | 3 | 1 | 修订 |
| china_1937 | 7 | 李宗仁 | 4 | 1 | 修订 |
| china_1937 | 8 | 刘湘 | 5 | 1 | 修订 |
| china_1937 | 9 | 龙云 | 3 | 1 | 修订 |
| china_1937 | 10 | 马步芳 | 3 | 1 | 修订 |
| china_1937 | 11 | 盛世才 | 1（分年 1） | 1 | 修订 |
| china_1937 | 12 | 热振呼图克图 | 1 | 1 | 沿用 |
| china_1937 | 13 | 郝德杰 | 2 | 1 | 沿用 |
| china_1937 | 14 | 巴波沙 | 1 | 1 | 沿用 |
| china_1937 | 15 | 林利思戈勋爵 | 3 | 1 | 修订 |
| china_1937 | 16 | 儒勒·布雷维耶 | 2 | 1 | 修订 |
| china_1937 | 17 | 约瑟夫·斯大林 | 3 | 1 | 修订 |
| china_1937 | 18 | 霍尔洛·乔巴山 | 1 | 1 | 沿用 |
| chu_han_206bce | 0 | 项羽 | 6 | 1 | 沿用 |
| chu_han_206bce | 1 | 刘邦 | 7 | 1 | 沿用 |
| chu_han_206bce | 2 | 章邯 | 5 | 1 | 沿用 |
| chu_han_206bce | 3 | 司马欣 | 5 | 1 | 沿用 |
| chu_han_206bce | 4 | 董翳 | 2 | 1 | 修订 |
| chu_han_206bce | 5 | 田荣 | 5 | 1 | 沿用 |
| chu_han_206bce | 6 | 赵歇 | 5 | 1 | 沿用 |
| chu_han_206bce | 7 | 魏豹 | 5 | 1 | 沿用 |
| chu_han_206bce | 8 | 臧荼 | 5 | 1 | 沿用 |
| chu_han_206bce | 9 | 英布 | 5 | 1 | 沿用 |
| chu_han_206bce | 10 | 吴芮 | 5 | 1 | 沿用 |
| chu_han_206bce | 11 | 赵佗 | 4 | 1 | 修订 |
| sui_tang_618 | 0 | 李渊 | 7 | 1 | 沿用 |
| sui_tang_618 | 1 | 王世充 | 5 | 1 | 沿用 |
| sui_tang_618 | 2 | 窦建德 | 5 | 1 | 沿用 |
| sui_tang_618 | 3 | 李密 | 5 | 1 | 沿用 |
| sui_tang_618 | 4 | 萧铣 | 5 | 1 | 沿用 |
| sui_tang_618 | 5 | 杜伏威 | 5 | 1 | 沿用 |
| sui_tang_618 | 6 | 薛仁杲 | 4 | 1 | 修订 |
| sui_tang_618 | 7 | 刘武周 | 5 | 1 | 沿用 |
| sui_tang_618 | 8 | 梁师都 | 5 | 1 | 沿用 |
| sui_tang_618 | 9 | 杨侗 | 5 | 1 | 沿用 |
| sui_tang_618 | 10 | 始毕可汗 | 5 | 1 | 沿用 |
| sui_tang_618 | 11 | 高建武 | 5 | 1 | 沿用 |
| sui_tang_618 | 12 | 慕容伏允 | 5 | 1 | 沿用 |
| mongol_1234 | 0 | 窝阔台 | 7 | 1 | 沿用 |
| mongol_1234 | 1 | 赵昀 | 7 | 1 | 沿用 |
| mongol_1234 | 2 | 段智祥 | 5 | 1 | 沿用 |
| mongol_1234 | 3 | 萨迦班智达 | 4 | 1 | 修订 |
| mongol_1234 | 4 | 察合台 | 5 | 1 | 沿用 |
| mongol_1234 | 5 | 王暾 | 5 | 1 | 沿用 |
| mongol_1234 | 6 | 北条泰时 | 4 | 1 | 修订 |
| mongol_1234 | 7 | 陈煚 | 5 | 1 | 沿用 |
| mongol_1234 | 8 | 悉多罗婆 | 5 | 1 | 沿用 |
| mongol_1234 | 9 | 蒲鲜万奴 | 4 | 1 | 修订 |
| mongol_1234 | 10 | 伊勒图特米什 | 5 | 1 | 沿用 |
| mongol_1234 | 11 | 忽都合别乞 | 4 | 1 | 修订 |
| yuan_ming_1360 | 0 | 朱元璋 | 7 | 1 | 沿用 |
| yuan_ming_1360 | 1 | 妥懽帖睦尔 | 6 | 1 | 沿用 |
| yuan_ming_1360 | 2 | 察罕帖木儿 | 5 | 1 | 沿用 |
| yuan_ming_1360 | 3 | 陈友谅 | 5 | 1 | 沿用 |
| yuan_ming_1360 | 4 | 张士诚 | 5 | 1 | 沿用 |
| yuan_ming_1360 | 5 | 明玉珍 | 5 | 1 | 沿用 |
| yuan_ming_1360 | 6 | 韩林儿 | 5 | 1 | 沿用 |
| yuan_ming_1360 | 7 | 方国珍 | 5 | 1 | 沿用 |
| yuan_ming_1360 | 8 | 王颛 | 5 | 1 | 沿用 |
| yuan_ming_1360 | 9 | 足利义诠 | 5 | 1 | 沿用 |
| yuan_ming_1360 | 10 | 陈暭 | 5 | 1 | 沿用 |
| yuan_ming_1360 | 11 | 绛曲坚赞 | 5 | 1 | 沿用 |
| thirty_years_1618 | 0 | 斐迪南二世 | 5 | 1 | 沿用 |
| thirty_years_1618 | 1 | 腓特烈五世 | 5 | 1 | 沿用 |
| thirty_years_1618 | 2 | 马克西米利安一世 | 5 | 1 | 沿用 |
| thirty_years_1618 | 3 | 路易十三 | 6 | 1 | 沿用 |
| thirty_years_1618 | 4 | 古斯塔夫二世·阿道夫 | 5 | 1 | 沿用 |
| thirty_years_1618 | 5 | 腓力三世 | 5 | 1 | 沿用 |
| thirty_years_1618 | 6 | 詹姆斯一世 | 5 | 1 | 沿用 |
| thirty_years_1618 | 7 | 拿骚·莫里斯 | 5 | 1 | 沿用 |
| thirty_years_1618 | 8 | 克里斯蒂安四世 | 5 | 1 | 沿用 |
| thirty_years_1618 | 9 | 齐格蒙特三世 | 5 | 1 | 沿用 |
| thirty_years_1618 | 10 | 米哈伊尔一世·罗曼诺夫 | 5 | 1 | 沿用 |
| thirty_years_1618 | 11 | 奥斯曼二世 | 5 | 1 | 沿用 |
| thirty_years_1618 | 12 | 约翰·西吉斯蒙德 | 5 | 1 | 沿用 |
| thirty_years_1618 | 13 | 约翰·格奥尔格一世 | 5 | 1 | 沿用 |
| thirty_years_1618 | 14 | 安东尼奥·普里乌利 | 4 | 1 | 修订 |
| thirty_years_1618 | 15 | 保禄五世 | 4 | 1 | 修订 |
| thirty_years_1618 | 16 | 约翰·鲁道夫·韦特施泰因 | 4 | 1 | 修订 |
| seven_years_1756 | 0 | 腓特烈二世 | 6 | 1 | 沿用，44 岁待核 |
| seven_years_1756 | 1 | 乔治二世 | 6 | 1 | 沿用 |
| seven_years_1756 | 2 | 路易十五 | 5 | 1 | 沿用 |
| seven_years_1756 | 3 | 玛丽亚·特蕾莎 | 5 | 1 | 修订 |
| seven_years_1756 | 4 | 伊丽莎白·彼得罗芙娜 | 5 | 1 | 修订 |
| seven_years_1756 | 5 | 斐迪南六世 | 5 | 1 | 沿用 |
| seven_years_1756 | 6 | 阿道夫·腓特烈 | 5 | 1 | 沿用 |
| seven_years_1756 | 7 | 奥古斯特三世 | 4 | 1 | 修订 |
| seven_years_1756 | 8 | 奥斯曼三世 | 5 | 1 | 沿用 |
| seven_years_1756 | 9 | 威廉五世 | 5 | 1 | 沿用 |
| seven_years_1756 | 10 | 腓特烈五世 | 5 | 1 | 沿用 |
| seven_years_1756 | 11 | 若泽一世 | 5 | 1 | 沿用 |
| seven_years_1756 | 12 | 卡洛·埃马努埃莱三世 | 4 | 1 | 修订 |
| seven_years_1756 | 13 | 卡洛七世 | 5 | 1 | 沿用 |
| seven_years_1756 | 14 | 马克西米利安三世 | 5 | 1 | 沿用 |
| seven_years_1756 | 15 | 阿尔布雷希特·冯·哈勒 | 5 | 1 | 沿用 |
| victorian_1836 | 0 | 威廉四世 | 6 | 1 | 沿用 |
| victorian_1836 | 1 | 路易-菲利普一世 | 5 | 1 | 沿用 |
| victorian_1836 | 2 | 尼古拉一世 | 5 | 1 | 沿用 |
| victorian_1836 | 3 | 斐迪南一世 | 4 | 1 | 修订 |
| victorian_1836 | 4 | 腓特烈·威廉三世 | 5 | 1 | 沿用 |
| victorian_1836 | 5 | 马哈茂德二世 | 5 | 1 | 沿用 |
| victorian_1836 | 6 | 旻宁 | 6 | 1 | 沿用 |
| victorian_1836 | 7 | 安德鲁·杰克逊 | 5 | 1 | 沿用 |
| victorian_1836 | 8 | 德川家齐 | 5 | 1 | 沿用 |
| victorian_1836 | 9 | 伊莎贝拉二世 | 5 | 待考 | 修订 |
| victorian_1836 | 10 | 玛丽亚二世 | 5 | 1 | 修订 |
| victorian_1836 | 11 | 威廉一世 | 4 | 1 | 修订 |
| victorian_1836 | 12 | 卡尔十四世·贝尔纳多特 | 5 | 1 | 沿用 |
| victorian_1836 | 13 | 卡洛·阿尔贝托 | 5 | 1 | 沿用 |
| victorian_1836 | 14 | 安东尼奥·圣安纳 | 5 | 1 | 沿用 |
| victorian_1836 | 15 | 佩德罗二世 | 5 | 待考 | 修订 |
| victorian_1836 | 16 | 胡安·曼努埃尔·罗萨斯 | 5 | 1 | 沿用 |
| victorian_1836 | 17 | 穆罕默德·阿里帕夏 | 5 | 1 | 沿用 |
| victorian_1836 | 18 | 穆罕默德沙·恺加 | 5 | 1 | 沿用 |
| victorian_1836 | 19 | 兰吉特·辛格 | 5 | 1 | 沿用 |
| victorian_1836 | 20 | 拉玛三世 | 4 | 1 | 修订 |
| victorian_1836 | 21 | 萨赫勒·塞拉西 | 5 | 1 | 沿用 |
| warlords_1920 | 0 | 段祺瑞 | 6 | 1 | 沿用 |
| warlords_1920 | 1 | 曹锟 | 6 | 1 | 沿用 |
| warlords_1920 | 2 | 张作霖 | 6 | 1 | 沿用 |
| warlords_1920 | 3 | 孙中山 | 5 | 1 | 修订 |
| warlords_1920 | 4 | 阎锡山 | 5 | 1 | 沿用 |
| warlords_1920 | 5 | 陆荣廷 | 5 | 1 | 沿用 |
| warlords_1920 | 6 | 唐继尧 | 5 | 1 | 沿用 |
| warlords_1920 | 7 | 熊克武 | 5 | 1 | 沿用 |
| warlords_1920 | 8 | 马福祥 | 5 | 1 | 沿用，44 岁待核 |
| warlords_1920 | 9 | 杨增新 | 5 | 1 | 沿用 |
| warlords_1920 | 10 | 土登嘉措 | 5 | 1 | 沿用，44 岁待核 |
| warlords_1920 | 11 | 博克多格根 | 4 | 1 | 修订 |
| warlords_1920 | 12 | 嘉仁 | 5 | 1 | 沿用 |
| warlords_1920 | 13 | 弗拉基米尔·列宁 | 5 | 1 | 沿用 |
| warlords_1920 | 14 | 莫里斯·朗 | 5 | 1 | 沿用 |
| barbarossa_1941 | 0 | 阿道夫·希特勒 | 7 | 1 | 沿用 |
| barbarossa_1941 | 1 | 约瑟夫·斯大林 | 7 | 1 | 沿用 |
| barbarossa_1941 | 2 | 乔治六世 | 5 | 1 | 沿用 |
| barbarossa_1941 | 3 | 贝尼托·墨索里尼 | 5 | 1 | 沿用 |
| barbarossa_1941 | 4 | 菲利普·贝当 | 5 | 1 | 修订 |
| barbarossa_1941 | 5 | 扬·安东内斯库 | 5 | 1 | 沿用 |
| barbarossa_1941 | 6 | 米克洛什·霍尔蒂 | 5 | 1 | 沿用 |
| barbarossa_1941 | 7 | 里斯托·吕蒂 | 5 | 1 | 沿用 |
| barbarossa_1941 | 8 | 鲍里斯三世 | 5 | 1 | 沿用 |
| barbarossa_1941 | 9 | 约瑟夫·蒂索 | 5 | 1 | 沿用 |
| barbarossa_1941 | 10 | 安特·帕韦利奇 | 5 | 1 | 沿用 |
| barbarossa_1941 | 11 | 弗朗西斯科·佛朗哥 | 5 | 1 | 沿用 |
| barbarossa_1941 | 12 | 安东尼奥·萨拉查 | 5 | 1 | 沿用 |
| barbarossa_1941 | 13 | 古斯塔夫五世 | 5 | 1 | 沿用 |
| barbarossa_1941 | 14 | 恩斯特·韦特 | 5 | 待考 | 修订 |
| barbarossa_1941 | 15 | 伊斯梅特·伊纳尼 | 5 | 1 | 沿用 |
| barbarossa_1941 | 16 | 埃蒙·德·瓦莱拉 | 5 | 1 | 沿用 |
| barbarossa_1941 | 17 | 夏尔·诺盖斯 | 5 | 1 | 沿用 |
| pacific_1941 | 0 | 裕仁 | 6 | 1 | 沿用 |
| pacific_1941 | 1 | 富兰克林·罗斯福 | 6 | 1 | 沿用 |
| pacific_1941 | 2 | 蒋中正 | 6 | 1 | 沿用 |
| pacific_1941 | 3 | 毛泽东 | 5 | 1 | 沿用 |
| pacific_1941 | 4 | 爱新觉罗·溥仪 | 5 | 1 | 沿用 |
| pacific_1941 | 5 | 銮披汶·颂堪 | 5 | 1 | 沿用，44 岁待核 |
| pacific_1941 | 6 | 阿瑟·珀西瓦尔 | 5 | 1 | 沿用 |
| pacific_1941 | 7 | 阿尔达斯·范·斯塔肯博格 | 5 | 1 | 沿用 |
| pacific_1941 | 8 | 阿奇博尔德·韦维尔 | 5 | 1 | 沿用 |
| pacific_1941 | 9 | 哈罗德·亚历山大 | 5 | 1 | 沿用 |
| pacific_1941 | 10 | 约翰·柯廷 | 5 | 1 | 沿用 |
| pacific_1941 | 11 | 约瑟夫·斯大林 | 5 | 1 | 沿用 |
| pacific_1941 | 12 | 让·德古 | 5 | 1 | 沿用 |
| pacific_1941 | 13 | 达扎·阿旺松绕 | 5 | 1 | 沿用 |
| europe_1944 | 0 | 阿道夫·希特勒 | 6 | 1 | 沿用 |
| europe_1944 | 1 | 约瑟夫·斯大林 | 6 | 1 | 沿用 |
| europe_1944 | 2 | 德怀特·艾森豪威尔 | 5 | 1 | 沿用 |
| europe_1944 | 3 | 温斯顿·丘吉尔 | 5 | 1 | 沿用 |
| europe_1944 | 4 | 夏尔·戴高乐 | 5 | 1 | 沿用 |
| europe_1944 | 5 | 翁贝托二世 | 5 | 1 | 沿用 |
| europe_1944 | 6 | 贝尼托·墨索里尼 | 5 | 1 | 沿用 |
| europe_1944 | 7 | 米哈伊一世 | 5 | 1 | 沿用 |
| europe_1944 | 8 | 米克洛什·霍尔蒂 | 5 | 1 | 沿用 |
| europe_1944 | 9 | 里斯托·吕蒂 | 6 | 2 | 修订 |
| europe_1944 | 10 | 基里尔摄政亲王 | 5 | 1 | 沿用 |
| europe_1944 | 11 | 约瑟普·布罗兹·铁托 | 5 | 1 | 沿用 |
| europe_1944 | 12 | 弗朗西斯科·佛朗哥 | 5 | 1 | 沿用 |
| europe_1944 | 13 | 佩尔·阿尔宾·汉松 | 5 | 1 | 沿用 |
| europe_1944 | 14 | 瓦尔特·施坦普夫利 | 5 | 待考 | 修订 |
| europe_1944 | 15 | 伊斯梅特·伊纳尼 | 5 | 1 | 沿用 |
| korean_1950 | 0 | 毛泽东 | 7 | 1 | 沿用 |
| korean_1950 | 1 | 金日成 | 5 | 1 | 沿用 |
| korean_1950 | 2 | 哈里·杜鲁门 | 6 | 1 | 沿用 |
| korean_1950 | 3 | 李承晚 | 5 | 1 | 沿用 |
| korean_1950 | 4 | 约瑟夫·斯大林 | 5 | 1 | 沿用 |
| korean_1950 | 5 | 吉田茂 | 5 | 1 | 沿用 |
| korean_1950 | 6 | 蒋中正 | 5 | 1 | 沿用 |
| korean_1950 | 7 | 霍尔洛·乔巴山 | 5 | 1 | 沿用 |
| korean_1950 | 8 | 胡志明 | 5 | 1 | 沿用 |
| korean_1950 | 9 | 让·德·拉特尔 | 5 | 1 | 沿用 |
| korean_1950 | 10 | 葛量洪 | 5 | 1 | 沿用 |
| korean_1950 | 11 | 贾瓦哈拉尔·尼赫鲁 | 5 | 1 | 沿用 |
| modern_2025 | 0 | 中华当代执政中枢 | 6 | 1 | 机构 |
| modern_2025 | 1 | 白宫最高执政中枢 | 6 | 1 | 机构 |
| modern_2025 | 2 | 克里姆林宫最高统帅 | 5 | 1 | 机构 |
| modern_2025 | 3 | 欧盟战略理事会 | 5 | 1 | 机构 |
| modern_2025 | 4 | 唐宁街内阁政府 | 5 | 1 | 机构 |
| modern_2025 | 5 | 新德里内阁中枢 | 5 | 1 | 机构 |
| modern_2025 | 6 | 永田町内阁政府 | 5 | 1 | 机构 |
| modern_2025 | 7 | 首尔执政中枢 | 5 | 1 | 机构 |
| modern_2025 | 8 | 巴西利亚联邦总统 | 5 | 1 | 机构 |
| modern_2025 | 9 | 渥太华联邦内阁 | 5 | 1 | 机构 |
| modern_2025 | 10 | 堪培拉联邦内阁 | 5 | 1 | 机构 |
| modern_2025 | 11 | 安卡拉总统府 | 5 | 1 | 机构 |
| modern_2025 | 12 | 利雅得王室中枢 | 5 | 1 | 机构 |
| modern_2025 | 13 | 德黑兰最高战略议会 | 5 | 1 | 机构 |
| modern_2025 | 14 | 以色列战时内阁 | 5 | 1 | 机构 |
| modern_2025 | 15 | 开罗总统府 | 5 | 1 | 机构 |
| modern_2025 | 16 | 比勒陀利亚联合内阁 | 5 | 1 | 机构 |
| modern_2025 | 17 | 阿布贾联邦总统 | 5 | 1 | 机构 |
| modern_2025 | 18 | 雅加达千岛总统府 | 5 | 1 | 机构 |
| modern_2025 | 19 | 河内中央执政中枢 | 5 | 1 | 机构 |
| modern_2025 | 20 | 伊斯兰堡战略内阁 | 5 | 1 | 机构 |
| modern_2025 | 21 | 墨西哥城国家宫 | 5 | 1 | 机构 |
| modern_2025 | 22 | 玫瑰宫改革内阁 | 5 | 1 | 机构 |
| modern_2025 | 23 | 基辅战时总统府 | 5 | 1 | 机构 |
| modern_2025 | 24 | 华沙总理内阁 | 5 | 1 | 机构 |
