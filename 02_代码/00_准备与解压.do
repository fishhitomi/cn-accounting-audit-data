*======================================================================
* 00 准备与解压
* 功能: 设定全局路径; 若尚未解压, 将五个 CSMAR 压缩包解压到 00_原始数据/
* 输入: 00_原始数据/ 下的五个 *.zip
* 输出: 00_原始数据/STK_LISTEDCOINFOANL.dta 等五个 dta
*======================================================================
clear all
set more off

*------------------------------------------------------------------
* 路径设置: 自动定位项目根目录 (本 do 文件所在目录的上一级)
* 若自动定位失败, 可手动修改下面一行:
*------------------------------------------------------------------
global root = subinstr(subinstr("`c(filename)'", "\", "/", .), "/02_code/00_*.do", "", .)
if "$root" == "" global root "."
global raw  "$root/00_原始数据"
global mid  "$root/01_中间数据"
global out  "$root/03_输出"

cap mkdir "$raw"
cap mkdir "$out"

* 若 dta 尚不存在则解压
* 注: 使用通配符匹配 zip 文件名, 避免硬编码文件名中的机构授权信息
cd "$raw"

* --- 1. 上市公司基本信息年度表 ---
cap confirm file "STK_LISTEDCOINFOANL.dta"
if _rc!=0 {
    local z : dir "$raw" files "上市公司基本信息年度表*.zip"
    if `"`z'"' != "" unzipfile `"$raw/`=subinstr(`"`z'"', `"', "", 1)'"'
}

* --- 2. 上市公司审计机构列表 ---
cap confirm file "AR_LISTCOMPAUDIT.dta"
if _rc!=0 {
    local z : dir "$raw" files "上市公司审计机构列表*.zip"
    if `"`z'"' != "" unzipfile `"$raw/`=subinstr(`"`z'"', `"', "", 1)'"'
}

* --- 3. 中国注册会计师个人情况表 ---
cap confirm file "AR_CPAINFO.dta"
if _rc!=0 {
    local z : dir "$raw" files "中国注册会计师个人情况表*.zip"
    if `"`z'"' != "" unzipfile `"$raw/`=subinstr(`"`z'"', `"', "", 1)'"'
}

* --- 4. 会计事务分所信息表 (2017-2025) ---
cap confirm file "AR_AFBRANCHINFO.dta"
if _rc!=0 {
    local z : dir "$raw" files "会计事务分所信息*.zip"
    if `"`z'"' != "" unzipfile `"$raw/`=subinstr(`"`z'"', `"', "", 1)'"'
}

* --- 5. 会计事务总所信息表 (2017-2025) ---
cap confirm file "AR_AFINFO.dta"
if _rc!=0 {
    local z : dir "$raw" files "会计事务总所信息*.zip"
    if `"`z'"' != "" unzipfile `"$raw/`=subinstr(`"`z'"', `"', "", 1)'"'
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
