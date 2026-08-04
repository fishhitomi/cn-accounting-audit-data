# -*- coding: utf-8 -*-
"""校验公开网络检索地址的高德编码结果: 城市一致性 + 精度层级, 不合格行回退城市中心。"""
import csv
import os


DATE = '2026-08-03'
COARSE_LEVELS = {'国家', '省', '市', '乡镇', '村庄', '道路', '未知'}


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


def short_city(c):
    c = (c or '').strip()
    for suf in ('特别行政区', '地区', '自治州', '盟'):
        if c.endswith(suf):
            return c[: -len(suf)]
    if c.endswith('市') and len(c) > 2:
        return c[:-1]
    return c


def read_csv(path):
    with open(path, encoding='utf-8-sig', newline='') as f:
        return list(csv.DictReader(f))


def write_csv(path, rows):
    with open(path, 'w', encoding='utf-8-sig', newline='') as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)


def main():
    geo = find_geo_dir()
    mid = find_mid_dir()
    web_f = os.path.join(geo, f'分所_网络检索_已编码_{DATE}.csv')
    web_rows = read_csv(web_f)
    web_by_name = {r['分所名称']: r for r in web_rows}

    cg = os.path.join(mid, '_citygeo.csv')
    citygeo = {r['city']: r for r in read_csv(cg)}

    sum_f = os.path.join(geo, f'分所办公地址_汇总_{DATE}.csv')
    sums = read_csv(sum_f)
    reverted = []
    for s in sums:
        if s['地址来源'] != '公开网络+高德编码':
            continue
        wb = web_by_name.get(s['分所名称'], {})
        level = wb.get('高德level', '') or s['编码精度']
        gcity = s.get('地址所在市', '') or ''
        rc = s['登记城市']
        city_ok = short_city(gcity) == short_city(rc) or (gcity and short_city(rc) in gcity)
        reason = ''
        if level in COARSE_LEVELS:
            reason = f'高德编码层级过粗({level})'
        elif not city_ok:
            reason = f'高德城市({gcity})与登记城市({rc})不一致'
        if reason:
            cc = citygeo.get(rc, {})
            old_addr = s['分所办公地址']
            s['地址来源'] = '城市中心兜底'
            s['分所办公地址'] = ''
            s['地址所在省'] = ''
            s['地址所在市'] = rc
            s['经度'] = cc.get('lng', '')
            s['纬度'] = cc.get('lat', '')
            s['编码精度'] = '市(中心)'
            s['高德匹配质量'] = '网络检索_已回退'
            s['高德POI名称'] = ''
            s['高德POI地址'] = old_addr
            s['高德命中方式'] = 'geocode_geo'
            s['手工数据来源'] = ''
            s['备注'] = f'{reason}, 网络地址[{old_addr}]已回退城市中心'
            reverted.append((s['分所名称'], reason, old_addr))
    write_csv(sum_f, sums)
    print('回退行数:', len(reverted))
    for name, reason, addr in reverted:
        print('  ', name, '|', reason, '|', (addr or '')[:50])

    # 同步: 已编码补全清单
    enc_f = os.path.join(geo, f'分所地址补全清单_已编码_{DATE}.csv')
    encs = read_csv(enc_f)
    sum_by_name = {r['分所名称']: r for r in sums}
    for e in encs:
        s = sum_by_name.get(e['分所名称'])
        if s is None or s['地址来源'] != '城市中心兜底' or '回退' not in (s.get('备注') or ''):
            continue
        e['地址来源'] = '城市中心兜底'
        e['分所办公地址'] = ''
        e['地址所在省'] = ''
        e['地址所在市'] = s['登记城市']
        e['经度'] = s['经度']
        e['纬度'] = s['纬度']
        e['编码精度'] = '市(中心)'
        e['高德匹配质量'] = '网络检索_已回退'
        e['高德POI名称'] = ''
        e['高德POI地址'] = s.get('高德POI地址', '')
        e['高德命中方式'] = 'geocode_geo'
        e['手工数据来源'] = ''
        e['备注'] = s['备注']
    write_csv(enc_f, encs)
    print('已编码补全清单已同步')

    # 同步: 合成表
    comb_f = os.path.join(geo, f'auditor_addr_geocoded_含分所_{DATE}.csv')
    combs = read_csv(comb_f)
    for c in combs:
        s = sum_by_name.get(c['AccountingFirm'])
        if s is None or s['地址来源'] != '城市中心兜底' or '回退' not in (s.get('备注') or ''):
            continue
        c['CityAddress'] = s['登记城市']
        c['CPACITY'] = s['登记城市']
        c['level'] = '市'
        c['lat'] = s['纬度']
        c['lon'] = s['经度']
        c['display_name'] = s['登记城市']
        c['method'] = 'city_center'
    write_csv(comb_f, combs)
    print('合成表已同步')


if __name__ == '__main__':
    main()
