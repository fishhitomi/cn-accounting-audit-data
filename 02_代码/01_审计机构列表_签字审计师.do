*======================================================================
* 01 审计机构列表 -> 签字审计师 PersonID1/2/3 (code-year)
* 输入: 00_原始数据/AR_LISTCOMPAUDIT.dta
* 输出: 中间数据/PersonID00-24.dta
* 口径: Source==0 定期财务公告; AuditItems==1 财务审计;
*       TerritoryForeignIdentity==1 境内; SignatureCPA 非空; code-year 唯一
*======================================================================
clear all
set more off

* 自动定位项目根目录 (本 do 文件所在目录的上一级)
global root = subinstr(subinstr("`c(filename)'", "\", "/", .), "/02_code/01_*.do", "", .)
if "$root" == "" global root "."
global raw  "$root\00_原始数据"
global mid  "$root\01_中间数据"

use "$raw\AR_LISTCOMPAUDIT.dta", clear

* 标识与年份
ren Symbol code
destring code, replace
cap confirm string variable EndDate
if _rc==0 gen year = real(substr(EndDate,1,4))
else {
    tostring EndDate, replace
    gen year = real(substr(EndDate,1,4))
}
order code year
drop if missing(code) | missing(year)

* 筛选: 定期财务公告 + 财务审计 + 境内 + 有签字会计师
keep if Source==0
keep if AuditItems==1
keep if TerritoryForeignIdentity==1
drop if missing(SignatureCPA) | SignatureCPA==""

* 公司-年度唯一
duplicates drop code year, force

keep code year AccountingFirmName InstitutionID SignatureCPA PersonID

* 拆分签字审计师 PersonID (按逗号, 取前3位)
cap confirm string variable PersonID
if _rc!=0 tostring PersonID, replace force
split PersonID, p(",")
drop PersonID
foreach i in 1 2 3 {
    cap confirm variable PersonID`i'
    if _rc==0 {
        replace PersonID`i' = "" if PersonID`i'=="N/A" | PersonID`i'=="NA" | PersonID`i'=="nan"
        destring PersonID`i', replace force
    }
}
keep code year AccountingFirmName InstitutionID SignatureCPA PersonID1 PersonID2 PersonID3

compress
save "$mid\PersonID00-24.dta", replace
di "==== 01 完成: 共 " _N " 个公司-年度 ===="
