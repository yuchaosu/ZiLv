#!/usr/bin/env python3
"""Hand-curated recipe/match definitions -> mapping.json.

Usage: python3 -I build_mapping.py <usda_cache.json> <cfct_csv> <out mapping.json>

Each key is a list of components (weight, usda_fdc_id, cfct_code_or_None).
A component's CFCT code means "for CFCT-preferred nutrients, use this CFCT row
for this component" (state-matched only).  WHOLE=<code> means a single CFCT row
matches the whole key (replaces all components for CFCT-preferred nutrients).
A weight of None = remainder (always water) so that weights sum to 1.0.
"""
import csv, json, sys

# ---------------------------------------------------------------- ingredients
WATER = 173647; SALT = 173468; SOY = 174277; SUGAR = 169655; OIL = 171411
FLOUR = 169761; STARCH = 169698; EGG = 171287; EGG_BOIL = 173424; EGG_FRIED = 173423
SCALLION = 170005; GARLIC = 169230; GINGER = 169231; VINEGAR = 172237
CHILI_DRY = 170932; WINE = 169070; SESAME_OIL = 171016; MISO = 172442
RICE_CK = 169757; RICE_RAW = 169756; PASTA_CK = 168928; GLUT_RAW = 168883
PORK_GROUND = 167902; PORK_GROUND_CK = 167903; BELLY = 167812; TENDERLOIN_CK = 167904
CHICKEN_BREAST_CK = 171477; FISH_CK_CARP = 174185; FISH_CK_TILAPIA = 175177
PAKCHOI = 170390; PAKCHOI_B = 170391; PETSAI = 169979; TOMATO_CK = 170050
GPEPPER_B = 170428; POTATO = 170026; POTATO_B = 170440; EGGPLANT_B = 169229
CARROT_B = 170394; WOODEAR = 169237; BAMBOO_B = 169211; SPINACH_B = 168463
BROCCOLI_B = 169967; MUNG_SPROUT_B = 169137; LETTUCE = 169249; ROMAINE = 169247
CUCUMBER = 168409; TOMATO = 170457; CARROT = 170393; RED_CABBAGE = 169977
SHIITAKE = 169242; ENOKI = 169382; KELP = 168457; RICE_NOODLE_CK = 168914
TOFU_FIRM = 174290; BEEF_CK = 170633; PEANUT_ROAST = 173806
MILK = 171265; MILK_SKIM = 171269; CREAM = 170859; TEA = 173227; TAPIOCA = 169717
ESPRESSO = 171891; COLA = 174852; WING_STEW = 173631; SPARERIB_BR = 167854
THIGH_BR = 172853; LAMB_LEG_CK = 174373; CUMIN = 170923
CAESAR = 169055; PARMESAN = 171247; CROUTON = 172751; CHICKEN_BREAST_RAW = 171077
TORTILLA = 175037; BREAD_WHITE = 174924; PB = 174266; JAM = 169641
TURKEY_DELI = 172941; CHEDDAR = 173414; MAYO = 171009; FRANK_BEEF = 174614
BUN = 172796; KETCHUP = 168556; MUSTARD = 172234; PINTO_CK = 175200
BEEF_80_CK = 171799; SOUR_CREAM = 171257; SALSA = 174524; OATS = 173904
WHEY = 173180; BANANA = 173944; STRAWBERRY = 167762; MANGO = 169910; OJ = 169100
HOISIN = 172886; LAVER = 168458; SALMON_RAW = 175167; SUSHI_RICE = 168932
SOYBEAN = 174270; WONTON = 172802; YOGURT = 171284; DUCK_MS = 172408; DUCK_M = 172410
LUNCH_SAUSAGE = 174587; CARP_RAW = 171952; TILAPIA_RAW = 175176

# CFCT codes (raw-state ingredient pairings)
C_FLOUR = "011201x"; C_EGG = "111101x"; C_EGG_BOIL = "111204"; C_OIL = "192004"
C_SESAME_OIL = "192017"; C_STARCH = "022103"; C_SCALLION = "044205"; C_GARLIC = "044101"
C_GINGER = "047301"; C_PORK = "081101x"; C_BELLY = "081105"; C_PAKCHOI = "045120"
C_PETSAI = "045101x"; C_POTATO = "021101"; C_RICE_CK = "012401x"; C_GLUT = "012301"
C_CHILI_DRY = "043108"; C_LETTUCE = "045333"; C_CUCUMBER = "043208"; C_TOMATO = "043119"
C_CARROT = "041201"; C_WOODEAR = "051014"; C_KELP = "052002"; C_ENOKI = "051008"
C_SHIITAKE = "051019"; C_MILK = "101101x"; C_BANANA = "065033"; C_STRAWBERRY = "063910"
C_MANGO = "065026"; C_SALMON = "121228"; C_SOYBEAN = "031101"; C_TOFU_N = "031306"

K = []  # (key, components, note, whole_cfct)


def add(key, comps, note="", whole=None):
    K.append((key, comps, note, whole))


def single(key, fdc, cfct=None, note=""):
    add(key, [(1.0, fdc, None)], note, cfct)


def stirfry(veg_b, cfct=None):
    # 清炒（含油）: 94.1% cooked vegetable + 5% soybean oil + 0.9% salt (~350 mg Na/100 g)
    return [(0.941, veg_b, cfct), (0.05, OIL, C_OIL), (0.009, SALT, None)]


def veg(name, raw, boiled, c_raw, note_b="", raw_as_boiled=False):
    single(f"{name}|生", raw, c_raw)
    b = raw if raw_as_boiled else boiled
    single(f"{name}|水煮", b, None,
           note_b or ("SR Legacy 无该蔬菜水煮条目，沿用生" if raw_as_boiled else ""))
    add(f"{name}|清炒（含油）", stirfry(b),
        "家常清炒：熟蔬菜 94.1% + 大豆油 5% + 盐 0.9%" + ("（无水煮条目，用生）" if raw_as_boiled else ""))


def vegmix(name, raw_comps, boiled_comps, note, whole_raw=None):
    add(f"{name}|生", raw_comps, note, whole_raw)
    add(f"{name}|水煮", boiled_comps, note)
    add(f"{name}|清炒（含油）", [(w * 0.941, f, None) for (w, f, _) in boiled_comps]
        + [(0.05, OIL, C_OIL), (0.009, SALT, None)], note + "；清炒 = 熟 94.1% + 油 5% + 盐 0.9%")


# ---------------------------------------------------------------- 主食
single("米饭|熟", RICE_CK, C_RICE_CK)
single("米饭|生米", RICE_RAW, "012001x")
single("糙米|熟", 169704)
single("糙米|生米", 169703, "012216")
add("小米|煮粥", [(0.39, 168871, None), (None, WATER, None)], "熟小米 39% + 水（稀释到粥的能量）", "015103")
single("小米|生米", 169702, "015101")
add("大米粥|熟", [(0.355, RICE_CK, None), (None, WATER, None)], "米饭 35.5% + 水", "012404")
add("面条|煮熟", [(0.70, 172014, None), (None, WATER, None)],
    "USDA 无中式挂面，用未强化意面（熟，加盐）70% + 水，使能量接近煮挂面", "011317")
add("面条|干面", [(0.996, 168927, None), (0.004, SALT, None)], "USDA 未强化干意面 + 盐 0.4%（挂面含盐）", "011302")
single("燕麦片|干", OATS, "019012")
single("燕麦片|煮熟", 173905)
add("馒头|蒸", [(0.61, FLOUR, C_FLOUR), (0.004, SALT, None), (None, WATER, None)], "面粉 61% + 盐/碱 0.4% + 水（发酵蒸制）", "011404x")
add("花卷|", [(0.57, FLOUR, C_FLOUR), (0.005, OIL, C_OIL), (0.01, SCALLION, C_SCALLION),
             (0.003, SALT, None), (None, WATER, None)], "面粉 57% + 油 0.5% + 葱 1% + 盐 0.3% + 水", "011401")
add("肉包子|", [(0.37, FLOUR, C_FLOUR), (0.28, PORK_GROUND, C_PORK), (0.08, PETSAI, C_PETSAI),
              (0.015, SOY, None), (0.006, SALT, None), (0.015, OIL, C_OIL), (0.006, GINGER, C_GINGER),
              (0.01, SCALLION, C_SCALLION), (None, WATER, None)],
    "皮（面粉 37% + 水）+ 馅（肥瘦猪肉末 28%、白菜 8%、葱姜、酱油 1.5%、盐 0.6%、油 1.5%）")
add("菜包子|", [(0.40, FLOUR, C_FLOUR), (0.25, PAKCHOI, C_PAKCHOI), (0.05, SHIITAKE, C_SHIITAKE),
              (0.035, OIL, C_OIL), (0.005, SESAME_OIL, C_SESAME_OIL), (0.006, SALT, None),
              (None, WATER, None)], "面粉 40% + 青菜 25% + 香菇 5% + 油 4% + 盐 0.6% + 水")
add("牛肉拉面|", [(0.45, PASTA_CK, None), (0.05, 169442, None), (0.015, OIL, C_OIL),
                (0.01, SCALLION, C_SCALLION), (0.008, SALT, None), (None, WATER, None)],
    "按整碗（面+汤）：熟面 45%（未强化意面代）+ 炖牛腱 5% + 辣油 1.5% + 葱 1% + 盐 0.8% + 汤水")
add("饺子|水煮", [(0.33, FLOUR, C_FLOUR), (0.36, PORK_GROUND, C_PORK), (0.07, PETSAI, C_PETSAI),
                (0.02, OIL, C_OIL), (0.015, SOY, None), (0.005, SALT, None), (0.01, SCALLION, C_SCALLION),
                (0.005, GINGER, C_GINGER), (None, WATER, None)],
    "猪肉白菜馅：面粉 33% + 肥瘦猪肉末 36% + 白菜 7% + 油 2% + 酱油 1.5% + 盐 0.5% + 葱姜 + 水")
add("饺子|煎", [(0.36, FLOUR, C_FLOUR), (0.38, PORK_GROUND, C_PORK), (0.07, PETSAI, C_PETSAI),
              (0.06, OIL, C_OIL), (0.015, SOY, None), (0.005, SALT, None), (0.01, SCALLION, C_SCALLION),
              (0.005, GINGER, C_GINGER), (None, WATER, None)],
    "同水煮饺子配方，含水较少 + 煎油 4%（共 6% 油）")
add("馄饨|", [(0.45, WONTON, None), (0.20, PORK_GROUND, C_PORK), (0.005, OIL, C_OIL), (0.01, SOY, None),
            (0.005, SALT, None), (0.005, LAVER, None), (0.01, SCALLION, C_SCALLION), (None, WATER, None)],
    "馄饨皮 45% + 猪肉末 20% + 紫菜/葱 + 酱油 1% + 盐 0.5% + 少量汤")
add("油条|", [(0.62, FLOUR, C_FLOUR), (0.17, OIL, C_OIL), (0.012, SALT, None), (None, WATER, None)],
    "面粉 62% + 吸油 17% + 盐 1.2% + 水", "011409")
add("煎饼果子|", [(0.38, FLOUR, C_FLOUR), (0.15, EGG_FRIED, None), (0.07, OIL, C_OIL),
                (0.03, HOISIN, None), (0.02, SCALLION, C_SCALLION), (0.003, SALT, None), (None, WATER, None)],
    "面糊+薄脆（面粉 38%）+ 煎蛋 15% + 油 7% + 甜面酱 3%（海鲜酱代）+ 葱 2% + 水")
single("全麦面包|", 172688)
single("吐司|", BREAD_WHITE, note="美国商业白面包（强化面粉）")
single("玉米|生", 169998, "013101")
single("玉米|煮熟", 169999)
single("红薯|生", 168482, "021205")
single("红薯|蒸/烤", 168483)
add("紫薯|生", [(1.0, 168482, None)],
    "SR Legacy 无紫薯：用红薯，但维生素 A 改取马铃薯（紫薯几乎不含 β-胡萝卜素）")
add("紫薯|蒸", [(1.0, 168483, None)], "同上，用烤红薯；维生素 A 改取马铃薯")
single("土豆|生", POTATO, C_POTATO)
single("土豆|蒸/煮", POTATO_B, "021106")
add("土豆|炒（含油）", [(0.936, POTATO_B, None), (0.055, OIL, C_OIL), (0.009, SALT, None)],
    "熟土豆 93.6% + 油 5.5% + 盐 0.9%")
single("山药|生", 168432, "047104", "USDA 用 Mountain yam (hawaii)")
single("山药|蒸", 168433, note="USDA 用 Mountain yam (hawaii), steamed")
add("蛋炒饭|", [(0.75, RICE_CK, C_RICE_CK), (0.14, EGG, C_EGG), (0.065, OIL, C_OIL),
              (0.02, SCALLION, C_SCALLION), (0.005, SOY, None), (0.006, SALT, None), (None, 170018, None)],
    "米饭 75% + 鸡蛋 14% + 油 6.5% + 葱 2% + 酱油 0.5% + 盐 0.6% + 豌豆胡萝卜（余量）")
add("炒面|", [(0.62, PASTA_CK, None), (0.06, OIL, C_OIL), (0.12, PETSAI, C_PETSAI),
            (0.06, TENDERLOIN_CK, None), (0.06, MUNG_SPROUT_B, None), (0.02, SOY, None),
            (0.004, SALT, None), (None, WATER, None)],
    "熟面 62%（意面代）+ 油 6% + 白菜 12% + 熟里脊 6% + 豆芽 6% + 酱油 2% + 盐 0.4%")
single("米粉|煮熟", RICE_NOODLE_CK)
single("米粉|干", 169742, "012406")
single("方便面|", 171177, note="Soup, ramen noodle, dry（含调料包）")
add("粽子|", [(0.48, GLUT_RAW, C_GLUT), (0.04, BELLY, C_BELLY), (0.01, SOY, None), (0.003, SALT, None),
            (None, WATER, None)], "生糯米 48% + 五花肉 4% + 酱油 1% + 盐 0.3% + 水（蒸煮吸水）")
add("肠粉|", [(0.75, RICE_NOODLE_CK, None), (0.05, EGG, C_EGG), (0.04, TENDERLOIN_CK, None),
            (0.015, OIL, C_OIL), (0.04, SOY, None), (0.01, SUGAR, None), (0.02, LETTUCE, C_LETTUCE),
            (None, WATER, None)], "米浆皮（熟米粉代）75% + 蛋 5% + 肉 4% + 油 1.5% + 甜酱油（酱油 4% + 糖 1%）")
single("面粉|", FLOUR, C_FLOUR, "USDA 用未强化面粉（中国面粉不强化）")
single("淀粉|", STARCH, C_STARCH)

# ---------------------------------------------------------------- 蛋
single("鸡蛋|水煮", EGG_BOIL, C_EGG_BOIL)
single("鸡蛋|生", EGG, C_EGG)
single("鸡蛋|煎（含油）", EGG_FRIED, "111206")
add("鸡蛋|炒（含油）", [(0.925, EGG, C_EGG), (0.065, OIL, C_OIL), (0.005, SALT, None),
                     (0.005, SCALLION, C_SCALLION)], "生蛋 92.5% + 油 6.5% + 盐 0.5% + 葱")
add("鸡蛋|蒸蛋羹", [(0.43, EGG, C_EGG), (0.01, SOY, None), (0.005, SESAME_OIL, C_SESAME_OIL),
                  (0.002, SALT, None), (None, WATER, None)], "鸡蛋 43% + 水 + 酱油 1% + 香油 0.5% + 盐 0.2%")
add("鸡蛋|茶叶蛋/卤蛋", [(0.98, EGG_BOIL, C_EGG_BOIL), (0.015, SOY, None), (0.005, SALT, None)],
    "煮蛋 98% + 卤汁渗入（酱油 1.5% + 盐 0.5%）")
single("鸡蛋白|生", 172183, "111105")
single("鸡蛋白|熟", 172183, "111105", "两库均无熟蛋白条目，沿用生蛋白")
single("鹌鹑蛋|水煮", 172191, "114101", "两库均只有生鹌鹑蛋，水煮营养基本不变")

# ---------------------------------------------------------------- 禽
single("鸡胸肉|生", 171077, "091112")
single("鸡胸肉|水煮/蒸", 171478, note="Chicken breast meat only, stewed")
add("鸡胸肉|煎（含油）", [(0.961, CHICKEN_BREAST_CK, None), (0.035, OIL, C_OIL), (0.004, SALT, None)],
    "烤鸡胸 96.1% + 油 3.5% + 盐 0.4%")
single("鸡腿|去皮·生", 173619)
single("鸡腿|带皮·生", 172385, None, "USDA 用鸡腿上部（thigh）带皮；CFCT「鸡腿」脂肪仅 7.2 g，带皮与否不明，不配对")
single("鸡腿|去皮·熟", 172380)
single("鸡腿|带皮·熟", 173625)
single("鸡腿|炸", 172386, note="thigh, meat and skin, fried, batter")
single("鸡翅|带皮·生", 172390, "091114")
single("鸡翅|烤/卤", 173630)
single("鸡翅|炸", 173628)
add("鸭肉|带皮·生", [(0.4, DUCK_MS, None), (0.6, DUCK_M, None)],
    "USDA 整鸭带皮过肥（404 kcal）：带皮 40% + 去皮 60% 拟合鸭腿", "092101x")
single("鸭肉|去皮·熟", 172411)

# ---------------------------------------------------------------- 畜
single("牛肉（瘦）|生", 173998, "082108x", "USDA eye of round, lean")
single("牛肉（瘦）|熟（炖/卤）", BEEF_CK, note="USDA eye of round, lean, roasted（未计卤汁盐分）")
single("牛排|生", 170839)
single("牛排|煎熟", 171209)
single("肥牛|", 172162, note="USDA 用 outside skirt（lean+fat, raw）")
single("猪里脊|生", 168312, "081110")
single("猪里脊|熟", TENDERLOIN_CK)
add("猪肉（肥瘦）|生", [(0.5, PORK_GROUND, None), (0.5, BELLY, None)],
    "USDA 肉末 50% + 五花 50%，拟合中国肥瘦猪肉", "081101x")
single("猪肉（肥瘦）|熟", 168373, note="ground pork 72/28, pan-broiled")
single("五花肉|生", BELLY, C_BELLY)
single("五花肉|熟", BELLY, note="SR Legacy 无熟五花，沿用生")
single("排骨|生（去骨计）", 167853, "081131")
single("排骨|熟（去骨计）", SPARERIB_BR)
single("羊肉|生", 174313, "083108")
single("羊肉|熟", 174314, None, "CFCT「羊肉（熟）」为调味熟制品（Na 408），不配对")
add("火腿肠|", [(0.65, LUNCH_SAUSAGE, None), (0.13, STARCH, None), (None, WATER, None)],
    "中式淀粉型火腿肠：猪牛肉肠 65% + 淀粉 13% + 水", "081409")
single("培根|", 168277)

# ---------------------------------------------------------------- 水产
single("三文鱼|生", SALMON_RAW, C_SALMON)
single("三文鱼|熟", 175168)
add("鱼肉|生", [(0.5, CARP_RAW, "121102"), (0.5, TILAPIA_RAW, "121112")], "鲤鱼 50% + 罗非鱼 50%（CFCT：草鱼 + 罗非鱼）")
add("鱼肉|清蒸", [(0.4, FISH_CK_CARP, None), (0.57, FISH_CK_TILAPIA, None), (0.015, SOY, None),
                (0.015, SCALLION, C_SCALLION)], "熟鱼（鲤 40% + 罗非 57%）+ 蒸鱼豉油 1.5% + 葱")
add("鱼肉|煎/炸", [(0.35, FISH_CK_CARP, None), (0.5, FISH_CK_TILAPIA, None), (0.07, OIL, C_OIL),
                 (0.04, FLOUR, C_FLOUR), (0.006, SALT, None), (None, WATER, None)],
    "熟鱼 85% + 吸油 7% + 面粉挂糊 4% + 盐 0.6%")
single("虾|生", 175179, "122106")
single("虾|熟", 175180)
single("金枪鱼罐头|", 173709, "121405", "水浸金枪鱼罐头（含盐）")

# ---------------------------------------------------------------- 豆、奶
single("豆腐|生", TOFU_FIRM, C_TOFU_N, "USDA extra firm, nigari")
add("豆腐|煎（含油）", [(0.88, TOFU_FIRM, C_TOFU_N), (0.10, OIL, C_OIL), (0.005, SALT, None), (0.015, SOY, None)],
    "北豆腐 88% + 油 10% + 盐 0.5% + 酱油 1.5%")
single("嫩豆腐|", 172449, "031304")
add("豆浆|", [(0.07, SOYBEAN, None), (None, WATER, None)], "黄豆 7% + 水（约 1:13）", "031405")
single("腐竹|", 172450, "031507", "USDA 无腐竹，用冻豆腐（koyadofu），宏量相近")
single("毛豆|生", 169282, "042109")
single("毛豆|煮熟", 169283)
single("牛奶|", MILK, C_MILK, "USDA 为美国维 D 强化全脂奶")
single("脱脂牛奶|", MILK_SKIM, "101161x")
add("酸奶|", [(0.93, YOGURT, None), (0.06, SUGAR, None), (0.01, WATER, None)], "原味全脂酸奶 93% + 糖 6%", "103001x")
single("希腊酸奶|", 171304)
single("奶酪|", CHEDDAR, "104001", "USDA 用切达")
single("蛋白粉|", WHEY)

# ---------------------------------------------------------------- 蔬菜
veg("西兰花", 170379, BROCCOLI_B, "045217")
veg("菠菜", 168462, SPINACH_B, "045301")
veg("生菜", LETTUCE, None, C_LETTUCE, raw_as_boiled=True)
veg("白菜", PETSAI, 169980, C_PETSAI)
veg("青菜", PAKCHOI, PAKCHOI_B, C_PAKCHOI)
veg("黄瓜", CUCUMBER, None, C_CUCUMBER, raw_as_boiled=True)
veg("番茄", TOMATO, TOMATO_CK, C_TOMATO)
veg("胡萝卜", CARROT, CARROT_B, C_CARROT)
veg("青椒", 170427, GPEPPER_B, "043124")
veg("茄子", 169228, EGGPLANT_B, "043101x")
vegmix("蘑菇", [(0.5, 169251, None), (0.5, SHIITAKE, None)],
       [(0.5, 169252, None), (0.5, 168435, None)],
       "白蘑菇 50% + 香菇 50%（香菇熟态用无油 stir-fried 条目）", whole_raw="051011")
veg("芹菜", 169988, 169989, "045312")
veg("洋葱", 170000, 170001, "044301")
veg("南瓜", 168448, 168449, "043213")
veg("豆芽", 169957, MUNG_SPROUT_B, "042206")
veg("四季豆", 169961, 169141, "042110")
veg("莲藕", 169250, 168430, "046010")
vegmix("海带", [(0.4, KELP, None), (0.6, WATER, None)], [(0.4, KELP, None), (0.6, WATER, None)],
       "USDA kelp raw 43 kcal，按泡发/鲜海带含水折算：kelp 40% + 水", whole_raw="052002")
single("大蒜|", GARLIC, C_GARLIC)
single("生姜|", GINGER, C_GINGER)
single("葱|", SCALLION, C_SCALLION)

# ---------------------------------------------------------------- 水果
single("苹果|", 171688, "061101x")
single("香蕉|", BANANA, C_BANANA)
single("橙子|", 169097, "064101")
single("葡萄|", 174683, "063101x")
single("西瓜|", 167765, "066201x")
single("草莓|", STRAWBERRY, C_STRAWBERRY)
single("猕猴桃|", 168153, "063909")
single("梨|", 168177, "061201x", "USDA 用 Asian pear")
single("芒果|", MANGO, C_MANGO)
single("蓝莓|", 171711)
single("柚子|", 167754, "064301")
single("牛油果|", 171705, "061227")
single("桃子|", 169928, "062101x")
single("火龙果|", 167750, "065023", "USDA 无火龙果，用同为仙人掌科的 prickly pear")

# ---------------------------------------------------------------- 家常菜
add("西红柿炒鸡蛋|", [(0.65, TOMATO_CK, None), (0.25, EGG, C_EGG), (0.045, OIL, C_OIL), (0.01, SUGAR, None),
                   (0.008, SALT, None), (0.01, SCALLION, C_SCALLION), (None, WATER, None)],
    "番茄 65% + 鸡蛋 25% + 油 4.5% + 糖 1% + 盐 0.8% + 葱")
add("宫保鸡丁|", [(0.48, CHICKEN_BREAST_CK, None), (0.08, PEANUT_ROAST, None), (0.07, OIL, C_OIL),
               (0.12, SCALLION, C_SCALLION), (0.005, CHILI_DRY, C_CHILI_DRY), (0.025, SUGAR, None),
               (0.03, SOY, None), (0.02, VINEGAR, None), (0.015, STARCH, C_STARCH), (0.004, SALT, None),
               (0.01, GARLIC, C_GARLIC), (0.005, GINGER, C_GINGER), (0.01, WINE, None), (None, WATER, None)],
    "熟鸡胸 48% + 花生 8% + 油 7% + 葱段 12% + 干辣椒 + 糖 2.5% + 酱油 3% + 醋 2% + 淀粉 1.5% + 盐 0.4% + 料酒")
add("鱼香肉丝|", [(0.32, TENDERLOIN_CK, None), (0.12, CARROT_B, None), (0.10, WOODEAR, C_WOODEAR),
               (0.08, BAMBOO_B, None), (0.08, OIL, C_OIL), (0.015, MISO, None), (0.003, CHILI_DRY, C_CHILI_DRY),
               (0.03, SUGAR, None), (0.03, VINEGAR, None), (0.02, SOY, None), (0.015, STARCH, C_STARCH),
               (0.015, GARLIC, C_GARLIC), (0.01, GINGER, C_GINGER), (0.02, SCALLION, C_SCALLION),
               (0.003, SALT, None), (None, WATER, None)],
    "熟里脊 32% + 胡萝卜 12% + 木耳 10% + 笋 8% + 油 8% + 豆瓣酱（味噌+辣椒代）+ 糖醋各 3% + 酱油 2% + 淀粉 + 葱姜蒜")
add("麻婆豆腐|", [(0.60, 172448, None), (0.07, PORK_GROUND_CK, None), (0.06, OIL, C_OIL), (0.02, MISO, None),
               (0.005, CHILI_DRY, C_CHILI_DRY), (0.004, SALT, None), (0.01, SOY, None), (0.015, STARCH, C_STARCH),
               (0.008, GARLIC, C_GARLIC), (0.01, SCALLION, C_SCALLION), (None, WATER, None)],
    "豆腐 60% + 熟肉末 7% + 油 6% + 豆瓣酱（味噌代）2% + 辣椒 + 盐 0.4% + 酱油 1% + 淀粉 1.5% + 汤汁")
add("红烧肉|", [(0.80, BELLY, C_BELLY), (0.05, SUGAR, None), (0.04, SOY, None), (0.02, WINE, None),
             (0.01, OIL, C_OIL), (0.01, GINGER, C_GINGER), (0.01, SCALLION, C_SCALLION), (0.003, SALT, None),
             (None, WATER, None)], "五花肉 80% + 冰糖 5% + 酱油 4% + 料酒 2% + 油 1% + 葱姜 + 盐 0.3%")
add("糖醋里脊|", [(0.45, TENDERLOIN_CK, None), (0.12, STARCH, C_STARCH), (0.03, EGG, C_EGG), (0.08, OIL, C_OIL),
               (0.10, SUGAR, None), (0.04, VINEGAR, None), (0.04, KETCHUP, None), (0.003, SALT, None),
               (None, WATER, None)], "熟里脊 45% + 挂糊淀粉 12% + 蛋 3% + 吸油 8% + 糖 10% + 醋 4% + 番茄酱 4%")
add("青椒肉丝|", [(0.30, TENDERLOIN_CK, None), (0.50, GPEPPER_B, None), (0.065, OIL, C_OIL), (0.02, SOY, None),
               (0.01, STARCH, C_STARCH), (0.006, SALT, None), (0.01, WINE, None), (0.005, GARLIC, C_GARLIC),
               (None, WATER, None)], "熟里脊 30% + 青椒 50% + 油 6.5% + 酱油 2% + 淀粉 1% + 盐 0.6%")
add("回锅肉|", [(0.45, BELLY, C_BELLY), (0.10, 167846, None), (0.20, GPEPPER_B, None), (0.05, SCALLION, C_SCALLION),
             (0.04, OIL, C_OIL), (0.03, MISO, None), (0.005, CHILI_DRY, C_CHILI_DRY), (0.004, SALT, None),
             (0.01, SUGAR, None), (0.015, SOY, None), (None, WATER, None)],
    "五花 45% + 熟瘦肉 10% + 青椒 20% + 蒜苗/葱 5% + 油 4% + 豆瓣酱（味噌代）3% + 糖 1% + 酱油 1.5%")
add("酸辣土豆丝|", [(0.82, POTATO, C_POTATO), (0.045, OIL, C_OIL), (0.04, VINEGAR, None), (0.004, CHILI_DRY, C_CHILI_DRY),
                 (0.008, SALT, None), (0.01, SCALLION, C_SCALLION), (0.008, GARLIC, C_GARLIC), (None, WATER, None)],
    "土豆丝 82% + 油 4.5% + 醋 4% + 干辣椒 + 盐 0.8% + 葱蒜")
add("清炒时蔬|", [(0.55, PAKCHOI_B, None), (0.20, SPINACH_B, None), (0.192, BROCCOLI_B, None), (0.04, OIL, C_OIL),
               (0.008, SALT, None), (0.01, GARLIC, C_GARLIC)], "青菜 55% + 菠菜 20% + 西兰花 19.2% + 油 4% + 盐 0.8% + 蒜")
add("地三鲜|", [(0.30, POTATO, C_POTATO), (0.35, EGGPLANT_B, None), (0.15, GPEPPER_B, None), (0.10, OIL, C_OIL),
             (0.02, SOY, None), (0.01, SUGAR, None), (0.01, STARCH, C_STARCH), (0.01, GARLIC, C_GARLIC),
             (0.005, SALT, None), (None, WATER, None)], "土豆 30% + 茄子 35% + 青椒 15% + 吸油 10% + 酱油 2% + 糖 + 淀粉 + 盐 0.5%")
add("水煮鱼|", [(0.18, FISH_CK_CARP, None), (0.27, FISH_CK_TILAPIA, None), (0.055, OIL, C_OIL),
             (0.20, MUNG_SPROUT_B, None), (0.02, MISO, None), (0.01, CHILI_DRY, C_CHILI_DRY), (0.008, SALT, None),
             (0.01, STARCH, C_STARCH), (0.02, 172183, None), (None, WATER, None)],
    "熟鱼片 45% + 红油 5.5% + 豆芽 20% + 豆瓣酱（味噌代）2% + 干辣椒 1% + 盐 0.8% + 淀粉蛋清 + 汤")
add("红烧排骨|", [(0.60, SPARERIB_BR, None), (0.04, SUGAR, None), (0.04, SOY, None), (0.02, WINE, None),
               (0.01, OIL, C_OIL), (0.02, GINGER, C_GINGER), (0.003, SALT, None), (None, WATER, None)],
    "熟排骨（去骨计）60% + 糖 4% + 酱油 4% + 料酒 2% + 油 1% + 姜葱 + 汤汁")
add("可乐鸡翅|", [(0.68, WING_STEW, None), (0.20, COLA, None), (0.03, SUGAR, None), (0.03, SOY, None),
               (0.01, OIL, C_OIL), (0.01, GINGER, C_GINGER), (None, WATER, None)],
    "炖鸡翅 68% + 收汁可乐 20% + 糖 3% + 酱油 3% + 油 1% + 姜")
add("麻辣烫|", [(0.15, PAKCHOI_B, None), (0.08, POTATO_B, None), (0.08, TOFU_FIRM, C_TOFU_N), (0.05, ENOKI, C_ENOKI),
             (0.04, KELP, None), (0.04, BEEF_CK, None), (0.12, RICE_NOODLE_CK, None), (0.03, OIL, C_OIL),
             (0.015, 170189, None), (0.01, SALT, None), (None, WATER, None)],
    "整碗含汤：青菜 15% + 土豆 8% + 豆腐 8% + 金针菇 5% + 海带 4% + 牛肉 4% + 粉 12% + 红油 3% + 麻酱 1.5% + 盐 1% + 汤")
add("黄焖鸡米饭|", [(0.50, RICE_CK, C_RICE_CK), (0.22, THIGH_BR, None), (0.05, SHIITAKE, C_SHIITAKE),
                 (0.05, GPEPPER_B, None), (0.05, POTATO_B, None), (0.03, OIL, C_OIL), (0.025, SOY, None),
                 (0.005, SUGAR, None), (0.004, SALT, None), (None, WATER, None)],
    "米饭 50% + 焖鸡腿肉 22% + 香菇 5% + 青椒 5% + 土豆 5% + 油 3% + 酱油 2.5% + 盐 0.4% + 汤汁")
add("蔬菜沙拉|", [(0.50, LETTUCE, C_LETTUCE), (0.20, CUCUMBER, C_CUCUMBER), (0.20, TOMATO, C_TOMATO),
               (0.05, CARROT, C_CARROT), (0.05, RED_CABBAGE, None)], "生菜 50% + 黄瓜 20% + 番茄 20% + 胡萝卜 5% + 紫甘蓝 5%（不含酱）")
add("凯撒沙拉|", [(0.60, ROMAINE, None), (0.18, CAESAR, None), (0.05, PARMESAN, None), (0.07, CROUTON, None),
               (None, WATER, None)], "罗马生菜 60% + 凯撒酱 18% + 帕玛森 5% + 面包丁 7%")
single("汉堡|", 170694, note="Fast foods, hamburger, single regular patty, with condiments")
single("炸鸡块|", 170718, "091303")
single("薯条|", 170698)
single("披萨|", 173292)
add("寿司|", [(0.82, SUSHI_RICE, None), (0.03, VINEGAR, None), (0.025, SUGAR, None), (0.005, SALT, None),
            (0.08, SALMON_RAW, C_SALMON), (0.01, LAVER, None), (None, CUCUMBER, None)],
    "寿司饭（短粒米饭 82% + 醋 3% + 糖 2.5% + 盐 0.5%）+ 三文鱼 8% + 海苔 1% + 黄瓜")
add("烤串|", [(0.94, LAMB_LEG_CK, None), (0.01, CUMIN, None), (0.01, CHILI_DRY, C_CHILI_DRY), (0.01, SALT, None),
            (0.01, OIL, C_OIL), (0.02, WATER, None)], "烤羊腿肉 94% + 孜然 1% + 辣椒面 1% + 盐 1% + 油 1%", "083304")

# ---------------------------------------------------------------- 零食饮品
single("可乐|", COLA)
single("无糖可乐|", 174850)
single("橙汁|", OJ)
add("奶茶|", [(0.58, TEA, None), (0.15, MILK, C_MILK), (0.04, CREAM, None), (0.08, SUGAR, None), (0.04, TAPIOCA, None),
            (None, WATER, None)], "红茶 58% + 全脂奶 15% + 奶油 4%（代奶精）+ 糖 8% + 珍珠（干木薯粉 4%）+ 水")
single("美式咖啡|", 171890)
add("拿铁|", [(0.80, MILK, C_MILK), (0.20, ESPRESSO, None)], "全脂奶 80% + 浓缩咖啡 20%")
add("啤酒|", [(0.5, 168746, None), (0.5, 168749, None)], "普通啤酒 50% + 淡啤 50%，拟合中国淡色拉格（约 32 kcal）")
single("红酒|", 173190)
single("白酒|", 173664, note="100 proof（50% vol）蒸馏酒")
single("薯片|", 169677)
single("饼干|", 172746, note="saltine crackers")
single("黑巧克力|", 170273)
single("蛋糕|", 174945, note="yellow cake with vanilla frosting")
single("冰淇淋|", 167575)
single("花生|", 174262, "072005", "炒花生米（加盐），USDA dry-roasted with salt")
single("核桃|", 170187, "071004")
single("杏仁|", 170567, "071014")
single("混合坚果|", 170585)
single("蛋白棒|", 173158)

# ---------------------------------------------------------------- 调味
single("食用油|", OIL, C_OIL, "大豆油")
single("黄油|", 173410)
single("白糖|", SUGAR)
single("蜂蜜|", 169640)
single("酱油|", SOY)
single("蚝油|", 174529)
single("料酒|", WINE, note="USDA cooking wine（含盐）")
single("沙拉酱|", MAYO)
single("芝麻酱|", 170189)
single("花生酱|", PB)
single("番茄酱|", KETCHUP)
add("豆瓣酱|", [(0.80, MISO, None), (0.05, CHILI_DRY, C_CHILI_DRY), (0.03, OIL, C_OIL), (0.06, SALT, None),
              (None, WATER, None)], "SR Legacy 无蚕豆辣酱：味噌 80% + 辣椒粉 5% + 油 3% + 盐 6%")
single("盐|", SALT)

# ---------------------------------------------------------------- 美式
single("贝果|", 174899)
single("英式松饼|", 175063)
single("美式松饼|", 175009)
single("华夫饼|", 175039)
single("甜甜圈|", 172758)
single("蓝莓玛芬|", 172765)
single("即食谷物麦片|", 173884)
single("格兰诺拉|", 171646)
add("花生酱果酱三明治|", [(0.55, BREAD_WHITE, None), (0.25, PB, None), (0.20, JAM, None)], "白面包 55% + 花生酱 25% + 果酱 20%")
single("火鸡胸肉片|", TURKEY_DELI)
single("牛肉饼|80/20·生", 174036)
single("牛肉饼|80/20·熟", 171797)
single("牛肉饼|90/10·生", 174030)
single("牛肉饼|90/10·熟", 174031)
add("墨西哥卷饼|", [(0.30, TORTILLA, None), (0.15, RICE_CK, None), (0.15, PINTO_CK, None), (0.15, BEEF_80_CK, None),
                 (0.06, CHEDDAR, None), (0.04, SOUR_CREAM, None), (0.10, SALSA, None), (0.05, ROMAINE, None)],
    "面饼 30% + 米饭 15% + 斑豆 15% + 牛肉末 15% + 切达 6% + 酸奶油 4% + 莎莎酱 10% + 生菜 5%")
single("塔可|", 170689)
single("面粉玉米饼|", TORTILLA)
single("芝士通心粉|", 169770)
add("热狗|", [(0.43, FRANK_BEEF, None), (0.50, BUN, None), (0.04, KETCHUP, None), (0.03, MUSTARD, None)],
    "牛肉热狗肠 43% + 面包 50% + 番茄酱 4% + 芥末酱 3%")
add("火鸡三明治|", [(0.40, BREAD_WHITE, None), (0.30, TURKEY_DELI, None), (0.06, CHEDDAR, None), (0.04, MAYO, None),
                 (0.10, ROMAINE, None), (0.10, TOMATO, None)], "白面包 40% + 火鸡片 30% + 切达 6% + 蛋黄酱 4% + 生菜 10% + 番茄 10%")
single("藜麦|熟", 168917)
single("藜麦|生", 168874)
add("燕麦奶|", [(0.10, OATS, None), (0.01, 171411, None), (None, WATER, None)],
    "燕麦 10% + 油 1% + 水；未计商业产品的钙/维 D/B12 强化")
single("杏仁奶（无糖）|", 174832)
single("切达奶酪|", CHEDDAR, "104005")
single("奶酪棒|", 170847)
single("牛肉干|", 167536)
add("蛋白奶昔（即饮）|", [(0.11, WHEY, None), (0.10, MILK_SKIM, None), (None, WATER, None)],
    "乳清蛋白粉 11% + 脱脂奶 10% + 水；未计商业产品的维生素矿物质强化")
single("芝士蛋糕|", 172711)
single("爆米花|无油", 167959)
single("爆米花|黄油微波", 173141)
add("水果冰沙|", [(0.30, BANANA, C_BANANA), (0.25, STRAWBERRY, C_STRAWBERRY), (0.15, MANGO, C_MANGO), (0.30, OJ, None)],
    "香蕉 30% + 草莓 25% + 芒果 15% + 橙汁 30%")
add("鸡肉凯撒卷|", [(0.35, TORTILLA, None), (0.25, CHICKEN_BREAST_CK, None), (0.18, ROMAINE, None), (0.10, CAESAR, None),
                 (0.03, PARMESAN, None), (None, WATER, None)], "面饼 35% + 烤鸡胸 25% + 生菜 18% + 凯撒酱 10% + 帕玛森 3%")

# per-component nutrient overrides, always applied (nutrient_id -> fdc to take that nutrient from)
SUBS = {
    "紫薯|生": {0: {"1106": 170026}},
    "紫薯|蒸": {0: {"1106": 170093}},
}

# substitutes applied wherever the fdc appears (nutrient missing in the matched entry)
ALL_V = ["1079", "2000", "1106", "1114", "1109", "1178", "1190", "1162"]
FDC_SUBS = {
    175179: {n: 174210 for n in ALL_V},          # shrimp raw -> shrimp mixed species raw
    175180: {n: 171971 for n in ALL_V},          # shrimp cooked -> mixed species, moist heat
    167902: {"1114": 167810, "1109": 167810, "2000": 167810},   # ground pork -> pork composite
    167812: {"1114": 167810},
    167904: {"1114": 168250, "1109": 168250, "2000": 168250},   # tenderloin l&f broiled -> lean roasted
    174185: {"1114": 171952, "1109": 171952},   # carp cooked -> carp raw
    174373: {"1109": 174313},
    171986: {"1106": 173709, "1114": 173709, "1109": 173709},   # tuna no-salt -> tuna canned in water
    175009: {"1079": 172771, "2000": 172771, "1109": 172771},   # pancake recipe -> frozen pancakes
    175039: {"1079": 175038, "2000": 175038, "1109": 175038},   # waffle recipe -> frozen waffles
    168433: {"1079": 168432, "1109": 168432},   # mountain yam steamed -> raw
    168932: {"1079": 169757, "1109": 169757, "1106": 169757, "2000": 169757},  # short-grain -> long-grain cooked
    167754: {"1190": 173033, "2000": 173033, "1109": 173033, "1258": 173033},  # pummelo -> grapefruit
    169442: {"1114": 173998, "1109": 173998},
    169282: {"2000": 168410, "1109": 168410},   # green soybeans -> edamame
    169283: {"2000": 168411, "1109": 168411},
    169980: {"2000": 169979, "1109": 169979},   # pe-tsai boiled -> raw
    172014: {"1106": 168928},
    172450: {"1109": 172448},                   # koyadofu -> firm tofu (vit E)
}

# ---------------------------------------------------------------- emit
def main():
    cache = json.load(open(sys.argv[1]))
    cf = {r["foodCode"]: r for r in csv.DictReader(open(sys.argv[2], encoding="utf-8-sig"))}
    out = {}
    for key, comps, note, whole in K:
        assert key not in out, key
        rem = 1.0 - sum(w for w, _, _ in comps if w is not None)
        usda, cfct = [], []
        for i, (w, f, c) in enumerate(comps):
            w = round(rem if w is None else w, 4)
            assert str(f) in cache, (key, f)
            e = {"fdc_id": f, "description": cache[str(f)]["d"], "weight": w}
            for nid, sf in FDC_SUBS.get(f, {}).items():
                e.setdefault("nutrient_subs", {})[nid] = {"fdc_id": sf, "description": cache[str(sf)]["d"]}
            for nid, sf in SUBS.get(key, {}).get(i, {}).items():
                e.setdefault("nutrient_override", {})[nid] = {"fdc_id": sf, "description": cache[str(sf)]["d"]}
            usda.append(e)
            if c and not whole:
                assert c in cf, (key, c)
                cfct.append({"foodCode": c, "foodName": cf[c]["foodName"], "weight": w, "pairs_usda_index": i})
        if whole:
            assert whole in cf, (key, whole)
            cfct = [{"foodCode": whole, "foodName": cf[whole]["foodName"], "weight": 1.0, "pairs_usda_index": None}]
        s = sum(e["weight"] for e in usda)
        assert abs(s - 1) < 1e-3, (key, s)
        out[key] = {"usda": usda, "cfct": cfct, "note": note}
    json.dump(out, open(sys.argv[3], "w"), ensure_ascii=False, indent=1)
    print(len(out), "keys")


if __name__ == "__main__":
    main()
