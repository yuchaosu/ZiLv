# 紫律 微量营养素表 — 生成报告

## 概要

- 键总数：**263**（FoodDatabase 中 181 个 FoodItem 的全部状态，顺序与 FoodDatabase 一致）
- 单一 USDA 条目匹配：177；加权配方（复合/菜肴/清炒等）：86
- 来源：USDA+CFCT（source=3）149 个；仅 USDA（source=1）114 个；仅 CFCT（source=2）0 个（糖、饱和脂肪、维 D、B12、叶酸 CFCT 不提供，始终取 USDA）
- 其中整键直接匹配 CFCT 条目：89；按配方成分配对 CFCT：60
- 营养素顺序（16 项）：膳食纤维 g、总糖 g、饱和脂肪 g、胆固醇 mg、钠 mg、钾 mg、钙 mg、铁 mg、镁 mg、锌 mg、维生素A µg RAE、维生素C mg、维生素D µg、维生素E mg（α-生育酚）、维生素B12 µg、叶酸 µg DFE（USDA nutrient id 1079/2000/1258/1253/1093/1092/1087/1089/1090/1095/1106/1162/1114/1109/1178/1190，已在 nutrient.csv 核对）

## 方法

- USDA：SR Legacy 2018-04 CSV。每键 = Σ 权重 × 成分值（权重为成品可食部质量分数，和为 1.0）。
- CFCT：《中国食物成分表标准版（第6版）》fixed_en 版 `food_composition_full.csv`，每 100 g 可食部。仅在**状态一致**时配对（生↔生、蒸米饭↔米饭（蒸）、煮鸡蛋↔鸡蛋（煮）等）；多数熟肉、水煮蔬菜在 CFCT 中无对应熟态条目，故只用 USDA。
  - 配对方式两种：整键配对（一个 CFCT 条目覆盖整个键，如 馒头↔馒头（代表值））；或成分级配对（配方中的生鸡蛋、面粉、猪肉、葱姜蒜、大豆油等各自配 CFCT 条目，盐/酱油/糖等 CFCT 无条目的成分仍用 USDA）。
- 逐营养素取值：纤维、胆固醇、钠、钾、钙、铁、镁、锌、维 A、维 C、维 E 优先取 CFCT（Tr=0，—/空=缺失→用 USDA）；其余取 USDA。维生素 E 取 CFCT 的 **vitaminE1（α-生育酚）** 列而不是总生育酚，以与 USDA/表头单位一致。
- 交叉校验：同一成分 CFCT 与 USDA 相差 >5 倍且两者都高于下限时保留 USDA 并在下方列出。下限：纤维 0.5 g，胆固醇 5 mg，钠/钾/钙 20 mg，镁 10 mg，铁/锌 0.5 mg，维 A 10 µg，维 C 2 mg，维 E 0.5 mg（1 mg 下限会把面粉/白菜里 2 vs 14 mg 这类无意义的钠差异也算进来，故略提高）。
- 数值保留 3 位有效数字，无指数写法。

## 交叉校验冲突（>5×，已保留 USDA 值）

| 键 | 营养素 | CFCT | USDA | CFCT 条目 | 判断 |
|---|---|---|---|---|---|
| 小米\|生米 | fiber g | 1.6 | 8.5 | 015101 小米 | CFCT 6 版谷物纤维多为不溶性/旧方法，不像 OCR 错 |
| 红薯\|生 | vitamin A ug RAE | 63.0 | 709.0 | 021205 甘薯（红心）［山芋、红薯］ | 品种差异（中国红心薯 vs 美国橙心薯），也可能偏低；保留 USDA 偏高 |
| 腐竹\| | fiber g | 1.0 | 7.2 | 031507 腐竹 | USDA 用冻豆腐代腐竹，差异来自代用品 |
| 奶酪\| | cholesterol mg | 11.0 | 99.0 | 104001 奶酪［干酪］ | 疑似 OCR 错（奶酪胆固醇通常 ~100 mg） |
| 南瓜\|生 | vitamin A ug RAE | 74.0 | 426.0 | 043213 南瓜（鲜）［倭瓜，番瓜］ | 品种差异（中国南瓜 vs 美国 pumpkin） |
| 海带\|生 | potassium mg | 246.0 | 35.6 | 052002 海带（鲜）［江白菜］ | USDA 侧为 kelp 40%+水 的稀释值，差异来自代用；CFCT 可能更准 |
| 鱼香肉丝\| | iron mg | 5.5 | 0.56 | 051014 木耳（水发）［黑木耳，云耳］ | 水发黑木耳铁本就高，USDA Jew's ear 低；更像真实差异 |
| 杏仁\| | potassium mg | 106.0 | 733.0 | 071014 杏仁 | 疑似 OCR 错（杏仁钾通常 ~700 mg） |

## 能量核对（与 App per100 kcal 相差 >25% 且 >10 kcal）

| 键 | App kcal | 来源 | 计算 kcal | 说明 |
|---|---|---|---|---|
| 红薯\|生 | 86 | CFCT | 61 | CFCT 红心甘薯含水高（61 kcal）；App 值来自 USDA，状态一致，保留 |
| 山药\|蒸 | 62 | USDA | 82 | USDA 只有夏威夷山药，淀粉偏高；保留 |
| 排骨\|熟（去骨计） | 300 | USDA | 397 | USDA 只有 braised spareribs（脂肪更高）；状态一致，保留 |
| 三文鱼\|生 | 208 | CFCT | 139 | CFCT 为野生鲑（低脂），App 为养殖；状态一致，保留 |
| 金枪鱼罐头\| | 116 | USDA | 86 | USDA 加盐水浸罐头（含盐款）86 kcal，App 值偏高；状态一致，保留 |
| 茄子\|水煮 | 22 | USDA | 35 | USDA 水煮茄子 35 kcal；绝对差小 |
| 蘑菇\|水煮 | 23 | USDA | 34 | 白蘑菇/香菇熟态；绝对差小 |
| 豆芽\|生 | 18 | USDA | 30 | USDA 绿豆芽 30 kcal vs 中国表 18；品种/测定差异 |
| 莲藕\|生 | 47 | USDA | 74 | USDA 74 vs 中国表 47；品种差异 |
| 莲藕\|水煮 | 45 | USDA | 66 | 同上 |
| 生姜\| | 46 | USDA | 80 | USDA 80 vs 中国表 46；品种/含水差异 |
| 葡萄\| | 44 | USDA | 69 | 美国鲜食葡萄含糖更高 |
| 火龙果\| | 55 | USDA | 41 | USDA 无火龙果，仙人掌果代用（CFCT 已整键覆盖主要矿物/维生素） |
| 蚝油\| | 114 | USDA | 51 | 美国蚝油较稀；中式蚝油含糖/淀粉更多。钠可能偏低 |

其余键 USDA 计算能量均在 App 值 ±25%（或 ±10 kcal）以内；CFCT 侧（整键或成分加权）亦然。

## USDA 缺失营养素

下列 USDA 条目缺失的营养素：若该成分配有 CFCT 且该营养素属 CFCT 优先项，则实际取 CFCT；否则按 0 计。多数为真实接近 0 的项（肉类的糖、植物的维 D、香菇胆固醇/B12）。已用替代条目补齐的见 mapping.json 的 `nutrient_subs`（虾 → mixed species、猪肉末/里脊/五花维 D/E → 猪肉 composite/里脊瘦肉、熟鲤鱼维 D/E → 生鲤鱼、金枪鱼、松饼/华夫饼纤维 → 速冻款、短粒米饭 → 长粒米饭、柚子叶酸 → 西柚、毛豆糖/维 E → edamame、熟白菜 → 生白菜、冻豆腐维 E → 硬豆腐等）。

| USDA 条目 | 缺失→0 | 涉及键 |
|---|---|---|
| 173664 Alcoholic beverage, distilled, all (gin, rum, vodka, whiskey) 100 proof | sugars g, vitamin A ug RAE, vitamin D ug, vitamin E mg (alpha-tocopherol) | 白酒\| |
| 169211 Bamboo shoots, cooked, boiled, drained, without salt | sugars g, vitamin E mg (alpha-tocopherol) | 鱼香肉丝\| |
| 169442 Beef, shank crosscuts, separable lean only, trimmed to 1/4" fat, choice, cooked, simmered | sugars g | 牛肉拉面\| |
| 172386 Chicken, broilers or fryers, thigh, meat and skin, cooked, fried, batter | sugars g, vitamin D ug, vitamin E mg (alpha-tocopherol) | 鸡腿\|炸 |
| 173628 Chicken, broilers or fryers, wing, meat and skin, cooked, fried, batter | sugars g, vitamin D ug, vitamin E mg (alpha-tocopherol) | 鸡翅\|炸 |
| 170273 Chocolate, dark, 70-85% cacao solids | folate ug DFE, vitamin C mg, vitamin D ug | 黑巧克力\| |
| 172751 Croutons, plain | sugars g, vitamin D ug, vitamin E mg (alpha-tocopherol) | 凯撒沙拉\| |
| 175063 English muffins, plain, enriched, without calcium propionate(includes sourdough) | sugars g, vitamin D ug, vitamin E mg (alpha-tocopherol) | 英式松饼\| |
| 174185 Fish, carp, cooked, dry heat | sugars g | 水煮鱼\|, 鱼肉\|清蒸, 鱼肉\|煎/炸 |
| 174614 Frankfurter, beef, heated | vitamin C mg | 热狗\| |
| 169237 Jew's ear, (pepeao), raw | fiber g, saturated fat g, sugars g, vitamin E mg (alpha-tocopherol) | 鱼香肉丝\| |
| 174373 Lamb, leg, whole (shank and sirloin), separable lean and fat, trimmed to 1/8" fat, choice, cooked, roasted | sugars g, vitamin D ug | 烤串\| |
| 174313 Lamb, leg, whole (shank and sirloin), separable lean only, trimmed to 1/4" fat, choice, raw | sugars g, vitamin D ug | 羊肉\|生 |
| 169250 Lotus root, raw | sugars g, vitamin E mg (alpha-tocopherol) | 莲藕\|生 |
| 174587 Luncheon sausage, pork and beef | sugars g, vitamin D ug, vitamin E mg (alpha-tocopherol) | 火腿肠\| |
| 169770 Macaroni and cheese, box mix with cheese sauce, prepared | folate ug DFE, vitamin C mg, vitamin D ug | 芝士通心粉\| |
| 169702 Millet, raw | sugars g | 小米\|生米 |
| 168433 Mountain yam, hawaii, cooked, steamed, without salt | sugars g | 山药\|蒸 |
| 168432 Mountain yam, hawaii, raw | vitamin A ug RAE | 山药\|生 |
| 169382 Mushrooms, enoki, raw | vitamin A ug RAE | 麻辣烫\| |
| 169242 Mushrooms, shiitake, raw | cholesterol mg, saturated fat g, vitamin A ug RAE, vitamin B12 ug, vitamin C mg, vitamin E mg (alpha-tocopherol) | 菜包子\|, 蘑菇\|生, 黄焖鸡米饭\| |
| 175009 Pancakes, plain, prepared from recipe | vitamin D ug | 美式松饼\| |
| 167750 Prickly pears, raw | sugars g, vitamin D ug, vitamin E mg (alpha-tocopherol) | 火龙果\| |
| 167754 Pummelo, raw | vitamin D ug | 柚子\| |
| 168874 Quinoa, uncooked | sugars g, vitamin C mg | 藜麦\|生 |
| 168883 Rice, white, glutinous, unenriched, uncooked | sugars g, vitamin E mg (alpha-tocopherol) | 粽子\| |
| 172450 Tofu, dried-frozen (koyadofu) | sugars g | 腐竹\| |
| 175039 Waffles, plain, prepared from recipe | vitamin D ug | 华夫饼\| |
| 172802 Wonton wrappers (includes egg roll wrappers) | sugars g, vitamin D ug, vitamin E mg (alpha-tocopherol) | 馄饨\| |

值得注意的真实缺口：炸鸡腿/炸鸡翅（batter）维 D、维 E 无数据；巧克力/芝士通心粉叶酸无数据；仙人掌果（火龙果代）维 E 无数据（火龙果其余由 CFCT 覆盖）。

## 复合配方（权重 = 成品质量分数）

所有比例为典型家常/餐馆做法的估计值。炒菜类按 0.8–1.2 g 盐/100 g 成品（含酱油）设定钠。

- **小米|煮粥** — 熟小米 39% + 水（稀释到粥的能量）  
  USDA：0.39 × Millet, cooked；0.61 × Beverages, water, tap, drinking  
  CFCT：[015103 小米粥 整键]
- **大米粥|熟** — 米饭 35.5% + 水  
  USDA：0.355 × Rice, white, long-grain, regular, unenriched, cooked without salt；0.645 × Beverages, water, tap, drinking  
  CFCT：[012404 粳米粥 整键]
- **面条|煮熟** — USDA 无中式挂面，用未强化意面（熟，加盐）70% + 水，使能量接近煮挂面  
  USDA：0.7 × Pasta, cooked, unenriched, with added salt；0.3 × Beverages, water, tap, drinking  
  CFCT：[011317 面条（富强粉，煮） 整键]
- **面条|干面** — USDA 未强化干意面 + 盐 0.4%（挂面含盐）  
  USDA：0.996 × Pasta, dry, unenriched；0.004 × Salt, table  
  CFCT：[011302 挂面（标准粉） 整键]
- **馒头|蒸** — 面粉 61% + 盐/碱 0.4% + 水（发酵蒸制）  
  USDA：0.61 × Wheat flour, white, all-purpose, unenriched；0.004 × Salt, table；0.386 × Beverages, water, tap, drinking  
  CFCT：[011404x 馒头（代表值） 整键]
- **花卷|** — 面粉 57% + 油 0.5% + 葱 1% + 盐 0.3% + 水  
  USDA：0.57 × Wheat flour, white, all-purpose, unenriched；0.005 × Oil, soybean, salad or cooking；0.01 × Onions, spring or scallions (includes tops and bulb), raw；0.003 × Salt, table；0.412 × Beverages, water, tap, drinking  
  CFCT：[011401 花卷 整键]
- **肉包子|** — 皮（面粉 37% + 水）+ 馅（肥瘦猪肉末 28%、白菜 8%、葱姜、酱油 1.5%、盐 0.6%、油 1.5%）  
  USDA：0.37 × Wheat flour, white, all-purpose, unenriched；0.28 × Pork, fresh, ground, raw；0.08 × Cabbage, chinese (pe-tsai), raw；0.015 × Soy sauce made from soy and wheat (shoyu)；0.006 × Salt, table；0.015 × Oil, soybean, salad or cooking；0.006 × Ginger root, raw；0.01 × Onions, spring or scallions (includes tops and bulb), raw；0.218 × Beverages, water, tap, drinking  
  CFCT：[011201x 小麦粉（代表值） ← 成分0]；[081101x 猪肉（代表值，fat30g） ← 成分1]；[045101x 大白菜（代表值） ← 成分2]；[192004 豆油 ← 成分5]；[047301 姜（鲜）［黄姜］ ← 成分6]；[044205 葱（小葱，鲜） ← 成分7]
- **菜包子|** — 面粉 40% + 青菜 25% + 香菇 5% + 油 4% + 盐 0.6% + 水  
  USDA：0.4 × Wheat flour, white, all-purpose, unenriched；0.25 × Cabbage, chinese (pak-choi), raw；0.05 × Mushrooms, shiitake, raw；0.035 × Oil, soybean, salad or cooking；0.005 × Oil, sesame, salad or cooking；0.006 × Salt, table；0.254 × Beverages, water, tap, drinking  
  CFCT：[011201x 小麦粉（代表值） ← 成分0]；[045120 小白菜［青菜］ ← 成分1]；[051019 香菇（鲜）［香蕈，冬菇］ ← 成分2]；[192004 豆油 ← 成分3]；[192017 芝麻油［香油］ ← 成分4]
- **牛肉拉面|** — 按整碗（面+汤）：熟面 45%（未强化意面代）+ 炖牛腱 5% + 辣油 1.5% + 葱 1% + 盐 0.8% + 汤水  
  USDA：0.45 × Pasta, cooked, unenriched, without added salt；0.05 × Beef, shank crosscuts, separable lean only, trimmed to 1/4" fat, choice, cooked, simmered；0.015 × Oil, soybean, salad or cooking；0.01 × Onions, spring or scallions (includes tops and bulb), raw；0.008 × Salt, table；0.467 × Beverages, water, tap, drinking  
  CFCT：[192004 豆油 ← 成分2]；[044205 葱（小葱，鲜） ← 成分3]
- **饺子|水煮** — 猪肉白菜馅：面粉 33% + 肥瘦猪肉末 36% + 白菜 7% + 油 2% + 酱油 1.5% + 盐 0.5% + 葱姜 + 水  
  USDA：0.33 × Wheat flour, white, all-purpose, unenriched；0.36 × Pork, fresh, ground, raw；0.07 × Cabbage, chinese (pe-tsai), raw；0.02 × Oil, soybean, salad or cooking；0.015 × Soy sauce made from soy and wheat (shoyu)；0.005 × Salt, table；0.01 × Onions, spring or scallions (includes tops and bulb), raw；0.005 × Ginger root, raw；0.185 × Beverages, water, tap, drinking  
  CFCT：[011201x 小麦粉（代表值） ← 成分0]；[081101x 猪肉（代表值，fat30g） ← 成分1]；[045101x 大白菜（代表值） ← 成分2]；[192004 豆油 ← 成分3]；[044205 葱（小葱，鲜） ← 成分6]；[047301 姜（鲜）［黄姜］ ← 成分7]
- **饺子|煎** — 同水煮饺子配方，含水较少 + 煎油 4%（共 6% 油）  
  USDA：0.36 × Wheat flour, white, all-purpose, unenriched；0.38 × Pork, fresh, ground, raw；0.07 × Cabbage, chinese (pe-tsai), raw；0.06 × Oil, soybean, salad or cooking；0.015 × Soy sauce made from soy and wheat (shoyu)；0.005 × Salt, table；0.01 × Onions, spring or scallions (includes tops and bulb), raw；0.005 × Ginger root, raw；0.095 × Beverages, water, tap, drinking  
  CFCT：[011201x 小麦粉（代表值） ← 成分0]；[081101x 猪肉（代表值，fat30g） ← 成分1]；[045101x 大白菜（代表值） ← 成分2]；[192004 豆油 ← 成分3]；[044205 葱（小葱，鲜） ← 成分6]；[047301 姜（鲜）［黄姜］ ← 成分7]
- **馄饨|** — 馄饨皮 45% + 猪肉末 20% + 紫菜/葱 + 酱油 1% + 盐 0.5% + 少量汤  
  USDA：0.45 × Wonton wrappers (includes egg roll wrappers)；0.2 × Pork, fresh, ground, raw；0.005 × Oil, soybean, salad or cooking；0.01 × Soy sauce made from soy and wheat (shoyu)；0.005 × Salt, table；0.005 × Seaweed, laver, raw；0.01 × Onions, spring or scallions (includes tops and bulb), raw；0.315 × Beverages, water, tap, drinking  
  CFCT：[081101x 猪肉（代表值，fat30g） ← 成分1]；[192004 豆油 ← 成分2]；[044205 葱（小葱，鲜） ← 成分6]
- **油条|** — 面粉 62% + 吸油 17% + 盐 1.2% + 水  
  USDA：0.62 × Wheat flour, white, all-purpose, unenriched；0.17 × Oil, soybean, salad or cooking；0.012 × Salt, table；0.198 × Beverages, water, tap, drinking  
  CFCT：[011409 油条 整键]
- **煎饼果子|** — 面糊+薄脆（面粉 38%）+ 煎蛋 15% + 油 7% + 甜面酱 3%（海鲜酱代）+ 葱 2% + 水  
  USDA：0.38 × Wheat flour, white, all-purpose, unenriched；0.15 × Egg, whole, cooked, fried；0.07 × Oil, soybean, salad or cooking；0.03 × Sauce, hoisin, ready-to-serve；0.02 × Onions, spring or scallions (includes tops and bulb), raw；0.003 × Salt, table；0.347 × Beverages, water, tap, drinking  
  CFCT：[011201x 小麦粉（代表值） ← 成分0]；[192004 豆油 ← 成分2]；[044205 葱（小葱，鲜） ← 成分4]
- **土豆|炒（含油）** — 熟土豆 93.6% + 油 5.5% + 盐 0.9%  
  USDA：0.936 × Potatoes, boiled, cooked without skin, flesh, without salt；0.055 × Oil, soybean, salad or cooking；0.009 × Salt, table  
  CFCT：[192004 豆油 ← 成分1]
- **蛋炒饭|** — 米饭 75% + 鸡蛋 14% + 油 6.5% + 葱 2% + 酱油 0.5% + 盐 0.6% + 豌豆胡萝卜（余量）  
  USDA：0.75 × Rice, white, long-grain, regular, unenriched, cooked without salt；0.14 × Egg, whole, raw, fresh；0.065 × Oil, soybean, salad or cooking；0.02 × Onions, spring or scallions (includes tops and bulb), raw；0.005 × Soy sauce made from soy and wheat (shoyu)；0.006 × Salt, table；0.014 × Peas and carrots, frozen, cooked, boiled, drained, without salt  
  CFCT：[012401x 米饭（蒸，代表值） ← 成分0]；[111101x 鸡蛋（代表值） ← 成分1]；[192004 豆油 ← 成分2]；[044205 葱（小葱，鲜） ← 成分3]
- **炒面|** — 熟面 62%（意面代）+ 油 6% + 白菜 12% + 熟里脊 6% + 豆芽 6% + 酱油 2% + 盐 0.4%  
  USDA：0.62 × Pasta, cooked, unenriched, without added salt；0.06 × Oil, soybean, salad or cooking；0.12 × Cabbage, chinese (pe-tsai), raw；0.06 × Pork, fresh, loin, tenderloin, separable lean and fat, cooked, broiled；0.06 × Mung beans, mature seeds, sprouted, cooked, boiled, drained, without salt；0.02 × Soy sauce made from soy and wheat (shoyu)；0.004 × Salt, table；0.056 × Beverages, water, tap, drinking  
  CFCT：[192004 豆油 ← 成分1]；[045101x 大白菜（代表值） ← 成分2]
- **粽子|** — 生糯米 48% + 五花肉 4% + 酱油 1% + 盐 0.3% + 水（蒸煮吸水）  
  USDA：0.48 × Rice, white, glutinous, unenriched, uncooked；0.04 × Pork, fresh, belly, raw；0.01 × Soy sauce made from soy and wheat (shoyu)；0.003 × Salt, table；0.467 × Beverages, water, tap, drinking  
  CFCT：[012301 糯米［江米］ ← 成分0]；[081105 猪肉（肋条肉） ← 成分1]
- **肠粉|** — 米浆皮（熟米粉代）75% + 蛋 5% + 肉 4% + 油 1.5% + 甜酱油（酱油 4% + 糖 1%）  
  USDA：0.75 × Rice noodles, cooked；0.05 × Egg, whole, raw, fresh；0.04 × Pork, fresh, loin, tenderloin, separable lean and fat, cooked, broiled；0.015 × Oil, soybean, salad or cooking；0.04 × Soy sauce made from soy and wheat (shoyu)；0.01 × Sugars, granulated；0.02 × Lettuce, green leaf, raw；0.075 × Beverages, water, tap, drinking  
  CFCT：[111101x 鸡蛋（代表值） ← 成分1]；[192004 豆油 ← 成分3]；[045333 生菜［叶用莴苣］ ← 成分6]
- **鸡蛋|炒（含油）** — 生蛋 92.5% + 油 6.5% + 盐 0.5% + 葱  
  USDA：0.925 × Egg, whole, raw, fresh；0.065 × Oil, soybean, salad or cooking；0.005 × Salt, table；0.005 × Onions, spring or scallions (includes tops and bulb), raw  
  CFCT：[111101x 鸡蛋（代表值） ← 成分0]；[192004 豆油 ← 成分1]；[044205 葱（小葱，鲜） ← 成分3]
- **鸡蛋|蒸蛋羹** — 鸡蛋 43% + 水 + 酱油 1% + 香油 0.5% + 盐 0.2%  
  USDA：0.43 × Egg, whole, raw, fresh；0.01 × Soy sauce made from soy and wheat (shoyu)；0.005 × Oil, sesame, salad or cooking；0.002 × Salt, table；0.553 × Beverages, water, tap, drinking  
  CFCT：[111101x 鸡蛋（代表值） ← 成分0]；[192017 芝麻油［香油］ ← 成分2]
- **鸡蛋|茶叶蛋/卤蛋** — 煮蛋 98% + 卤汁渗入（酱油 1.5% + 盐 0.5%）  
  USDA：0.98 × Egg, whole, cooked, hard-boiled；0.015 × Soy sauce made from soy and wheat (shoyu)；0.005 × Salt, table  
  CFCT：[111204 鸡蛋（煮） ← 成分0]
- **鸡胸肉|煎（含油）** — 烤鸡胸 96.1% + 油 3.5% + 盐 0.4%  
  USDA：0.961 × Chicken, broilers or fryers, breast, meat only, cooked, roasted；0.035 × Oil, soybean, salad or cooking；0.004 × Salt, table  
  CFCT：[192004 豆油 ← 成分1]
- **鸭肉|带皮·生** — USDA 整鸭带皮过肥（404 kcal）：带皮 40% + 去皮 60% 拟合鸭腿  
  USDA：0.4 × Duck, domesticated, meat and skin, raw；0.6 × Duck, domesticated, meat only, raw  
  CFCT：[092101x 鸭（代表值） 整键]
- **猪肉（肥瘦）|生** — USDA 肉末 50% + 五花 50%，拟合中国肥瘦猪肉  
  USDA：0.5 × Pork, fresh, ground, raw；0.5 × Pork, fresh, belly, raw  
  CFCT：[081101x 猪肉（代表值，fat30g） 整键]
- **火腿肠|** — 中式淀粉型火腿肠：猪牛肉肠 65% + 淀粉 13% + 水  
  USDA：0.65 × Luncheon sausage, pork and beef；0.13 × Cornstarch；0.22 × Beverages, water, tap, drinking  
  CFCT：[081409 火腿肠 整键]
- **鱼肉|生** — 鲤鱼 50% + 罗非鱼 50%（CFCT：草鱼 + 罗非鱼）  
  USDA：0.5 × Fish, carp, raw；0.5 × Fish, tilapia, raw  
  CFCT：[121102 草鱼 ← 成分0]；[121112 罗非鱼 ← 成分1]
- **鱼肉|清蒸** — 熟鱼（鲤 40% + 罗非 57%）+ 蒸鱼豉油 1.5% + 葱  
  USDA：0.4 × Fish, carp, cooked, dry heat；0.57 × Fish, tilapia, cooked, dry heat；0.015 × Soy sauce made from soy and wheat (shoyu)；0.015 × Onions, spring or scallions (includes tops and bulb), raw  
  CFCT：[044205 葱（小葱，鲜） ← 成分3]
- **鱼肉|煎/炸** — 熟鱼 85% + 吸油 7% + 面粉挂糊 4% + 盐 0.6%  
  USDA：0.35 × Fish, carp, cooked, dry heat；0.5 × Fish, tilapia, cooked, dry heat；0.07 × Oil, soybean, salad or cooking；0.04 × Wheat flour, white, all-purpose, unenriched；0.006 × Salt, table；0.034 × Beverages, water, tap, drinking  
  CFCT：[192004 豆油 ← 成分2]；[011201x 小麦粉（代表值） ← 成分3]
- **豆腐|煎（含油）** — 北豆腐 88% + 油 10% + 盐 0.5% + 酱油 1.5%  
  USDA：0.88 × Tofu, extra firm, prepared with nigari；0.1 × Oil, soybean, salad or cooking；0.005 × Salt, table；0.015 × Soy sauce made from soy and wheat (shoyu)  
  CFCT：[031306 豆腐（北豆腐） ← 成分0]；[192004 豆油 ← 成分1]
- **豆浆|** — 黄豆 7% + 水（约 1:13）  
  USDA：0.07 × Soybeans, mature seeds, raw；0.93 × Beverages, water, tap, drinking  
  CFCT：[031405 豆浆 整键]
- **酸奶|** — 原味全脂酸奶 93% + 糖 6%  
  USDA：0.93 × Yogurt, plain, whole milk；0.06 × Sugars, granulated；0.01 × Beverages, water, tap, drinking  
  CFCT：[103001x 酸奶（代表值，全脂） 整键]
- **西兰花|清炒（含油）** — 家常清炒：熟蔬菜 94.1% + 大豆油 5% + 盐 0.9%  
  USDA：0.941 × Broccoli, cooked, boiled, drained, without salt；0.05 × Oil, soybean, salad or cooking；0.009 × Salt, table  
  CFCT：[192004 豆油 ← 成分1]
- **菠菜|清炒（含油）** — 家常清炒：熟蔬菜 94.1% + 大豆油 5% + 盐 0.9%  
  USDA：0.941 × Spinach, cooked, boiled, drained, without salt；0.05 × Oil, soybean, salad or cooking；0.009 × Salt, table  
  CFCT：[192004 豆油 ← 成分1]
- **生菜|清炒（含油）** — 家常清炒：熟蔬菜 94.1% + 大豆油 5% + 盐 0.9%（无水煮条目，用生）  
  USDA：0.941 × Lettuce, green leaf, raw；0.05 × Oil, soybean, salad or cooking；0.009 × Salt, table  
  CFCT：[192004 豆油 ← 成分1]
- **白菜|清炒（含油）** — 家常清炒：熟蔬菜 94.1% + 大豆油 5% + 盐 0.9%  
  USDA：0.941 × Cabbage, chinese (pe-tsai), cooked, boiled, drained, without salt；0.05 × Oil, soybean, salad or cooking；0.009 × Salt, table  
  CFCT：[192004 豆油 ← 成分1]
- **青菜|清炒（含油）** — 家常清炒：熟蔬菜 94.1% + 大豆油 5% + 盐 0.9%  
  USDA：0.941 × Cabbage, chinese (pak-choi), cooked, boiled, drained, without salt；0.05 × Oil, soybean, salad or cooking；0.009 × Salt, table  
  CFCT：[192004 豆油 ← 成分1]
- **黄瓜|清炒（含油）** — 家常清炒：熟蔬菜 94.1% + 大豆油 5% + 盐 0.9%（无水煮条目，用生）  
  USDA：0.941 × Cucumber, with peel, raw；0.05 × Oil, soybean, salad or cooking；0.009 × Salt, table  
  CFCT：[192004 豆油 ← 成分1]
- **番茄|清炒（含油）** — 家常清炒：熟蔬菜 94.1% + 大豆油 5% + 盐 0.9%  
  USDA：0.941 × Tomatoes, red, ripe, cooked；0.05 × Oil, soybean, salad or cooking；0.009 × Salt, table  
  CFCT：[192004 豆油 ← 成分1]
- **胡萝卜|清炒（含油）** — 家常清炒：熟蔬菜 94.1% + 大豆油 5% + 盐 0.9%  
  USDA：0.941 × Carrots, cooked, boiled, drained, without salt；0.05 × Oil, soybean, salad or cooking；0.009 × Salt, table  
  CFCT：[192004 豆油 ← 成分1]
- **青椒|清炒（含油）** — 家常清炒：熟蔬菜 94.1% + 大豆油 5% + 盐 0.9%  
  USDA：0.941 × Peppers, sweet, green, cooked, boiled, drained, without salt；0.05 × Oil, soybean, salad or cooking；0.009 × Salt, table  
  CFCT：[192004 豆油 ← 成分1]
- **茄子|清炒（含油）** — 家常清炒：熟蔬菜 94.1% + 大豆油 5% + 盐 0.9%  
  USDA：0.941 × Eggplant, cooked, boiled, drained, without salt；0.05 × Oil, soybean, salad or cooking；0.009 × Salt, table  
  CFCT：[192004 豆油 ← 成分1]
- **蘑菇|生** — 白蘑菇 50% + 香菇 50%（香菇熟态用无油 stir-fried 条目）  
  USDA：0.5 × Mushrooms, white, raw；0.5 × Mushrooms, shiitake, raw  
  CFCT：[051011 蘑菇（鲜蘑） 整键]
- **蘑菇|水煮** — 白蘑菇 50% + 香菇 50%（香菇熟态用无油 stir-fried 条目）  
  USDA：0.5 × Mushrooms, white, cooked, boiled, drained, without salt；0.5 × Mushrooms, shiitake, stir-fried
- **蘑菇|清炒（含油）** — 白蘑菇 50% + 香菇 50%（香菇熟态用无油 stir-fried 条目）；清炒 = 熟 94.1% + 油 5% + 盐 0.9%  
  USDA：0.47 × Mushrooms, white, cooked, boiled, drained, without salt；0.47 × Mushrooms, shiitake, stir-fried；0.05 × Oil, soybean, salad or cooking；0.009 × Salt, table  
  CFCT：[192004 豆油 ← 成分2]
- **芹菜|清炒（含油）** — 家常清炒：熟蔬菜 94.1% + 大豆油 5% + 盐 0.9%  
  USDA：0.941 × Celery, cooked, boiled, drained, without salt；0.05 × Oil, soybean, salad or cooking；0.009 × Salt, table  
  CFCT：[192004 豆油 ← 成分1]
- **洋葱|清炒（含油）** — 家常清炒：熟蔬菜 94.1% + 大豆油 5% + 盐 0.9%  
  USDA：0.941 × Onions, cooked, boiled, drained, without salt；0.05 × Oil, soybean, salad or cooking；0.009 × Salt, table  
  CFCT：[192004 豆油 ← 成分1]
- **南瓜|清炒（含油）** — 家常清炒：熟蔬菜 94.1% + 大豆油 5% + 盐 0.9%  
  USDA：0.941 × Pumpkin, cooked, boiled, drained, without salt；0.05 × Oil, soybean, salad or cooking；0.009 × Salt, table  
  CFCT：[192004 豆油 ← 成分1]
- **豆芽|清炒（含油）** — 家常清炒：熟蔬菜 94.1% + 大豆油 5% + 盐 0.9%  
  USDA：0.941 × Mung beans, mature seeds, sprouted, cooked, boiled, drained, without salt；0.05 × Oil, soybean, salad or cooking；0.009 × Salt, table  
  CFCT：[192004 豆油 ← 成分1]
- **四季豆|清炒（含油）** — 家常清炒：熟蔬菜 94.1% + 大豆油 5% + 盐 0.9%  
  USDA：0.941 × Beans, snap, green, cooked, boiled, drained, without salt；0.05 × Oil, soybean, salad or cooking；0.009 × Salt, table  
  CFCT：[192004 豆油 ← 成分1]
- **莲藕|清炒（含油）** — 家常清炒：熟蔬菜 94.1% + 大豆油 5% + 盐 0.9%  
  USDA：0.941 × Lotus root, cooked, boiled, drained, without salt；0.05 × Oil, soybean, salad or cooking；0.009 × Salt, table  
  CFCT：[192004 豆油 ← 成分1]
- **海带|生** — USDA kelp raw 43 kcal，按泡发/鲜海带含水折算：kelp 40% + 水  
  USDA：0.4 × Seaweed, kelp, raw；0.6 × Beverages, water, tap, drinking  
  CFCT：[052002 海带（鲜）［江白菜］ 整键]
- **海带|水煮** — USDA kelp raw 43 kcal，按泡发/鲜海带含水折算：kelp 40% + 水  
  USDA：0.4 × Seaweed, kelp, raw；0.6 × Beverages, water, tap, drinking
- **海带|清炒（含油）** — USDA kelp raw 43 kcal，按泡发/鲜海带含水折算：kelp 40% + 水；清炒 = 熟 94.1% + 油 5% + 盐 0.9%  
  USDA：0.376 × Seaweed, kelp, raw；0.565 × Beverages, water, tap, drinking；0.05 × Oil, soybean, salad or cooking；0.009 × Salt, table  
  CFCT：[192004 豆油 ← 成分2]
- **西红柿炒鸡蛋|** — 番茄 65% + 鸡蛋 25% + 油 4.5% + 糖 1% + 盐 0.8% + 葱  
  USDA：0.65 × Tomatoes, red, ripe, cooked；0.25 × Egg, whole, raw, fresh；0.045 × Oil, soybean, salad or cooking；0.01 × Sugars, granulated；0.008 × Salt, table；0.01 × Onions, spring or scallions (includes tops and bulb), raw；0.027 × Beverages, water, tap, drinking  
  CFCT：[111101x 鸡蛋（代表值） ← 成分1]；[192004 豆油 ← 成分2]；[044205 葱（小葱，鲜） ← 成分5]
- **宫保鸡丁|** — 熟鸡胸 48% + 花生 8% + 油 7% + 葱段 12% + 干辣椒 + 糖 2.5% + 酱油 3% + 醋 2% + 淀粉 1.5% + 盐 0.4% + 料酒  
  USDA：0.48 × Chicken, broilers or fryers, breast, meat only, cooked, roasted；0.08 × Peanuts, all types, dry-roasted, without salt；0.07 × Oil, soybean, salad or cooking；0.12 × Onions, spring or scallions (includes tops and bulb), raw；0.005 × Spices, pepper, red or cayenne；0.025 × Sugars, granulated；0.03 × Soy sauce made from soy and wheat (shoyu)；0.02 × Vinegar, distilled；0.015 × Cornstarch；0.004 × Salt, table；0.01 × Garlic, raw；0.005 × Ginger root, raw；0.01 × Alcoholic beverage, wine, cooking；0.126 × Beverages, water, tap, drinking  
  CFCT：[192004 豆油 ← 成分2]；[044205 葱（小葱，鲜） ← 成分3]；[043108 辣椒（红，尖，干） ← 成分4]；[022103 玉米淀粉 ← 成分8]；[044101 大蒜（白皮，鲜）［蒜头］ ← 成分10]；[047301 姜（鲜）［黄姜］ ← 成分11]
- **鱼香肉丝|** — 熟里脊 32% + 胡萝卜 12% + 木耳 10% + 笋 8% + 油 8% + 豆瓣酱（味噌+辣椒代）+ 糖醋各 3% + 酱油 2% + 淀粉 + 葱姜蒜  
  USDA：0.32 × Pork, fresh, loin, tenderloin, separable lean and fat, cooked, broiled；0.12 × Carrots, cooked, boiled, drained, without salt；0.1 × Jew's ear, (pepeao), raw；0.08 × Bamboo shoots, cooked, boiled, drained, without salt；0.08 × Oil, soybean, salad or cooking；0.015 × Miso；0.003 × Spices, pepper, red or cayenne；0.03 × Sugars, granulated；0.03 × Vinegar, distilled；0.02 × Soy sauce made from soy and wheat (shoyu)；0.015 × Cornstarch；0.015 × Garlic, raw；0.01 × Ginger root, raw；0.02 × Onions, spring or scallions (includes tops and bulb), raw；0.003 × Salt, table；0.139 × Beverages, water, tap, drinking  
  CFCT：[051014 木耳（水发）［黑木耳，云耳］ ← 成分2]；[192004 豆油 ← 成分4]；[043108 辣椒（红，尖，干） ← 成分6]；[022103 玉米淀粉 ← 成分10]；[044101 大蒜（白皮，鲜）［蒜头］ ← 成分11]；[047301 姜（鲜）［黄姜］ ← 成分12]；[044205 葱（小葱，鲜） ← 成分13]
- **麻婆豆腐|** — 豆腐 60% + 熟肉末 7% + 油 6% + 豆瓣酱（味噌代）2% + 辣椒 + 盐 0.4% + 酱油 1% + 淀粉 1.5% + 汤汁  
  USDA：0.6 × Tofu, firm, prepared with calcium sulfate and magnesium chloride (nigari)；0.07 × Pork, fresh, ground, cooked；0.06 × Oil, soybean, salad or cooking；0.02 × Miso；0.005 × Spices, pepper, red or cayenne；0.004 × Salt, table；0.01 × Soy sauce made from soy and wheat (shoyu)；0.015 × Cornstarch；0.008 × Garlic, raw；0.01 × Onions, spring or scallions (includes tops and bulb), raw；0.198 × Beverages, water, tap, drinking  
  CFCT：[192004 豆油 ← 成分2]；[043108 辣椒（红，尖，干） ← 成分4]；[022103 玉米淀粉 ← 成分7]；[044101 大蒜（白皮，鲜）［蒜头］ ← 成分8]；[044205 葱（小葱，鲜） ← 成分9]
- **红烧肉|** — 五花肉 80% + 冰糖 5% + 酱油 4% + 料酒 2% + 油 1% + 葱姜 + 盐 0.3%  
  USDA：0.8 × Pork, fresh, belly, raw；0.05 × Sugars, granulated；0.04 × Soy sauce made from soy and wheat (shoyu)；0.02 × Alcoholic beverage, wine, cooking；0.01 × Oil, soybean, salad or cooking；0.01 × Ginger root, raw；0.01 × Onions, spring or scallions (includes tops and bulb), raw；0.003 × Salt, table；0.057 × Beverages, water, tap, drinking  
  CFCT：[081105 猪肉（肋条肉） ← 成分0]；[192004 豆油 ← 成分4]；[047301 姜（鲜）［黄姜］ ← 成分5]；[044205 葱（小葱，鲜） ← 成分6]
- **糖醋里脊|** — 熟里脊 45% + 挂糊淀粉 12% + 蛋 3% + 吸油 8% + 糖 10% + 醋 4% + 番茄酱 4%  
  USDA：0.45 × Pork, fresh, loin, tenderloin, separable lean and fat, cooked, broiled；0.12 × Cornstarch；0.03 × Egg, whole, raw, fresh；0.08 × Oil, soybean, salad or cooking；0.1 × Sugars, granulated；0.04 × Vinegar, distilled；0.04 × Catsup；0.003 × Salt, table；0.137 × Beverages, water, tap, drinking  
  CFCT：[022103 玉米淀粉 ← 成分1]；[111101x 鸡蛋（代表值） ← 成分2]；[192004 豆油 ← 成分3]
- **青椒肉丝|** — 熟里脊 30% + 青椒 50% + 油 6.5% + 酱油 2% + 淀粉 1% + 盐 0.6%  
  USDA：0.3 × Pork, fresh, loin, tenderloin, separable lean and fat, cooked, broiled；0.5 × Peppers, sweet, green, cooked, boiled, drained, without salt；0.065 × Oil, soybean, salad or cooking；0.02 × Soy sauce made from soy and wheat (shoyu)；0.01 × Cornstarch；0.006 × Salt, table；0.01 × Alcoholic beverage, wine, cooking；0.005 × Garlic, raw；0.084 × Beverages, water, tap, drinking  
  CFCT：[192004 豆油 ← 成分2]；[022103 玉米淀粉 ← 成分4]；[044101 大蒜（白皮，鲜）［蒜头］ ← 成分7]
- **回锅肉|** — 五花 45% + 熟瘦肉 10% + 青椒 20% + 蒜苗/葱 5% + 油 4% + 豆瓣酱（味噌代）3% + 糖 1% + 酱油 1.5%  
  USDA：0.45 × Pork, fresh, belly, raw；0.1 × Pork, fresh, shoulder, whole, separable lean only, cooked, roasted；0.2 × Peppers, sweet, green, cooked, boiled, drained, without salt；0.05 × Onions, spring or scallions (includes tops and bulb), raw；0.04 × Oil, soybean, salad or cooking；0.03 × Miso；0.005 × Spices, pepper, red or cayenne；0.004 × Salt, table；0.01 × Sugars, granulated；0.015 × Soy sauce made from soy and wheat (shoyu)；0.096 × Beverages, water, tap, drinking  
  CFCT：[081105 猪肉（肋条肉） ← 成分0]；[044205 葱（小葱，鲜） ← 成分3]；[192004 豆油 ← 成分4]；[043108 辣椒（红，尖，干） ← 成分6]
- **酸辣土豆丝|** — 土豆丝 82% + 油 4.5% + 醋 4% + 干辣椒 + 盐 0.8% + 葱蒜  
  USDA：0.82 × Potatoes, flesh and skin, raw；0.045 × Oil, soybean, salad or cooking；0.04 × Vinegar, distilled；0.004 × Spices, pepper, red or cayenne；0.008 × Salt, table；0.01 × Onions, spring or scallions (includes tops and bulb), raw；0.008 × Garlic, raw；0.065 × Beverages, water, tap, drinking  
  CFCT：[021101 马铃薯［土豆、洋芋］ ← 成分0]；[192004 豆油 ← 成分1]；[043108 辣椒（红，尖，干） ← 成分3]；[044205 葱（小葱，鲜） ← 成分5]；[044101 大蒜（白皮，鲜）［蒜头］ ← 成分6]
- **清炒时蔬|** — 青菜 55% + 菠菜 20% + 西兰花 19.2% + 油 4% + 盐 0.8% + 蒜  
  USDA：0.55 × Cabbage, chinese (pak-choi), cooked, boiled, drained, without salt；0.2 × Spinach, cooked, boiled, drained, without salt；0.192 × Broccoli, cooked, boiled, drained, without salt；0.04 × Oil, soybean, salad or cooking；0.008 × Salt, table；0.01 × Garlic, raw  
  CFCT：[192004 豆油 ← 成分3]；[044101 大蒜（白皮，鲜）［蒜头］ ← 成分5]
- **地三鲜|** — 土豆 30% + 茄子 35% + 青椒 15% + 吸油 10% + 酱油 2% + 糖 + 淀粉 + 盐 0.5%  
  USDA：0.3 × Potatoes, flesh and skin, raw；0.35 × Eggplant, cooked, boiled, drained, without salt；0.15 × Peppers, sweet, green, cooked, boiled, drained, without salt；0.1 × Oil, soybean, salad or cooking；0.02 × Soy sauce made from soy and wheat (shoyu)；0.01 × Sugars, granulated；0.01 × Cornstarch；0.01 × Garlic, raw；0.005 × Salt, table；0.045 × Beverages, water, tap, drinking  
  CFCT：[021101 马铃薯［土豆、洋芋］ ← 成分0]；[192004 豆油 ← 成分3]；[022103 玉米淀粉 ← 成分6]；[044101 大蒜（白皮，鲜）［蒜头］ ← 成分7]
- **水煮鱼|** — 熟鱼片 45% + 红油 5.5% + 豆芽 20% + 豆瓣酱（味噌代）2% + 干辣椒 1% + 盐 0.8% + 淀粉蛋清 + 汤  
  USDA：0.18 × Fish, carp, cooked, dry heat；0.27 × Fish, tilapia, cooked, dry heat；0.055 × Oil, soybean, salad or cooking；0.2 × Mung beans, mature seeds, sprouted, cooked, boiled, drained, without salt；0.02 × Miso；0.01 × Spices, pepper, red or cayenne；0.008 × Salt, table；0.01 × Cornstarch；0.02 × Egg, white, raw, fresh；0.227 × Beverages, water, tap, drinking  
  CFCT：[192004 豆油 ← 成分2]；[043108 辣椒（红，尖，干） ← 成分5]；[022103 玉米淀粉 ← 成分7]
- **红烧排骨|** — 熟排骨（去骨计）60% + 糖 4% + 酱油 4% + 料酒 2% + 油 1% + 姜葱 + 汤汁  
  USDA：0.6 × Pork, fresh, spareribs, separable lean and fat, cooked, braised；0.04 × Sugars, granulated；0.04 × Soy sauce made from soy and wheat (shoyu)；0.02 × Alcoholic beverage, wine, cooking；0.01 × Oil, soybean, salad or cooking；0.02 × Ginger root, raw；0.003 × Salt, table；0.267 × Beverages, water, tap, drinking  
  CFCT：[192004 豆油 ← 成分4]；[047301 姜（鲜）［黄姜］ ← 成分5]
- **可乐鸡翅|** — 炖鸡翅 68% + 收汁可乐 20% + 糖 3% + 酱油 3% + 油 1% + 姜  
  USDA：0.68 × Chicken, broilers or fryers, wing, meat and skin, cooked, stewed；0.2 × Beverages, carbonated, cola, regular；0.03 × Sugars, granulated；0.03 × Soy sauce made from soy and wheat (shoyu)；0.01 × Oil, soybean, salad or cooking；0.01 × Ginger root, raw；0.04 × Beverages, water, tap, drinking  
  CFCT：[192004 豆油 ← 成分4]；[047301 姜（鲜）［黄姜］ ← 成分5]
- **麻辣烫|** — 整碗含汤：青菜 15% + 土豆 8% + 豆腐 8% + 金针菇 5% + 海带 4% + 牛肉 4% + 粉 12% + 红油 3% + 麻酱 1.5% + 盐 1% + 汤  
  USDA：0.15 × Cabbage, chinese (pak-choi), cooked, boiled, drained, without salt；0.08 × Potatoes, boiled, cooked without skin, flesh, without salt；0.08 × Tofu, extra firm, prepared with nigari；0.05 × Mushrooms, enoki, raw；0.04 × Seaweed, kelp, raw；0.04 × Beef, round, eye of round roast, boneless, separable lean only, trimmed to 0" fat, all grades, cooked, roasted；0.12 × Rice noodles, cooked；0.03 × Oil, soybean, salad or cooking；0.015 × Seeds, sesame butter, tahini, from roasted and toasted kernels (most common type)；0.01 × Salt, table；0.385 × Beverages, water, tap, drinking  
  CFCT：[031306 豆腐（北豆腐） ← 成分2]；[051008 金针菇（鲜）［智力菇］ ← 成分3]；[192004 豆油 ← 成分7]
- **黄焖鸡米饭|** — 米饭 50% + 焖鸡腿肉 22% + 香菇 5% + 青椒 5% + 土豆 5% + 油 3% + 酱油 2.5% + 盐 0.4% + 汤汁  
  USDA：0.5 × Rice, white, long-grain, regular, unenriched, cooked without salt；0.22 × Chicken, broilers or fryers, dark meat, thigh, meat only, cooked, braised；0.05 × Mushrooms, shiitake, raw；0.05 × Peppers, sweet, green, cooked, boiled, drained, without salt；0.05 × Potatoes, boiled, cooked without skin, flesh, without salt；0.03 × Oil, soybean, salad or cooking；0.025 × Soy sauce made from soy and wheat (shoyu)；0.005 × Sugars, granulated；0.004 × Salt, table；0.066 × Beverages, water, tap, drinking  
  CFCT：[012401x 米饭（蒸，代表值） ← 成分0]；[051019 香菇（鲜）［香蕈，冬菇］ ← 成分2]；[192004 豆油 ← 成分5]
- **蔬菜沙拉|** — 生菜 50% + 黄瓜 20% + 番茄 20% + 胡萝卜 5% + 紫甘蓝 5%（不含酱）  
  USDA：0.5 × Lettuce, green leaf, raw；0.2 × Cucumber, with peel, raw；0.2 × Tomatoes, red, ripe, raw, year round average；0.05 × Carrots, raw；0.05 × Cabbage, red, raw  
  CFCT：[045333 生菜［叶用莴苣］ ← 成分0]；[043208 黄瓜（鲜）［胡瓜］ ← 成分1]；[043119 番茄［西红柿］ ← 成分2]；[041201 胡萝卜（红）［金笋，丁香萝卜］ ← 成分3]
- **凯撒沙拉|** — 罗马生菜 60% + 凯撒酱 18% + 帕玛森 5% + 面包丁 7%  
  USDA：0.6 × Lettuce, cos or romaine, raw；0.18 × Salad dressing, caesar dressing, regular；0.05 × Cheese, parmesan, grated；0.07 × Croutons, plain；0.1 × Beverages, water, tap, drinking
- **寿司|** — 寿司饭（短粒米饭 82% + 醋 3% + 糖 2.5% + 盐 0.5%）+ 三文鱼 8% + 海苔 1% + 黄瓜  
  USDA：0.82 × Rice, white, short-grain, cooked, unenriched；0.03 × Vinegar, distilled；0.025 × Sugars, granulated；0.005 × Salt, table；0.08 × Fish, salmon, Atlantic, farmed, raw；0.01 × Seaweed, laver, raw；0.03 × Cucumber, with peel, raw  
  CFCT：[121228 鲑鱼［大马哈鱼、三文鱼］ ← 成分4]
- **烤串|** — 烤羊腿肉 94% + 孜然 1% + 辣椒面 1% + 盐 1% + 油 1%  
  USDA：0.94 × Lamb, leg, whole (shank and sirloin), separable lean and fat, trimmed to 1/8" fat, choice, cooked, roasted；0.01 × Spices, cumin seed；0.01 × Spices, pepper, red or cayenne；0.01 × Salt, table；0.01 × Oil, soybean, salad or cooking；0.02 × Beverages, water, tap, drinking  
  CFCT：[083304 羊肉串（烤） 整键]
- **奶茶|** — 红茶 58% + 全脂奶 15% + 奶油 4%（代奶精）+ 糖 8% + 珍珠（干木薯粉 4%）+ 水  
  USDA：0.58 × Beverages, tea, black, brewed, prepared with tap water；0.15 × Milk, whole, 3.25% milkfat, with added vitamin D；0.04 × Cream, fluid, heavy whipping；0.08 × Sugars, granulated；0.04 × Tapioca, pearl, dry；0.11 × Beverages, water, tap, drinking  
  CFCT：[101101x 纯牛奶（代表值，全脂） ← 成分1]
- **拿铁|** — 全脂奶 80% + 浓缩咖啡 20%  
  USDA：0.8 × Milk, whole, 3.25% milkfat, with added vitamin D；0.2 × Beverages, coffee, brewed, espresso, restaurant-prepared  
  CFCT：[101101x 纯牛奶（代表值，全脂） ← 成分0]
- **啤酒|** — 普通啤酒 50% + 淡啤 50%，拟合中国淡色拉格（约 32 kcal）  
  USDA：0.5 × Alcoholic beverage, beer, regular, all；0.5 × Alcoholic beverage, beer, light
- **豆瓣酱|** — SR Legacy 无蚕豆辣酱：味噌 80% + 辣椒粉 5% + 油 3% + 盐 6%  
  USDA：0.8 × Miso；0.05 × Spices, pepper, red or cayenne；0.03 × Oil, soybean, salad or cooking；0.06 × Salt, table；0.06 × Beverages, water, tap, drinking  
  CFCT：[043108 辣椒（红，尖，干） ← 成分1]；[192004 豆油 ← 成分2]
- **花生酱果酱三明治|** — 白面包 55% + 花生酱 25% + 果酱 20%  
  USDA：0.55 × Bread, white, commercially prepared (includes soft bread crumbs)；0.25 × Peanut butter, smooth style, with salt (Includes foods for USDA's Food Distribution Program)；0.2 × Jams and preserves
- **墨西哥卷饼|** — 面饼 30% + 米饭 15% + 斑豆 15% + 牛肉末 15% + 切达 6% + 酸奶油 4% + 莎莎酱 10% + 生菜 5%  
  USDA：0.3 × Tortillas, ready-to-bake or -fry, flour, refrigerated；0.15 × Rice, white, long-grain, regular, unenriched, cooked without salt；0.15 × Beans, pinto, mature seeds, cooked, boiled, without salt；0.15 × Beef, ground, 80% lean meat / 20% fat, crumbles, cooked, pan-browned；0.06 × Cheese, cheddar (Includes foods for USDA's Food Distribution Program)；0.04 × Cream, sour, cultured；0.1 × Sauce, salsa, ready-to-serve；0.05 × Lettuce, cos or romaine, raw
- **热狗|** — 牛肉热狗肠 43% + 面包 50% + 番茄酱 4% + 芥末酱 3%  
  USDA：0.43 × Frankfurter, beef, heated；0.5 × Rolls, hamburger or hotdog, plain；0.04 × Catsup；0.03 × Mustard, prepared, yellow
- **火鸡三明治|** — 白面包 40% + 火鸡片 30% + 切达 6% + 蛋黄酱 4% + 生菜 10% + 番茄 10%  
  USDA：0.4 × Bread, white, commercially prepared (includes soft bread crumbs)；0.3 × Turkey breast, sliced, prepackaged；0.06 × Cheese, cheddar (Includes foods for USDA's Food Distribution Program)；0.04 × Salad dressing, mayonnaise, regular；0.1 × Lettuce, cos or romaine, raw；0.1 × Tomatoes, red, ripe, raw, year round average
- **燕麦奶|** — 燕麦 10% + 油 1% + 水；未计商业产品的钙/维 D/B12 强化  
  USDA：0.1 × Cereals, oats, regular and quick, not fortified, dry；0.01 × Oil, soybean, salad or cooking；0.89 × Beverages, water, tap, drinking
- **蛋白奶昔（即饮）|** — 乳清蛋白粉 11% + 脱脂奶 10% + 水；未计商业产品的维生素矿物质强化  
  USDA：0.11 × Beverages, Protein powder whey based；0.1 × Milk, nonfat, fluid, with added vitamin A and vitamin D (fat free or skim)；0.79 × Beverages, water, tap, drinking
- **水果冰沙|** — 香蕉 30% + 草莓 25% + 芒果 15% + 橙汁 30%  
  USDA：0.3 × Bananas, raw；0.25 × Strawberries, raw；0.15 × Mangos, raw；0.3 × Orange juice, chilled, includes from concentrate  
  CFCT：[065033 香蕉［甘蕉］ ← 成分0]；[063910 草莓［洋莓，凤阳草莓］ ← 成分1]；[065026 芒果（大头） ← 成分2]
- **鸡肉凯撒卷|** — 面饼 35% + 烤鸡胸 25% + 生菜 18% + 凯撒酱 10% + 帕玛森 3%  
  USDA：0.35 × Tortillas, ready-to-bake or -fry, flour, refrigerated；0.25 × Chicken, broilers or fryers, breast, meat only, cooked, roasted；0.18 × Lettuce, cos or romaine, raw；0.1 × Salad dressing, caesar dressing, regular；0.03 × Cheese, parmesan, grated；0.09 × Beverages, water, tap, drinking

## 不确定/代用的键

- 紫薯（生/蒸）：SR Legacy 无紫薯，用红薯；维生素 A 强制取马铃薯（≈0），CFCT 亦无紫薯。
- 火龙果：USDA 用 prickly pear 代，CFCT 火龙果整键覆盖矿物/维生素（钾仅 20 mg，可能偏低）。
- 腐竹：USDA 用冻豆腐（koyadofu）代；CFCT 腐竹覆盖矿物/维生素（纤维、钾冲突已列）。
- 山药：USDA 只有 Mountain yam (hawaii)；生态由 CFCT 山药（鲜）覆盖。
- 面条/炒面/牛肉拉面：USDA 无中式挂面，用未强化意面；煮熟/干面态由 CFCT 整键覆盖。
- 豆瓣酱及含豆瓣酱菜（鱼香肉丝、麻婆豆腐、回锅肉、水煮鱼）：USDA 无蚕豆辣酱，用味噌+辣椒+盐代。
- 蚝油：USDA 蚝油能量/钠可能低于中式蚝油。
- 酱油：USDA shoyu（Na 5493 mg），老抽/生抽差异未区分。
- 料酒：USDA cooking wine（含盐 Na 626）。
- 海带：USDA kelp raw 按 40%+水 折算到鲜海带能量；生态由 CFCT 海带（鲜）覆盖。
- 鸭肉 带皮·生：USDA 带皮 40% + 去皮 60% 拟合；CFCT 鸭（代表值）整键覆盖。
- 猪肉（肥瘦）生：USDA 肉末 50% + 五花 50% 拟合；熟态用 72/28 肉末煎，能量偏低约 16%。
- 五花肉 熟：SR Legacy 无熟五花，沿用生。
- 鸡蛋白 熟、鹌鹑蛋 水煮：两库均只有生的，沿用。
- 鸡腿 带皮·生：CFCT「鸡腿」未注明带皮且脂肪 7.2 g，未配对。
- 羊肉 熟：CFCT「羊肉（熟）」为调味熟制品（Na 408），未配对。
- 牛肉（瘦）熟（炖/卤）：按无盐炖/烤瘦牛肉；若为卤牛肉，实际钠会高很多（CFCT 酱牛肉 Na ~870）。
- 肥牛：USDA 用 outside skirt（lean+fat）；未配 CFCT（牛腩 332 kcal 偏差大）。
- 火腿肠：USDA 猪牛肉肠+淀粉+水 拟合；CFCT 火腿肠整键覆盖。
- 牛奶：USDA 为美国维 D 强化全脂奶（维 D 1.3 µg），中国牛奶多不强化。
- 燕麦奶、蛋白奶昔（即饮）：按自制配方，未计商业产品的钙/维 D/B12 强化，实际可能显著更高。
- 奶茶：用淡奶油代奶精，珍珠按干木薯淀粉计。
- 啤酒：普通 50% + 淡啤 50% 拟合中国拉格。
- 汉堡、塔可、披萨、炸鸡块、薯条、芝士通心粉等：直接用 USDA 快餐/通用条目；炸鸡块另配 CFCT 炸鸡块[肯德基] 整键。
- 格兰诺拉：用 homemade granola（能量相近）。
- 混合坚果：用 dry-roasted mixed nuts with peanuts（不含果干）。
- 花生：按炒花生米（加盐），USDA dry-roasted with salt + CFCT 花生仁（炒）。
- 蔬菜「清炒（含油）」：熟（水煮）蔬菜 94.1% + 大豆油 5% + 盐 0.9%；生菜、黄瓜 SR 无水煮条目，用生；维生素 C 按水煮损失估计，实际快炒可能略高。
- 所有中式菜肴（西红柿炒鸡蛋…黄焖鸡米饭、包子、饺子、馄饨、煎饼果子、粽子、肠粉等）均为估计配方，钠的不确定性最大（±30%）。

## 文件

- `mapping.json`：每键 `usda`（fdc_id/description/weight，可含 nutrient_subs / nutrient_override）、`cfct`（foodCode/foodName/weight/pairs_usda_index；null = 整键）、`note`、`sources`。
- `build_mapping.py`：手工配方定义 → mapping.json（`python3 -I build_mapping.py cache.json food_composition_full.csv mapping.json`；cache.json 由 `cache.py <usda_dir> cache.json` 生成，仅用于取描述）。
- `generate.py`：`python3 -I generate.py mapping.json <USDA csv 目录> <food_composition_full.csv> MicronutrientTable.swift [--diag diag.json] [--write-sources]`。
- `MicronutrientTable.swift`：per100（16 值）+ source（1/2/3）。

## 1.2 新增 17 项营养素

- 追加在原 16 项之后（数组第 17–33 位），原 16 项数值不变（重新生成后逐项比对一致）。
- 维生素 B1、B2、烟酸、磷、铜、锰优先取 CFCT（thiamin / riboflavin / niacin / P / Cu / Mn 列），5 倍交叉校验下限：B1/B2 0.05 mg、烟酸 0.5 mg、磷 20 mg、铜 0.05 mg、锰 0.1 mg。
- 硒取 CFCT 且不做 5 倍校验：中国多数地区土壤低硒，CFCT 稻米、小麦、肉类的硒普遍只有 USDA 的 1/5–1/7，属真实的产地差异。
- B6、泛酸、胆碱、维生素 K（叶绿醌）、氟取 USDA（氟 μg → mg）。生物素、碘、铬、钼、氯 SR Legacy 中这些条目均无数据，CFCT 也没有这些列：全部为 nil。
- 新增项不补 0：某成分（权重 ≥ 2%，饮用水除外）缺 USDA 数据且没有 CFCT 值时，该键该项为 nil。

| 营养素 | 有数据的键 |
|---|---|
| 维生素B1 mg | 262 / 263 |
| 维生素B2 mg | 262 / 263 |
| 烟酸 mg | 262 / 263 |
| 维生素B6 mg | 261 / 263 |
| 泛酸 mg | 249 / 263 |
| 生物素 µg | 0 / 263 |
| 胆碱 mg | 212 / 263 |
| 维生素K µg | 221 / 263 |
| 磷 mg | 263 / 263 |
| 硒 µg | 259 / 263 |
| 碘 µg | 0 / 263 |
| 铜 mg | 263 / 263 |
| 锰 mg | 258 / 263 |
| 铬 µg | 0 / 263 |
| 钼 µg | 0 / 263 |
| 氟 mg | 43 / 263 |
| 氯 mg | 0 / 263 |

### 新增项交叉校验冲突（>5×，已保留 USDA 值）

| 键 | 营养素 | CFCT | USDA | CFCT 条目 |
|---|---|---|---|---|
| 肉包子\| | manganese mg | 3.2 | 0.229 | 047301 姜（鲜）［黄姜］ |
| 饺子\|水煮 | manganese mg | 3.2 | 0.229 | 047301 姜（鲜）［黄姜］ |
| 饺子\|煎 | manganese mg | 3.2 | 0.229 | 047301 姜（鲜）［黄姜］ |
| 火腿肠\| | copper mg | 0.36 | 0.061 | 081409 火腿肠 |
| 大蒜\| | manganese mg | 0.29 | 1.672 | 044101 大蒜（白皮，鲜）［蒜头］ |
| 生姜\| | manganese mg | 3.2 | 0.229 | 047301 姜（鲜）［黄姜］ |
| 猕猴桃\| | copper mg | 1.87 | 0.13 | 063909 中华猕猴桃［毛叶猕猴桃］ |
| 宫保鸡丁\| | riboflavin mg | 0.16 | 0.919 | 043108 辣椒（红，尖，干） |
| 宫保鸡丁\| | niacin mg | 1.2 | 8.701 | 043108 辣椒（红，尖，干） |
| 宫保鸡丁\| | manganese mg | 11.7 | 2.0 | 043108 辣椒（红，尖，干） |
| 宫保鸡丁\| | manganese mg | 0.29 | 1.672 | 044101 大蒜（白皮，鲜）［蒜头］ |
| 宫保鸡丁\| | manganese mg | 3.2 | 0.229 | 047301 姜（鲜）［黄姜］ |
| 鱼香肉丝\| | riboflavin mg | 0.16 | 0.919 | 043108 辣椒（红，尖，干） |
| 鱼香肉丝\| | niacin mg | 1.2 | 8.701 | 043108 辣椒（红，尖，干） |
| 鱼香肉丝\| | manganese mg | 0.97 | 0.101 | 051014 木耳（水发）［黑木耳，云耳］ |
| 鱼香肉丝\| | manganese mg | 11.7 | 2.0 | 043108 辣椒（红，尖，干） |
| 鱼香肉丝\| | manganese mg | 0.29 | 1.672 | 044101 大蒜（白皮，鲜）［蒜头］ |
| 鱼香肉丝\| | manganese mg | 3.2 | 0.229 | 047301 姜（鲜）［黄姜］ |
| 麻婆豆腐\| | riboflavin mg | 0.16 | 0.919 | 043108 辣椒（红，尖，干） |
| 麻婆豆腐\| | niacin mg | 1.2 | 8.701 | 043108 辣椒（红，尖，干） |
| 麻婆豆腐\| | manganese mg | 11.7 | 2.0 | 043108 辣椒（红，尖，干） |
| 麻婆豆腐\| | manganese mg | 0.29 | 1.672 | 044101 大蒜（白皮，鲜）［蒜头］ |
| 红烧肉\| | manganese mg | 3.2 | 0.229 | 047301 姜（鲜）［黄姜］ |
| 青椒肉丝\| | manganese mg | 0.29 | 1.672 | 044101 大蒜（白皮，鲜）［蒜头］ |
| 回锅肉\| | riboflavin mg | 0.16 | 0.919 | 043108 辣椒（红，尖，干） |
| 回锅肉\| | niacin mg | 1.2 | 8.701 | 043108 辣椒（红，尖，干） |
| 回锅肉\| | manganese mg | 11.7 | 2.0 | 043108 辣椒（红，尖，干） |
| 酸辣土豆丝\| | riboflavin mg | 0.16 | 0.919 | 043108 辣椒（红，尖，干） |
| 酸辣土豆丝\| | niacin mg | 1.2 | 8.701 | 043108 辣椒（红，尖，干） |
| 酸辣土豆丝\| | manganese mg | 11.7 | 2.0 | 043108 辣椒（红，尖，干） |
| 酸辣土豆丝\| | manganese mg | 0.29 | 1.672 | 044101 大蒜（白皮，鲜）［蒜头］ |
| 清炒时蔬\| | manganese mg | 0.29 | 1.672 | 044101 大蒜（白皮，鲜）［蒜头］ |
| 地三鲜\| | manganese mg | 0.29 | 1.672 | 044101 大蒜（白皮，鲜）［蒜头］ |
| 水煮鱼\| | riboflavin mg | 0.16 | 0.919 | 043108 辣椒（红，尖，干） |
| 水煮鱼\| | niacin mg | 1.2 | 8.701 | 043108 辣椒（红，尖，干） |
| 水煮鱼\| | manganese mg | 11.7 | 2.0 | 043108 辣椒（红，尖，干） |
| 红烧排骨\| | manganese mg | 3.2 | 0.229 | 047301 姜（鲜）［黄姜］ |
| 可乐鸡翅\| | manganese mg | 3.2 | 0.229 | 047301 姜（鲜）［黄姜］ |
| 杏仁\| | phosphorus mg | 27.0 | 481.0 | 071014 杏仁 |
| 豆瓣酱\| | riboflavin mg | 0.16 | 0.919 | 043108 辣椒（红，尖，干） |
| 豆瓣酱\| | niacin mg | 1.2 | 8.701 | 043108 辣椒（红，尖，干） |
| 豆瓣酱\| | manganese mg | 11.7 | 2.0 | 043108 辣椒（红，尖，干） |
