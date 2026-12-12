import csv, json, sys
D = sys.argv[1]; out = sys.argv[2]
want = {1079,2000,1258,1253,1093,1092,1087,1089,1090,1095,1106,1162,1114,1109,1178,1190,1008,1003,1004,1005}
foods = {}
with open(D+'/food.csv', newline='') as f:
    for r in csv.DictReader(f): foods[r['fdc_id']] = {'d': r['description'], 'n': {}}
with open(D+'/food_nutrient.csv', newline='') as f:
    for r in csv.DictReader(f):
        n = int(r['nutrient_id'])
        if n in want and r['fdc_id'] in foods:
            foods[r['fdc_id']]['n'][str(n)] = float(r['amount'])
json.dump(foods, open(out,'w'))
print(len(foods))
