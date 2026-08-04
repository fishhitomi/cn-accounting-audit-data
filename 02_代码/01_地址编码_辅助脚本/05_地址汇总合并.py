# -*- coding: utf-8 -*-
"""
汇总分所办公地址: 高德POI(主) + 手工Excel(辅) + 城市中心(兜底)。

输入(01_中间数据/geo/):
  - 分所_高德检索结果_2026-08-03.csv  (含缺表头情况, 自动修复)
  - manual_分所街道地址_2026-08-03.csv
  - 分所地址补全清单.csv
  以及 01_中间数据/_citygeo.csv (城市中心兜底坐标)
  和 geo/auditor_addr_geocoded.csv (原总所地理编码表, 用于合成管线表)

输出(01_中间数据/geo/, 文件名带日期便于版本管理):
  - 分所办公地址_汇总_2026-08-03.csv       : 590 家分所逐家结果(最终使用表)
  - auditor_addr_geocoded_含分所_2026-08-03.csv : 总所+分所合成地理编码表(管线可读)
  - 分所地址补全清单_已编码_2026-08-03.csv : 原清单 + 编码结果列
  - README_分所地址_数据说明.md             : 字段与来源说明
"""
import csv
import os
from collections import Counter


DATE = '2026-08-03'


def find_geo_dir():
    for d in os.listdir('.'):
        if d.startswith('01_'):
            return os.path.join(d, 'geo')
    raise FileNotFoundError('geo dir not found')


def find_mid_dir():
    for d in os.listdir('.'):
        if d.startswith('01_'):
            return d
    raise FileNotFoundError('mid dir not found')


def norm(s):
    if s is None:
        return ''
    return str(s).replace(' ', '').replace('\u3000', '').replace('（', '(').replace('）', ')').strip()


def short_city(c):
    c = norm(c)
    for suf in ('特别行政区', '地区', '自治州', '盟'):
        if c.endswith(suf):
            return c[: -len(suf)]
    if c.endswith('市') and len(c) > 2:
        return c[:-1]
    return c


def city_ok(text, city):
    if not city:
        return True
    sc = short_city(city)
    t = norm(text)
    return bool(sc) and (sc in t or city in t)


def read_csv(path):
    with open(path, encoding='utf-8-sig', newline='') as f:
        return list(csv.DictReader(f))


def main():
    geo = find_geo_dir()
    mid = find_mid_dir()

    # ---- 1. 读取高德结果(兼容缺表头) ----
    gf = os.path.join(geo, f'分所_高德检索结果_{DATE}.csv')
    with open(gf, encoding='utf-8-sig', newline='') as f:
        raw = list(csv.reader(f))
    flds = ['分所名称', '登记城市', '所属总所', '签字审计师人数', '查询城市',
            'poi名称', 'poi地址', 'poi省份', 'poi城市', 'poi类型', 'poi编号',
            '经度', '纬度', '匹配质量', '命中方式', '失败原因']
    if raw and raw[0] and raw[0][0] == '分所名称':
        amap_rows = [dict(zip(flds, r)) for r in raw[1:]]
    else:
        amap_rows = [dict(zip(flds, r)) for r in raw]
        with open(gf, 'w', encoding='utf-8-sig', newline='') as f:
            w = csv.writer(f)
            w.writerow(flds)
            w.writerows(raw)
        print('已修复表头:', gf)
    print('高德结果行数:', len(amap_rows))

    # ---- 2. 读取手工分所街道地址 ----
    mf = os.path.join(geo, f'manual_分所街道地址_{DATE}.csv')
    manual = {norm(r['分所名称']): r for r in read_csv(mf)}

    # ---- 3. 读取 590 清单与城市坐标 ----
    lf = os.path.join(geo, [x for x in os.listdir(geo) if x.startswith('分所地址补全清单') and '已编码' not in x][0])
    lst = {r['分所名称'].strip(): r for r in read_csv(lf)}
    print('590 清单行数:', len(lst))

    cg = os.path.join(mid, '_citygeo.csv')
    citygeo = {r['city']: r for r in read_csv(cg)}

    # ---- 4. 逐家判定 ----
    out = []
    for r in amap_rows:
        name = r['分所名称']
        reg_city = (lst.get(name, {}).get('登记城市_最新快照') or r.get('登记城市') or '').strip()
        if not reg_city and name.endswith('海口分所'):
            reg_city = '海口市'
        base = {
            '分所名称': name,
            '登记城市': reg_city,
            '所属总所': (lst.get(name, {}).get('所属总所') or '').strip(),
            '签字审计师人数': (lst.get(name, {}).get('签字审计师人数') or '').strip(),
        }
        q = r.get('匹配质量', '')
        poi_name = r.get('poi名称', '') or ''
        poi_addr = r.get('poi地址', '') or ''
        poi_type = r.get('poi类型', '') or ''
        poi_city = r.get('poi城市', '') or ''
        poi_prov = r.get('poi省份', '') or ''
        lng, lat = (r.get('经度', '') or ''), (r.get('纬度', '') or '')
        c_ok = city_ok(poi_city + poi_addr, reg_city)

        usable = False
        quality = q
        note = ''
        if q in ('精确匹配', '名称匹配'):
            usable = True
        elif q == '部分匹配':
            if c_ok and ('会计师事务所' in poi_type or '会计师事务所' in poi_name):
                usable = True
                quality = '部分匹配_已审核'
            else:
                note = '高德部分匹配但类型/城市存疑, 弃用'
        elif q == '候选兜底':
            note = '高德候选不相关, 弃用'
        else:
            note = '高德未匹配'

        row = dict(base)
        if usable:
            row.update({
                '地址来源': '高德POI',
                '分所办公地址': poi_addr,
                '地址所在省': poi_prov,
                '地址所在市': poi_city,
                '经度': lng,
                '纬度': lat,
                '编码精度': '兴趣点(街道级)',
                '高德匹配质量': quality,
                '高德POI名称': poi_name,
                '高德POI地址': poi_addr,
                '高德命中方式': r.get('命中方式', ''),
                '手工数据来源': '',
                '备注': note,
            })
            out.append(row)
            continue

        # ---- 手工Excel 兜底(城市一致性校验) ----
        mrow = manual.get(norm(name))
        used_manual = False
        if mrow is not None:
            maddr = (mrow.get('分所街道地址_手工') or '').strip()
            mcity = (mrow.get('地址所在市_手工') or '').strip()
            if maddr and maddr not in ('0', '查无此人') and city_ok(maddr + mcity, reg_city):
                row.update({
                    '地址来源': '手工Excel',
                    '分所办公地址': maddr,
                    '地址所在省': mrow.get('地址所在省_手工', ''),
                    '地址所在市': mcity,
                    '经度': '',
                    '纬度': '',
                    '编码精度': '手工地址(未编码)',
                    '高德匹配质量': q,
                    '高德POI名称': poi_name,
                    '高德POI地址': poi_addr,
                    '高德命中方式': r.get('命中方式', ''),
                    '手工数据来源': f"{mrow.get('源文件','')}|{mrow.get('源工作表','')}|行{mrow.get('源行号','')}",
                    '备注': note + '; 已用手工地址, 坐标待地理编码',
                })
                used_manual = True
                out.append(row)
        if used_manual:
            continue

        # ---- 城市中心兜底 ----
        cc = citygeo.get(reg_city, {})
        if cc:
            row.update({
                '地址来源': '城市中心兜底',
                '分所办公地址': '',
                '地址所在省': cc.get('prov', ''),
                '地址所在市': reg_city,
                '经度': cc.get('lng', ''),
                '纬度': cc.get('lat', ''),
                '编码精度': '市(中心)',
                '高德匹配质量': q,
                '高德POI名称': poi_name,
                '高德POI地址': poi_addr,
                '高德命中方式': r.get('命中方式', ''),
                '手工数据来源': '',
                '备注': note + '; 城市中心兜底',
            })
        else:
            row.update({
                '地址来源': '缺失',
                '分所办公地址': '',
                '地址所在省': '',
                '地址所在市': reg_city,
                '经度': '',
                '纬度': '',
                '编码精度': '缺失',
                '高德匹配质量': q,
                '高德POI名称': poi_name,
                '高德POI地址': poi_addr,
                '高德命中方式': r.get('命中方式', ''),
                '手工数据来源': '',
                '备注': note + '; 城市坐标缺失',
            })
        out.append(row)

    flds_out = ['分所名称', '登记城市', '所属总所', '签字审计师人数', '地址来源',
                '分所办公地址', '地址所在省', '地址所在市', '经度', '纬度', '编码精度',
                '高德匹配质量', '高德POI名称', '高德POI地址', '高德命中方式',
                '手工数据来源', '备注']
    of = os.path.join(geo, f'分所办公地址_汇总_{DATE}.csv')
    with open(of, 'w', encoding='utf-8-sig', newline='') as f:
        w = csv.DictWriter(f, fieldnames=flds_out)
        w.writeheader()
        for r in out:
            w.writerow(r)
    print('已写出:', of, len(out))
    print('地址来源分布:', dict(Counter(r['地址来源'] for r in out)))

    # ---- 5. 合成管线地理编码表 (总所 + 分所) ----
    og = os.path.join(geo, 'auditor_addr_geocoded.csv')
    orig = read_csv(og)
    hq = [r for r in orig if '分所' not in r.get('AccountingFirm', '')]
    branch_rows = []
    for r in out:
        if r['地址来源'] in ('高德POI', '手工Excel'):
            branch_rows.append({
                'CityAddress': r['分所办公地址'] or r['登记城市'],
                'AccountingFirm': r['分所名称'],
                'CPACITY': r['登记城市'],
                'level': '兴趣点' if r['编码精度'].startswith('兴趣点') else '市',
                'lat': r['纬度'],
                'lon': r['经度'],
                'display_name': r['高德POI名称'] or r['登记城市'],
                'method': 'amap_poi' if r['地址来源'] == '高德POI' else 'manual_excel',
            })
        else:
            branch_rows.append({
                'CityAddress': r['登记城市'],
                'AccountingFirm': r['分所名称'],
                'CPACITY': r['登记城市'],
                'level': '市',
                'lat': r['纬度'],
                'lon': r['经度'],
                'display_name': r['登记城市'],
                'method': 'city_center',
            })
    comb = hq + branch_rows
    cf = os.path.join(geo, f'auditor_addr_geocoded_含分所_{DATE}.csv')
    with open(cf, 'w', encoding='utf-8-sig', newline='') as f:
        w = csv.DictWriter(f, fieldnames=list(orig[0].keys()))
        w.writeheader()
        for r in comb:
            w.writerow(r)
    print('合成表:', cf, len(comb), '(总所', len(hq), '+ 分所', len(branch_rows), ')')

    # ---- 6. 补全清单已编码版 ----
    lf_out = os.path.join(geo, f'分所地址补全清单_已编码_{DATE}.csv')
    src_flds = list(next(iter(lst.values())).keys())
    with open(lf_out, 'w', encoding='utf-8-sig', newline='') as f:
        w = csv.DictWriter(f, fieldnames=src_flds + flds_out[4:])
        w.writeheader()
        for r in out:
            src = lst.get(r['分所名称'], {})
            row = {k: src.get(k, '') for k in src_flds}
            for k in flds_out[4:]:
                row[k] = r.get(k, '')
            w.writerow(row)
    print('已写出:', lf_out)

    # ---- 7. 数据说明 ----
    readme = os.path.join(geo, f'README_分所地址_数据说明.md')
    lines = [
        f'# 分所办公地址编码说明 ({DATE})',
        '',
        '## 文件清单',
        f'| 文件 | 内容 |',
        f'| - | - |',
        f'| `分所_高德检索结果_{DATE}.csv` | 高德 POI 逐家原始检索结果与匹配质量 |',
        f'| `分所办公地址_汇总_{DATE}.csv` | **最终使用表**: 590 家分所的地址/坐标/来源/质量 |',
        f'| `auditor_addr_geocoded_含分所_{DATE}.csv` | 总所+分所合成地理编码表, 可直接替换原表接入 do 管道 |',
        f'| `分所地址补全清单_已编码_{DATE}.csv` | 原待办清单 + 本次编码结果列 |',
        f'| `manual_分所街道地址_{DATE}.csv` | 两个手工 Excel 中抽取的分所街道地址(含来源行号) |',
        f'| `manual_总所办公地址_{DATE}.csv` | 手工 Excel 中的总所办公地址 |',
        f'| `manual_分所城市信息_{DATE}.csv` | 手工 Excel 中的分所省/市信息 |',
        f'| `manual_来源登记_{DATE}.csv` | 手工数据的源文件/工作表/行号登记 |',
        '',
        '## 字段说明(汇总表)',
        '- `地址来源`: 高德POI(街道级) > 手工Excel(街道地址未编码) > 城市中心兜底(市) > 缺失',
        '- `高德匹配质量`: 精确匹配=名称全等+城市一致; 名称匹配=名称包含/前缀+分所标记+城市一致;',
        '  部分匹配_已审核=POI类型为事务所且城市一致; 其余均为弃用后走兜底',
        '- `编码精度`: 兴趣点(街道级) 或 市(中心)',
        '',
        '## 使用建议',
        '- 街道级地址仅用于办公室级距离; 同城/异地哑变量仍建议以当年城市为准',
        '- 手工Excel地址坐标为空, 若采用需先地理编码(可用总所表同款高德 geocode 接口)',
        '- 分所地址为 2026 年快照, 用于 2017 年前审计年份属回填, 注意测度误差',
        '',
    ]
    with open(readme, 'w', encoding='utf-8') as f:
        f.write('\n'.join(lines))
    print('已写出:', readme)


if __name__ == '__main__':
    main()
