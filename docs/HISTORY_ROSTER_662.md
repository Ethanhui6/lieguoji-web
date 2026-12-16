# 1962 年波兰和土耳其的开局人物与继任

以古巴导弹危机剧本的开局日 1962 年 10 月 16 日为准。原来这两方只有一位执政者，年龄都填成了 44 岁。现在各有两名在任官员和一位有日期门槛的政治继任人选。开局人选沿用原剧本的执政职位，波兰按党内第一书记、土耳其按总理排列。

## 两国任职记录

| 势力与人物 | 开局身份和处理 | 史料 |
| --- | --- | --- |
| 波兰 · 瓦迪斯瓦夫·哥穆尔卡 | 1905 年 2 月 6 日生，57 岁，波兰统一工人党中央第一书记 | [波兰国家记忆研究院名录](https://katalog.bip.ipn.gov.pl/informacje/465) |
| 波兰 · 约瑟夫·西伦凯维兹 | 1911 年 4 月 23 日生，51 岁。1954 年再任部长会议主席，主持政府 | [波兰国家记忆研究院任职记录](https://katalog.bip.ipn.gov.pl/informacje/654) |
| 波兰 · 亚当·拉帕茨基 | 1909 年 12 月 24 日生，当年生日未到，52 岁。1956 年至 1968 年任外交部长 | [波兰外交部历任外长](https://www.gov.pl/web/dyplomacja/adam-rapacki-27-iv-1956-22-xii-1968) |
| 波兰 · 爱德华·盖莱克 | 1913 年 1 月 6 日生，开局时任卡托维兹省委第一书记。中央第一书记继任资格从 **1970 年 12 月 20 日** 开始，2001 年去世 | [国家记忆研究院任职表](https://katalog.bip.ipn.gov.pl/informacje/727) · [波兰历史网纪念文章](https://dzieje.pl/content/10-lat-temu-zmar%C5%82-edward-gierek) |
| 土耳其 · 伊斯梅特·伊纳尼 | 1884 年 9 月 24 日生，78 岁，担任总理。总统杰马勒·古尔塞勒仅在说明中列出，不占内阁职位 | [土耳其国防部人物资料](https://ata.msb.gov.tr/Sayfa/SayfaGoster/mustafa-ismet-inonu) · [土耳其国家档案馆总理史，第 59 页](https://www.devletarsivleri.gov.tr/varliklar/dosyalar/eskisiteden/yayinlar/genel-mudurluk-yayinlar/basbakanlik__tarihi.pdf#page=59) · [美国外交文献人物表](https://history.state.gov/historicaldocuments/frus1961-63v16/persons) |
| 土耳其 · 费里特·梅伦 | 1906 年生，1962 年 6 月 25 日起担任财政部长 | [土耳其财政部历任财长，第 50 页](https://ms.hmb.gov.tr/uploads/sites/18/2023/12/MaliyeBakanligiAlbum_1920_2018.pdf#page=50) |
| 土耳其 · 费里敦·杰马尔·埃尔金 | 1899 年生，1962 年 4 月 1 日起担任外交部长 | [土耳其外交部个人简历](https://www.mfa.gov.tr/sayin-feridun-cemal-erkin_in-ozgecmisi.tr.mfa) · [历任外长表](https://www.mfa.gov.tr/_disisleri-bakanlari-listesi.tr.mfa) |
| 土耳其 · 苏阿特·海里·于尔居普吕 | 1903 年生，伊纳尼辞职后组阁。总理继任资格从 **1965 年 2 月 20 日** 开始，1981 年去世 | [土耳其大国民议会出版物，PDF 第 225 页，印刷页码 224](https://cdn.tbmm.gov.tr/TbmmWeb/Yayinlar/Dosya/dbcfc33f-6123-4311-9c9b-60ebda56c6db.pdf#page=225) · [国家档案馆总理史，第 77 页](https://www.devletarsivleri.gov.tr/varliklar/dosyalar/eskisiteden/yayinlar/genel-mudurluk-yayinlar/basbakanlik__tarihi.pdf#page=77) |

美国外交文献人物表将埃尔金任职起点列为 1963 年 3 月，与土耳其外交部的个人简历和历任外长表不符。这里采用主管部门直接登记的任期。

## 推演边界

- 有出生月日的五人用 `ageEvidence = recorded`。另三人的所引资料只采用出生年，标为 `year`，不填出生月日。按年份算出的年龄可能相差一岁。
- 继任队列保存 `earliestYear`、`earliestMonth`、`earliestDay`。这三项限定候选资格，不会因史实日期到来强制撤掉仍在任的领导人。两名继任者均不添加亲属关系。人物能力沿用已有内阁默认值。
- 仅修改 `cuban_1962` 的第 7、11 号势力。原有 1950 年剧本、同盟、地图和事件包保持原样。两国仍无直接以本国为主方或对象的历史事件，本次没有扩写这部分剧情。

## 复核与重建

在仓库根目录运行。生成脚本读取正式名册和镜像，核对内容包标识、摘要与数量，确认两方原执政者和职务相符后再应用变更。重复运行时字节和时间戳保持原样。如从上一版重建并需要还原本次清单时间，先在 PowerShell 设置 `$env:SOURCE_DATE_EPOCH='1797434943'`。

```powershell
node asset-pipeline/build-history-662.mjs
node --test asset-pipeline/history-roster-662.test.mjs asset-pipeline/content-pack-compiler.test.mjs asset-pipeline/history-roster-652.test.mjs asset-pipeline/history-cabinets-652.test.mjs
node asset-pipeline/audit-history-coverage-652.mjs --json
```

Windows 本地读取两套正式 LGCP，以上 17 项 Node 测试均通过。隔离重建和正式文件逐项比对通过，名册为 1,169,215 字节，应用和核心两个副本相同。两份事件包与改动前逐字节相同。

| 全部 38 个剧本、538 个势力 | 修改前 | 修改后 |
| --- | ---: | ---: |
| 名臣记录 | 1,926 | 1,930 |
| 继任记录 | 553 | 555 |
| 各势力内按姓名去重后合计人数 | 2,867 | 2,873 |
| 没有名臣的势力 | 49 | 47 |
| 没有继任人选的势力 | 88 | 86 |
| 没有出现在事件主方和对象中的势力 | 137 | 137 |
| 上述三项均空的势力 | 21 | 19 |

表中仅统计名册与事件数据。不同剧本下同名人物可分别计数，事件主客统计也不能代替对剧情完整性的审阅。国家名录与名册间原有的 8 条执政者姓名差异仍待逐条核实。

## 图鉴与开局使用同一份人物资料

全量比对 538 方发现，原图鉴用剧本初稿，开局先套用初稿，再由名册写入领袖。8 方姓名不同，127 方头衔不同，156 方武力或行政不同，合并去重后共 182 方。现在展开一份剧本时异步读一次名册，姓名、称谓、武力、行政均取开局的同一条人物记录。没有名册时沿用声明，编号冲突时显示异常，避免替用户挑选其中一条。1936 年与 1939 年的意大利原先只列首相。两局名册中的国王与首相各自有独立记录，现在同时列出。单纯的译名差异不会多列一人。

用 Windows Swift 6.1.2 编译运行 `ScenarioNation662Probe`，逐方核对所有四个字段，538 方与正式开局名册一致。也覆盖撤去单国名册、保留邻国名册、重复索引、负索引及去掉首相记录。这里验证的是图鉴与开局取值一致，没有更改模拟人物和属性。鲜卑、吐蕃诸部等实际代表人选及 1950 年南斯拉夫的职衔仍须另作史料考证，不能从显示一致推断史实正确。
