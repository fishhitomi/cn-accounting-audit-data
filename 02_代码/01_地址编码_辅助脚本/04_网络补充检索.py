# -*- coding: utf-8 -*-
"""
对公开网络检索"未找到"的分所做第二轮补充检索:
搜狗移动(带Cookie) 为主, 神马搜索兜底; 全文本上下文过滤抽取地址。
"""
import csv
import html as htmlmod
import json
import os
import re
import time
import urllib.parse
import urllib.request


UA_SOGOU = {
    'User-Agent': 'Mozilla/5.0 (Linux; Android 10; SM-G981B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36',
    'Cookie': 'SUV=1901010000000000; ABTEST=0|1680000000|v1; IPLOC=CN1100; SUID=0000000000000000',
    'Referer': 'https://www.sogou.com/',
    'Accept-Language': 'zh-CN,zh;q=0.9',
}
UA_SM = {
    'User-Agent': 'Mozilla/5.0 (Linux; Android 10; SM-G981B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36',
    'Accept-Language': 'zh-CN,zh;q=0.9',
}


def find_geo_dir():
    for d in os.listdir('.'):
        if d.startswith('01_'):
            return os.path.join(d, 'geo')
    raise FileNotFoundError('geo dir not found')


def fetch(url, headers):
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=20) as r:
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
    r'(?:注册地址|经营场所|联系地址|办公地址|住所地|企业通信地址|通讯地址|单位地址|公司地址|机构地址|地址)\s*[:：]?\s*'
    r'([\u4e00-\u9fa5A-Za-z0-9#（）()\-—]{6,90})'
)
ADDR_RE2 = re.compile(
    r'([\u4e00-\u9fa5]{2,6}(?:省|自治区))?([\u4e00-\u9fa5]{2,8}?(?:市|州|盟|地区))?'
    r'[\u4e00-\u9fa5]{0,12}?(?:区|县|市)?[\u4e00-\u9fa5A-Za-z0-9\-]{1,8}?'
    r'(?:路|街|大道|巷|弄|号|广场|大厦|中心|楼|园|城|苑|庭|府)'
    r'[\u4e00-\u9fa5A-Za-z0-9（）()\-—]{0,40}'
)


def firm_prefix(firm):
    b = firm.replace('（', '(').replace('）', ')')
    m = re.match(r'^(.+?)(?:会计师事务所|事务所|会计师)', b)
    return m.group(1) if m else b[:6]


def extract_candidates(text, prefix, city):
    sc = short_city(city)
    cands = []
    for m in ADDR_RE.finditer(text):
        a = m.group(1).strip(' ,，。;；|')
        win = text[max(0, m.start() - 70): m.end() + 70]
        if sc in a and (prefix in win or '会计师' in win or '分所' in win):
            cands.append(a)
    for m in ADDR_RE2.finditer(text):
        a = m.group(0)
        win = text[max(0, m.start() - 50): m.end() + 50]
        if len(a) >= 8 and sc in a and (prefix in win or '会计师' in win or '分所' in win):
            cands.append(a)
    return list(dict.fromkeys(cands))


def query_sogou_m(firm, city):
    h = fetch('https://www.sogou.com/web?query=' + urllib.parse.quote(firm + ' 地址'), UA_SOGOU)
    cands = extract_candidates(clean(h), firm_prefix(firm), city)
    return 'sogou_m', h, cands


def query_sm(firm, city):
    h = fetch('https://m.sm.cn/s?q=' + urllib.parse.quote(firm + ' 地址'), UA_SM)
    cands = extract_candidates(clean(h), firm_prefix(firm), city)
    return 'sm_m', h, cands


def main():
    date = '2026-08-03'
    geo = find_geo_dir()
    csv_f = os.path.join(geo, f'分所_网络检索_{date}.csv')
    raw_f = os.path.join(geo, f'raw_web_分所_{date}.jsonl')
    with open(csv_f, encoding='utf-8-sig', newline='') as f:
        rows = list(csv.DictReader(f))
    todo = [r for r in rows if r['状态'] == '未找到']
    print('待重试:', len(todo))

    rf = open(raw_f, 'a', encoding='utf-8')
    updated = 0
    for idx, r in enumerate(todo):
        name = r['分所名称']
        city = r['登记城市']
        done_flag = False
        for engine, qf in (('sogou_m', query_sogou_m), ('sm_m', query_sm)):
            if done_flag:
                break
            try:
                en, h, cands = qf(name, city)
                rf.write(json.dumps({'分所名称': name, '引擎': en, 'html_len': len(h),
                                     '候选': cands[:5]}, ensure_ascii=False) + '\n')
                rf.flush()
                if cands:
                    r['状态'] = '已找到'
                    r['地址_首选'] = cands[0]
                    r['地址_候选'] = ' || '.join(cands[1:4])
                    r['来源_首选'] = f'搜狗移动({en}) 全文本抽取'
                    r['来源_候选'] = ''
                    r['匹配说明'] = f'第二轮{en}命中; 候选数 {len(cands)}'
                    updated += 1
                    done_flag = True
            except Exception as e:
                rf.write(json.dumps({'分所名称': name, '引擎': en, '错误': str(e)}, ensure_ascii=False) + '\n')
                rf.flush()
        if not done_flag:
            r['匹配说明'] = r.get('匹配说明', '') + '; 第二轮仍未找到'
        if (idx + 1) % 10 == 0:
            print(f'进度: {idx + 1}/{len(todo)}, 本轮新增 {updated}')
        time.sleep(1.8)
    rf.close()

    by_name = {r['分所名称']: r for r in todo}
    with open(csv_f, 'w', encoding='utf-8-sig', newline='') as f:
        flds = list(rows[0].keys())
        w = csv.DictWriter(f, fieldnames=flds)
        w.writeheader()
        for r in rows:
            w.writerow(by_name.get(r['分所名称'], r))
    print('完成, 本轮新增命中:', updated)


if __name__ == '__main__':
    main()
