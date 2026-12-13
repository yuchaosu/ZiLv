#!/usr/bin/env python3
"""生成 ZiLv/Data/Additives/additives.json（添加剂 / 配料词典）。

只用 python3 标准库；读 PDF 需要 poppler 的 pdftotext（-raw 模式）。
原始文件不进仓库，下载地址、日期与校验和见同目录 README.md。

用法（务必带 -I，源文件目录与脚本目录分开）：
    python3 -I build_additives.py <源文件目录> <输出 json> [--report <报告路径>]

源文件目录结构：
    gb2760/gb2760.pdf                  GB 2760-2024 全文
    uk/uk.html                         英国 FSA Approved additives and E numbers 页面
    fda-FoodSubstances-xls/data.xls    FDA Substances Added to Food（CSV 格式的 .xls 下载）
    fda-color-xls/data.xls             FDA Color Additive Status List（同上）
    fda-GRASNotices-xls/data.xls       FDA GRAS Notices（同上）

只保存事实字段：名称、编号、功能类别、各地许可状态、CFR 条款号。不复制任何说明性文字。
"""

import csv
import html
import io
import json
import os
import re
import subprocess
import sys
import unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
CJK = re.compile(r"[㐀-鿿]")

# ---------------------------------------------------------------- 通用小工具


def squeeze(s):
    """去掉所有空白（pdftotext -raw 在每个字之间都加了空格）"""
    return re.sub(r"\s+", "", s)


def norm_cn(s):
    s = unicodedata.normalize("NFKC", s)
    s = s.replace("а", "α").replace("а", "α")  # 西里尔字母 а 误作 α
    s = s.replace("［", "[").replace("］", "]").replace("“", "").replace("”", "").replace("\"", "")
    s = s.replace("，", ",").replace("、", "、")
    return s


def en_key(s):
    """英文名的比对键：小写，只留字母数字；英式拼写换成美式"""
    t = unicodedata.normalize("NFKC", s).lower()
    t = t.replace("’", "'")
    for a, b in (("sulph", "sulf"), ("aluminium", "aluminum"), ("colour", "color"), ("oxidised", "oxidized"),
                 ("isomerised", "isomerized"), ("caesium", "cesium"), ("fibre", "fiber"), ("ise ", "ize ")):
        t = t.replace(a, b)
    return re.sub(r"[^a-z0-9]", "", t)


def norm_code(raw):
    """INS / E 编号规范化：'E 160a(ii)' → '160aii'，与 App 内 IngredientText.normalizeCode 一致"""
    t = unicodedata.normalize("NFKC", raw).lower().strip()
    t = re.sub(r"^\s*(ins|e)\s*(no\.?)?\s*-?\s*", "", t)
    t = re.sub(r"[\s()\-.]", "", t)
    return t if re.fullmatch(r"[0-9]{3,4}[a-z]?(i{1,3}|iv|v|vi)?", t) else ""


def code_root(c):
    return re.match(r"[0-9]+", c).group(0) if c and c[0].isdigit() else c


def code_parents(c):
    """'160aii' → ['160aii', '160a', '160']"""
    out = [c]
    r = re.sub(r"(i{1,3}|iv|v|vi)$", "", c)
    if r != c and r:
        out.append(r)
    d = code_root(c)
    if d not in out:
        out.append(d)
    return out


def split_top(s, seps=",、;"):
    """按顶层（不在括号里）的分隔符切开；数字间的逗号（1,2-丙二醇）不切"""
    out, buf, depth = [], "", 0
    for i, ch in enumerate(s):
        if ch in "([（【":
            depth += 1
        elif ch in ")]）】":
            depth = max(0, depth - 1)
        if ch in seps and depth == 0:
            if ch == "," and len(buf.strip()) == 1 and CJK.match(buf.strip()):
                buf += ch  # “单,双甘油脂肪酸酯”“辛,癸酸甘油酯”
                continue
            p = s[i - 1] if i > 0 else ""
            n = s[i + 1] if i + 1 < len(s) else ""
            if ch == "," and p.isdigit() and n.isdigit():
                buf += ch
                continue
            out.append(buf)
            buf = ""
            continue
        buf += ch
    out.append(buf)
    return [x.strip() for x in out if x.strip()]


def strip_outer(s):
    s = s.strip()
    while s and s[0] in "([" and s[-1] in ")]":
        s = s[1:-1].strip()
    return s


# ---------------------------------------------------------------- GB 2760-2024

GB_FUNC_CAT = {
    "酸度调节剂": "acidity", "抗结剂": "other", "消泡剂": "other", "抗氧化剂": "antioxidant", "漂白剂": "bleaching",
    "膨松剂": "leavening", "胶基糖果中基础剂物质": "other", "着色剂": "colorant", "护色剂": "bleaching", "乳化剂": "emulsifier",
    "酶制剂": "other", "增味剂": "flavorEnhancer", "面粉处理剂": "other", "被膜剂": "other", "水分保持剂": "other",
    "营养强化剂": "other", "防腐剂": "preservative", "稳定剂和凝固剂": "thickener", "稳定剂": "thickener", "凝固剂": "thickener",
    "甜味剂": "sweetener", "增稠剂": "thickener", "食品用香料": "flavoring", "香料": "flavoring", "加工助剂": "other",
    "食品工业用加工助剂": "other", "其他": "other", "胶基糖果中基础剂": "other", "稳定和凝固剂": "thickener",
    "胶姆糖基础剂": "other",
}


GASES = {"二氧化碳", "液体二氧化碳", "氮气", "氧化亚氮", "氩气", "氦气", "氧气", "氢气"}


def category_for(cn_name, funcs):
    if cn_name in GASES or cn_name.startswith("液体二氧化碳"):
        return "other"  # 包装 / 充填气体：GB 2760 功能栏虽写防腐剂等，归到“其他”
    first = funcs[0] if funcs else "其他"
    cat = GB_FUNC_CAT.get(first, "other")
    name = cn_name or ""
    if cat == "sweetener" and name.endswith("醇"):
        cat = "sugarAlcohol"
    if first == "水分保持剂" and "磷酸" in name:
        cat = "phosphate"
    if cat == "other" and "磷酸" in name and ("水分保持剂" in funcs):
        cat = "phosphate"
    return cat


def pdf_text(pdf):
    out = subprocess.run(["pdftotext", "-raw", pdf, "-"], check=True, capture_output=True)
    return out.stdout.decode("utf-8", "replace")


HEADER = re.compile(r"^GB2760—2024")


def clean_line(line):
    s = squeeze(norm_cn(line))
    s = HEADER.sub("", s)
    s = re.sub(r"^表A\.1\(续\)", "", s)
    return s


def cn_part(s):
    """一段“中文名+英文名”里的中文名：到最后一个汉字为止，再带上紧跟的右括号"""
    last = -1
    for i, ch in enumerate(s):
        if CJK.match(ch):
            last = i
    if last < 0:
        return "", s
    j = last + 1
    while j < len(s) and s[j] in ")]）】":
        j += 1
    # “(简称BHA)”“(又名维生素C)”“(又名司盘80)]”：括号没配上时，往后补到配上为止（最多 12 个字符）
    def unbalanced(t):
        return t.count("(") + t.count("[") - t.count(")") - t.count("]")
    if unbalanced(s[:j]) > 0:
        k = j
        while k < len(s) and k - j <= 12 and unbalanced(s[:k]) > 0:
            k += 1
        if unbalanced(s[:k]) == 0:
            j = k
    return s[:j], s[j:]


def parse_gb_index(lines):
    """附录 F 索引：全部 A.1 添加剂的中文名（用来确定 A.1 里每一条名称从哪一行开始）"""
    start = None
    for i, l in enumerate(lines):
        if squeeze(l).startswith("食品添加剂中文名称INS号页码"):
            start = i + 1
    names, cur, open_ = [], None, False
    for l in lines[start:]:
        s = clean_line(l)
        if not s:
            continue
        if CJK.search(s):
            name, tail = cn_part(s)
            if open_ and cur is not None:
                cur += name
            else:
                if cur:
                    names.append(cur)
                cur = name
            open_ = tail == ""
        else:
            open_ = False
    if cur:
        names.append(cur)
    return [n for n in names if n]


def loose(s):
    return s.replace("、", "").replace(",", "").replace("包括", "").replace("-", "")


def match_index(cn, idx):
    """A.1 里的名称对上索引：完全一致；或索引里的名称被截断（括号不配对）而 A.1 的以它开头；或只差一个错字"""
    if not cn:
        return None
    lc = loose(cn)
    for n in idx:
        ln = loose(n)
        if ln == lc:
            return n
    for n in idx:
        ln = loose(n)
        unbalanced = ln.count("(") + ln.count("[") > ln.count(")") + ln.count("]")
        if unbalanced and len(ln) >= 6 and lc.startswith(ln) and lc.count("(") + lc.count("[") == lc.count(")") + lc.count("]"):
            return cn
    for n in idx:
        ln = loose(n)
        if len(ln) == len(lc) and len(ln) >= 4 and sum(a != b for a, b in zip(ln, lc)) == 1 and ln[0] == lc[0]:
            return n
    return None


def parse_gb_a1(lines, index_names):
    idx = set(index_names)
    start = next(i for i, l in enumerate(lines) if squeeze(l).startswith("GB2760—2024表A.1食品添加剂的允许使用品种"))
    end = next(i for i, l in enumerate(lines) if i > start and squeeze(l).startswith("GB2760—2024附录B"))
    out, misses = [], []
    i = start
    while i < end:
        s = clean_line(lines[i])
        if not s.startswith("CNS号"):
            i += 1
            continue
        # 编号：CNS 行到“功能”行之间
        j, code_txt = i, ""
        while j < end and not clean_line(lines[j]).startswith("功能"):
            code_txt += clean_line(lines[j])
            j += 1
        func_txt = clean_line(lines[j])[2:]
        k = j + 1
        while k < end and not clean_line(lines[k]).startswith("食品分类号") and CJK.search(clean_line(lines[k])) \
                and len(clean_line(lines[k])) < 30 and "、" in func_txt[-1:]:
            func_txt += clean_line(lines[k])
            k += 1
        m = re.search(r"INS号(.*)$", code_txt)
        ins_txt = m.group(1) if m else ""
        ins = [x.strip() for x in ins_txt.split(",") if x.strip()]
        funcs = [f for f in split_top(func_txt, "、,") if f]
        # 名称：往回找若干行，取中文部分与附录 F 索引一致的那一种（索引里折行的长名称只有前半段）
        best = None
        for back in range(1, 26):
            cand = "".join(c for c in (clean_line(lines[x]) for x in range(i - back, i)) if not c.isdigit())
            cand = re.sub(r"(?<=[\u4e00-\u9fff])\d\)(?=,)", "", cand)  # 脚注标记“磷酸7)”
            cn, en = cn_part(cand)
            hit = match_index(cn, idx)
            if hit:
                best = (hit, en)
                break
        if best is None:
            misses.append(clean_line(lines[i - 1]))
            best = cn_part(clean_line(lines[i - 1]))
        cn, en = best
        out.append({"cn": cn, "en_raw": en, "ins": ins, "funcs": funcs})
        i = k
    return out, misses


NOT_ALIAS = {"提取物", "天然", "合成", "浸膏", "油", "酊", "粉", "液", "结晶", "固体", "液体"}


def parse_cn_name(full):
    """'苯甲酸及其钠盐(包括苯甲酸,苯甲酸钠)' → 主名、别名、组成（包括…）"""
    full = full.strip()
    aliases, parts = [], []
    main, inner = full, ""
    # 末尾配对的括号
    if full and full[-1] in ")]":
        depth = 0
        for i in range(len(full) - 1, -1, -1):
            ch = full[i]
            if ch in ")]}":
                depth += 1
            elif ch in "([{":
                depth -= 1
                if depth == 0:
                    if i > 0:
                        main, inner = full[:i], full[i + 1:-1]
                    break
    if inner:
        if inner.startswith("包括"):
            inner = inner[2:]
        if inner.startswith("又名") or inner.startswith("简称"):
            for p in split_top(inner[2:]):
                if p.startswith("简称"):
                    p = p[2:]
                aliases.append(p)
        elif "," in inner or "又名" in inner or main.endswith("类") or "及其" in main or main.endswith("盐"):
            for p in split_top(inner):
                parts.append(p)
        elif inner.endswith("法") or inner.endswith("生产"):
            aliases.append(main + inner)  # “焦糖色(普通法)” → “焦糖色普通法”
            main = main + "(" + inner + ")"
        elif len(inner) <= 8 and inner not in NOT_ALIAS and CJK.search(inner):
            # “氮气(液氮)”：括号里是另一个名称
            aliases.append(inner)
    tops = split_top(main, ",")
    if len(tops) > 1 and not parts:
        parts = tops
    aliases = [a.strip("“”\"") for a in aliases]
    aliases = [a for a in aliases if a and not (a.isascii() and len(a) < 3) and len(a) <= 24]
    return main, aliases, parts


def split_en(en_raw):
    t = re.sub(r"-(?=[a-z])", "-", en_raw)
    return [p for p in split_top(t, ",") if re.search(r"[a-zA-Z]{3}", p)]


def gb_records(a1):
    """A.1 条目 → 记录；“包括”的组成与 INS 编号一一对应（或都没有编号）时拆成单独的记录"""
    recs = []
    for e in a1:
        cn = e["cn"].replace("单,双", "单双").replace("辛,癸", "辛癸").replace("单、双", "单双")
        main, aliases, parts = parse_cn_name(cn)
        ins = e["ins"]
        en_parts = split_en(e["en_raw"])
        en_keys = [en_key(x) for x in en_parts] + [en_key(e["en_raw"])]
        no_codes = all(not norm_code(c) for c in ins)
        if len(parts) > 1 and (len(parts) == len(ins) or no_codes):
            ens = en_parts if len(en_parts) == len(parts) else [None] * len(parts)
            cs = ins if len(ins) == len(parts) else [""] * len(parts)
            for p, c, en in zip(parts, cs, ens):
                pm, pal, _ = parse_cn_name(p)
                recs.append({"cn": pm, "syn": pal, "codes": [norm_code(c)] if norm_code(c) else [],
                             "funcs": e["funcs"], "enkeys": [en_key(en)] if en else [], "group": main})
        else:
            codes = [norm_code(c) for c in ins if norm_code(c)]
            syn = list(aliases)
            pmains = []
            for p in parts:
                pm, pal, pparts = parse_cn_name(p)
                pmains.append(pm)
                syn += [pm] + pal + [parse_cn_name(x)[0] for x in pparts]
            name = main if "," not in main else pmains[0]
            recs.append({"cn": name, "syn": syn, "codes": codes, "funcs": e["funcs"], "enkeys": en_keys, "group": None})
    for r in recs:
        r["syn"] = list(dict.fromkeys(x for x in r["syn"] if x and x != r["cn"]))
    return recs


def parse_gb_tables(lines):
    """附录 B（香料）与附录 C（加工助剂、酶制剂）的中文名"""
    sq = [clean_line(l) for l in lines]

    def find(prefix, after=0):
        return next(i for i, s in enumerate(sq) if i > after and s.startswith(prefix))

    b2 = find("表B.2允许使用的食品用天然香料名单", 200)
    b3 = find("表B.3允许使用的食品用合成香料名单", b2)
    c1 = find("表C.1可在各类食品加工过程中使用", b3)
    c2 = find("表C.2需要规定功能和使用范围的加工助剂名单", c1)
    c3 = find("表C.3食品用酶制剂及其来源名单", c2)
    d = find("附录D", c3)

    flavors = []
    for i in range(b2, c1):
        m = re.match(r"^\d+([NS]\d{3,4})(.*)$", sq[i])
        if not m:
            continue
        rest = m.group(2)
        # 名称折行：下一行不是新序号、也没有英文时接上
        cn, en = cn_part(rest)
        if not cn:
            continue
        fema = ""
        fm = re.search(r"(\d{4})$", en)
        if fm:
            fema = fm.group(1)
        flavors.append({"code": m.group(1), "cn": cn, "enkey": en_key(re.sub(r"\d{4}$|—$", "", en)), "fema": fema})

    def rows(lo, hi):
        """按序号（1、2、3…）切出表格的行，序号不连续的行（续行、页眉、备注）接到上一行"""
        out, cur, n = [], None, 1
        for i in range(lo, hi):
            t = sq[i]
            if t.startswith(str(n)) and len(t) > len(str(n)):
                rest = t[len(str(n)):]
                if re.match(r"^[\u3400-\u9fffA-Za-zα-ωDL0-9(]", rest):
                    if cur is not None:
                        out.append(cur)
                    cur, n = rest, n + 1
                    continue
            if t == str(n):
                if cur is not None:
                    out.append(cur)
                cur, n = "", n + 1
                continue
            if cur is not None and not t.startswith("序号") and not t.startswith("表C"):
                cur += t
        if cur is not None:
            out.append(cur)
        return out

    def name_of(row):
        m = re.match(r"^([A-Za-zα-ω0-9,\-'()]*?[\u3400-\u9fff][^A-Za-z]*?)(?=[a-zA-Z]|$)", row)
        if not m:
            return "", ""
        cn = m.group(1)
        en = re.split(r"[\u3400-\u9fff]", row[len(cn):])[0]
        while cn and not re.search(r"[\u3400-\u9fff)]$", cn):
            cn = cn[:-1]
        return cn, en

    aids = []
    for lo, hi in ((c1, c2), (c2, c3)):
        for row in rows(lo + 1, hi):
            cn, en = name_of(row)
            cn = re.sub(r"(?<=[\u3400-\u9fff])\d+\)$", "", cn)  # 脚注标记“磷酸10)”
            if cn and len(cn) <= 24 and cn not in ("维生素",):
                aids.append({"cn": cn, "enkey": en_key(en)})
    enzymes = set()
    for row in rows(c3 + 1, d):
        cn, en = name_of(row)
        cn = re.sub(r"^\d+", "", cn)
        m = re.match(r"^(.*?酶)", cn)
        if m and len(m.group(1)) >= 2:
            enzymes.add(m.group(1))
    return flavors, aids, sorted(enzymes)


# 配料表上常见、但上面几个来源没有给出的写法（本项目整理的别名，只用于匹配）
EXTRA_ALIASES = {
    "340iii": ["tripotassium phosphate", "potassium phosphate tribasic"], "339iii": ["trisodium phosphate"],
    "339ii": ["disodium phosphate", "disodium hydrogen phosphate"], "339i": ["monosodium phosphate", "sodium dihydrogen phosphate"],
    "341iii": ["tricalcium phosphate"], "341ii": ["dicalcium phosphate"], "341i": ["monocalcium phosphate"],
    "340ii": ["dipotassium phosphate"], "340i": ["monopotassium phosphate"],
    "450i": ["sodium acid pyrophosphate", "sapp"], "450iii": ["tetrasodium pyrophosphate"], "451i": ["sodium tripolyphosphate", "stpp"],
    "452i": ["sodium hexametaphosphate"], "554": ["硅铝酸钠"], "503ii": ["ammonium bicarbonate"], "476": ["pgpr", "polyglycerol polyricinoleate"],
    "472e": ["datem"], "481i": ["sodium stearoyl lactylate"], "482i": ["calcium stearoyl lactylate"], "160c": ["paprika extract", "paprika oleoresin"],
    "1442": ["hydroxypropyl distarch phosphate"], "1414": ["acetylated distarch phosphate"], "1450": ["sodium starch octenyl succinate"],
}


def gb_aids(aids, enzymes):
    out = []
    for a in aids:
        main, al, parts = parse_cn_name(a["cn"].replace("单,双", "单双"))
        if main.endswith("及液氨"):
            al.append("液氨")
            main = main[:-3]
        out.append({"cn": main, "syn": al + parts, "enkeys": [a["enkey"]] if a["enkey"] else []})
    for z in enzymes:
        z = z.strip("-")
        if len(z) < 3 or re.search(r"[为从或包括编码]", z):
            continue
        out.append({"cn": z, "syn": [], "enkeys": [], "enzyme": True})
    return out


def gb_flavors(flavors):
    out = []
    for f in flavors:
        main, al, parts = parse_cn_name(f["cn"])
        if not main or not CJK.search(main):
            continue
        out.append({"cn": main, "syn": [a for a in al if CJK.search(a)], "enkeys": [f["enkey"]] if f["enkey"] else [],
                    "code": f["code"], "fema": f["fema"]})
    return out


# ---------------------------------------------------------------- 英国 FSA 许可添加剂与 E 编号（欧盟状态的依据）

UK_SECTION_CAT = {"Colours": "colorant", "Preservatives": "preservative", "Antioxidants": "antioxidant",
                  "Sweeteners": "sweetener", "Emulsifiers, stabilisers, thickeners and gelling agents": "emulsifier",
                  "Others": "other"}


def uk_category(section, code, name):
    cat = UK_SECTION_CAT.get(section, "other")
    n = name.lower()
    root = int(code_root(code)) if code_root(code).isdigit() else 0
    if cat == "sweetener" and (n.endswith("itol") or "itol " in n or "syrup" in n or "isomalt" in n):
        return "sugarAlcohol"
    if cat == "emulsifier" and (any(w in n for w in ("gum", "alginat", "carrageenan", "pectin", "cellulose", "agar",
                                                      "seaweed", "konjac", "gelatin", "starch", "glucomannan", "curdlan",
                                                      "soybean hemicellulose", "polydextrose")) or 400 <= root <= 418 or 460 <= root <= 469):
        return "thickener"
    if cat == "other":
        if 260 <= root <= 299 or 325 <= root <= 337 or 350 <= root <= 385 or 500 <= root <= 530 or root in (575, 574, 507, 513):
            return "acidity"
        if 338 <= root <= 343 or 450 <= root <= 452 or root == 541:
            return "phosphate"
        if 620 <= root <= 641:
            return "flavorEnhancer"
        if 1400 <= root <= 1452:
            return "thickener"
    return cat


def parse_uk(path):
    t = open(path, encoding="utf-8").read()
    t = re.sub(r"<script.*?</script>", "", t, flags=re.S)
    s = re.sub(r"<[^>]+>", "|", t)
    s = html.unescape(s)
    toks = [x.strip() for x in s.split("|") if x.strip()]
    start = toks.index("2. Colours")
    recs, section, cur = [], None, None
    for x in toks[start:]:
        if x.startswith("Back to top"):
            break
        m = re.match(r"^\d+\. (.+)$", x)
        if m:
            section = m.group(1)
            cur = None
            continue
        if re.match(r"^\d+\.\d+ ", x) or x in ("E numbers", "Additives") or len(x) > 120:
            continue
        m = re.match(r"^E\s?(\d{3,4}[a-z]?)(\((i{1,3}|iv|v)\))?$", x)
        if m:
            cur = {"code": norm_code(m.group(1) + (m.group(3) or "")), "names": [], "section": section, "eu": "p", "gb": "p", "subs": []}
            recs.append(cur)
            continue
        if cur is None:
            continue
        if "not permitted for use in Northern Ireland" in x:
            cur["eu"] = "x"
            continue
        x = re.sub(r"^l(?=[a-z])", "I", x).replace("’", "'").replace("\xad", "")
        sm = re.match(r"^\((i{1,3}|iv|v)\)\s*(.+)$", x)
        if sm:
            cur["subs"].append((cur["code"] + sm.group(1), [n.strip() for n in sm.group(2).split(";") if n.strip()]))
            continue
        cur["names"] += [n.strip(" ;") for n in x.split(";") if n.strip(" ;")]
    # 只在北爱尔兰（即欧盟）许可、英国本土不许可：E960d
    if "E 960d glucosylated steviol glycosides" in s:
        recs.append({"code": "960d", "names": ["Glucosylated steviol glycosides"], "section": "Sweeteners", "eu": "p", "gb": "n", "subs": []})
    out = []
    for r in recs:
        if not r["names"] and r["subs"]:
            r["names"] = [r["subs"][0][1][0]]
        out.append(r)
        for c, names in r["subs"]:
            out.append({"code": c, "names": names, "section": r["section"], "eu": r["eu"], "gb": r["gb"], "subs": [], "parent": r["code"]})
    return out


def en_variants(name, commas=True):
    """'Cyclamic acid and its Na and Ca salts' → 还能比对的写法"""
    out = [name]
    m = re.match(r"^(.*?) and its .*salts?$", name, re.I)
    if m:
        out.append(m.group(1))
    m = re.match(r"^(.*?)\s*\((.+)\)$", name)
    if m:
        out += [m.group(1)] + ([m.group(2)] if commas else [])
    if commas and "," in name:
        out += [p.strip() for p in name.split(",")]
    return [o for o in out if o]


# ---------------------------------------------------------------- FDA

ADDITIVE_EFFECTS = {
    "ANTICAKING AGENT OR FREE-FLOW AGENT": "other", "ANTIMICROBIAL AGENT": "preservative", "ANTIOXIDANT": "antioxidant",
    "COLOR OR COLORING ADJUNCT": "colorant", "CURING OR PICKLING AGENT": "bleaching", "DOUGH STRENGTHENER": "other",
    "DRYING AGENT": "other", "EMULSIFIER OR EMULSIFIER SALT": "emulsifier", "FIRMING AGENT": "thickener",
    "FLAVOR ENHANCER": "flavorEnhancer", "FLOUR TREATING AGENT": "other", "FORMULATION AID": "other", "HUMECTANT": "other",
    "LEAVENING AGENT": "leavening", "LUBRICANT OR RELEASE AGENT": "other", "NON-NUTRITIVE SWEETENER": "sweetener",
    "OXIDIZING OR REDUCING AGENT": "other", "PH CONTROL AGENT": "acidity", "PROCESSING AID": "other",
    "PROPELLANT": "other", "SEQUESTRANT": "other", "SOLVENT OR VEHICLE": "other", "STABILIZER OR THICKENER": "thickener",
    "SURFACE-ACTIVE AGENT": "emulsifier", "SURFACE-FINISHING AGENT": "other", "SYNERGIST": "other", "TEXTURIZER": "thickener",
    "MASTICATORY SUBSTANCE": "other",
}
DIRECT_PARTS = {"172", "173", "180", "181", "182", "184"}
FLAVOR_REGS = {"172.510", "172.515", "172.520", "172.530", "172.535", "172.560", "182.10", "182.20", "182.40", "182.50", "182.60"}
EFFECT_PRIORITY = ["NON-NUTRITIVE SWEETENER", "ANTIMICROBIAL AGENT", "ANTIOXIDANT", "CURING OR PICKLING AGENT",
                   "EMULSIFIER OR EMULSIFIER SALT", "STABILIZER OR THICKENER", "TEXTURIZER", "FIRMING AGENT", "PH CONTROL AGENT",
                   "LEAVENING AGENT", "SURFACE-ACTIVE AGENT"]


def fda_category(effects, cfr):
    for p in EFFECT_PRIORITY:
        if p in effects:
            return ADDITIVE_EFFECTS[p]
    if "COLOR OR COLORING ADJUNCT" in effects and any(x.split(".")[0] in ("73", "74") for x in cfr):
        return "colorant"
    return "other"


def read_fda_csv(path, header="CAS Reg No"):
    t = open(path, encoding="latin-1").read()
    m = re.search(r"^" + re.escape(header), t, re.M)
    return list(csv.DictReader(io.StringIO(t[m.start():])))


def cell(v):
    v = (v or "").strip()
    m = re.match(r'^=T\("(.*)"\)$', v)
    return (m.group(1) if m else v).strip()


def fda_names(r, name_col="Substance", other_col="Other Names"):
    names = [re.sub(r"--\s*PROHIBITED.*$", "", cell(r.get(name_col, ""))).strip()]
    other = html.unescape(r.get(other_col, "") or "")
    names += [re.sub(r"<[^>]+>", "", x).replace("♦", "").strip() for x in re.split(r"<br\s*/?>", other)]
    return [n for n in names if n]


def parse_fda_substances(path):
    out = []
    for r in read_fda_csv(path):
        regs = []
        for k, v in r.items():
            if k and (k.startswith("Reg add") or k.startswith("Reg col") or k.startswith("regs Labeling")):
                c = cell(v)
                if c:
                    regs += re.findall(r"\d+\.\d+", c)
        prohibited = cell(r.get("Reg prohibited189", ""))
        effects = [e.strip() for e in re.sub(r"<[^>]+>", ",", r.get("Used for (Technical Effect)", "")).split(",") if e.strip()]
        fema = cell(r.get("FEMA No", "")) or cell(r.get("GRAS Pub No", ""))
        if prohibited:
            st = "x"
        elif any(x.split(".")[0] in DIRECT_PARTS for x in regs) or any(x.split(".")[0] in ("73", "74") for x in regs) or fema:
            st = "p"
        else:
            st = "u"
        direct = sorted({x for x in regs if x.split(".")[0] in DIRECT_PARTS | {"73", "74"}})
        out.append({"names": fda_names(r), "st": st, "cfr": direct + ([prohibited] if prohibited else []), "effects": effects,
                    "flavor_only": bool(effects) and all(e == "FLAVORING AGENT OR ADJUVANT" for e in effects)})
    return out


FDC_NO_EEC = {"FD&C Red No. 2": "123", "FD&C Green No. 3": "143"}


def parse_fda_colors(path):
    out = []
    for r in read_fda_csv(path):
        color = html.unescape(cell(r.get("Color", ""))).replace("&beta;", "β")
        eec = cell(r.get("EEC No", ""))
        codes = []
        m = re.match(r"^E?(\d{3})([a-z])?(?:-([a-z]))?$", eec.replace(" ", ""))
        if m:
            if m.group(3):
                codes = [m.group(1) + chr(c) for c in range(ord(m.group(2)), ord(m.group(3)) + 1)]
            else:
                codes = [m.group(1) + (m.group(2) or "")]
        if color in FDC_NO_EEC:
            codes = [FDC_NO_EEC[color]]
        status = cell(r.get("Status", "")).lower()
        use = cell(r.get("Use", ""))
        if status.startswith("delisted"):
            st = "x"
        elif "listed" in status and "Foods" in use:
            st = "p"
        else:
            st = "n"
        regs = [cell(r.get("RegnumCA%d" % i, "")) for i in range(1, 7)]
        names = [color] + [p.strip() for p in re.split(r"\s*/\s*|\s*\(|\)", color) if p.strip()] + fda_names(r, "Color", "Other names")[1:]
        out.append({"names": names, "codes": codes, "st": st, "cfr": [x for x in regs if x]})
    return out


def parse_gras(path):
    out = {}
    for r in read_fda_csv(path, "GRAS Notice (GRN) No."):
        sub = re.sub(r"<[^>]+>", "", html.unescape(cell(r.get("Substance", ""))))
        resp = cell(r.get("FDA's Letter", ""))
        grn = cell(r.get("GRAS Notice (GRN) No.", ""))
        if "no questions" in resp.lower():
            for v in en_variants(sub):
                out.setdefault(en_key(v), "GRN " + grn)
    return out


# ---------------------------------------------------------------- 合并

class Entry:
    def __init__(self, kind, cn="", en=""):
        self.kind = kind          # a 添加剂 / f 香料 / p 加工助剂 / e 酶制剂 / i 配料
        self.cn = cn
        self.en = en
        self.syn = []
        self.codes = []
        self.funcs = []
        self.cat = "other"
        self.st = {"cn": "u", "eu": "u", "us": "u"}
        self.cfr = []
        self.src = set()
        self.enkeys = set()
        self.weak = False
        self.group = ""

    def add_syn(self, names):
        for n in names:
            n = (n or "").strip()
            if n and n != self.cn and n != self.en and n not in self.syn:
                self.syn.append(n)

    def add_codes(self, codes):
        for c in codes:
            if c and c not in self.codes:
                self.codes.append(c)


def title_en(s):
    s = s.strip()
    if s.isupper():
        small = {"and", "of", "or", "with", "from", "in", "the", "a"}
        words = re.split(r"(\s+|-|/|\()", s.lower())
        out = []
        for i, w in enumerate(words):
            out.append(w if (w in small and i > 0) else w[:1].upper() + w[1:])
        s = "".join(out)
    return s


def build(src_dir):
    lines = pdf_text(os.path.join(src_dir, "gb2760", "gb2760.pdf")).split("\n")
    idx = parse_gb_index(lines)
    a1, misses = parse_gb_a1(lines, idx)
    if misses:
        print("A.1 未对上索引的条目：", misses, file=sys.stderr)
    flavors, aids, enzymes = parse_gb_tables(lines)
    entries = []
    stats = {"gb_a1_blocks": len(a1)}

    # 1. GB 2760 表 A.1
    by_cn = {}
    seen_group = set()
    for r in gb_records(a1):
        e = by_cn.get(r["cn"])
        if e is None:
            e = Entry("a", r["cn"])
            entries.append(e)
            by_cn[r["cn"]] = e
        e.add_syn(r["syn"])
        if r["group"] and r["group"] not in seen_group and "," not in r["group"]:
            seen_group.add(r["group"])
            e.add_syn([r["group"]])
        e.add_codes(r["codes"])
        e.funcs = e.funcs or r["funcs"]
        e.cat = category_for(e.cn, e.funcs)
        e.st["cn"] = "p"
        e.src.add("gb")
        e.enkeys.update(k for k in r["enkeys"] if k)
    stats["gb_additives"] = len(entries)

    # 2. GB 2760 附录 C：加工助剂、酶制剂（与 A.1 同名的并入）
    n_aid = 0
    for e in list(by_cn.values()):
        for x in e.syn:
            by_cn.setdefault(x, e)
    for a in gb_aids(aids, enzymes):
        e = by_cn.get(a["cn"])
        if e is None:
            e = Entry("e" if a.get("enzyme") else "p", a["cn"])
            e.funcs = ["酶制剂"] if a.get("enzyme") else ["加工助剂"]
            entries.append(e)
            by_cn[a["cn"]] = e
            n_aid += 1
        e.add_syn(a["syn"])
        e.st["cn"] = "p"
        e.src.add("gb")
        e.enkeys.update(a["enkeys"])
    stats["gb_aids_enzymes"] = n_aid

    # 3. 英国 / 欧盟 E 编号
    uk = parse_uk(os.path.join(src_dir, "uk", "uk.html"))
    stats["uk_e_numbers"] = len(uk)
    eu_codes = {}
    for u in uk:
        eu_codes[u["code"]] = u["eu"]

    def by_code(c):
        return [e for e in entries if c in e.codes]

    enkey_index = {}
    for e in entries:
        for k in sorted(e.enkeys):
            enkey_index.setdefault(k, e)
    n_uk_new = 0
    for u in uk:
        names = u["names"]
        keys = [en_key(v) for n in names for v in en_variants(n)]
        targets = by_code(u["code"])
        if not targets and u.get("parent") is None:
            # E331“Sodium citrates”对应 GB 的 331(i)、331(iii)……
            targets = [e for e in entries if any(code_parents(c)[-1] == u["code"] or re.sub(r"(i{1,3}|iv|v|vi)$", "", c) == u["code"]
                                                 for c in e.codes)]
        if not targets:
            # E160b(i)“Annatto, bixin”并入 GB 的“胭脂树橙 160b”
            for p in code_parents(u["code"])[1:]:
                targets = [e for e in entries if "gb" in e.src and p in e.codes]
                if targets:
                    for e in targets:
                        e.add_codes([u["code"]])
                    break
        if not targets:
            hit = next((enkey_index[k] for k in keys if k in enkey_index), None)
            if hit is not None and (not hit.codes or u["code"] in hit.codes):
                targets = [hit]
                hit.add_codes([u["code"]])
        if not targets:
            e = Entry("a", "", names[0])
            e.add_codes([u["code"]])
            e.cat = uk_category(u["section"], u["code"], names[0])
            entries.append(e)
            targets = [e]
            n_uk_new += 1
        for e in targets:
            if not e.en:
                e.en = names[0]
            e.add_syn(names[1:] if e.en == names[0] else names)
            e.src.add("uk")
            e.enkeys.update(keys)
            for k in keys:
                enkey_index.setdefault(k, e)
    stats["uk_only_entries"] = n_uk_new

    # 欧盟 / 中国状态：有编号的按编号（含上一级编号）判断；没有编号的不下结论
    gb_codes = {c for e in entries if "gb" in e.src for c in e.codes}
    gb_roots = {code_root(c) for c in gb_codes}
    eu_roots = {}
    for c, s in eu_codes.items():
        eu_roots.setdefault(code_root(c), set()).add(s)
    for e in entries:
        if e.kind in ("p", "e") and not e.codes:
            continue
        if e.codes:
            sts = []
            for c in e.codes:
                for p in code_parents(c):
                    if p in eu_codes:
                        sts.append(eu_codes[p])
                        break
                else:
                    # E 编号表里只有更细的编号（如 E553a 的 (i)(ii)）
                    sub = [s for k, s in eu_codes.items() if k.startswith(c)]
                    if sub:
                        sts.append(sub[0])
            e.st["eu"] = "p" if "p" in sts else ("x" if "x" in sts else "n")
            if "gb" not in e.src:
                e.st["cn"] = "p" if any(p in gb_codes for c in e.codes for p in code_parents(c)) else "n"

    # 4. FDA：色素状态表（按 E 编号或名称）、Substances Added to Food、GRAS 通知
    colors = parse_fda_colors(os.path.join(src_dir, "fda-color-xls", "data.xls"))
    subs = parse_fda_substances(os.path.join(src_dir, "fda-FoodSubstances-xls", "data.xls"))
    gras = parse_gras(os.path.join(src_dir, "fda-GRASNotices-xls", "data.xls"))
    stats["fda_colors"] = len(colors)
    stats["fda_substances"] = len(subs)
    stats["fda_gras_no_questions_names"] = len(gras)
    sub_index = {}
    for s in subs:
        for n in s["names"]:
            for v in en_variants(n, commas=False):
                k = en_key(v)
                if k and (k not in sub_index or (sub_index[k]["st"] != "p" and s["st"] == "p")):
                    sub_index[k] = s
                    s.setdefault("keyname", {})[k] = v
    color_by_code, color_by_name = {}, {}
    for c in colors:
        for code in c["codes"]:
            if code not in color_by_code or c["st"] == "p":
                color_by_code[code] = c
        for n in c["names"]:
            color_by_name.setdefault(en_key(n), c)

    matched_subs = set()
    for e in entries:
        hit = None
        if e.cat == "colorant" or any(code_root(c).startswith("1") and len(code_root(c)) == 3 for c in e.codes):
            for c in e.codes:
                for p in code_parents(c):
                    if p in color_by_code:
                        hit = color_by_code[p]
                        break
                if hit:
                    break
            if hit is None:
                hit = next((color_by_name[k] for k in e.enkeys if k in color_by_name), None)
        if hit is not None:
            e.st["us"] = hit["st"]
            e.cfr = ["21 CFR " + x for x in hit["cfr"][:2]]
            e.src.add("fdacolor")
            continue
        keys = sorted(e.enkeys) + [en_key(v) for v in en_variants(e.en)] if e.en else sorted(e.enkeys)
        s = next((sub_index[k] for k in keys if k in sub_index and sub_index[k]["st"] == "p"), None) \
            or next((sub_index[k] for k in keys if k in sub_index), None)
        if s is not None:
            matched_subs.add(id(s))
            e.st["us"] = s["st"]
            e.cfr = ["21 CFR " + x for x in s["cfr"][:3]]
            e.src.add("fda")
            if not e.en:
                k = next(k for k in keys if k in sub_index and sub_index[k] is s)
                e.en = title_en(s.get("keyname", {}).get(k, s["names"][0]))
            continue
        g = next((gras[k] for k in keys if k in gras), None)
        if g:
            e.st["us"] = "p"
            e.cfr = [g]
            e.src.add("gras")

    # 只在 FDA 名单里、且是添加剂用途（不是香料、营养素）的物质：只有英文名，状态只知道美国
    lex = load_lexicon()
    lex_en = {en_key(n) for _, _, ens in lex for n in ens}
    n_fda_only = 0
    for s in subs:
        if id(s) in matched_subs or s["st"] != "p":
            continue
        effects = [x for x in s["effects"] if x in ADDITIVE_EFFECTS]
        if not effects or s["flavor_only"]:
            continue
        if not any(x.split(".")[0] in DIRECT_PARTS for x in s["cfr"]):
            continue
        # 香料条款（合成 / 天然香料、香辛料、精油）：不算添加剂
        if all(x in FLAVOR_REGS for x in s["cfr"]):
            continue
        name = title_en(s["names"][0])
        k = en_key(name)
        if k in lex_en or k in enkey_index:
            continue
        e = Entry("a", "", name)
        e.weak = True
        e.cat = fda_category(effects, s["cfr"])
        e.st = {"cn": "u", "eu": "u", "us": "p"}
        e.cfr = ["21 CFR " + x for x in s["cfr"][:3]]
        e.src.add("fda")
        e.add_syn([title_en(n) for n in s["names"][1:6] if 3 <= len(n) <= 40 and not re.search(r"\d,\d|\(\d", n)])
        enkey_index[k] = e
        entries.append(e)
        n_fda_only += 1
    stats["fda_only_entries"] = n_fda_only

    # 5. GB 2760 附录 B 香料（只收名称；与已有条目同名的跳过）
    n_fl = 0
    for f in gb_flavors(flavors):
        if f["cn"] in by_cn:
            continue
        e = Entry("f", f["cn"])
        e.cat = "flavoring"
        e.funcs = ["食品用香料"]
        e.add_syn(f["syn"])
        e.st["cn"] = "p"
        e.src.add("gb")
        e.weak = True
        if any(k in sub_index and sub_index[k]["st"] == "p" for k in f["enkeys"]):
            e.st["us"] = "p"
        by_cn[f["cn"]] = e
        entries.append(e)
        n_fl += 1
    stats["gb_flavorings"] = n_fl

    # 6. 常见配料（手写词表）
    n_lex = 0
    for group, cns, ens in lex:
        e = Entry("i", cns[0] if cns else "", ens[0] if ens else "")
        e.group = group
        e.add_syn(cns[1:] + ens[1:])
        e.src.add("lexicon")
        entries.append(e)
        n_lex += 1
    stats["lexicon_groups_rows"] = n_lex

    for e in entries:
        for c in e.codes:
            if c in EXTRA_ALIASES:
                e.add_syn(EXTRA_ALIASES[c])
    # 加工助剂、酶制剂，以及功能为“其他”、同时也是常见配料 / 营养强化剂的（硫酸锌、氯化钾……）：配料词表优先
    lex_cn = {n for _, cns, _ in lex for n in cns}
    for e in entries:
        if e.kind in ("p", "e"):
            e.weak = True
        elif e.kind == "a" and "gb" in e.src and (e.funcs[:1] == ["其他"] or e.funcs[:1] == ["营养强化剂"]) and e.cn in lex_cn:
            e.weak = True
    return entries, stats


def load_lexicon():
    out = []
    for line in open(os.path.join(HERE, "ingredients.tsv"), encoding="utf-8"):
        line = line.rstrip("\n")
        if not line or line.startswith("#"):
            continue
        parts = line.split("\t")
        group, cns = parts[0], [x for x in parts[1].split("|") if x]
        ens = [x for x in parts[2].split("|") if x] if len(parts) > 2 else []
        # 每行拆成若干条：每条一个主名，便于显示（同一行同组）
        for n in cns:
            out.append((group, [n], []))
        for n in ens:
            out.append((group, [], [n]))
    return out


def make_key(e, used):
    if e.kind == "i":
        base = "i:" + (e.cn or e.en.lower())
    elif e.codes:
        base = "ins:" + e.codes[0]
    elif e.cn:
        base = ("fl:" if e.kind == "f" else "cn:") + e.cn
    else:
        base = "en:" + en_key(e.en)
    k, n = base, 2
    while k in used:
        k = "%s#%d" % (base, n)
        n += 1
    used.add(k)
    return k


def to_json(entries):
    """添加剂、加工助剂、酶制剂逐条写；香料只写 [名称, 状态]；配料按类别列名称"""
    used, items = set(), []
    order = {"a": 0, "p": 1, "e": 2, "f": 3, "i": 4}
    entries = sorted(entries, key=lambda e: (order[e.kind], e.weak))
    flavors, lexicon, lex_seen = [], {}, set()
    for e in entries:
        if not e.cn and not e.en:
            continue
        if e.kind == "i":
            for n in [e.cn or e.en] + e.syn:
                k = n.lower()
                if k not in lex_seen:  # 同一个词只归一类（词表里先出现的）
                    lex_seen.add(k)
                    lexicon.setdefault(e.group, []).append(n)
            continue
        if e.kind == "f":
            flavors.append([e.cn, e.st["us"]] + e.syn)
            continue
        d = {"k": make_key(e, used), "t": e.kind}
        if e.cn:
            d["cn"] = e.cn
        if e.en:
            d["en"] = e.en
        if e.codes:
            d["c"] = e.codes
        if e.syn:
            d["s"] = e.syn
        if e.kind == "i":
            d["g"] = e.group
        else:
            d["cat"] = e.cat
            if e.funcs:
                d["fn"] = "、".join(e.funcs)
            d["st"] = e.st["cn"] + e.st["eu"] + e.st["us"]
            if e.cfr:
                d["cfr"] = e.cfr
            if e.weak:
                d["w"] = 1
        items.append(d)
    return items, flavors, lexicon


def main():
    args = sys.argv[1:]
    if len(args) < 2:
        print(__doc__)
        sys.exit(2)
    src, out = args[0], args[1]
    entries, stats = build(src)
    items, flavors, lexicon = to_json(entries)
    from collections import Counter
    kinds = Counter(i["t"] for i in items)
    kinds["flavor"] = len(flavors)
    kinds["lexicon_names"] = sum(len(v) for v in lexicon.values())
    st = Counter()
    for i in items:
        if "st" in i:
            for region, ch in zip(("cn", "eu", "us"), i["st"]):
                st[region + ":" + ch] += 1
    doc = {
        "version": 1,
        "generated": "2026-12-13",
        "note": "由 tools/additives/build_additives.py 生成，勿手改。只含名称、编号、功能类别、许可状态等事实字段。",
        "status": "st = 中国/欧盟/美国：p 许可，n 未列入许可清单，x 已禁用或撤销，u 未知",
        "items": items,
        "flavors": flavors,
        "lexicon": lexicon,
    }
    with open(out, "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False, separators=(",", ":"))
        f.write("\n")
    stats["items_by_kind"] = dict(kinds)
    stats["status_counts"] = dict(sorted(st.items()))
    stats["bytes"] = os.path.getsize(out)
    print(json.dumps(stats, ensure_ascii=False, indent=1))


if __name__ == "__main__":
    main()
