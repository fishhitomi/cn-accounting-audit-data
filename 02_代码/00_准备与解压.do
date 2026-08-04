*======================================================================
* 00 准备与解压
* 功能: 设定全局路径; 若尚未解压, 将五个 CSMAR 压缩包解压到 00_原始数据/
* 输入: 00_原始数据/ 下的五个 *.zip
* 输出: 00_原始数据/STK_LISTEDCOINFOANL.dta 等五个 dta
*======================================================================
clear all
set more off

global root "D:\BaiduSyncdisk\A4下\审计地理距离、异地审计（2000-2024）"
global raw  "$root\00_原始数据"
global mid  "$root\01_中间数据"
global out  "$root\03_输出"

cap mkdir "$raw"
cap mkdir "$out"

* 若 dta 尚不存在则解压
* 注: 文件名硬编码, 避免中文文件名通配符枚举在部分环境下失效
cd "$raw"
cap confirm file "STK_LISTEDCOINFOANL.dta"
if _rc!=0 {
    unzipfile "$raw\上市公司基本信息年度表104049436(仅供首都经济贸易大学使用).zip"
}
cap confirm file "AR_LISTCOMPAUDIT.dta"
if _rc!=0 {
    unzipfile "$raw\上市公司审计机构列表135655476(仅供安徽师范大学使用).zip"
}
cap confirm file "AR_CPAINFO.dta"
if _rc!=0 {
    unzipfile "$raw\中国注册会计师个人情况表132526654(仅供中央财经大学使用).zip"
}
* 分总所信息表 (2017-2025): 分所登记城市 / 总所办公地址
cap confirm file "AR_AFBRANCHINFO.dta"
if _rc!=0 {
    unzipfile "$raw\会计事务分所信息(2017-2025)133301945(仅供首都经济贸易大学使用).zip"
}
cap confirm file "AR_AFINFO.dta"
if _rc!=0 {
    unzipfile "$raw\会计事务总所信息(2017-2025)133252635(仅供首都经济贸易大学使用).zip"
}

* 校验
foreach f in STK_LISTEDCOINFOANL AR_LISTCOMPAUDIT AR_CPAINFO AR_AFBRANCHINFO AR_AFINFO {
    cap confirm file "`f'.dta"
    if _rc!=0 {
        di as error "缺少 `f'.dta, 请检查原始压缩包"
        error 601
    }
}
di "==== 00 完成 ===="
