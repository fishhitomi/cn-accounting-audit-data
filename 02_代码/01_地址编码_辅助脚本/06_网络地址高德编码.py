# -*- coding: utf-8 -*-
"""
对公开网络检索命中(首轮可靠结果)的分所地址做高德编码, 并合并进三张正式表。

处理规则:
  - 仅采用"匹配说明"不含"第二轮/重试"的首轮 360 检索结果 (来源明确)
  - 第二轮全文本抽取结果标记"待复核", 不进入最终地址, 维持城市中心兜底
  - 高德编码失败/降到市级的行维持城市中心兜底并备注

输出: 分所_网络检索_已编码_2026-08-03.csv + 更新 汇总表/已编码补全清单/合成表

用法:
  set AMAP_KEY=your_key (Windows) 或 export AMAP_KEY=your_key (Linux/Mac)
  python 06_网络地址高德编码.py

注意: 高德 API Key 需通过环境变量 AMAP_KEY 传入, 不再硬编码于代码中。
"""
import csv
import json
import os
import time
import urllib.parse
import urllib.request


DATE = os.environ.get('AMAP_DATE', '2026-08-03')
KEY = os.environ.get('AMAP_KEY', '')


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


def geocode(addr, city):
    a = addr.strip()
    sc = short_city(city)
    if sc and sc not in a and city not in a:
        a = city + a
    url = 'https://restapi.amap.com/v3/geocode/geo?' + urllib.parse.urlencode(
        {'address': a, 'key': KEY, 'output': 'json'})
    req = urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0'})
    with urllib.request.urlopen(req, timeout=20) as r:
        resp = json.loads(r.read().decode('utf-8'))
    if resp.get('status') != '1' or not resp.get('geocodes'):
        return None
    g = resp['geocodes'][0]
    lng, lat = ('', '')
    if g.get('location') and ',' in g['location']:
        lng, lat = g['location'].split(',', 1)
    return {
        '高德formatted': g.get('formatted_address', ''),
        '高德level': g.get('level', ''),
        '高德province': g.get('province', ''),
        '高德city': g.get('city', ''),
        '经度': lng,
        '纬度': lat,
    }


def read_csv(path):
    with open(path, encoding='utf-8-sig', newline='') as f:
        return list(csv.DictReader(f))


def write_csv(path, rows, flds):
    with open(path, 'w', encoding='utf-8-sig', newline='') as f:
        w = csv.DictWriter(f, fieldnames=flds)
        w.writeheader()
        w.writerows(rows)


def main():
    geo = find_geo_dir()
    mid = find_mid_dir()
    web_f = os.path.join(geo, f'分所_网络检索_{DATE}.csv')
    web_rows = read_csv(web_f)
    out_rows = []
    for r in web_rows:
        row = dict(r)
        row['高德formatted'] = ''
        row['高德level'] = ''
        row['经度_高德'] = ''
        row['纬度_高德'] = ''
        if r['状态'] == '已找到' and '第二轮' not in (r.get('匹配说明') or '') and '重试' not in (r.get('匹配说明') or ''):
            try:
                g = geocode(r['地址_首选'], r['登记城市'])
                time.sleep(0.5)
                if g:
                    row.update({
                        '高德formatted': g['高德formatted'],
                        '高德level': g['高德level'],
                        '经度_高德': g['经度'],
                        '纬度_高德': g['纬度'],
                    })
            except Exception as e:
                row['匹配说明'] = (row.get('匹配说明') or '') + f'; 高德编码异常:{e}'
        out_rows.append(row)
    out_f = os.path.join(geo, f'分所_网络检索_已编码_{DATE}.csv')
    flds = list(out_rows[0].keys())
    write_csv(out_f, out_rows, flds)
    print('已写出编码结果:', out_f)

    # ---- 合并进汇总表 ----
    sum_f = os.path.join(geo, f'分所办公地址_汇总_{DATE}.csv')
    sums = read_csv(sum_f)
    web_by_name = {r['分所名称']: r for r in out_rows}
    n_use = 0
    n_review = 0
    for s in sums:
        wb = web_by_name.get(s['分所名称'])
        if wb is None or s['地址来源'] != '城市中心兜底':
            continue
        if wb['状态'] == '已找到' and '第二轮' not in (wb.get('匹配说明') or '') and '重试' not in (wb.get('匹配说明') or ''):
            if wb.get('经度_高德') and wb.get('高德level') and wb['高德level'] not in ('城市', '区县'):
                s['地址来源'] = '公开网络+高德编码'
                s['分所办公地址'] = wb['高德formatted'] or wb['地址_首选']
                s['地址所在省'] = wb.get('高德province', '')
                s['地址所在市'] = wb.get('高德city', '') or s['登记城市']
                s['经度'] = wb['经度_高德']
                s['纬度'] = wb['纬度_高德']
                s['编码精度'] = '兴趣点(街道级)' if wb['高德level'] in ('兴趣点', '门址') else wb['高德level']
                s['高德匹配质量'] = '网络检索_高德编码'
                s['高德POI名称'] = wb['高德formatted']
                s['高德POI地址'] = wb['地址_首选']
                s['高德命中方式'] = 'geocode_geo'
                s['手工数据来源'] = ''
                s['备注'] = f"公开网络检索来源: {(wb.get('来源_首选') or '')[:150]}"
                n_use += 1
            else:
                s['备注'] = (s['备注'] or '') + '; 网络检索到地址但高德未能街道级编码, 维持城市中心'
        elif wb['状态'] == '已找到':
            s['备注'] = (s['备注'] or '') + f"; 网络检索待复核: {(wb.get('地址_首选') or '')[:60]}"
            n_review += 1
    write_csv(sum_f, sums, list(sums[0].keys()))
    print(f'汇总表更新: 采用 {n_use} 家, 标注待复核 {n_review} 家')

    # ---- 已编码补全清单 ----
    enc_f = os.path.join(geo, f'分所地址补全清单_已编码_{DATE}.csv')
    encs = read_csv(enc_f)
    for e in encs:
        wb = web_by_name.get(e['分所名称'])
        if wb is None or e['地址来源'] != '城市中心兜底':
            continue
        if wb['状态'] == '已找到' and '第二轮' not in (wb.get('匹配说明') or '') and '重试' not in (wb.get('匹配说明') or ''):
            if wb.get('经度_高德') and wb.get('高德level') and wb['高德level'] not in ('城市', '区县'):
                e['地址来源'] = '公开网络+高德编码'
                e['分所办公地址'] = wb['高德formatted'] or wb['地址_首选']
                e['地址所在省'] = wb.get('高德province', '')
                e['地址所在市'] = wb.get('高德city', '') or e['登记城市_最新快照']
                e['经度'] = wb['经度_高德']
                e['纬度'] = wb['纬度_高德']
                e['编码精度'] = '兴趣点(街道级)' if wb['高德level'] in ('兴趣点', '门址') else wb['高德level']
                e['高德匹配质量'] = '网络检索_高德编码'
                e['高德POI名称'] = wb['高德formatted']
                e['高德POI地址'] = wb['地址_首选']
                e['高德命中方式'] = 'geocode_geo'
                e['手工数据来源'] = ''
                e['备注'] = f"公开网络检索来源: {(wb.get('来源_首选') or '')[:150]}"
    write_csv(enc_f, encs, list(encs[0].keys()))
    print('已编码补全清单已更新')

    # ---- 合成表 ----
    comb_f = os.path.join(geo, f'auditor_addr_geocoded_含分所_{DATE}.csv')
    combs = read_csv(comb_f)
    for c in combs:
        wb = web_by_name.get(c['AccountingFirm'])
        if wb is None or c['method'] != 'city_center':
            continue
        if wb['状态'] == '已找到' and '第二轮' not in (wb.get('匹配说明') or '') and '重试' not in (wb.get('匹配说明') or ''):
            if wb.get('经度_高德') and wb.get('高德level') and wb['高德level'] not in ('城市', '区县'):
                c['CityAddress'] = wb['高德formatted'] or wb['地址_首选']
                c['CPACITY'] = wb.get('高德city', '') or c['CPACITY']
                c['level'] = '兴趣点' if wb['高德level'] in ('兴趣点', '门址') else wb['高德level']
                c['lat'] = wb['纬度_高德']
                c['lon'] = wb['经度_高德']
                c['display_name'] = wb['高德formatted']
                c['method'] = 'web_amap'
    write_csv(comb_f, combs, list(combs[0].keys()))
    print('合成表已更新')


if __name__ == '__main__':
    main()
