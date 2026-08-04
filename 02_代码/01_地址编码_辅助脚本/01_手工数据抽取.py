# -*- coding: utf-8 -*-
"""
离线抽取两个手工 Excel 中的地址数据, 整理为规范 CSV (命名管理见输出文件名)。

输入(00_原始数据/):
  (1) 08-20数据 第一部分(亓峰).xlsx
      - Sheet1: 公司-年度 + 会计师事务所/事务所总所具体地址 + 分所所在省/市
      - Sheet3: 审计师-分所手工明细, 含"分所具体地址"(街道级, 稀疏)
  (3) 数据最终版.xlsx
      - 整合版: 公司-年度 + 会计师事务所/事务所具体地址 + 分所所在省/市

输出(01_中间数据/geo/, 统一前缀 manual_ + 日期):
  manual_分所街道地址_YYYYMMDD.csv   : 分所名称 -> 街道地址(来源 Sheet3, 唯一键)
  manual_总所办公地址_YYYYMMDD.csv   : 事务所名称 -> 办公地址(Sheet1 + 整合版)
  manual_分所城市信息_YYYYMMDD.csv   : 分所名称 -> 省/市(两份表合并)
  manual_来源登记_YYYYMMDD.csv       : 每个唯一值对应的源文件/工作表/行号
"""
import csv
import os
from collections import OrderedDict


def find_raw_dir():
    for d in os.listdir('.'):
        if d.startswith('00_'):
            return d
    raise FileNotFoundError('00_原始数据 目录不存在')


def find_geo_dir():
    for d in os.listdir('.'):
        if d.startswith('01_'):
            return os.path.join(d, 'geo')
    raise FileNotFoundError('01_中间数据/geo 目录不存在')


def norm(s):
    if s is None:
        return ''
    return str(s).replace(' ', '').replace('\u3000', '').replace('（', '(').replace('）', ')').strip()


def main():
    import openpyxl

    raw = find_raw_dir()
    geo = find_geo_dir()
    f1 = os.path.join(raw, [f for f in os.listdir(raw) if f.startswith('（1）')][0])
    f3 = os.path.join(raw, [f for f in os.listdir(raw) if f.startswith('（3）')][0])

    # ---------------- Sheet3: 分所街道地址 ----------------
    branch_addr = OrderedDict()   # 分所名称 -> {地址, 源文件, 工作表, 行号, 城市}
    source_reg = []
    wb = openpyxl.load_workbook(f1, read_only=True, data_only=True)
    ws = wb['Sheet3']
    for i, row in enumerate(ws.iter_rows(values_only=True), start=1):
        if i <= 2 or row is None or len(row) < 13:
            continue
        vals = [str(x).strip() if x is not None else '' for x in row]
        branch = norm(vals[8])
        addr = vals[12]
        prov = vals[10]
        city = vals[11]
        special = vals[13]
        if addr and addr not in ('0', '查无此人') and branch:
            key = branch
            if key not in branch_addr:
                branch_addr[key] = {
                    '分所名称': branch,
                    '分所街道地址_手工': addr,
                    '地址所在省_手工': prov,
                    '地址所在市_手工': city,
                    '特殊情况_手工': special,
                    '源文件': os.path.basename(f1),
                    '源工作表': 'Sheet3',
                    '源行号': i,
                }
            source_reg.append({
                '数据类型': '分所街道地址', '唯一键': key,
                '源文件': os.path.basename(f1), '源工作表': 'Sheet3', '源行号': i,
            })
    wb.close()

    # ---------------- Sheet1: 总所办公地址 + 分所城市 ----------------
    hq_addr = OrderedDict()
    branch_city = OrderedDict()
    wb = openpyxl.load_workbook(f1, read_only=True, data_only=True)
    ws = wb['Sheet1']
    for i, row in enumerate(ws.iter_rows(values_only=True), start=1):
        if i == 1 or row is None or len(row) < 23:
            continue
        vals = [str(x).strip() if x is not None else '' for x in row]
        firm = norm(vals[6])
        hq = vals[7]
        if firm and hq:
            key = firm
            if key not in hq_addr:
                hq_addr[key] = {
                    '事务所名称': firm,
                    '办公地址_手工': hq,
                    '源文件': os.path.basename(f1),
                    '源工作表': 'Sheet1',
                    '源行号': i,
                }
        # 两位审计师的分所省/市
        for c0, c1, c2 in ((9, 11, 12), (17, 19, 20)):
            if len(vals) > c2:
                bprov, bcity, _ = vals[c0], vals[c1], vals[c2]
                if bcity and bcity not in ('0', ''):
                    key = (norm(vals[6]), bcity)
                    if key not in branch_city:
                        branch_city[key] = {
                            '所属总所_手工': norm(vals[6]),
                            '分所所在省_手工': bprov,
                            '分所所在市_手工': bcity,
                            '源文件': os.path.basename(f1),
                            '源工作表': 'Sheet1',
                            '源行号': i,
                        }
    wb.close()

    # ---------------- 整合版: 总所办公地址 + 分所城市 ----------------
    wb = openpyxl.load_workbook(f3, read_only=True, data_only=True)
    ws = wb['整合版']
    for i, row in enumerate(ws.iter_rows(values_only=True), start=1):
        if i == 1 or row is None or len(row) < 23:
            continue
        vals = [str(x).strip() if x is not None else '' for x in row]
        firm = norm(vals[7])
        hq = vals[8]
        if firm and hq:
            key = firm
            if key not in hq_addr:
                hq_addr[key] = {
                    '事务所名称': firm,
                    '办公地址_手工': hq,
                    '源文件': os.path.basename(f3),
                    '源工作表': '整合版',
                    '源行号': i,
                }
        for c0, c1 in ((13, 14), (18, 19)):
            if len(vals) > c1:
                bprov, bcity = vals[c0], vals[c1]
                if bcity and bcity not in ('0', ''):
                    key = (firm, bcity)
                    if key not in branch_city:
                        branch_city[key] = {
                            '所属总所_手工': firm,
                            '分所所在省_手工': bprov,
                            '分所所在市_手工': bcity,
                            '源文件': os.path.basename(f3),
                            '源工作表': '整合版',
                            '源行号': i,
                        }
    wb.close()

    # ---------------- 写输出 ----------------
    date = '2026-08-03'

    def write_csv(fname, fieldnames, rows):
        path = os.path.join(geo, fname)
        with open(path, 'w', encoding='utf-8-sig', newline='') as f:
            w = csv.DictWriter(f, fieldnames=fieldnames)
            w.writeheader()
            for r in rows:
                w.writerow(r)
        print('已写出:', path, '行数=', len(rows))

    write_csv(
        f'manual_分所街道地址_{date}.csv',
        ['分所名称', '分所街道地址_手工', '地址所在省_手工', '地址所在市_手工',
         '特殊情况_手工', '源文件', '源工作表', '源行号'],
        list(branch_addr.values()),
    )
    write_csv(
        f'manual_总所办公地址_{date}.csv',
        ['事务所名称', '办公地址_手工', '源文件', '源工作表', '源行号'],
        list(hq_addr.values()),
    )
    write_csv(
        f'manual_分所城市信息_{date}.csv',
        ['所属总所_手工', '分所所在省_手工', '分所所在市_手工', '源文件', '源工作表', '源行号'],
        list(branch_city.values()),
    )
    write_csv(
        f'manual_来源登记_{date}.csv',
        ['数据类型', '唯一键', '源文件', '源工作表', '源行号'],
        source_reg,
    )


if __name__ == '__main__':
    main()
