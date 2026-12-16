# 650 · 甲午时间线与近代内阁

## 开局的国家元首、政府首脑和将领

以各剧本开局日为准。名册中的 `Chancellor` 由首相或总理担任，`WarCommander` 代表军事指挥，`Diplomat` 包含可供任用的文官和议员。后两类是引擎岗位分类，人物显示的史实职衔另外记录。能力值用于游戏推演。只核到出生年的记录不强填月日，李经方的年龄标未详。

| 剧本开局 | 纠正的任职及依据 |
|---|---|
| 1914 年 8 月 1 日法国 | 普恩加莱任总统，[维维亚尼当日任总理兼外交部长](https://www.senat.fr/senateur-3eme-republique/viviani_rene0627r3.html)。[克列孟梭是参议员，1917 年才再次组阁](https://www.senat.fr/senateur-3eme-republique/clemenceau_georges1741r3.html)。总统继任队列改为 1920 年先后上任的[德沙内尔](https://www.elysee.fr/paul-deschanel)和[米勒兰](https://www.elysee.fr/alexandre-millerand)。 |
| 1936 年 1 月 1 日法国 | [勒布伦](https://www.elysee.fr/albert-lebrun)任总统，[赖伐尔](https://www.senat.fr/senateur-3eme-republique/laval_pierre1565r3.html)主持内阁。[萨罗](https://www.senat.fr/senateur-3eme-republique/sarraut_albert0265r3.html)和[布鲁姆](https://www.assemblee-nationale.fr/gouv_parl/fiches_personnalites/Blum.asp)在册，供 1 月和 6 月相继改组，开局不占总理席位。 |
| 1939 年 9 月 1 日法国 | 总统仍为勒布伦。[达拉第的任职履历](https://www.assemblee-nationale.fr/gouv_parl/fiches_personnalites/Daladier.asp)列明当日兼任总理及国防与战争部长。 |
| 1936 年及 1939 年波兰 | 两次开局的总统均为[莫希齐茨基](https://ipn.gov.pl/pl/dla-mediow/komunikaty/171422%2C76-lat-temu-zmarl-Ignacy-Moscicki-ostatni-prezydent-II-RP.html)。前期开局为[曾德拉姆-科希恰乌科夫斯基内阁](https://bialystok.pth.net.pl/biografie/zyndram-koscialkowski-marian)，1936 年 5 月 15 日[斯瓦沃伊-斯克瓦德科夫斯基接替](https://ipn.gov.pl/pl/historia-z-ipn/217427%2CFelicjan-Slawoj-Skladkowski.html)，参见[波兰政府公报](https://www.dziennikustaw.gov.pl/M1936115000000.pdf)。[希米格维](https://biogramy.ipn.gov.pl/bio/wszystkie-biogramy/106220%2CEdward-Rydz-Smigly.html)负责军方，1936 年元旦尚未获元帅军衔。1939 年 9 月 30 日[拉奇凯维奇](https://ipn.gov.pl/pl/historia-z-ipn/230835%2CIrena-Siwinska-Polski-prezydent-czasu-wojny-Wladyslaw-Raczkiewicz-18851947.html)出任总统，西科尔斯基列为将领，保留后来担任流亡政府总理的履历。 |
| 1931 年 9 月 18 日日本 | 本庄繁回归关东军指挥岗位。新入册的[若槻礼次郎](https://www.ndl.go.jp/portrait/datas/219)主持内阁，[日本首相官邸的第二次若槻内阁记录](https://www.kantei.go.jp/jp/rekidainaikaku/028.html)列明任期为 4 月 14 日到 12 月 13 日。 |

总统继任的 `earliestYear` 只表示最早可参与的年份。在没有专门交接事件的情况下，不会按现实日期强制废黜当前领袖，也不能仅靠年份字段还原流亡政府的成立条件。旧档保留已经生成的人物。在任人选的实际交接、角色生死校验和界面显示由 Swift 读取层承担。

## 甲午各步的依据与条件

| 时间 | 事实、选择及前提 |
|---|---|
| 1894 年 7 月 25 日开局 | 山县有朋、大山岩以当时身份入册，避免把[第一军成立](https://www.jacar.go.jp/exhibition/glossary/term4/0010-0060-0040.html)及[第二军登陆](https://www.jacar.go.jp/exhibition/jacarbl-fsjwar-j/smart/about/p003.html)提前到七月。另补清方前驻日使臣李经方和日方[外务大臣陆奥宗光](https://ndlsearch.ndl.go.jp/rnavi/kensei/mutsumunemitsu)。 |
| 9 月 15 日及 17 日 | 新增[平壤之战](https://www.jacar.go.jp/english/exhibition/jacarbl-fsjwar-e/smart/main/18940915/index.html)，[左宝贵负责城北防守](https://zx.huaian.gov.cn/col/13970_116131/art/m/17539776/1756454092884ERALIexy.html)。清日须交战、朝鲜仍存在，不预先改写城池归属。两天后[黄海海战](https://www.fmprc.gov.cn/web/ziliao_674904/historytoday_674971/200309/t20030917_9284644.shtml)单独结算，删去“致远舰撞敌成功”的暗示。 |
| 10 月 24 日至次年 2 月 | 原十月事件保留先前的黄海事件键与局势检查，专讲[渡鸭绿江](https://www.jacar.go.jp/english/exhibition/jacarbl-fsjwar-e/smart/main/18941024/index.html)和辽东沿岸。[旅顺攻守](https://www.jacar.go.jp/english/exhibition/jacarbl-fsjwar-e/smart/main/18941121/index.html)落在 11 月 21 日，须仍在交战、且日方已接近前线或占领达到相应比例。海城反攻保留冬季决策，不把延续到春季的行动全部写作一月当日发生。 |
| 1895 年 3 月 20 日及 4 月 17 日 | [春帆楼开议](https://www.jacar.go.jp/english/exhibition/jacarbl-fsjwar-e/smart/main/18950320/index.html)和[马关签约](https://www.fmprc.gov.cn/diaoyudao/chn/flfg/gjty/201510/t20151009_8560614.htm)分开。两件事都要求威海卫事件已发生、清日仍在交战。三月只决定交涉与筹防，四月才决定是否签约。保留原签约前置，避免已经过了三月的旧档被新增步骤卡住。 |
| 1895 年 4 月 23 日至 1896 年 6 月 | [三国干涉还辽](https://www.jacar.go.jp/english/exhibition/jacarbl-fsjwar-e/about/p004.html)及新增[公车上书](https://www.fmprc.gov.cn/ziliao_674904/historytoday_674971/200305/t20030502_9284556.shtml)分别要求已签约并停战。5 月 2 日是举人联名陈情的传统纪日，不断言呈文已获御览。1896 年 6 月 3 日[中俄密约](https://www.yantian.gov.cn/ytdayszxxw/lsjt/content/post_11736754.html)由俄、清交涉，沿用干涉还辽的史实分支。 |
| 1898 年 6 月 11 日及 9 月 21 日 | [明定国是诏与京师大学堂](https://www.pku.edu.cn/detail/902.html)属于清廷内政。沿用旧变法事件键，取消对日本存续的依赖。选择推行新政后才接[戊戌政变](https://www.yantian.gov.cn/ytdayszxxw/lsjt/content/post_11736692.html)，暂缓不会触发。选项结算经费、实业及稳定度，不自动改写君主身份。 |

## 验证范围

- `node --test asset-pipeline/history-cabinets-652.test.mjs` 共 7 项。实际解码正式包，重建缺失的 4 个事件，检查职务、旧键、前后依赖、分支和第二遍生成结果。既有的其他剧本事件保持原样。
- 四个新键为 `jw650_pyongyang_1894`、`jw650_shimonoseki_talks`、`jw650_petition_1895` 和 `jw650_wuxu_coup`。旧版未记录历史选择时，运行时沿用原有兼容策略。资料日期是事件应到日，战局条件不符或玩家未答复时可能延后或不出现。
- 数据包测试不能证明设备实际界面、自动托管结果或历史人物实际占据特定官位。本轮引擎联测从 1936 年法国、波兰开局核对总统、内阁记录和实际官职，在 1 月、5 月和 6 月分别进行换届。甲午用真实地图跳日期，先验证没有占城时后续事件被挡，再设定平壤、旅顺已被日方控制，核对谈判、签约、公车上书、变法和政变，重载保留 10 次决定。暂缓新政的前置检查亦阻断政变。这不代表自动推演会打出同一战局。
