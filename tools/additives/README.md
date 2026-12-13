# 添加剂 / 配料词典生成

`ZiLv/Data/Additives/additives.json` 由这里的 `build_additives.py` 生成，勿手改。App 里由 `ZiLv/Services/AdditiveDatabase.swift` 加载；
手写的 `AdditiveCatalog`（带说明和地区提示）始终优先，这份数据只补充它没收录的添加剂，并把常见配料归类。

原始文件不进仓库，需要时按下表重新下载（每个文件放进源目录下各自的空文件夹）：

| 路径 | 来源 | 取得日期 | 大小 / SHA-256 |
|---|---|---|---|
| `gb2760/gb2760.pdf` | GB 2760-2024《食品安全国家标准 食品添加剂使用标准》全文。官方查询：https://sppt.cfsa.net.cn:8086/db ；本次下载的副本：https://file.jgvogel.cn/134/upload/resources/file/595476.pdf | 2026-12-13 | 2603320 B，`16510a1bb9123d7b9a8657823450a2656701297690f905a1384a80d9489f3083` |
| `uk/uk.html` | 英国 FSA “Approved additives and E numbers”：https://www.gov.uk/government/publications/approved-additives-and-e-numbers/approved-additives-and-e-numbers （Open Government Licence v3.0） | 2026-12-13 | 153306 B，`4a51f953807220a75d8b3f5cd14ef62847c68a292ec9a14fe9aab217c8bb1799` |
| `fda-FoodSubstances-xls/data.xls` | FDA Substances Added to Food（原 EAFUS），页面 https://www.hfpappexternal.fda.gov/scripts/fdcc/index.cfm?set=FoodSubstances ，下载 `cfc/XMLService.cfm?method=downloadxls&set=FoodSubstances`（美国政府作品，公有领域；文件内注明 2026-09-08 更新） | 2026-12-13 | 1456113 B，`2bfa8850cbb5f72d5f5efa36110fe309421911656148f0a0ee4b12cc5506d014` |
| `fda-color-xls/data.xls` | FDA Color Additive Status List，`…?method=downloadxls&set=ColorAdditives`（公有领域；2026-08-14 更新） | 2026-12-13 | 319016 B，`b99e3a006eda1409955c724633fa696c520580c4b1ae2716d85ea5463a3d147e` |
| `fda-GRASNotices-xls/data.xls` | FDA GRAS Notices，`…?method=downloadxls&set=GRASNotices`（公有领域；2026-12-04 更新） | 2026-12-13 | 776016 B，`0bb7e86483eb58d28dc82df9a79d2f6674846302fac91419309b55c2e458b30d` |

没取到 / 没用的：Codex CXG 36（INS 类别名，fao.org 返回网页而不是 PDF）；欧盟委员会食品添加剂数据库（动态网页）。
欧盟状态因此按英国名单加上其中写明的北爱尔兰（适用欧盟法规）差异：E171 二氧化钛欧盟禁用、E960d 只在欧盟许可。

```bash
# 需要 poppler 的 pdftotext（-raw 模式读 PDF）；只用 python3 标准库。脚本目录与源文件目录分开，带 -I 运行
python3 -I build_additives.py <源文件目录> ../../ZiLv/Data/Additives/additives.json
```

## 合并规则

1. **GB 2760 表 A.1**（287 条）：中文名、“又名 / 简称”别名、CNS / INS 编号、功能栏。名称以附录 F 索引核对；
   “包括 A，B” 与 INS 编号一一对应时拆成单独条目（苯甲酸 210 / 苯甲酸钠 211）。中国状态 = 许可。
2. **GB 2760 附录 C** 加工助剂、酶制剂（与 A.1 同名的并入）；**附录 B** 食品用香料（只收中文名，类别“香精香料”）。
3. **英国 FSA E 编号**：按编号（含上一级编号，E160b(i) 并入 GB 的 160b）合并；GB 无编号的按英文名（去掉空格、英式拼写换成美式）合并；
   都对不上的新建条目（只有英文名）。欧盟状态：编号在名单里 = 许可，有编号但不在名单里 = 未列入；没有编号的不下结论。
   英国 / FDA 独有、有编号但不在 GB 2760 的，中国状态 = 未列入。
4. **FDA**：色素先按 EEC 编号、再按名称对上 Color Additive Status List（列入且用于食品 = 许可，Delisted = 禁用）；
   其他按英文名对上 Substances Added to Food（21 CFR 172/173/180/181/182/184 或 FEMA/GRAS 出版物 = 许可，189 = 禁用），
   再按名称对上 GRAS 通知（FDA has no questions = 许可）。对不上 = 未知（FDA 名单本身不完整）。
   FDA 名单里有直接添加法规、用途是添加剂（不是香料、营养素）而前面都没对上的，新建只有英文名的条目，只按全名匹配。
5. **常见配料**（`ingredients.tsv`，本项目手写）：糖和糖浆、油脂（含氢化油、棕榈油、起酥油、代可可脂）、淀粉和谷物粉、
   分离 / 浓缩蛋白、乳制品、香辛料、营养强化剂（GB 14880 常见化合物形式）、新食品原料（低聚果糖、菊粉、阿洛酮糖……）等。
6. `EXTRA_ALIASES`：配料表常见、但上述来源没给出的写法（tripotassium phosphate、硅铝酸钠……），只用于匹配。

键：有编号用 `ins:<首个编号>`，否则 `cn:<中文名>` / `en:<英文名>`；同名重复加 `#2`。状态字段 `st` 三个字符依次是中国 / 欧盟 / 美国：
`p` 许可、`n` 未列入许可清单、`x` 已禁用或撤销、`u` 未知。只保存名称、编号、功能类别、许可状态和 CFR 条款号，不复制说明文字。

本次生成（2026-12-13）：添加剂 829 条（GB 2760 表 A.1 338、只在英国 / 欧盟名单 119、只在 FDA 名单 372）、加工助剂 56、酶制剂 57、
香料 1667、常见配料名称 2537；文件 239811 字节。
各地状态（添加剂 + 加工助剂 + 酶制剂 942 条）：中国 许可 451 / 未列入 119 / 未知 372；欧盟 许可 356 / 未列入 26 / 禁用 1 / 未知 559；
美国 许可 658 / 未许可 5 / 禁用 4 / 未知 275。
