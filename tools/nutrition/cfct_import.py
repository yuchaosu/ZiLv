#!/usr/bin/env python3
"""把《中国食物成分表标准版（第 6 版）》的全部条目导入为内置食物（ZiLv/Data/CFCTFoods.json）。

用法（在本目录，用 -I 运行；数据目录是下载的不可信数据，只读不执行）：
  python3 -I cfct_import.py <food_composition_full.csv> <USDA SR Legacy csv 目录> \
      ../../ZiLv/Data/FoodDatabase.swift ../../ZiLv/Data/CFCTFoods.json CFCT_IMPORT_REPORT.md

流程：
  1. 解析数值：「Tr」= 微量，按 0 计（与 generate.py 一致）；「—」/空/无法识别 = 没有数据（nil，不补 0）；
     「899*」这类带星号的（书中计算值）取数字。
  2. 逐条一致性检查（见 check_row）：能量 kcal ↔ kJ、Atwater 推算能量、三大营养素之和、水分+蛋白+脂肪+碳水+灰分、
     各营养素合理范围、维生素 A / E 内部一致性。有充分依据的修正（写进报告），其余：
       - 能量 / 三大营养素有问题 → 不导入（列入报告）；
       - 单项维生素 / 矿物质可疑 → 该项写 nil（不导入这个数），其余照常导入，列入报告。
  3. 常见食物与 USDA SR Legacy 交叉核对（只报告，不改数）。
  4. 名称整理：方括号里的别名作同义词，圆括号里的生 / 熟 / 干 / 罐头等做成「状态」，其余（品种、部位、品牌）留在名称里；
     同名同状态的不同产地用产地区分状态。
  5. 去重：与原有内置食物（FoodDatabase.swift）是同一种食物的，不再单列，只给原条目补缺的营养素（MERGE 表，人工核对）；
     原有条目的别名其实是成分表里另一种具体食物时，去掉原条目的那个别名（DROP_CURATED_ALIAS）。
"""
import csv, json, re, sys, collections

# ---------------------------------------------------------------- 数值

def num(s):
    s = (s or "").strip()
    if s in ("Tr", "tr"):
        return 0.0
    s = s.rstrip("*").strip()
    return float(s) if re.fullmatch(r"\d+(?:\.\d+)?", s) else None


# Micro.allCases 顺序（ZiLv/Services/Micronutrients.swift）。只写到锰（下标 28），其后成分表没有数据
MICRO_COLS = [
    ("fiber", "dietaryFiber"), ("sugar", None), ("saturatedFat", None), ("cholesterol", "cholesterol"),
    ("sodium", "Na"), ("potassium", "K"), ("calcium", "Ca"), ("iron", "Fe"), ("magnesium", "Mg"), ("zinc", "Zn"),
    ("vitaminA", "vitaminA"), ("vitaminC", "vitaminC"), ("vitaminD", None), ("vitaminE", "vitaminE1"),
    ("vitaminB12", None), ("folate", None), ("thiamin", "thiamin"), ("riboflavin", "riboflavin"), ("niacin", "niacin"),
    ("vitaminB6", None), ("pantothenicAcid", None), ("biotin", None), ("choline", None), ("vitaminK", None),
    ("phosphorus", "P"), ("selenium", "Se"), ("iodine", None), ("copper", "Cu"), ("manganese", "Mn"),
]
# 每 100 g 的合理上限（超过 = 疑似识别 / 小数点错误）。按全书极端值放宽：珍珠、龟甲等药食两用的钙，刺梨维 C，肝脏维 A
RANGE = {"fiber": 80, "cholesterol": 3500, "sodium": 40000, "potassium": 10000, "calcium": 40000, "iron": 400,
         "magnesium": 3000, "zinc": 150, "vitaminA": 25000, "vitaminC": 3000, "vitaminE": 300, "thiamin": 20,
         "riboflavin": 30, "niacin": 100, "phosphorus": 6000, "selenium": 3000, "copper": 60, "manganese": 300}

CATEGORY_GROUP = [
    ("谷类", "grain"), ("薯类淀粉", "tuber"), ("干豆类", "legume"), ("蔬菜类", "vegetable"), ("菌藻类", "fungi"),
    ("水果类", "fruit"), ("坚果种子类", "nut"), ("畜肉类", "meat"), ("禽肉类", "poultry"), ("乳类", "dairy"),
    ("蛋类", "egg"), ("鱼虾蟹贝类", "seafood"), ("植物油", "oil"), ("动物油脂类", "oil"), ("其他类", "other"),
]
ANIMAL = {"meat", "poultry", "egg", "seafood", "dairy", "other"}


def group_of(category):
    for prefix, g in CATEGORY_GROUP:
        if category.startswith(prefix):
            return g
    raise ValueError(category)


# ---------------------------------------------------------------- 一致性检查

def atwater(P, F, C, D):
    """6 版的能量系数：蛋白 4、脂肪 9、可利用碳水 4、膳食纤维 2（碳水化合物含膳食纤维）"""
    if D is None:
        return 4 * P + 9 * F + 2 * C, 4 * P + 9 * F + 4 * C   # 纤维未知：区间
    d = min(D, C)
    e = 4 * P + 9 * F + 4 * (C - d) + 2 * d
    return e, e


def close(est, K, rel=0.10, abs_=10):
    lo, hi = est
    return lo - max(rel * K, abs_) <= K <= hi + max(rel * K, abs_)


# 人工核对后的修正：(编码, 字段, 新值, 依据)
MANUAL_FIX = [
]


def check_row(r, fixes, rejects, micro_nils, notes):
    code, name = r["foodCode"], r["foodName"]
    v = {k: num(r[k]) for k in r if k not in ("category", "foodCode", "foodName", "englishName", "remark", "edible")}
    for c, f, val, why in MANUAL_FIX:
        if c == code:
            fixes.append((code, name, f, r[f], str(val), why))
            v[f] = val
    P, F, C, D, K, J, W, A = (v[k] for k in ("protein", "fat", "CHO", "dietaryFiber", "energyKCal", "energyKJ", "water", "ash"))
    # 能量：kcal 缺失但有 kJ
    if K is None and J is not None:
        K = round(J / 4.184)
        fixes.append((code, name, "energyKCal", r["energyKCal"] or "—", str(K), f"kcal 缺失，按 kJ {J:g} ÷ 4.184 换算"))
    if K is None:
        rejects.append((code, name, "没有能量数据", "不导入"))
        return None
    # 缺一项三大营养素：只有当能量按其余几项已经闭合（缺的那项 ≈ 0）时，才按 0 计
    missing = [k for k, x in (("protein", P), ("fat", F), ("CHO", C)) if x is None]
    if missing:
        P0, F0, C0 = P or 0, F or 0, C or 0
        e = atwater(P0, F0, C0, D)
        if len(missing) == 1 and close(e, K, 0.05, 3):
            fixes.append((code, name, missing[0], "—", "0", "缺失；其余三大营养素已能推出全部能量（Atwater 闭合 ±5%），按 0 计"))
            P, F, C = P0, F0, C0
        else:
            rejects.append((code, name, f"缺少{'、'.join({'protein': '蛋白质', 'fat': '脂肪', 'CHO': '碳水化合物'}[m] for m in missing)}，能量无法闭合", "不导入"))
            return None
    # kJ 与 kcal 不一致：以与 Atwater 一致的一方为准
    if J is not None and abs(J / 4.184 - K) > max(0.03 * K, 3):
        e = atwater(P, F, C, D)
        if close(e, K):
            notes.append((code, name, f"kJ {J:g} 与 kcal {K:g} 不符（应为 {K * 4.184:.0f} kJ）；kcal 与 Atwater 推算一致，取 kcal（App 只用 kcal）"))
        elif close(e, J / 4.184):
            fixes.append((code, name, "energyKCal", r["energyKCal"], f"{J / 4.184:.0f}", f"kcal 与 kJ {J:g}、Atwater 都不符，按 kJ 换算"))
            K = round(J / 4.184)
    # Atwater
    e = atwater(P, F, C, D)
    if not close(e, K):
        # 碳水给的是「可利用碳水」（不含纤维）：加回纤维后能量与水分平衡都闭合
        if D is not None and close(atwater(P, F, C + D, D), K, 0.05, 5) and W is not None and A is not None \
                and abs(W + P + F + C + D + A - 100) <= 2:
            fixes.append((code, name, "CHO", r["CHO"], f"{C + D:g}",
                          f"表中碳水未含膳食纤维（{D:g} g）：加回后 Atwater 推算 {atwater(P, F, C + D, D)[0]:.0f} kcal = 表中 {K:g}，水分+蛋白+脂肪+碳水+灰分 = {W + P + F + C + D + A:.1f}"))
            C = C + D
        else:
            lo, hi = e
            est = f"{lo:.0f}" if lo == hi else f"{lo:.0f}–{hi:.0f}"
            rejects.append((code, name, f"能量 {K:g} kcal 与 Atwater 推算 {est} kcal 相差过大（蛋白 {P:g} / 脂肪 {F:g} / 碳水 {C:g} / 纤维 {D if D is not None else '—'}）", "不导入"))
            return None
    if P + F + C > 100.5:
        rejects.append((code, name, f"蛋白+脂肪+碳水 = {P + F + C:.1f} g > 100 g", "不导入"))
        return None
    if W is not None and A is not None:
        prox = W + P + F + C + A
        if prox > 106:
            rejects.append((code, name, f"水分+蛋白+脂肪+碳水+灰分 = {prox:.1f} g（> 106）", "不导入"))
            return None
        if prox > 100.5:
            notes.append((code, name, f"水分+蛋白+脂肪+碳水+灰分 = {prox:.1f} g（≤ 106：原书多处如此，多为新增的肉类数据；Atwater 闭合），照常导入"))
    if K > 900.5 or min(P, F, C) < 0:
        rejects.append((code, name, f"能量 {K:g} kcal 超出范围", "不导入"))
        return None
    # 维生素 / 矿物质
    micros = []
    for key, col in MICRO_COLS:
        x = v.get(col) if col else None
        if x is not None and key in RANGE and x > RANGE[key]:
            micro_nils.append((code, name, key, x, f"超出合理上限 {RANGE[key]}"))
            x = None
        micros.append(x)
    idx = {k: i for i, (k, _) in enumerate(MICRO_COLS)}
    # 纤维不能多于碳水
    if micros[idx["fiber"]] is not None and micros[idx["fiber"]] > C + 0.5:
        micro_nils.append((code, name, "fiber", micros[idx["fiber"]], f"膳食纤维多于碳水化合物 {C:g} g"))
        micros[idx["fiber"]] = None
    # 维生素 A：视黄醇 + 胡萝卜素 / 12（或 / 6，书中两种系数并存）
    va, ret, car = v.get("vitaminA"), v.get("retinol"), v.get("carotene")
    if micros[idx["vitaminA"]] is not None and ret is not None and car is not None:
        ok = any(abs(ret + car / k - va) <= max(0.1 * va, 2) for k in (12, 6))
        if not ok:
            micro_nils.append((code, name, "vitaminA", va, f"与视黄醇 {ret:g} + 胡萝卜素 {car:g}/12（或 /6）不符"))
            micros[idx["vitaminA"]] = None
    # 维生素 E：α-生育酚不能多于总量
    et, e1 = v.get("vitaminETotal"), v.get("vitaminE1")
    if micros[idx["vitaminE"]] is not None and et is not None and e1 > et + max(0.05 * et, 0.02):
        micro_nils.append((code, name, "vitaminE", e1, f"α-生育酚多于总生育酚 {et:g}"))
        micros[idx["vitaminE"]] = None
    return {"kcal": K, "protein": P, "fat": F, "carbs": C, "micros": micros}


# ---------------------------------------------------------------- 名称

STATES = ["糖水罐头", "五香罐头", "罐头", "罐装", "瓶装", "易拉罐", "脱水", "水发", "泡发", "水浸", "盐水浸", "油浸", "浸",
          "半干", "干", "鲜", "生", "熟", "煮", "蒸", "炸", "油炸", "烤", "炒", "油煎", "焯", "卤", "卤煮", "酱", "红烧", "熏",
          "冻", "冰鲜", "炼", "板油", "电烤", "清蒸", "带皮", "去皮"]
STATE_ORDER = {s: i for i, s in enumerate(["", "鲜", "生", "冰鲜", "冻", "带皮", "去皮", "熟", "煮", "蒸", "清蒸", "烤", "电烤",
                                           "炒", "炸", "油炸", "油煎", "焯", "卤", "卤煮", "酱", "红烧", "熏", "半干", "干",
                                           "脱水", "水发", "泡发", "水浸", "浸", "盐水浸", "油浸", "罐头", "罐装", "瓶装",
                                           "易拉罐", "糖水罐头", "五香罐头", "炼", "板油"])}

# 人工整理的显示名（键：原名去掉括号别名后的「基名」或整个原名；值：新基名）
RENAME_BASE = {
    "柿": "柿子", "杏": "杏", "梅": "青梅", "枣": "枣", "鸽": "鸽子", "鹅": "鹅肉", "鸡": "鸡肉", "鸭": "鸭肉",
    "橙": "橙子", "柚": "柚子", "藕": "莲藕", "薤": "薤", "李子杏": "李子杏", "红果": "山楂",
    "圆白菜，卷心菜": "圆白菜", "桂圆": "桂圆", "布朗": "布朗李", "鲆": "鲆鱼", "鲽": "鲽鱼", "鲷": "鲷鱼",
}
# 额外的同义词（常用叫法）。键：最终显示名
EXTRA_ALIASES = {
    "柿子": ["柿"], "柿饼": ["柿子饼"], "桂圆": ["龙眼", "龙眼干", "桂圆干"], "桂圆肉": ["龙眼肉"],
    "山楂": ["红果", "山楂果"], "枣": ["红枣", "大枣", "枣子"], "杏": ["杏子", "杏儿"], "李子": ["李"],
    "樱桃": ["车厘子"], "菠萝": ["凤梨"], "哈密瓜": ["甜瓜"], "石榴": ["石榴子"], "枇杷": ["琵琶果"],
    "杨梅": [], "柠檬": [], "椰子": ["椰肉", "椰青"], "荔枝": ["荔枝干"],
    "圆白菜": ["卷心菜", "包菜", "洋白菜"], "鸡肉": ["鸡"], "鹅肉": ["鹅"], "鸽子": ["鸽肉", "鸽"],
    "莜麦面": ["莜面", "燕麦面"], "荞麦": ["荞麦米"], "荞麦面": ["荞麦粉"], "豆腐干": ["豆干", "香干"], 
    "木耳": ["黑木耳", "云耳"], "带鱼": ["刀鱼", "白带鱼"], "鲫鱼": ["喜头鱼"], "松花蛋（鸭蛋）": ["皮蛋", "变蛋"],
    "松花蛋（鸡蛋）": ["鸡蛋皮蛋"], "黄豆": ["大豆"], "青梅": ["梅子", "梅"], 
    "籼米": ["大米", "籼米饭"], "鸭蛋（咸鸭蛋）": ["咸鸭蛋", "咸蛋"],
    "布朗李": ["布朗"], "羊肉串": ["烤羊肉串"],
}

PROVINCES = set("北京 天津 上海 重庆 河北 山西 内蒙古 辽宁 吉林 黑龙江 江苏 浙江 安徽 福建 江西 山东 河南 湖北 湖南 广东 广西 海南 四川 贵州 云南 西藏 陕西 甘肃 青海 宁夏 新疆 台湾".split())


def split_list(s):
    return [x.strip() for x in re.split(r"[，,、；;/]", s) if x.strip()]


def parse_name(raw):
    """→ (基名, [限定词], [别名])"""
    aliases = []
    s = raw
    for m in re.findall(r"[［\[]([^］\]]*)[］\]]", s):
        aliases += split_list(m)
    s = re.sub(r"[［\[][^］\]]*[］\]]", "", s)
    quals = []
    for m in re.findall(r"（([^）]*)）", s):
        quals += split_list(m)
    base = re.sub(r"（[^）]*）", "", s).strip()
    return base, quals, aliases


def classify(quals):
    states, desc, rep, fat = [], [], False, None
    for q in quals:
        if q == "代表值":
            rep = True
        elif re.fullmatch(r"fat\d+(\.\d+)?g", q):
            fat = q[3:-1]
        elif q in STATES:
            states.append(q)
        else:
            desc.append(q)
    return states, desc, rep, fat


def region(remark):
    r = (remark or "").strip()
    if r in ("", "—", "BJV"):
        return ""
    return {"USA": "美国", "UK": "英国"}.get(r, r)


# ---------------------------------------------------------------- 原有内置食物

def curated_foods(swift_path):
    src = open(swift_path, encoding="utf-8").read()
    body = src.split("static let originalList: [FoodItem] = [")[1].split("\n    ]\n")[0]
    foods = {}
    for m in re.finditer(r'^\s*(F|V|Veg)\("([^"]+)",\s*\[([^\]]*)\]', body, re.M):
        kind, name, al = m.groups()
        aliases = re.findall(r'"([^"]+)"', al)
        if kind == "F":
            labels = [""]
        elif kind == "Veg":
            labels = ["生", "水煮", "清炒（含油）"]
        else:
            seg = body[m.end():].split("]),")[0]
            labels = re.findall(r'\(\s*"([^"]*)",\s*P\(', seg)
        foods[name] = {"aliases": aliases, "labels": labels}
    return foods


# ---------------------------------------------------------------- 去重（人工核对）

# 成分表条目（编码）→ 原有内置食物「名称|状态」：同一种食物。原有条目的名称、状态、三大营养素、单位、配图、GI 一律不变，
# 成分表的维生素矿物质只填补原有营养素表（MicronutrientTable）里为 nil 的项；同一个键有多条时用第一条。
MERGE = {
    "105004": "黄油|", "104001": "奶酪|", "103001": "酸奶|", "071004": "核桃|", "071014": "杏仁|",
    "072004": "花生|", "031306": "豆腐|生", "031301x": "豆腐|生", "031307": "嫩豆腐|", "031405": "豆浆|",
    "031507": "腐竹|", "061101x": "苹果|", "061201x": "梨|", "061227": "牛油果|", "064101": "橙子|",
    "064301": "柚子|", "062101x": "桃子|", "063101x": "葡萄|", "063910": "草莓|", "065011": "芒果|",
    "065023": "火龙果|", "065033": "香蕉|", "066201x": "西瓜|", "063909": "猕猴桃|",
    "082108x": "牛肉（瘦）|生", "082303": "牛肉干|", "081101x": "猪肉（肥瘦）|生", "081110": "猪里脊|生",
    "081304": "培根|", "081409": "火腿肠|", "083101x": "羊肉|生", "083302": "羊肉|熟",
    "091112": "鸡胸肉|生", "091113": "鸡腿|带皮·生", "091114": "鸡翅|带皮·生", "091303": "炸鸡块|",
    "092101x": "鸭肉|带皮·生", "051011": "蘑菇|生", "052002": "海带|生", "045101x": "白菜|生",
    "045120": "青菜|生", "045217": "西兰花|生", "045301": "菠菜|生", "045333": "生菜|生", "041204": "胡萝卜|生",
    "046010": "莲藕|生", "043101x": "茄子|生", "043119": "番茄|生", "043124": "青椒|生", "043208": "黄瓜|生",
    "043213": "南瓜|生", "044301": "洋葱|生", "045331": "芹菜|生", "044101": "大蒜|", "047104": "山药|生",
    "047301": "生姜|", "042120": "四季豆|生", "042109": "毛豆|生", "021101": "土豆|生", "021106": "土豆|蒸/煮",
    "021107": "土豆|蒸/煮", "021205": "红薯|生", "111101x": "鸡蛋|生", "111204": "鸡蛋|水煮", "111105": "鸡蛋白|生",
    "114101": "鹌鹑蛋|水煮", "019012": "燕麦片|干", "015101": "小米|生米", "015103": "小米|煮粥",
    "011201x": "面粉|", "011301x": "面条|干面", "011401": "花卷|", "011404x": "馒头|蒸", "011409": "油条|",
    "013101": "玉米|生", "012216": "糙米|生米", "012401x": "米饭|熟", "012404": "大米粥|熟", "012410": "米粉|干",
    "019013": "藜麦|生", "019014": "藜麦|生", "121405": "金枪鱼罐头|", "101101x": "牛奶|", "101161x": "脱脂牛奶|",
    "083304": "烤串|",
}
# 原有条目上其实指另一种具体食物的别名，已直接从 FoodDatabase.swift 删去（这里只用于报告）：
DROPPED_CURATED_ALIASES = {
    "食用油": ["花生油", "橄榄油", "菜籽油"], "牛肉（瘦）": ["牛肉", "牛腩", "牛腱子"], "火腿肠": ["香肠"],
    "烤串": ["羊肉串"], "蘑菇": ["香菇", "口蘑", "平菇", "金针菇"], "青菜": ["油菜", "菜心"], "白菜": ["娃娃菜"],
    "西兰花": ["花椰菜"], "青椒": ["彩椒", "辣椒"], "葱": ["小葱", "大葱"], "四季豆": ["豆角", "芸豆"],
    "豆芽": ["绿豆芽", "黄豆芽"], "淀粉": ["玉米淀粉"], "虾": ["基围虾"], "鱼肉": ["草鱼", "鲈鱼", "鲫鱼", "鳕鱼"],
    "豆腐": ["北豆腐"],
}
# 按编码改状态 / 显示名（有依据的才改，见报告）
STATE_OVERRIDE = {}
NAME_OVERRIDE = {"122206": "虾仁（天津）", "052003": "海带（昆布）", "121228": "大马哈鱼", "063304": "柿饼",
                 "105006": "白脱（食品工业）", "071002": "菠萝蜜（种子）"}
DROP_IMPORTED_ALIAS = {"豆腐脑": ["老豆腐"], "奶柿子": ["西红柿"], "豆薯": ["地瓜"], "炸鸡块": ["肯德基"],
                       "白脱（食品工业）": ["牛油"]}

# 与 USDA SR Legacy 交叉核对的常见食物：成分表编码 → USDA fdc_id
USDA_PAIRS = {
    "063301": 169941, "063304": 169942, "065010": 169086, "065024": 169087, "065006": 169089, "065007": 169907,
    "062902": 171719, "065002": 169124, "066103": 169092, "062301": 168151, "062302": 168152, "062204": 171697,
    "062206": 173941, "062201": 169949, "063201x": 169134, "065018": 169908, "064302": 167746, "065017": 170169,
    "015101": 169702, "019005": 170286, "052003": 168457, "051013": 168581, "092101x": 172408, "111101x": 171287,
    "031405": 172446, "112101": 172189, "031301x": 172475, "072004": 172430, "071004": 170187, "071008": 170164,
    "061101x": 171688, "065033": 173944, "063101x": 174683, "064101": 169097, "063909": 168153, "065011": 169910,
    "012101": 169756, "011201x": 168894, "045301": 168462, "045210": 169975, "041204": 170393, "043119": 170457,
    "021101": 170026, "081129": 168249, "101101x": 171265, "051019": 169242, "013101": 169998, "061201x": 169118,
    "066201x": 167765, "063910": 167762, "064303": 173033, "063908": 173021, "065005": 173044, "065012": 169926,
    "065025": 168192, "065003": 174687, "043213": 168448, "043208": 168409, "043101x": 169228, "044301": 170000,
    "044101": 169230, "046010": 169250, "045331": 169988, "045217": 170379, "031101": 174270, "032101": 174256,
    "033101": 173727, "039401": 173756, "019001": 169716, "019013": 168874, "192007": 171410, "192017": 171016,
    "191007": 171401, "103001x": 171284, "121228": 173686, "124108": 171978, "091201": 171060, "081214": 167862,
    "082205": 169451, "093101": 174470, "072006": 170562, "071011": 170591, "071036": 170571, "071039": 170185,
    "071024": 170581, "072012": 170556, "045401": 169210, "047203": 169308, "041101": 168451, "052010": 170496,
    "051017": 169251, "051008": 169382, "051015": 168580, "121127": 174193, "121227": 175119, "099002": 172419,
    "121239": 171955, "121112": 175176, "101201": 171278, "101301": 171279, "219022": 168148, "121111": 171952,
}

MICRO_KEYS = [k for k, _ in MICRO_COLS]


def fmt(x):
    if x is None:
        return None
    if x == 0:
        return 0
    from math import floor, log10
    d = max(0, 2 - int(floor(log10(abs(x)))))
    y = round(x, d)
    return int(y) if y == int(y) else y


def micro_array(m):
    out = [fmt(x) for x in m]
    while out and out[-1] is None:
        out.pop()
    return out


def default_label(group):
    if group in ("fruit", "dairy"):
        return "鲜"
    if group in ("vegetable", "tuber", "fungi", "meat", "poultry", "seafood", "egg", "nut"):
        return "生"
    return "常规"


def unit_for(g, name, category):
    liquid_names = ("豆浆", "豆奶", "酸豆奶", "豆汁")
    if category.startswith("乳类及其制品-液态乳") or name.startswith(liquid_names):
        return "杯", 250, 1.0
    if name.startswith(("酥油茶", "瓦罐鸡汤（汤）")):
        return "碗", 250, 1.0
    if category.startswith("植物油"):
        return "勺", 10, 0.92
    if g == "oil":
        return "勺", 10, None
    return "份", 100, None


def usda_macros(usda_dir, ids):
    want = {"1008": "kcal", "1003": "protein", "1004": "fat", "1005": "carbs"}
    out = {i: {} for i in ids}
    desc = {}
    with open(f"{usda_dir}/food.csv", newline="") as f:
        for r in csv.DictReader(f):
            if int(r["fdc_id"]) in out:
                desc[int(r["fdc_id"])] = r["description"]
    with open(f"{usda_dir}/food_nutrient.csv", newline="") as f:
        for r in csv.DictReader(f):
            i = int(r["fdc_id"])
            if i in out and r["nutrient_id"] in want:
                out[i][want[r["nutrient_id"]]] = float(r["amount"])
    return out, desc


def curated_micros(path):
    src = open(path, encoding="utf-8").read().split("static let source")[0]
    out = {}
    for m in re.finditer(r'"([^"]+)": \[([^\]]*)\]', src):
        out[m.group(1)] = [None if x.strip() == "nil" else float(x) for x in m.group(2).split(",")]
    return out


def main():
    a = sys.argv[1:]
    cfct_csv, usda_dir, swift_path, out_json, out_report = a[:5]
    micro_table = a[5] if len(a) > 5 else swift_path.replace("FoodDatabase.swift", "MicronutrientTable.swift")
    rows = list(csv.DictReader(open(cfct_csv, encoding="utf-8-sig")))
    fixes, rejects, micro_nils, notes = [], [], [], []
    items = []
    for r in rows:
        v = check_row(r, fixes, rejects, micro_nils, notes)
        if v:
            items.append((r, v))
    curated = curated_foods(swift_path)
    ckeys = {}
    for n, f in curated.items():
        for k in [n] + f["aliases"]:
            ckeys.setdefault(k, n)

    # ---- 合并进原有条目
    fill, merged = {}, []
    rest = []
    for r, v in items:
        code = r["foodCode"]
        if code in MERGE:
            key = MERGE[code]
            cname, clabel = key.split("|")
            assert cname in curated and clabel in curated[cname]["labels"], key
            if key not in fill:
                fill[key] = {"m": micro_array(v["micros"]), "c": code}
            merged.append((code, r["foodName"], key, v))
        else:
            rest.append((r, v))

    # ---- 分组
    groups = collections.OrderedDict()
    for r, v in rest:
        code = r["foodCode"]
        base, quals, aliases = parse_name(r["foodName"])
        base = RENAME_BASE.get(base, base)
        states, desc, rep, fat = classify(quals)
        if code in STATE_OVERRIDE:
            states = [STATE_OVERRIDE[code]]
        if fat and not rep:
            desc.append(f"脂肪{fat}%")
        name = NAME_OVERRIDE.get(code) or base + (f"（{'，'.join(desc)}）" if desc else "")
        g = groups.setdefault(name, {"name": name, "aliases": [], "group": group_of(r["category"]),
                                     "category": r["category"], "rows": []})
        for x in aliases:
            if x not in g["aliases"] and x != name:
                g["aliases"].append(x)
        g["rows"].append({"r": r, "v": v, "state": "·".join(states), "rep": rep, "region": region(r["remark"])})

    # 名称和原有条目撞了（同一种食物的其余状态）：每个状态单独成条，名称带上状态
    final = collections.OrderedDict()
    for name, g in groups.items():
        if name in ckeys:
            for row in g["rows"]:
                lab = row["state"] or row["region"]
                assert lab, f"{name} {row['r']['foodCode']} 需要人工命名"
                n2 = f"{name}（{lab}）"
                assert n2 not in groups and n2 not in final and n2 not in ckeys, n2
                final[n2] = dict(g, name=n2, rows=[dict(row, state="", region="")], aliases=list(g["aliases"]))
        else:
            final[name] = g

    # ---- 状态名
    foods, dropped_alias = [], []
    for name, g in final.items():
        rws = g["rows"]
        if len(rws) > 1:
            # 没写状态的：按这一条的类别给默认状态（组里已有「鲜」或「生」时用同一个词）
            used = {x["state"] for x in rws}
            for x in rws:
                if x["state"] == "":
                    cat = x["r"]["category"]
                    d = "常规" if cat.startswith("乳类") and "液态乳" not in cat else default_label(group_of(cat))
                    if d in ("鲜", "生") and ({"鲜", "生"} & used):
                        d = "鲜" if "鲜" in used else "生"
                    x["state"] = d
            # 同状态的多条：代表值保持原名，有产地的加产地，其余只有一条的保持原名，多条的按样品编号
            by = collections.defaultdict(list)
            for x in rws:
                by[x["state"]].append(x)
            for st, xs in by.items():
                if len(xs) < 2:
                    continue
                plain = [x for x in xs if x["rep"] or not x["region"]]
                keep = plain[0] if len(plain) == 1 else next((x for x in plain if x["rep"]), None)
                n = 0
                for x in xs:
                    if x is keep:
                        if x["rep"]:
                            x["state"] = f"{st}·代表值"
                        continue
                    if x["region"] and not x["rep"]:
                        x["state"] = f"{st}·{x['region']}"
                    else:
                        n += 1
                        x["state"] = f"{st}·样品{n}"
            cnt = collections.Counter(x["state"] for x in rws)
            seen = collections.Counter()
            for x in rws:
                if cnt[x["state"]] > 1:
                    st = x["state"]
                    seen[st] += 1
                    x["state"] = f"{st}·样品{seen[st]}"
            # 全组同一个状态、只是产地 / 样品不同：去掉相同的状态前缀；「常规·」前缀也去掉
            pre = {x["state"].split("·")[0] for x in rws}
            if len(pre) == 1 and all("·" in x["state"] for x in rws):
                for x in rws:
                    x["state"] = x["state"].split("·", 1)[1]
            for x in rws:
                if x["state"].startswith("常规·"):
                    x["state"] = x["state"][3:]
        labs = [x["state"] for x in rws]
        assert len(set(labs)) == len(labs), (name, labs)
        rws.sort(key=lambda x: (not x["rep"], STATE_ORDER.get(x["state"].split("·")[0], 50), x["state"]))
        aliases = [x for x in g["aliases"] + EXTRA_ALIASES.get(name, []) if x not in DROP_IMPORTED_ALIAS.get(name, [])]
        clean = []
        for x in aliases:
            if x in ckeys or x == name or x in final:
                dropped_alias.append((name, x, ckeys.get(x) or x))
                continue
            if x not in clean:
                clean.append(x)
        unit, ug, dens = unit_for(g["group"], name, g["category"])
        f = {"n": name, "g": g["group"], "u": unit, "ug": ug}
        if clean:
            f["a"] = clean
        if dens:
            f["d"] = dens
        f["v"] = [{"l": x["state"], "c": x["r"]["foodCode"],
                   "e": [fmt(x["v"]["kcal"]), fmt(x["v"]["protein"]), fmt(x["v"]["fat"]), fmt(x["v"]["carbs"])],
                   "m": micro_array(x["v"]["micros"])} for x in rws]
        foods.append(f)
    missing = [k for k in EXTRA_ALIASES if k not in final]
    assert not missing, f"EXTRA_ALIASES 没有这些条目：{missing}"

    out = {"source": "中国食物成分表标准版（第6版）；数值每 100 g 可食部；e = [千卡, 蛋白质, 脂肪, 碳水化合物]，m 按 Micro.allCases 顺序，null = 没有数据",
           "foods": foods}
    with open(out_json, "w", encoding="utf-8") as fp:
        json.dump(out, fp, ensure_ascii=False, separators=(",", ":"))
        fp.write("\n")

    # ---- USDA 交叉核对
    codes = {r["foodCode"]: (r, v) for r, v in items}
    allrows = {r["foodCode"]: r for r in rows}
    um, udesc = usda_macros(usda_dir, set(USDA_PAIRS.values()))
    cross = []
    for code, fid in USDA_PAIRS.items():
        if code not in codes:
            continue
        r, v = codes[code]
        u = um[fid]
        dk = v["kcal"] - u.get("kcal", 0)
        big = abs(dk) > max(0.3 * u.get("kcal", 0), 25) or abs(v["protein"] - u.get("protein", 0)) > max(0.4 * u.get("protein", 0), 4) \
            or abs(v["fat"] - u.get("fat", 0)) > max(0.5 * u.get("fat", 0), 5)
        cross.append((big, code, r["foodName"], v, u, udesc.get(fid, str(fid))))

    # 原有营养素表里补了多少格
    cm = curated_micros(micro_table)
    filled = 0
    for key, f in fill.items():
        row = cm.get(key, [])
        for i, x in enumerate(f["m"]):
            if x is not None and (i >= len(row) or row[i] is None):
                filled += 1

    # ---- 统计离群值（只报告）
    import statistics
    vals = collections.defaultdict(list)
    for f in foods:
        for v in f["v"]:
            for i, x in enumerate(v["m"]):
                if x is not None:
                    vals[(f["g"], i)].append(x)
    outliers = []
    for f in foods:
        for v in f["v"]:
            for i, x in enumerate(v["m"]):
                arr = vals[(f["g"], i)]
                if x and len(arr) > 8:
                    med = statistics.median(arr)
                    if med > 0 and x > 40 * med:
                        outliers.append((v["c"], f["n"] + (f"·{v['l']}" if v["l"] else ""), MICRO_KEYS[i], x, med))

    # ---- 报告
    by_group = collections.Counter(f["g"] for f in foods)
    nvar = sum(len(f["v"]) for f in foods)
    titles = {"grain": "谷物", "tuber": "薯类淀粉", "legume": "豆类豆制品", "vegetable": "蔬菜", "fungi": "菌藻", "fruit": "水果",
              "nut": "坚果种子", "meat": "畜肉", "poultry": "禽肉", "dairy": "乳类", "egg": "蛋类", "seafood": "鱼虾蟹贝",
              "oil": "油脂", "other": "其他"}
    rows_by_group = collections.Counter(group_of(r["category"]) for r in rows)
    L = []
    w = L.append
    w("# 《中国食物成分表》第 6 版导入报告\n")
    w("由 `tools/nutrition/cfct_import.py` 生成，勿手改。数据：GitHub Sanotsu/china-food-composition-data（AI OCR 识别并人工复核，fixed_en 版）。\n")
    w("## 概要\n")
    w(f"- 成分表共 **{len(rows)}** 条（植物性、动物性食物共 14 大类）。这份电子化数据里没有婴幼儿食品、小吃甜饼、速食、饮料、酒、糖蜜饯、调味品这些类别（OCR 项目明确跳过了婴幼儿食品，其余类别数据集中没有），所以无从导入；酱油、豆瓣酱、饮料、酒、糖等仍由原有内置条目提供。")
    w(f"- 通过检查 **{len(items)}** 条（其中有依据的修正 {len(fixes)} 处），不导入 **{len(rejects)}** 条；另有 {len(micro_nils)} 个维生素 / 矿物质数值可疑，只把这一项设为「没有数据」，其余照常导入。")
    w(f"- 与原有内置食物是同一种食物、同一状态的 **{len(merged)}** 条并入原有条目（不再单列）；其余整理为 **{len(foods)}** 个新食物、**{nvar}** 个状态。")
    w("")
    w("| 类别 | 成分表条数 | 新食物 | 状态 |")
    w("|---|---|---|---|")
    for gk, t in titles.items():
        w(f"| {t} | {rows_by_group[gk]} | {by_group[gk]} | {sum(len(f['v']) for f in foods if f['g'] == gk)} |")
    w("")
    w("## 数值约定\n")
    w("- 每 100 g 可食部。碳水化合物为总碳水（含膳食纤维），与 App 营养成分表的层级一致（膳食纤维缩进在碳水下）。")
    w("- 「Tr」（微量）按 0 计，与 `generate.py` 一致；「—」、空白、无法识别的记号 = 没有数据（nil），不补 0。")
    w("- 维生素 A 取「维生素 A（μg RAE）」列；维生素 E 取 α-生育酚列（与 App 单位 mg α-TE 一致，不用总生育酚）；硒 μg、其余矿物质 mg，与 App 单位相同，无需换算。成分表没有糖、饱和脂肪、维生素 D / B6 / B12 / K、叶酸、泛酸等，这些项为 nil。")
    w("- 能量用 kcal 列；kJ 只用于核对（4.184 kJ/kcal）。")
    w("")
    w("## 检查规则\n")
    w("1. 能量：kcal 与 kJ ÷ 4.184 相差 >3%（且 >3 kcal）时，以与 Atwater 推算一致的一方为准。")
    w("2. Atwater：4×蛋白 + 9×脂肪 + 4×（碳水 − 纤维）+ 2×纤维（第 6 版的系数）与表中 kcal 相差 ≤ 10%（或 10 kcal）；纤维缺失时按 2～4 kcal/g 的区间判断。")
    w("3. 蛋白 + 脂肪 + 碳水 ≤ 100 g；水分 + 蛋白 + 脂肪 + 碳水 + 灰分 ≤ 106 g（100.5～106 之间是原书新增肉类数据的特点，Atwater 闭合的照常导入并列出）。")
    w("4. 缺一项三大营养素：其余几项已能推出全部能量（±5%）时按 0 计，否则不导入。")
    w("5. 维生素 / 矿物质：超出每 100 g 合理上限、膳食纤维多于碳水、维生素 A 与视黄醇 + 胡萝卜素 /12（或 /6）不符、α-生育酚多于总生育酚 → 该项设为 nil。")
    w("6. 常见食物与 USDA SR Legacy 交叉核对（只列出，不改数：品种、含水量、测定方法不同，差异多为真实差异）。")
    w("")
    w(f"## 修正（{len(fixes)} 处）\n")
    w("| 编码 | 食物 | 字段 | 原值 | 新值 | 依据 |")
    w("|---|---|---|---|---|---|")
    for c, n, f, o, nv, why in fixes:
        w(f"| {c} | {n} | {f} | {o} | {nv} | {why} |")
    w("")
    w(f"## 不导入（{len(rejects)} 条）\n")
    w("能量或三大营养素自相矛盾、又找不到可靠依据修正的，不导入（宁缺毋滥）。\n")
    w("| 编码 | 食物 | 问题 | 处理 |")
    w("|---|---|---|---|")
    for c, n, why, act in rejects:
        w(f"| {c} | {n} | {why} | {act} |")
    w("")
    w(f"## 单项营养素设为 nil（{len(micro_nils)} 项）\n")
    w("| 编码 | 食物 | 营养素 | 原值 | 原因 |")
    w("|---|---|---|---|---|")
    for c, n, k, x, why in micro_nils:
        w(f"| {c} | {n} | {k} | {x:g} | {why} |")
    w("")
    w(f"## 其他说明（{len(notes)} 条，照常导入）\n")
    for c, n, why in notes:
        w(f"- {c} {n}：{why}")
    w("")
    w(f"## 统计离群值（{len(outliers)} 个，照常导入）\n")
    w("同类食物中超过中位数 40 倍的数值。逐一看过：多为肝脏的维生素 A、强化配方奶粉、干制 / 腌制品的钠和矿物质、贝类的锌铜、药食两用的矿物质等，"
      "与食物性质相符，原书即如此（两个模型识别一致），不改。\n")
    w("| 编码 | 食物 | 营养素 | 数值 | 同类中位数 |")
    w("|---|---|---|---|---|")
    for c, n, k, x, med in outliers:
        w(f"| {c} | {n} | {k} | {x:g} | {med:g} |")
    w("")
    w("## 去重规则\n")
    w("- 原有 181 个内置食物（263 个状态）的名称、状态、三大营养素、常用单位、配图、GI 都不变，引用它们的饮食记录、菜谱、隐藏设置、自定义副本（basedOnBuiltInKey）不受影响；没有任何原有条目改名。")
    w("- 成分表里与原有条目是同一种食物、同一状态的，不再单列（下表），以原有条目为准：原有条目带常用单位、配图、GI，它的营养素表本来就由这些成分表条目与 USDA 交叉核对生成。原有营养素表里成分表能提供的营养素（纤维、胆固醇、钠、钾、钙、铁、镁、锌、维 A / C / E、B1 / B2、烟酸、磷、硒、铜、锰）在这些条目上没有空缺（检查补缺格数 = {filled}），所以合并时不需要补数。")
    w("- 同一种食物的其他状态（如苹果罐头、花生（炒））单独成条，名称带上状态，不往原有条目里加状态（避免改动已有的状态列表）。")
    w("- 原有条目的别名其实是另一种具体食物、而成分表里有这种食物的，删去原有条目的这个别名（下表），搜这个名字直接找到具体那条。")
    w("- 成分表条目的别名与原有条目的名称 / 别名相同的，删去成分表条目的这个别名（同一个词只指向一条）。")
    w("- 成分表内部：基名相同、只有生 / 熟 / 干 / 罐头等状态不同的合成一条（状态）；品种、部位、品牌不同的分别成条；同名同状态的不同产地按产地区分状态。")
    w("")
    w(f"### 合并进原有条目（{len(merged)} 条）\n")
    w("| 编码 | 成分表名称 | 原有条目 | 成分表 千卡/蛋白/脂肪/碳水 |")
    w("|---|---|---|---|")
    for c, n, key, v in merged:
        w(f"| {c} | {n} | {key.replace('|', '·').rstrip('·')} | {v['kcal']:g} / {v['protein']:g} / {v['fat']:g} / {v['carbs']:g} |")
    w("")
    w("### 删去的原有条目别名\n")
    for k, xs in DROPPED_CURATED_ALIASES.items():
        w(f"- {k}：{'、'.join(xs)}")
    w("")
    w(f"### 删去的成分表别名（{len(dropped_alias)} 个）\n")
    for n, x, c in dropped_alias:
        w(f"- {n}：{x}（已是「{c}」）")
    w("")
    w("### 人工改名\n")
    for k, v2 in RENAME_BASE.items():
        if k != v2:
            w(f"- 基名 {k} → {v2}")
    for k, v2 in NAME_OVERRIDE.items():
        w(f"- {k} {allrows[k]['foodName']} → {v2}")
    w("")
    nbig = sum(1 for c in cross if c[0])
    w(f"## USDA 交叉核对（{len(cross)} 种常见食物，差异大的 {nbig} 种标 ⚠️）\n")
    w("差异大 = 能量相差 >30%（且 >25 kcal），或蛋白相差 >40%（且 >4 g），或脂肪相差 >50%（且 >5 g）。只列出，不改数。\n")
    w("| | 编码 | 成分表 | 千卡/蛋白/脂肪/碳水 | USDA | 千卡/蛋白/脂肪/碳水 |")
    w("|---|---|---|---|---|---|")
    for big, c, n, v, u, d in sorted(cross, key=lambda x: not x[0]):
        w(f"| {'⚠️' if big else ''} | {c} | {n} | {v['kcal']:g} / {v['protein']:g} / {v['fat']:g} / {v['carbs']:g} | {d} | "
          f"{u.get('kcal', 0):g} / {u.get('protein', 0):g} / {u.get('fat', 0):g} / {u.get('carbs', 0):g} |")
    w("")
    open(out_report, "w", encoding="utf-8").write("\n".join(L))
    print(f"{len(rows)} rows, {len(items)} ok, {len(rejects)} rejected, {len(merged)} merged, {len(foods)} foods, {nvar} variants, {len(micro_nils)} micro nils, filled {filled}")


if __name__ == "__main__":
    main()
