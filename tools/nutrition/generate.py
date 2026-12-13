#!/usr/bin/env python3
"""Generate MicronutrientTable.swift from mapping.json + USDA SR Legacy CSVs + CFCT CSV.

Usage:
  python3 -I generate.py <mapping.json> <usda_sr_legacy_csv_dir> <cfct food_composition_full.csv> \
      <out MicronutrientTable.swift> [--diag diag.json] [--write-sources]

Per nutrient and per mapping component:
  * CFCT-preferred nutrients (fiber, cholesterol, Na, K, Ca, Fe, Mg, Zn, vit A, C, E) use the paired
    CFCT row when present and numeric ("Tr" = 0, "—"/empty = missing);
  * otherwise (and for sugars, saturated fat, vit D, B12, folate) USDA is used;
  * if CFCT and USDA differ by >5x with both above a floor, USDA is kept (suspected OCR error);
  * a USDA value missing for a component falls back to its "nutrient_subs" entry, else 0 (logged);
    "nutrient_override" entries are always used for that nutrient (e.g. 紫薯 vitamin A).
  * nutrients added in 1.2 (B1 … chloride, index >= 16) never fall back to 0: if a component lacks the
    value (and no CFCT value replaces it) the whole cell is written as nil (unknown).
Mapping key order is preserved (it follows FoodDatabase order).
"""
import csv, json, re, sys

# (label, USDA nutrient id, CFCT column or None, floor for the 5x cross-check)
NUTRIENTS = [
    ("fiber g", "1079", "dietaryFiber", 0.5),
    ("sugars g", "2000", None, 0),
    ("saturated fat g", "1258", None, 0),
    ("cholesterol mg", "1253", "cholesterol", 5),
    ("sodium mg", "1093", "Na", 20),
    ("potassium mg", "1092", "K", 20),
    ("calcium mg", "1087", "Ca", 20),
    ("iron mg", "1089", "Fe", 0.5),
    ("magnesium mg", "1090", "Mg", 10),
    ("zinc mg", "1095", "Zn", 0.5),
    ("vitamin A ug RAE", "1106", "vitaminA", 10),
    ("vitamin C mg", "1162", "vitaminC", 2),
    ("vitamin D ug", "1114", None, 0),
    ("vitamin E mg (alpha-tocopherol)", "1109", "vitaminE1", 0.5),  # CFCT α-tocopherol column
    ("vitamin B12 ug", "1178", None, 0),
    ("folate ug DFE", "1190", None, 0),
    # ---- 以下为 1.2 新增（追加在末尾，保持 Micro.allCases 顺序）。缺数据输出 nil，不当成 0 ----
    ("thiamin mg", "1165", "thiamin", 0.05),
    ("riboflavin mg", "1166", "riboflavin", 0.05),
    ("niacin mg", "1167", "niacin", 0.5),
    ("vitamin B6 mg", "1175", None, 0),
    ("pantothenic acid mg", "1170", None, 0),
    ("biotin ug", "1176", None, 0),
    ("choline mg", "1180", None, 0),
    ("vitamin K ug (phylloquinone)", "1185", None, 0),
    ("phosphorus mg", "1091", "P", 20),
    ("selenium ug", "1103", "Se", float("inf")),  # 硒含量随产地土壤差异极大（中国多数地区低硒），一律取 CFCT，不做 5 倍校验
    ("iodine ug", "1100", None, 0),
    ("copper mg", "1098", "Cu", 0.05),
    ("manganese mg", "1101", "Mn", 0.1),
    ("chromium ug", "1096", None, 0),
    ("molybdenum ug", "1102", None, 0),
    ("fluoride mg", "1099", None, 0),       # USDA 单位 μg，下面换算成 mg
    ("chloride mg", "1088", None, 0),
]
# 新增的营养素：某个成分（权重 ≥ 2%，饮用水除外）缺 USDA 数据、又没有 CFCT 值可用时，整项输出 nil（未知），不补 0
NULLABLE_FROM = 16
USDA_SCALE = {"1099": 0.001}
MACRO = {"kcal": "1008", "protein": "1003", "fat": "1004", "carbs": "1005"}
CFCT_MACRO = {"kcal": "energyKCal", "protein": "protein", "fat": "fat", "carbs": "CHO"}


def load_usda(d, ids):
    want = {n[1] for n in NUTRIENTS} | set(MACRO.values())
    out = {i: {} for i in ids}
    with open(f"{d}/food_nutrient.csv", newline="") as f:
        for r in csv.DictReader(f):
            if r["fdc_id"] in out and r["nutrient_id"] in want:
                out[r["fdc_id"]][r["nutrient_id"]] = float(r["amount"])
    return out


def cfct_num(s):
    s = (s or "").strip()
    if s in ("Tr", "tr"):
        return 0.0
    m = re.fullmatch(r"\s*(\d+(?:\.\d+)?)\s*\*?\s*", s)
    return float(m.group(1)) if m else None


def fmt(v):
    if v is None:
        return "nil"
    if v == 0 or abs(v) < 0.0005:
        return "0"
    from math import floor, log10
    digits = max(0, 2 - int(floor(log10(abs(v)))))
    s = f"{round(v, digits):.{digits}f}"
    if "." in s:
        s = s.rstrip("0").rstrip(".")
    return s


def main():
    a = sys.argv[1:]
    mapping_path, usda_dir, cfct_csv, out_swift = a[:4]
    diag_path = a[a.index("--diag") + 1] if "--diag" in a else None
    mapping = json.load(open(mapping_path))
    ids = set()
    for v in mapping.values():
        for c in v["usda"]:
            ids.add(str(c["fdc_id"]))
            for s in list(c.get("nutrient_subs", {}).values()) + list(c.get("nutrient_override", {}).values()):
                ids.add(str(s["fdc_id"]))
    usda = load_usda(usda_dir, ids)
    cf = {r["foodCode"]: r for r in csv.DictReader(open(cfct_csv, encoding="utf-8-sig"))}

    rows, sources, diag = [], {}, {"missing": [], "crosscheck": [], "macros": {}}
    for key, v in mapping.items():
        comps = v["usda"]
        whole = next((c for c in v["cfct"] if c["pairs_usda_index"] is None), None)
        paired = {c["pairs_usda_index"]: c for c in v["cfct"] if c["pairs_usda_index"] is not None}
        used_cfct = False
        vals = []
        for ni, (label, nid, col, floor) in enumerate(NUTRIENTS):
            nullable = ni >= NULLABLE_FROM
            scale = USDA_SCALE.get(nid, 1.0)
            # USDA total for this nutrient
            u_tot = 0.0
            u_parts = []
            u_known = []
            for i, c in enumerate(comps):
                n = usda[str(c["fdc_id"])]
                x = n.get(nid)
                if nid in c.get("nutrient_override", {}):
                    x = usda[str(c["nutrient_override"][nid]["fdc_id"])].get(nid)
                elif x is None and nid in c.get("nutrient_subs", {}):
                    x = usda[str(c["nutrient_subs"][nid]["fdc_id"])].get(nid)
                known = x is not None or c["weight"] < 0.02 or c["fdc_id"] == 173647
                u_known.append(known)
                if x is not None:
                    x *= scale
                if x is None:
                    x = 0.0
                    if c["weight"] >= 0.02 and c["fdc_id"] != 173647 and not nullable:
                        diag["missing"].append({"key": key, "nutrient": label, "fdc_id": c["fdc_id"],
                                                "description": c["description"], "weight": c["weight"]})
                u_parts.append(x)
                u_tot += c["weight"] * x
            total = u_tot
            complete = all(u_known)
            if col:
                def check(cv, uv, who):
                    if cv is not None and cv > floor and uv > floor and max(cv, uv) / min(cv, uv) > 5:
                        diag["crosscheck"].append({"key": key, "nutrient": label, "cfct": cv, "usda": round(uv, 3),
                                                   "cfct_code": who["foodCode"], "cfct_name": who["foodName"]})
                        return False
                    return cv is not None
                if whole:
                    cv = cfct_num(cf[whole["foodCode"]].get(col))
                    if check(cv, u_tot, whole):
                        total = cv
                        used_cfct = True
                        complete = True
                else:
                    total = 0.0
                    complete = True
                    for i, c in enumerate(comps):
                        x = u_parts[i]
                        ok = u_known[i]
                        if i in paired:
                            cv = cfct_num(cf[paired[i]["foodCode"]].get(col))
                            if check(cv, x, paired[i]):
                                x = cv
                                ok = True
                                used_cfct = True
                        complete = complete and ok
                        total += c["weight"] * x
            vals.append(total if complete or not nullable else None)
        # macro sanity values
        um = {m: sum(c["weight"] * usda[str(c["fdc_id"])].get(nid, 0) for c in comps) for m, nid in MACRO.items()}
        cm = None
        if whole:
            cm = {m: cfct_num(cf[whole["foodCode"]].get(col)) for m, col in CFCT_MACRO.items()}
        elif paired:
            cm = {}
            for m, col in CFCT_MACRO.items():
                t = 0.0
                for i, c in enumerate(comps):
                    x = cfct_num(cf[paired[i]["foodCode"]].get(col)) if i in paired else None
                    t += c["weight"] * (x if x is not None else usda[str(c["fdc_id"])].get(MACRO[m], 0))
                cm[m] = t
        diag["macros"][key] = {"usda": um, "cfct": cm}
        sources[key] = 3 if used_cfct else 1
        rows.append((key, vals))

    with open(out_swift, "w") as f:
        f.write("// 由《中国食物成分表标准版（第6版）》（经 GitHub Sanotsu/china-food-composition-data 整理）\n")
        f.write("// 与 USDA FoodData Central SR Legacy（公有领域）生成，勿手改；生成脚本见 tools/\n")
        f.write("enum MicronutrientTable {\n")
        f.write("    /// 键：「食物名|状态」；值：每 100 g 可食部，顺序见 Micro.allCases\n")
        f.write("    static let per100: [String: [Double?]] = [\n")
        for key, vals in rows:
            f.write(f'        "{key}": [{", ".join(fmt(x) for x in vals)}],\n')
        f.write("    ]\n\n")
        f.write("    /// 数据来源：1 = USDA，2 = 中国食物成分表，3 = 两者（按营养素取用）\n")
        f.write("    static let source: [String: UInt8] = [\n")
        for key, _ in rows:
            f.write(f'        "{key}": {sources[key]},\n')
        f.write("    ]\n}\n")

    if "--write-sources" in a:
        for key in mapping:
            mapping[key]["sources"] = {1: "usda", 2: "cfct", 3: "usda+cfct"}[sources[key]]
        json.dump(mapping, open(mapping_path, "w"), ensure_ascii=False, indent=1)
    if diag_path:
        diag["values"] = {k: v for k, v in rows}
        diag["sources"] = sources
        json.dump(diag, open(diag_path, "w"), ensure_ascii=False, indent=1)
    print(f"{len(rows)} keys written; {sum(1 for s in sources.values() if s == 3)} use CFCT")


if __name__ == "__main__":
    main()
