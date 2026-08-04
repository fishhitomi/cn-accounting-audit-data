*======================================================================
* 03 审计师分所与城市 (无手工表: 人->机构来自 AR_CPAINFO 原始快照)
* 输入: 原始数据/AR_CPAINFO.dta (CPA 注册快照, 人->机构, 取每人最新一条)
*       原始数据/AR_AFBRANCHINFO.dta (分所登记表, 分所->城市, 取最新快照)
*       中间数据/PersonID00-24.dta (签署名录)
*       中间数据/geo/auditor_addr_geocoded_含分所_2026-08-03.csv
*                  (高德地理编码: 总所地址/坐标 + 分所街道级地址/坐标)
*       中间数据/_citygeo.csv (城市中心坐标, 分所/城市名地址)
*       中间数据/FIRMCITY00-24.dta (公司省市, 用于城市->省份映射)
* 输出: 中间数据/CPAOFFICE.dta (PersonID -> 省市/办公室地址/是否分所/办公室坐标)
*       中间数据/CPALOCATION.xlsx (审计师省市字典, 04 步人级兜底)
*       中间数据/CPAYEAR.dta (PersonID x 年 -> 当年机构/省市/是否分所/坐标,
*                              按审计年份匹配注册快照, 04/05/06 步使用)
* 注: 审计师分所.xlsx 已删除; 不在 AR_CPAINFO 的旧 ID 签字人城市接受缺失。
*======================================================================
clear all
set more off

* 自动定位项目根目录 (本 do 文件所在目录的上一级)
global root = subinstr(subinstr("`c(filename)'", "\", "/", .), "/02_code/03_*.do", "", .)
if "$root" == "" global root "."
global mid  "$root\01_中间数据"

* ---- 1. 签署名录 (PersonID) ----
preserve
    use "$mid\PersonID00-24.dta", clear
    keep PersonID1 PersonID2 PersonID3
    gen long _id = _n
    reshape long PersonID, i(_id) j(_s)
    drop _s _id
    drop if missing(PersonID)
    duplicates drop PersonID, force
    tempfile roster
    save `roster'
restore

* ---- 2. 人->机构: AR_CPAINFO 每人最新快照 ----
preserve
    use "$root\00_原始数据\AR_CPAINFO.dta", clear
    gen long _sgn = date(SgnTime, "YMD")
    format _sgn %td
    sort PersonID _sgn
    by PersonID: keep if _n==_N
    keep PersonID AccountingFirm
    replace AccountingFirm = trim(AccountingFirm) if !missing(AccountingFirm)
    tempfile pfirm
    save `pfirm'
restore
use `roster', clear
merge m:1 PersonID using `pfirm', keep(1 3) nogen
gen byte Branch = (regexm(AccountingFirm, "分所") & !missing(AccountingFirm))

* ---- 3. 分所城市: AR_AFBRANCHINFO 最新快照 ----
preserve
    use "$root\00_原始数据\AR_AFBRANCHINFO.dta", clear
    sort BranchName EntryTime
    by BranchName: keep if _n==_N
    keep BranchName RegistedCity
    ren BranchName AccountingFirm
    ren RegistedCity _REG_CITY
    replace _REG_CITY = trim(_REG_CITY) if !missing(_REG_CITY)
    replace _REG_CITY = subinstr(_REG_CITY, " ", "", .) if !missing(_REG_CITY)
    tempfile reg
    save `reg'
restore
merge m:1 AccountingFirm using `reg', keep(1 3) nogen keepusing(_REG_CITY)
gen str30 CPACITY = _REG_CITY
drop _REG_CITY

* ---- 4. 事务所地址/城市/坐标: 合成高德地理编码表 (按机构, 含总所+分所) ----
preserve
    import delimited "$mid\geo\auditor_addr_geocoded_含分所_2026-08-03.csv", clear varnames(1) case(preserve)
    keep CityAddress AccountingFirm CPACITY lat lon level
    drop if missing(AccountingFirm) | AccountingFirm==""
    duplicates drop AccountingFirm, force
    ren CityAddress _G_ADDR
    ren CPACITY _G_CITY
    ren lat _G_LAT
    ren lon _G_LNG
    ren level _G_LEVEL
    tempfile gmap
    save `gmap'
restore
merge m:1 AccountingFirm using `gmap', keep(1 3) nogen keepusing(_G_ADDR _G_CITY _G_LAT _G_LNG _G_LEVEL)
* 城市: 分所=登记城市(第3步); 总所=地理编码城市
replace CPACITY = _G_CITY if missing(CPACITY) | CPACITY==""
replace CPACITY = trim(CPACITY) if !missing(CPACITY)
replace CPACITY = subinstr(CPACITY, " ", "", .) if !missing(CPACITY)

* ---- 4b. 总所城市补充: AR_AFINFO 注册办公地址解析 (覆盖更名机构) ----
preserve
    use "$root\00_原始数据\AR_AFINFO.dta", clear
    sort AccountingFirmName EntryTime
    by AccountingFirmName: keep if _n==_N
    keep AccountingFirmName OfficeAddress
    ren AccountingFirmName AccountingFirm
    ren OfficeAddress _AF_ADDR
    tempfile afmap
    save `afmap'
restore
merge m:1 AccountingFirm using `afmap', keep(1 3) nogen keepusing(_AF_ADDR)
* 城市词典: _citygeo + 直辖市/港澳短名
preserve
    clear
    input str20 _C
    "北京"
    "上海"
    "天津"
    "重庆"
    "香港"
    "澳门"
    end
    tempfile muni
    save `muni'
restore
preserve
    import delimited "$mid\_citygeo.csv", clear varnames(1) case(preserve)
    ren city _C
    keep _C
    append using `muni'
    duplicates drop _C, force
    gen long _len = -strlen(_C)
    sort _len _C
    drop _len
    tempfile cdict
    save `cdict'
restore
preserve
    use `cdict', clear
    quietly count
    local n = r(N)
    local cities ""
    forvalues j = 1/`n' {
        local c = _C[`j']
        local cities `cities' "`c'"
    }
restore
gen long _pp = .
foreach c of local cities {
    quietly gen long _sp = strpos(_AF_ADDR, "`c'")
    quietly replace CPACITY = "`c'" if _sp > 0 & (_sp < _pp | missing(_pp)) & (missing(CPACITY) | CPACITY=="")
    quietly replace _pp = _sp if _sp > 0 & (_sp < _pp | missing(_pp)) & (missing(CPACITY) | CPACITY=="")
    drop _sp
}
replace CPACITY = "北京市" if CPACITY=="北京"
replace CPACITY = "上海市" if CPACITY=="上海"
replace CPACITY = "天津市" if CPACITY=="天津"
replace CPACITY = "重庆市" if CPACITY=="重庆"
replace CPACITY = "香港特别行政区" if CPACITY=="香港"
replace CPACITY = "澳门特别行政区" if CPACITY=="澳门"
drop _pp _AF_ADDR

* ---- 5. 办公室地址与坐标 ----
gen str200 CityAddress = _G_ADDR
* 分所无街道地址时退回城市名
replace CityAddress = CPACITY if Branch==1 & (missing(_G_ADDR) | _G_ADDR=="")
preserve
    import delimited "$mid\_citygeo.csv", clear varnames(1) case(preserve)
    ren city CPACITY
    ren lng _YLNG
    ren lat _YLAT
    duplicates drop CPACITY, force
    tempfile ycg
    save `ycg'
restore
merge m:1 CPACITY using `ycg', keep(1 3) nogen keepusing(_YLNG _YLAT)
gen double CPA_LNG = _G_LNG
gen double CPA_LAT = _G_LAT
gen str10 CPA_GEOLEVEL = _G_LEVEL
* 分所无街道级坐标(合成表未命中/市级) -> 城市中心兜底
replace CPA_LNG = _YLNG if Branch==1 & missing(CPA_LNG) & !missing(_YLNG)
replace CPA_LAT = _YLAT if Branch==1 & missing(CPA_LAT) & !missing(_YLAT)
replace CPA_GEOLEVEL = "市" if Branch==1 & (missing(CPA_GEOLEVEL) | CPA_GEOLEVEL=="") & !missing(_YLNG)
* 其余机构坐标缺失 -> 城市中心兜底
replace CPA_LNG = _YLNG if missing(CPA_LNG) & !missing(_YLNG)
replace CPA_LAT = _YLAT if missing(CPA_LAT) & !missing(_YLAT)
replace CPA_GEOLEVEL = "市" if missing(CPA_GEOLEVEL) & !missing(CPA_LNG)
drop _G_ADDR _G_CITY _G_LAT _G_LNG _G_LEVEL _YLNG _YLAT

* ---- 6. 省份: 城市->省份映射 (公司省市表 + 硬编码) ----
preserve
    use "$mid\FIRMCITY00-24.dta", clear
    keep FOPROVINCE FOCITY
    drop if missing(FOPROVINCE) | FOPROVINCE=="" | missing(FOCITY) | FOCITY==""
    replace FOCITY = trim(FOCITY) if !missing(FOCITY)
    replace FOCITY = subinstr(FOCITY, " ", "", .) if !missing(FOCITY)
    collapse (firstnm) FOPROVINCE, by(FOCITY)
    ren FOCITY CPACITY
    ren FOPROVINCE _PROV
    tempfile p1
    save `p1'
restore
merge m:1 CPACITY using `p1', keep(1 3) nogen keepusing(_PROV)
gen str24 CPAPROV = _PROV
replace CPAPROV = "吉林省" if CPACITY=="吉林市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "海南省" if CPACITY=="儋州市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "海南省" if CPACITY=="五指山市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "海南省" if CPACITY=="澄迈县" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "新疆维吾尔自治区" if CPACITY=="喀什地区" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "新疆维吾尔自治区" if CPACITY=="铁门关市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "西藏自治区" if CPACITY=="林芝市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "浙江省" if CPACITY=="义乌市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "浙江省" if CPACITY=="建德市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "浙江省" if CPACITY=="诸暨市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "江苏省" if CPACITY=="张家港市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "江苏省" if CPACITY=="常熟市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "江苏省" if CPACITY=="江阴市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "江苏省" if CPACITY=="宜兴市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "江苏省" if CPACITY=="太仓市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "山东省" if CPACITY=="胶州市" & (missing(CPAPROV) | CPAPROV=="")
drop _PROV

* ---- 7. 保存人级文件 + 字典 ----
order PersonID AccountingFirm Branch CPAPROV CPACITY CityAddress CPA_LNG CPA_LAT CPA_GEOLEVEL
compress
save "$mid\CPAOFFICE.dta", replace
count if !missing(CPA_LAT)
di "==== 03 完成: 共 " _N " 名审计师 ===="

preserve
    keep PersonID CPAPROV CPACITY
    duplicates drop PersonID, force
    order PersonID CPAPROV CPACITY
    export excel using "$mid\CPALOCATION.xlsx", firstrow(variables) replace
restore

*======================================================================
* 03b 按审计年份匹配快照 (PersonID x 年 -> 当年机构 -> 当年城市)
* 规则: 审计年度Y取注册快照中"会计年度末(12-31)之前最近一条";
*       Y早于快照起始年(2017)时取最早一条快照。
* 例如: 天健江苏分所 2017-2019 在常州市、2020 起迁南京市 ->
*       FY2019=常州、FY2021=南京; 吉林分所一族 2024 迁吉林市 -> FY2023=长春、FY2024=吉林市。
*======================================================================
* (1) 签署名录 (PersonID, year)
use "$mid\PersonID00-24.dta", clear
keep code year PersonID1 PersonID2 PersonID3
reshape long PersonID, i(code year) j(_s)
drop _s
drop if missing(PersonID)
duplicates drop year PersonID, force
tempfile roster
save `roster'

* (2) CPA 注册快照: 人 -> 机构
use "$root\00_原始数据\AR_CPAINFO.dta", clear
gen long _sgn = date(SgnTime, "YMD")
format _sgn %td
keep PersonID AccountingFirm _sgn
drop if missing(PersonID) | missing(_sgn)
duplicates drop PersonID _sgn, force
tempfile cpasnap
save `cpasnap'

* (3) 分所登记快照: 机构 -> 城市
use "$root\00_原始数据\AR_AFBRANCHINFO.dta", clear
gen long _ent = date(EntryTime, "YMD")
format _ent %td
keep BranchName RegistedCity _ent
replace BranchName = trim(BranchName) if !missing(BranchName)
drop if missing(BranchName) | missing(_ent)
duplicates drop BranchName _ent, force
tempfile brsnap
save `brsnap'

* (4) 逐年取"年度末之前最近一条快照"
forvalues y = 2000/2024 {
    local thr = mdy(12,31, cond(`y'<2017, 2017, `y'))
    preserve
        use `cpasnap', clear
        keep if _sgn <= `thr'
        sort PersonID _sgn
        by PersonID: keep if _n==_N
        keep PersonID AccountingFirm
        replace AccountingFirm = trim(AccountingFirm) if !missing(AccountingFirm)
        gen int year = `y'
        tempfile c`y'
        save `c`y''
    restore
    preserve
        use `brsnap', clear
        keep if _ent <= `thr'
        sort BranchName _ent
        by BranchName: keep if _n==_N
        keep BranchName RegistedCity
        ren BranchName AccountingFirm
        gen int year = `y'
        tempfile b`y'
        save `b`y''
    restore
}
use `c2000', clear
forvalues y = 2001/2024 {
    append using `c`y''
}
sort year PersonID
tempfile pyfirm
save `pyfirm'

use `b2000', clear
forvalues y = 2001/2024 {
    append using `b`y''
}
sort year AccountingFirm
tempfile bycity
save `bycity'

* (5) 名录 -> 当年机构 -> 当年登记城市
use `roster', clear
merge m:1 year PersonID using `pyfirm', keep(1 3) nogen keepusing(AccountingFirm)
merge m:1 year AccountingFirm using `bycity', keep(1 3) nogen keepusing(RegistedCity)
replace RegistedCity = trim(RegistedCity) if !missing(RegistedCity)
replace RegistedCity = subinstr(RegistedCity, " ", "", .) if !missing(RegistedCity)
gen byte Branch = (regexm(AccountingFirm, "分所") & !missing(AccountingFirm))

* (6) 总所/未匹配机构: 城市、省份用人级 CPAOFFICE 兜底
preserve
    use "$mid\CPAOFFICE.dta", clear
    keep PersonID CPAPROV CPACITY
    ren CPAPROV _P_PROV
    ren CPACITY _P_CITY
    tempfile plev
    save `plev'
restore
merge m:1 PersonID using `plev', keep(1 3) nogen keepusing(_P_PROV _P_CITY)

* (6b) 机构级兜底: 总所机构 -> 城市/省份/坐标 (来自人级表中同一机构的其他人)
preserve
    use "$mid\CPAOFFICE.dta", clear
    collapse (firstnm) CPACITY CPAPROV, by(AccountingFirm)
    ren CPACITY _F_CITY
    ren CPAPROV _F_PROV
    tempfile fmap
    save `fmap'
restore
preserve
    use "$mid\CPAOFFICE.dta", clear
    collapse (firstnm) CPA_LNG CPA_LAT CPA_GEOLEVEL, by(AccountingFirm)
    ren CPA_LNG _F_LNG
    ren CPA_LAT _F_LAT
    ren CPA_GEOLEVEL _F_LEVEL
    tempfile fgeo
    save `fgeo'
restore
merge m:1 AccountingFirm using `fmap', keep(1 3) nogen keepusing(_F_CITY _F_PROV)
merge m:1 AccountingFirm using `fgeo', keep(1 3) nogen keepusing(_F_LNG _F_LAT _F_LEVEL)

* (6c) 分所街道级办公室坐标: 合成高德地理编码表 (按机构, 覆盖当年城市中心)
preserve
    import delimited "$mid\geo\auditor_addr_geocoded_含分所_2026-08-03.csv", clear varnames(1) case(preserve)
    keep CityAddress AccountingFirm lat lon level
    drop if missing(AccountingFirm) | AccountingFirm==""
    duplicates drop AccountingFirm, force
    ren CityAddress _O_ADDR
    ren lat _O_LAT
    ren lon _O_LNG
    ren level _O_LEVEL
    tempfile omap
    save `omap'
restore
merge m:1 AccountingFirm using `omap', keep(1 3) nogen keepusing(_O_ADDR _O_LAT _O_LNG _O_LEVEL)

* 当年城市: 分所=登记城市(按年); 总所/未匹配=人级城市
* 注意: 当年无注册快照(机构为空)的行不在此兜底, 留空交由 04 步的人级字典兜底
*       (人工校正表已删除, 其余接受缺失)
gen str30 CPACITY = ""
replace CPACITY = RegistedCity if Branch==1 & !missing(RegistedCity) & RegistedCity!=""
replace CPACITY = _P_CITY if (missing(CPACITY) | CPACITY=="") & !missing(AccountingFirm) & AccountingFirm!=""
replace CPACITY = _F_CITY if (missing(CPACITY) | CPACITY=="") & !missing(AccountingFirm) & AccountingFirm!=""
replace CPACITY = trim(CPACITY) if !missing(CPACITY)
replace CPACITY = subinstr(CPACITY, " ", "", .) if !missing(CPACITY)

* 省份: 城市 -> 省份 (人级字典 + 公司省市表 + 硬编码兜底)
preserve
    use "$mid\CPAOFFICE.dta", clear
    collapse (firstnm) CPAPROV, by(CPACITY)
    ren CPAPROV _PROV1
    tempfile p1
    save `p1'
restore
preserve
    use "$mid\FIRMCITY00-24.dta", clear
    keep FOPROVINCE FOCITY
    drop if missing(FOPROVINCE) | FOPROVINCE=="" | missing(FOCITY) | FOCITY==""
    replace FOCITY = trim(FOCITY) if !missing(FOCITY)
    replace FOCITY = subinstr(FOCITY, " ", "", .) if !missing(FOCITY)
    collapse (firstnm) FOPROVINCE, by(FOCITY)
    ren FOCITY CPACITY
    ren FOPROVINCE _PROV2
    tempfile p2
    save `p2'
restore
merge m:1 CPACITY using `p1', keep(1 3) nogen keepusing(_PROV1)
merge m:1 CPACITY using `p2', keep(1 3) nogen keepusing(_PROV2)
gen str24 CPAPROV = _PROV1
replace CPAPROV = _PROV2 if missing(CPAPROV) | CPAPROV==""
replace CPAPROV = _P_PROV if missing(CPAPROV) | CPAPROV==""
replace CPAPROV = _F_PROV if missing(CPAPROV) | CPAPROV==""
replace CPAPROV = "海南省" if CPACITY=="儋州市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "海南省" if CPACITY=="五指山市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "海南省" if CPACITY=="澄迈县" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "新疆维吾尔自治区" if CPACITY=="喀什地区" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "新疆维吾尔自治区" if CPACITY=="铁门关市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "西藏自治区" if CPACITY=="林芝市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "浙江省" if CPACITY=="义乌市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "浙江省" if CPACITY=="建德市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "浙江省" if CPACITY=="诸暨市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "江苏省" if CPACITY=="张家港市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "江苏省" if CPACITY=="常熟市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "江苏省" if CPACITY=="江阴市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "江苏省" if CPACITY=="宜兴市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "江苏省" if CPACITY=="太仓市" & (missing(CPAPROV) | CPAPROV=="")
replace CPAPROV = "山东省" if CPACITY=="胶州市" & (missing(CPAPROV) | CPAPROV=="")
drop _PROV1 _PROV2

* (7) 坐标: 分所=当年城市中心(_citygeo); 总所=人级地理编码(CPAOFFICE)
preserve
    use "$mid\CPAOFFICE.dta", clear
    keep PersonID CPA_LNG CPA_LAT CPA_GEOLEVEL
    ren CPA_LNG _P_LNG
    ren CPA_LAT _P_LAT
    ren CPA_GEOLEVEL _P_LEVEL
    tempfile pgeo
    save `pgeo'
restore
preserve
    import delimited "$mid\_citygeo.csv", clear varnames(1) case(preserve)
    ren city CPACITY
    ren lng _YLNG
    ren lat _YLAT
    duplicates drop CPACITY, force
    tempfile ycg
    save `ycg'
restore
merge m:1 PersonID using `pgeo', keep(1 3) nogen keepusing(_P_LNG _P_LAT _P_LEVEL)
merge m:1 CPACITY using `ycg', keep(1 3) nogen keepusing(_YLNG _YLAT)
gen double CPA_LNG = _P_LNG
gen double CPA_LAT = _P_LAT
gen str10 CPA_GEOLEVEL = _P_LEVEL
replace CPA_LNG = _F_LNG if missing(CPA_LNG) & !missing(AccountingFirm) & AccountingFirm!=""
replace CPA_LAT = _F_LAT if missing(CPA_LAT) & !missing(AccountingFirm) & AccountingFirm!=""
replace CPA_GEOLEVEL = _F_LEVEL if missing(CPA_GEOLEVEL) & !missing(AccountingFirm) & AccountingFirm!=""
* 当年无快照(机构为空)的行坐标留空, 交由 05 步按最终城市中心兜底
replace CPA_LNG = . if missing(AccountingFirm) | AccountingFirm==""
replace CPA_LAT = . if missing(AccountingFirm) | AccountingFirm==""
replace CPA_GEOLEVEL = "" if missing(AccountingFirm) | AccountingFirm==""
* 分所: 优先街道级办公室坐标(合成表), 无则按当年城市中心
gen byte _OFFICE_OK = (Branch==1 & _O_LEVEL!="市" & !missing(_O_LEVEL) & _O_LEVEL!="" & !missing(_O_LNG))
replace CPA_LNG = _O_LNG if _OFFICE_OK==1
replace CPA_LAT = _O_LAT if _OFFICE_OK==1
replace CPA_GEOLEVEL = _O_LEVEL if _OFFICE_OK==1
replace CPA_LNG = _YLNG if Branch==1 & _OFFICE_OK!=1 & !missing(_YLNG)
replace CPA_LAT = _YLAT if Branch==1 & _OFFICE_OK!=1 & !missing(_YLAT)
replace CPA_GEOLEVEL = "市" if Branch==1 & _OFFICE_OK!=1 & !missing(_YLNG)
gen str100 CityAddress = CPACITY
replace CityAddress = _O_ADDR if _OFFICE_OK==1
drop _OFFICE_OK _P_PROV _P_CITY _P_LNG _P_LAT _P_LEVEL _F_CITY _F_PROV _F_LNG _F_LAT _F_LEVEL _O_ADDR _O_LAT _O_LNG _O_LEVEL _YLNG _YLAT RegistedCity
order PersonID year AccountingFirm Branch CPAPROV CPACITY CityAddress CPA_LNG CPA_LAT CPA_GEOLEVEL
sort year PersonID
compress
save "$mid\CPAYEAR.dta", replace
count
di "==== 03b 完成: CPAYEAR 共 " _N " 个 (PersonID x 年) ===="
