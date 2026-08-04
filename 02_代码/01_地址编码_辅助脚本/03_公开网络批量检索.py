# -*- coding: utf-8 -*-
"""
公开网络批量检索分所办公地址 (360搜索为主, 搜狗兜底)。

用法:
  python -X utf8 02_代码/fetch_branch_addresses_web.py [--limit N] [--date 2026-08-03]

输入: 01_中间数据/geo/分所办公地址_汇总_<date>.csv 中 地址来源=城市中心兜底 的分所
输出: 01_中间数据/geo/分所_网络检索_<date>.csv (逐家结果, 增量)
      01_中间数据/geo/raw_web_分所_<date>.jsonl (原始抓取留痕)
"""
import argparse
import csv
import html as htmlmod
import json
import os
import re
import time
import urllib.parse
import urllib.request


UA = {
    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36',
    'Accept-Language': 'zh-CN,zh;q=0.9',
}


def find_geo_dir():
    for d in os.listdir('.'):
        if d.startswith('01_'):
            return os.path.join(d, 'geo')
    raise FileNotFoundError('geo dir not found')


def fetch(url, timeout=20):
    req = urllib.request.Request(url, headers=dict(UA))
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read().decode('utf-8', 'ignore')


def clean(s):
    s = re.sub(r'<script.*?</script>', ' ', s, flags=re.S)
    s = re.sub(r'<style.*?</style>', ' ', s, flags=re.S)
    s = re.sub(r'<[^>]+>', ' ', s)
    return htmlmod.unescape(re.sub(r'\s+', ' ', s)).strip()


def short_city(c):
    c = (c or '').strip()
    for suf in ('特别行政区', '地区', '自治州', '盟'):
        if c.endswith(suf):
            return c[: -len(suf)]
    if c.endswith('市') and len(c) > 2:
        return c[:-1]
    return c


ADDR_RE = re.compile(
    r'(?:注册地址|联系地址|办公地址|经营场所|住所地|企业通信地址|通讯地址|单位地址|公司地址|机构地址|地址)\s*[:：]?\s*'
    r'([\u4e00-\u9fa5A-Za-z0-9#（）()\-—]{6,90})'
)
ADDR_RE2 = re.compile(
    r'([\u4e00-\u9fa5]{2,6}(?:省|自治区))?([\u4e00-\u9fa5]{2,8}?(?:市|州|盟|地区))?'
    r'[\u4e00-\u9fa5]{0,12}?(?:区|县|市)?[\u4e00-\u9fa5A-Za-z0-9\-]{1,8}?'
    r'(?:路|街|大道|巷|弄|号|广场|大厦|中心|楼|园|城|苑|庭|府)'
    r'[\u4e00-\u9fa5A-Za-z0-9（）()\-—]{0,40}'
)


def extract_addresses(text):
    out = []
    for m in ADDR_RE.finditer(text):
        out.append(m.group(1).strip(' ,，。;；|'))
    if not out:
        for m in ADDR_RE2.finditer(text):
            a = m.group(0)
            if len(a) >= 8:
                out.append(a)
    # 去重保序
    seen = set()
    res = []
    for a in out:
        if a not in seen:
            seen.add(a)
            res.append(a)
    return res


def parse_360(h):
    items = re.findall(r'<li class="res-list".*?</li>', h, re.S)
    res = []
    for it in items:
        murl = re.search(r'<h3[^>]*><a[^>]*href="([^"]+)"', it)
        mtitle = re.search(r'<h3[^>]*>(.*?)</h3>', it, re.S)
        mp = re.findall(r'<p class="res-desc[^"]*"[^>]*>(.*?)</p>', it, re.S) or \
             re.findall(r'<p[^>]*>(.*?)</p>', it, re.S)
        title = clean(mtitle.group(1)) if mtitle else ''
        url = murl.group(1) if murl else ''
        snip = ' | '.join(clean(p) for p in mp)
        if title or url:
            res.append({'title': title, 'url': url, 'snippet': snip})
    return res


def parse_sogou(h):
    blocks = re.findall(r'<div class="vrwrap".*?</div>\s*</div>', h, re.S)
    if not blocks:
        blocks = re.findall(r'<div class="rb".*?</div>', h, re.S)
    res = []
    for b in blocks:
        t = re.search(r'<h3[^>]*>(.*?)</h3>', b, re.S)
        a = re.search(r'<a[^>]*href="([^"]+)"', b)
        p = re.findall(r'<div class="text-layout">(.*?)</div>', b, re.S) or \
            re.findall(r'<div class="star-wiki[^"]*">(.*?)</div>', b, re.S) or \
            re.findall(r'<p[^>]*>(.*?)</p>', b, re.S)
        title = clean(t.group(1)) if t else ''
        url = a.group(1) if a else ''
        snip = clean(' '.join(p))
        if title or url:
            res.append({'title': title, 'url': url, 'snippet': snip})
    return res


def query_360(firm):
    h = fetch('https://www.so.com/s?q=' + urllib.parse.quote(firm + ' 地址'))
    return h, parse_360(h)


def query_360_reg(firm):
    h = fetch('https://www.so.com/s?q=' + urllib.parse.quote(firm + ' 注册地址'))
    return h, parse_360(h)


def query_sogou(firm):
    h = fetch('https://www.sogou.com/web?query=' + urllib.parse.quote(firm + ' 地址'))
    return h, parse_sogou(h)


def pick_address(hits, city):
    """从结果集中抽取候选地址, 返回 (city_ok列表, 全部地址, 来源映射)。"""
    sc = short_city(city)
    addrs = []
    for x in hits[:10]:
        addrs.extend(extract_addresses(x['title'] + ' ' + x['snippet']))
    city_ok = []
    for a in addrs:
        if sc and sc not in a:
            continue
        ctx = ''
        for x in hits:
            if a in (x['title'] + ' ' + x['snippet']):
                ctx = (x['title'] + ' ' + x['snippet'])
                break
        if '会计师' not in ctx and '分所' not in ctx:
            continue
        city_ok.append(a)
    city_ok = list(dict.fromkeys(city_ok))
    src_by_addr = {}
    for x in hits:
        for a in extract_addresses(x['title'] + ' ' + x['snippet']):
            src_by_addr.setdefault(a, []).append((x['title'][:60], x['url'][:140]))
    return city_ok, addrs, src_by_addr


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--limit', type=int, default=0)
    ap.add_argument('--date', default='2026-08-03')
    ap.add_argument('--retry', action='store_true', help='只重试"未找到"行(搜狗+360注册地址变体)')
    args = ap.parse_args()

    geo = find_geo_dir()
    date = args.date
    sum_f = os.path.join(geo, f'分所办公地址_汇总_{date}.csv')
    with open(sum_f, encoding='utf-8-sig', newline='') as f:
        rows = list(csv.DictReader(f))
    if args.retry:
        csv_f = os.path.join(geo, f'分所_网络检索_{date}.csv')
        with open(csv_f, encoding='utf-8-sig', newline='') as f:
            all_rows = list(csv.DictReader(f))
        todo = [r for r in all_rows if r['状态'] == '未找到']
    else:
        todo = [r for r in rows if r['地址来源'] == '城市中心兜底']
    if args.limit:
        todo = todo[: args.limit]
    print('待检索分所:', len(todo))

    out_f = os.path.join(geo, f'分所_网络检索_{date}.csv')
    raw_f = os.path.join(geo, f'raw_web_分所_{date}.jsonl')
    flds = ['分所名称', '登记城市', '所属总所', '签字审计师人数', '状态',
            '地址_首选', '地址_候选', '来源_首选', '来源_候选', '匹配说明']

    done = set()
    if os.path.exists(out_f) and not args.retry:
        with open(out_f, encoding='utf-8-sig', newline='') as f:
            for r in csv.DictReader(f):
                done.add(r['分所名称'])
        print('断点续跑: 已完成', len(done))

    if args.retry:
        updated = []
        rf = open(raw_f, 'a', encoding='utf-8')
        for idx, r in enumerate(todo):
            name = r['分所名称']
            city = r['登记城市']
            hits = []
            try:
                h2, res2 = query_sogou(name)
                hits.extend(res2)
                rf.write(json.dumps({'分所名称': name, '引擎': 'sogou_retry', 'html_len': len(h2),
                                     '结果': res2[:8]}, ensure_ascii=False) + '\n')
            except Exception as e:
                rf.write(json.dumps({'分所名称': name, '引擎': 'sogou_retry', '错误': str(e)}, ensure_ascii=False) + '\n')
            try:
                h3, res3 = query_360_reg(name)
                hits.extend(res3)
                rf.write(json.dumps({'分所名称': name, '引擎': '360_reg', 'html_len': len(h3),
                                     '结果': res3[:8]}, ensure_ascii=False) + '\n')
            except Exception as e:
                rf.write(json.dumps({'分所名称': name, '引擎': '360_reg', '错误': str(e)}, ensure_ascii=False) + '\n')
            rf.flush()
            city_ok, addrs, src_by_addr = pick_address(hits, city)
            if city_ok:
                best = city_ok[0]
                srcs = src_by_addr.get(best, [])
                r['状态'] = '已找到'
                r['地址_首选'] = best
                r['地址_候选'] = ' || '.join(city_ok[1:4])
                r['来源_首选'] = ' | '.join(f'{t} ({u})' for t, u in srcs[:2])
                r['来源_候选'] = ''
                r['匹配说明'] = f'重试命中; 候选数 {len(city_ok)}'
            else:
                r['匹配说明'] = r.get('匹配说明', '') + '; 重试仍未找到'
            updated.append(r)
            if (idx + 1) % 10 == 0:
                print(f'重试进度: {idx + 1}/{len(todo)}')
            time.sleep(0.8)
        rf.close()
        with open(out_f, 'w', encoding='utf-8-sig', newline='') as f:
            w = csv.DictWriter(f, fieldnames=flds)
            w.writeheader()
            for r in all_rows:
                if r['分所名称'] in {x['分所名称'] for x in todo}:
                    # 用更新后的版本
                    match = next((u for u in updated if u['分所名称'] == r['分所名称']), r)
                    w.writerow(match)
                else:
                    w.writerow(r)
        print('重试完成:', out_f)
        return

    new_file = not os.path.exists(out_f)
    fo = open(out_f, 'a', encoding='utf-8-sig', newline='')
    w = csv.DictWriter(fo, fieldnames=flds)
    if new_file:
        w.writeheader()
    rf = open(raw_f, 'a', encoding='utf-8')

    for idx, r in enumerate(todo):
        name = r['分所名称']
        if name in done:
            continue
        city = r['登记城市']
        sc = short_city(city)
        hits = []
        try:
            h1, res1 = query_360(name)
            hits = res1
            rf.write(json.dumps({'分所名称': name, '引擎': '360', 'html_len': len(h1),
                                 '结果': res1[:8]}, ensure_ascii=False) + '\n')
        except Exception as e:
            rf.write(json.dumps({'分所名称': name, '引擎': '360', '错误': str(e)}, ensure_ascii=False) + '\n')
        addrs = []
        for x in hits[:8]:
            addrs.extend(extract_addresses(x['title'] + ' ' + x['snippet']))
        if not addrs:
            try:
                h2, res2 = query_sogou(name)
                hits = hits + res2
                rf.write(json.dumps({'分所名称': name, '引擎': 'sogou', 'html_len': len(h2),
                                     '结果': res2[:8]}, ensure_ascii=False) + '\n')
            except Exception as e:
                rf.write(json.dumps({'分所名称': name, '引擎': 'sogou', '错误': str(e)}, ensure_ascii=False) + '\n')
            for x in hits[len(res1):][:8]:
                addrs.extend(extract_addresses(x['title'] + ' ' + x['snippet']))
        rf.flush()

        # 筛选: 地址须含登记城市短名, 且来源文本含"会计师"字样(排除同名异业)
        city_ok = []
        for a in addrs:
            if sc and sc not in a:
                continue
            # 匹配到该地址的来源文本
            ctx = ''
            for x in hits:
                if a in (x['title'] + ' ' + x['snippet']):
                    ctx = (x['title'] + ' ' + x['snippet'])
                    break
            if '会计师' not in ctx and '分所' not in ctx:
                continue
            city_ok.append(a)
        city_ok = list(dict.fromkeys(city_ok))
        src_by_addr = {}
        for x in hits:
            for a in extract_addresses(x['title'] + ' ' + x['snippet']):
                src_by_addr.setdefault(a, []).append((x['title'][:60], x['url'][:140]))

        if city_ok:
            best = city_ok[0]
            srcs = src_by_addr.get(best, [])
            row = {
                '分所名称': name, '登记城市': city, '所属总所': r['所属总所'],
                '签字审计师人数': r['签字审计师人数'], '状态': '已找到',
                '地址_首选': best,
                '地址_候选': ' || '.join(city_ok[1:4]),
                '来源_首选': ' | '.join(f'{t} ({u})' for t, u in srcs[:2]),
                '来源_候选': '',
                '匹配说明': f'候选数 {len(city_ok)}; 命中引擎 bing/sogou',
            }
        else:
            row = {
                '分所名称': name, '登记城市': city, '所属总所': r['所属总所'],
                '签字审计师人数': r['签字审计师人数'], '状态': '未找到',
                '地址_首选': '', '地址_候选': '',
                '来源_首选': '', '来源_候选': '',
                '匹配说明': f'未抽到含{city}的地址 (候选{len(addrs)}条)',
            }
        w.writerow(row)
        fo.flush()
        if (idx + 1) % 10 == 0:
            print(f'进度: {idx + 1}/{len(todo)}')
        time.sleep(0.8)

    fo.close()
    rf.close()
    print('完成:', out_f)


if __name__ == '__main__':
    main()
