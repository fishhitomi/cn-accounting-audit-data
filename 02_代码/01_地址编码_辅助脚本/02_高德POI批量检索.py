# -*- coding: utf-8 -*-
"""
批量高德 POI 检索: 590 家分所 -> 街道级办公地址与坐标 (GCJ-02)。

用法:
  python -X utf8 02_代码/geocode_branches_amap.py <高德Key> [输出日期]

行为:
  - 输入: 01_中间数据/geo/分所地址补全清单.csv
  - 每家用 place/text 先按"分所全名+登记城市"检索, 无结果再按"分所全名"不限城市,
    再不行用 inputtips 兜底; 逐行断点续跑 (已处理行跳过)。
  - 匹配质量: 精确匹配(名称全等+城市一致) > 名称匹配 > 部分匹配 > 候选兜底 > 未匹配
  - 输出: 01_中间数据/geo/分所_高德检索结果_YYYY-MM-DD.csv (增量)
          01_中间数据/geo/raw_amap_分所_YYYY-MM-DD.jsonl (原始响应, 审计留痕)
"""
import csv
import json
import os
import sys
import time
import urllib.parse
import urllib.request
import re
from difflib import SequenceMatcher


LEGAL_FORMS = [
    '（特殊普通合伙）', '(特殊普通合伙)', '（普通合伙）', '(普通合伙)',
    '（特殊普通合作）', '(特殊普通合作)', '（有限责任）', '(有限责任)',
    '有限责任公司', '股份有限公司', '（有限合伙）', '(有限合伙)',
]


def find_geo_dir():
    for d in os.listdir('.'):
        if d.startswith('01_'):
            return os.path.join(d, 'geo')
    raise FileNotFoundError('01_中间数据/geo 不存在')


def norm(s):
    if s is None:
        return ''
    return str(s).replace(' ', '').replace('\u3000', '').replace('（', '(').replace('）', ')').replace('，', ',').strip()


def norm_name(s):
    s = norm(s)
    for x in LEGAL_FORMS:
        s = s.replace(x, '')
    return s


def strip_parens(s):
    return re.sub(r'\([^)]*\)', '', s)


def firm_prefix(branch):
    b = norm(branch)
    m = re.match(r'^(.+?)(?:会计师事务所|事务所|会计师)', b)
    if m:
        return m.group(1)
    return b[:6]


def short_city(c):
    c = norm(c)
    for suf in ('特别行政区', '地区', '自治州', '盟'):
        if c.endswith(suf):
            return c[: -len(suf)]
    if c.endswith('市') and len(c) > 2:
        return c[:-1]
    return c


def city_in(text, city):
    if not text or not city:
        return True
    sc = short_city(city)
    t = norm(text)
    return sc in t or city in t


def request_amap(url):
    req = urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0'})
    with urllib.request.urlopen(req, timeout=20) as r:
        return json.loads(r.read().decode('utf-8'))


def place_text(key, keywords, city=''):
    params = {'keywords': keywords, 'key': key, 'offset': 10, 'page': 1, 'extensions': 'all', 'output': 'json'}
    if city:
        params['city'] = city
    r = request_amap('https://restapi.amap.com/v3/place/text?' + urllib.parse.urlencode(params))
    if r.get('status') != '1':
        raise RuntimeError(f"AMapERR {r.get('infocode', '')} {r.get('info', '')}")
    return r


def input_tips(key, keywords, city=''):
    params = {'keywords': keywords, 'key': key, 'citylimit': 'true' if city else 'false', 'output': 'json'}
    if city:
        params['city'] = city
    r = request_amap('https://restapi.amap.com/v3/assistant/inputtips?' + urllib.parse.urlencode(params))
    if r.get('status') != '1':
        raise RuntimeError(f"AMapERR {r.get('infocode', '')} {r.get('info', '')}")
    return r


def score_poi(poi, branch, city):
    pname = strip_parens(norm_name(poi.get('name', '')))
    bname = strip_parens(norm_name(branch))
    city_ok = city_in(
        str(poi.get('cityname', '')) + str(poi.get('pname', '')) + str(poi.get('address', '')),
        city,
    )
    if pname and pname == bname:
        base = 100
    elif pname and bname and (bname in pname or pname in bname):
        base = 85
    else:
        prefix = firm_prefix(branch)
        has_marker = '分所' in pname or '总部' in pname
        if prefix and prefix in pname and has_marker:
            base = 70
        elif prefix and prefix in pname:
            base = 60
        else:
            base = 0
    return base, city_ok


def pick_best(pois, branch, city):
    """返回 (best_poi, quality)。"""
    scored = []
    for p in pois:
        base, city_ok = score_poi(p, branch, city)
        scored.append((base, city_ok, p))
    scored.sort(key=lambda x: -x[0])
    if not scored:
        return None, '未匹配'
    base, city_ok, p = scored[0]
    if base >= 100:
        q = '精确匹配' if city_ok else '名称匹配'
    elif base >= 85:
        q = '名称匹配' if city_ok else '部分匹配'
    elif base >= 70:
        q = '名称匹配' if city_ok else '部分匹配'
    elif base >= 60:
        q = '部分匹配' if city_ok else '候选兜底'
    else:
        q = '候选兜底'
    return p, q


def fetch_poi(key, branch, city):
    """返回 (poi, quality, method, raw_responses)。"""
    raws = []
    fallback = None
    # 变体1: 全名 + 城市
    r = place_text(key, branch, city)
    raws.append(('place_city', r))
    if r.get('status') == '1':
        pois = r.get('pois') or []
        p, q = pick_best(pois, branch, city)
        if p is not None and q == '候选兜底' and fallback is None:
            fallback = (p, q, 'place_city')
        if p is not None and q != '候选兜底':
            return p, q, 'place_city', raws
    # 变体2: 全名, 不限城市
    r = place_text(key, branch, '')
    raws.append(('place_nocity', r))
    if r.get('status') == '1':
        pois = r.get('pois') or []
        p, q = pick_best(pois, branch, city)
        if p is not None and q == '候选兜底' and fallback is None:
            fallback = (p, q, 'place_nocity')
        if p is not None and q not in ('未匹配', '候选兜底'):
            return p, q, 'place_nocity', raws
    # 变体3: 去掉律所后缀的全名 + 城市
    r = place_text(key, norm_name(branch), city)
    raws.append(('place_city_nolegal', r))
    if r.get('status') == '1':
        pois = r.get('pois') or []
        p, q = pick_best(pois, branch, city)
        if p is not None and q == '候选兜底' and fallback is None:
            fallback = (p, q, 'place_city_nolegal')
        if p is not None and q not in ('未匹配', '候选兜底'):
            return p, q, 'place_city_nolegal', raws
    # 变体4: inputtips 兜底
    r = input_tips(key, branch, city)
    raws.append(('inputtips', r))
    if r.get('status') == '1':
        tips = r.get('tips') or []
        cands = []
        for t in tips:
            loc = t.get('location') or ''
            if not loc or ',' not in loc:
                continue
            cands.append({
                'name': t.get('name', ''),
                'address': t.get('address', ''),
                'cityname': t.get('city', ''),
                'pname': t.get('province', ''),
                'location': loc,
                'type': t.get('type', ''),
                'id': t.get('id', ''),
                'adcode': t.get('adcode', ''),
            })
        p, q = pick_best(cands, branch, city)
        if p is not None and q == '候选兜底' and fallback is None:
            fallback = (p, q, 'inputtips')
        if p is not None and q not in ('未匹配', '候选兜底'):
            return p, q, 'inputtips', raws
    if fallback is not None:
        return fallback[0], fallback[1], fallback[2], raws
    return None, '未匹配', '', raws


def main():
    if len(sys.argv) < 2:
        print('用法: python geocode_branches_amap.py <高德Key> [输出日期]')
        sys.exit(2)
    key = sys.argv[1]
    date = sys.argv[2] if len(sys.argv) > 2 else '2026-08-03'
    geo = find_geo_dir()
    src = os.path.join(geo, [f for f in os.listdir(geo) if f.endswith('.csv') and not f.startswith(('auditor_addr', 'manual_', '分所_高德', '分所办公'))][0])
    out = os.path.join(geo, f'分所_高德检索结果_{date}.csv')
    rawlog = os.path.join(geo, f'raw_amap_分所_{date}.jsonl')

    with open(src, encoding='utf-8-sig', newline='') as f:
        rows = list(csv.DictReader(f))
    print(f'输入: {src} 共 {len(rows)} 家分所')

    flds = ['分所名称', '登记城市', '所属总所', '签字审计师人数', '查询城市',
            'poi名称', 'poi地址', 'poi省份', 'poi城市', 'poi类型', 'poi编号',
            '经度', '纬度', '匹配质量', '命中方式', '失败原因']
    done_names = {}
    if os.path.exists(out):
        with open(out, encoding='utf-8-sig', newline='') as f:
            all_rows = list(csv.DictReader(f))
        seen = {}
        for r in all_rows:
            seen[r['分所名称']] = r
        final_rows = [r for r in seen.values() if r['匹配质量'] in ('精确匹配', '名称匹配')]
        if len(final_rows) != len(all_rows):
            with open(out, 'w', encoding='utf-8-sig', newline='') as f:
                w = csv.DictWriter(f, fieldnames=flds)
                w.writeheader()
                for r in final_rows:
                    w.writerow(r)
            print(f'去重清理: {len(all_rows)} -> {len(final_rows)} 行(仅保留精确/名称匹配)')
        done_names = {r['分所名称'] for r in final_rows}
        print(f'断点续跑: 保留高质量 {len(done_names)} 家, 其余重跑')

    new_file = not os.path.exists(out)
    fout = open(out, 'a', encoding='utf-8-sig', newline='')
    w = csv.DictWriter(fout, fieldnames=flds)
    if new_file:
        w.writeheader()
    rawf = open(rawlog, 'a', encoding='utf-8')

    quota_hit = False
    for idx, r in enumerate(rows):
        name = r['分所名称'].strip()
        if name in done_names:
            continue
        city = r['登记城市_最新快照'].strip()
        branch_q = name
        city_q = city if city else ''
        out_row = {
            '分所名称': name, '登记城市': city, '所属总所': r.get('所属总所', '').strip(),
            '签字审计师人数': r.get('签字审计师人数', '').strip(), '查询城市': city_q,
        }
        try:
            poi, q, method, raws = fetch_poi(key, branch_q, city_q)
        except urllib.error.HTTPError as e:
            body = ''
            try:
                body = e.read().decode('utf-8')
            except Exception:
                pass
            out_row['失败原因'] = f'HTTP {e.code} {body[:200]}'
            w.writerow(out_row)
            fout.flush()
            if e.code in (403, 429):
                quota_hit = True
                break
            continue
        except RuntimeError as e:
            msg = str(e)
            out_row['失败原因'] = msg
            w.writerow(out_row)
            fout.flush()
            if 'AMapERR 10003' in msg or 'AMapERR 10009' in msg or 'AMapERR 10020' in msg:
                print('高德返回业务错误, 停止:', msg)
                quota_hit = True
                break
            time.sleep(2)
            continue
        except Exception as e:
            out_row['失败原因'] = f'异常: {type(e).__name__} {e}'
            w.writerow(out_row)
            fout.flush()
            time.sleep(2)
            continue

        for tag, resp in raws:
            rawf.write(json.dumps({'分所名称': name, '查询城市': city_q, '接口': tag,
                                   '响应': resp}, ensure_ascii=False) + '\n')
        rawf.flush()

        if poi is not None:
            loc = poi.get('location', '')
            lng, lat = '', ''
            if loc and ',' in loc:
                lng, lat = loc.split(',', 1)
            out_row.update({
                'poi名称': poi.get('name', ''), 'poi地址': poi.get('address', ''),
                'poi省份': poi.get('pname', ''), 'poi城市': poi.get('cityname', ''),
                'poi类型': poi.get('type', ''), 'poi编号': poi.get('id', ''),
                '经度': lng, '纬度': lat, '匹配质量': q, '命中方式': method,
            })
        else:
            out_row['失败原因'] = '未匹配'
        w.writerow(out_row)
        fout.flush()
        if (idx + 1) % 20 == 0:
            print(f'进度: {idx + 1}/{len(rows)}')
        time.sleep(0.65)

    fout.close()
    rawf.close()
    if quota_hit:
        print('注意: 高德返回配额/权限错误, 已停止。请检查 Key 配额或稍后再跑。')
    print('完成。输出:', out)


if __name__ == '__main__':
    main()
