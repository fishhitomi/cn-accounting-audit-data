*======================================================================
* 05 办公室级距离
* 输入: 中间数据/异地审计_地级市_2000-2024.dta
*       中间数据/CPAOFFICE.dta (审计师办公室坐标, 高德 GCJ-02)
*       中间数据/_citygeo.csv (城市中心坐标兜底)
* 输出: 中间数据/异地审计_办公室级_2000-2024.dta
* 校验: 公司坐标偏离所属城市中心>100km 时降级为城市中心并打标
*======================================================================
clear all
set more off

* 自动定位项目根目录 (本 do 文件所在目录的上一级)
global root = subinstr(subinstr("`c(filename)'", "\", "/", .), "/02_code/05_*.do", "", .)
if "$root" == "" global root "."
global mid  "$root\01_中间数据"

use "$mid\异地审计_地级市_2000-2024.dta", clear

* ---------- 1. 审计师办公室坐标 ----------
preserve
    use "$mid\CPAOFFICE.dta", clear
    keep PersonID CPA_LAT CPA_LNG CPA_GEOLEVEL
    duplicates drop PersonID, force
    tempfile cpa
    save `cpa'
restore
foreach i in 1 2 3 {
    preserve
        use `cpa', clear
        ren PersonID PersonID`i'
        ren CPA_LAT CPA`i'_LAT
        ren CPA_LNG CPA`i'_LNG
        ren CPA_GEOLEVEL CPA`i'_GEOLEVEL
        tempfile g`i'
        save `g`i''
    restore
    merge m:1 PersonID`i' using `g`i'', keep(1 3) nogen keepusing(CPA`i'_LAT CPA`i'_LNG CPA`i'_GEOLEVEL)
}

* ---------- 1b. 按审计年份匹配快照坐标 (CPAYEAR: PersonID x 年) ----------
* 分所按当年登记城市取城市中心坐标; 总所沿用办公室地理编码 (与 CPAOFFICE 一致)
preserve
    use "$mid\CPAYEAR.dta", clear
    keep PersonID year CPA_LNG CPA_LAT CPA_GEOLEVEL
    ren CPA_LNG YLNG
    ren CPA_LAT YLAT
    ren CPA_GEOLEVEL YLEVEL
    duplicates drop PersonID year, force
    tempfile yg
    save `yg'
restore
foreach i in 1 2 3 {
    preserve
        use `yg', clear
        ren PersonID PersonID`i'
        ren YLNG YLNG`i'
        ren YLAT YLAT`i'
        ren YLEVEL YLEVEL`i'
        tempfile yg`i'
        save `yg`i''
    restore
    merge m:1 PersonID`i' year using `yg`i'', keep(1 3) nogen keepusing(YLNG`i' YLAT`i' YLEVEL`i')
    replace CPA`i'_LNG = YLNG`i' if !missing(YLNG`i')
    replace CPA`i'_LAT = YLAT`i' if !missing(YLAT`i')
    replace CPA`i'_GEOLEVEL = YLEVEL`i' if !missing(YLEVEL`i')
}

* ---------- 2. 城市中心坐标 ----------
preserve
    import delimited "$mid\_citygeo.csv", clear varnames(1) case(preserve)
    ren city GEO_CITY
    ren lng GEO_LNG
    ren lat GEO_LAT
    duplicates drop GEO_CITY, force
    tempfile citygeo
    save `citygeo'
restore

* 公司办公地: 一致性校验 + 兜底
preserve
    use `citygeo', clear
    ren GEO_CITY FOCITY
    ren GEO_LNG CITY_FOC_LNG
    ren GEO_LAT CITY_FOC_LAT
    tempfile cf
    save `cf'
restore
merge m:1 FOCITY using `cf', keep(1 3) nogen keepusing(CITY_FOC_LNG CITY_FOC_LAT)
gen byte FOC_CORRECTED = 0
gen double _d = 2*6371*asin(sqrt( sin((FOC_LAT-CITY_FOC_LAT)*_pi/360)^2 + cos(FOC_LAT*_pi/180)*cos(CITY_FOC_LAT*_pi/180)*sin((FOC_LNG-CITY_FOC_LNG)*_pi/360)^2 )) if !missing(FOC_LNG,FOC_LAT,CITY_FOC_LNG,CITY_FOC_LAT)
replace FOC_CORRECTED = 1 if _d>100 & !missing(_d)
replace FOC_LNG = CITY_FOC_LNG if _d>100 & !missing(_d)
replace FOC_LAT = CITY_FOC_LAT if _d>100 & !missing(_d)
replace FOC_LNG = CITY_FOC_LNG if missing(FOC_LNG) & !missing(CITY_FOC_LNG)
replace FOC_LAT = CITY_FOC_LAT if missing(FOC_LAT) & !missing(CITY_FOC_LAT)
drop _d CITY_FOC_LNG CITY_FOC_LAT

* 公司注册地: 一致性校验 + 兜底
preserve
    use `citygeo', clear
    ren GEO_CITY FRCITY
    ren GEO_LNG CITY_FRC_LNG
    ren GEO_LAT CITY_FRC_LAT
    tempfile cr
    save `cr'
restore
merge m:1 FRCITY using `cr', keep(1 3) nogen keepusing(CITY_FRC_LNG CITY_FRC_LAT)
gen byte FRC_CORRECTED = 0
gen double _d2 = 2*6371*asin(sqrt( sin((FRC_LAT-CITY_FRC_LAT)*_pi/360)^2 + cos(FRC_LAT*_pi/180)*cos(CITY_FRC_LAT*_pi/180)*sin((FRC_LNG-CITY_FRC_LNG)*_pi/360)^2 )) if !missing(FRC_LNG,FRC_LAT,CITY_FRC_LNG,CITY_FRC_LAT)
replace FRC_CORRECTED = 1 if _d2>100 & !missing(_d2)
replace FRC_LNG = CITY_FRC_LNG if _d2>100 & !missing(_d2)
replace FRC_LAT = CITY_FRC_LAT if _d2>100 & !missing(_d2)
replace FRC_LNG = CITY_FRC_LNG if missing(FRC_LNG) & !missing(CITY_FRC_LNG)
replace FRC_LAT = CITY_FRC_LAT if missing(FRC_LAT) & !missing(CITY_FRC_LAT)
drop _d2 CITY_FRC_LNG CITY_FRC_LAT

* 审计师办公室坐标缺失时用城市中心兜底
foreach i in 1 2 3 {
    replace CPA`i'_LNG = CPA`i'LNG if missing(CPA`i'_LNG) & !missing(CPA`i'LNG)
    replace CPA`i'_LAT = CPA`i'LAT if missing(CPA`i'_LAT) & !missing(CPA`i'LAT)
}

* 删除 CPAYEAR 辅助列
cap drop YLNG1 YLNG2 YLNG3 YLAT1 YLAT2 YLAT3 YLEVEL1 YLEVEL2 YLEVEL3

* ---------- 3. 办公室级 Haversine 距离 ----------
foreach i in 1 2 3 {
    gen double AUDIST1_`i' = .
    replace AUDIST1_`i' = 2*6371*asin(sqrt( sin((FOC_LAT-CPA`i'_LAT)*_pi/360)^2 + cos(FOC_LAT*_pi/180)*cos(CPA`i'_LAT*_pi/180)*sin((FOC_LNG-CPA`i'_LNG)*_pi/360)^2 )) if !missing(FOC_LNG,FOC_LAT,CPA`i'_LNG,CPA`i'_LAT)
    gen double AUDISTR_`i' = .
    replace AUDISTR_`i' = 2*6371*asin(sqrt( sin((FRC_LAT-CPA`i'_LAT)*_pi/360)^2 + cos(FRC_LAT*_pi/180)*cos(CPA`i'_LAT*_pi/180)*sin((FRC_LNG-CPA`i'_LNG)*_pi/360)^2 )) if !missing(FRC_LNG,FRC_LAT,CPA`i'_LNG,CPA`i'_LAT)
}

* 办公地基准聚合
egen OFF_N = rownonmiss(AUDIST1_1 AUDIST1_2 AUDIST1_3)
egen OFF_MIN = rowmin(AUDIST1_1 AUDIST1_2 AUDIST1_3)
egen OFF_MAX = rowmax(AUDIST1_1 AUDIST1_2 AUDIST1_3)
egen OFF_SUM = rowtotal(AUDIST1_1 AUDIST1_2 AUDIST1_3)
gen double OFF_AVG = OFF_SUM/OFF_N if OFF_N>0
gen double LNOFF_MIN = ln(OFF_MIN+1)
gen double LNOFF_AVG = ln(OFF_AVG+1)

* 注册地基准聚合
egen REG_N = rownonmiss(AUDISTR_1 AUDISTR_2 AUDISTR_3)
egen REG_MIN = rowmin(AUDISTR_1 AUDISTR_2 AUDISTR_3)
egen REG_MAX = rowmax(AUDISTR_1 AUDISTR_2 AUDISTR_3)
egen REG_SUM = rowtotal(AUDISTR_1 AUDISTR_2 AUDISTR_3)
gen double REG_AVG = REG_SUM/REG_N if REG_N>0
gen double LNREG_MIN = ln(REG_MIN+1)
gen double LNREG_AVG = ln(REG_AVG+1)

sort code year
compress
save "$mid\异地审计_办公室级_2000-2024.dta", replace
di "==== 05 完成: 办公室级距离覆盖 " _N " ===="
