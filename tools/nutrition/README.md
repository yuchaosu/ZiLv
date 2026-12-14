# 营养素表生成

`ZiLv/Data/MicronutrientTable.swift` 由这里的脚本生成，勿手改。原始数据不放进仓库，需要时自行下载：

| 数据 | 来源 | 用途 |
|---|---|---|
| USDA FoodData Central SR Legacy CSV（`FoodData_Central_sr_legacy_food_csv_2018-04.zip`） | https://fdc.nal.usda.gov ，公有领域 | 糖、饱和脂肪、维生素 D、B12、叶酸、B6、泛酸、胆碱、维生素 K、氟，以及中国成分表没有的食材 / 营养素 |
| 《中国食物成分表标准版（第 6 版）》增强版 `food_composition_full.csv` | GitHub Sanotsu/china-food-composition-data（`json_data_v3_20260825_qwen38max_kimi_k3_fixed_en`） | 膳食纤维、胆固醇、维生素 A / C / E / B1 / B2、烟酸、钙、磷、钾、钠、镁、铁、锌、硒、铜、锰（与 USDA 相差 5 倍以上时视为识别错误，改用 USDA；硒随产地差异大，一律用成分表） |

```bash
python3 -I cache.py <USDA csv 目录> usda_cache.json          # 只取用到的条目
python3 -I build_mapping.py usda_cache.json <food_composition_full.csv> mapping.json
python3 -I generate.py mapping.json <USDA csv 目录> <food_composition_full.csv> ../../ZiLv/Data/MicronutrientTable.swift --write-sources
```

生物素、碘、铬、钼、氯两个来源（SR Legacy）都没有数据，表里为 nil；其他新增项某个成分缺数据时整项为 nil（不补 0）。

`mapping.json` 记录每个「食物名|状态」对应的 USDA / 中国成分表条目和权重（中式菜肴按常见做法的食材比例）；`REPORT.md` 列出两个来源的冲突、能量差异和不确定的条目。GI 表在 `ZiLv/Data/GlycemicIndex.swift`，手工对照该书的「食物血糖生成指数」表。

## 《中国食物成分表》全部条目导入为内置食物

`ZiLv/Data/CFCTFoods.json`（App 第一次用到内置食物库时读取）由 `cfct_import.py` 生成，勿手改；检查、修正、不导入的条目和去重规则见 `CFCT_IMPORT_REPORT.md`。

```bash
python3 -I cfct_import.py <food_composition_full.csv> <USDA csv 目录> ../../ZiLv/Data/FoodDatabase.swift \
    ../../ZiLv/Data/CFCTFoods.json CFCT_IMPORT_REPORT.md
```

去重表（`MERGE`、`DROPPED_CURATED_ALIASES` 等）是人工核对的；原有条目的名称和状态不能改（饮食记录、隐藏设置、自定义副本按「名称|状态」引用）。
