*======================================================================
* 04 主合并与地级市指标
* 输入: PersonID00-24.dta + FIRMCITY00-24.dta
*       CPAYEAR.dta (按审计年份匹配快照) + CPALOCATION.xlsx (人级字典兜底)
*       _citygeo.csv
*       _citygeo.csv (城市中心坐标, GCJ-02)
* 输出: 中间数据/异地审计_地级市_2000-2024.dta
*======================================================================
clear all
set more off

* 自动定位项目根目录 (本 do 文件所在目录的上一级)
global root = subinstr(subinstr("`c(filename)'", "\", "/", .), "/02_code/04_*.do", "", .)
if "$root" == "" global root "."
global mid  "$root\01_中间数据"

* ---------- 1. 主数据 ----------
use "$mid\PersonID00-24.dta", clear
merge 1:1 code year using "$mid\FIRMCITY00-24.dta", keep(1 3) nogen
count

* ---------- 2. 审计师城市字典 (CPALOCATION) ----------
preserve
    import excel "$mid\CPALOCATION.xlsx", firstrow clear
    destring PersonID, replace force
    duplicates drop PersonID, force
    ren PersonID DICT_PID
    ren CPAPROV DICT_PROV
    ren CPACITY DICT_CITY
    tempfile dict
    save `dict'
restore

foreach i in 1 2 3 {
    cap confirm variable PersonID`i'
    if _rc==0 {
        preserve
            use `dict', clear
            ren DICT_PID PersonID`i'
            ren DICT_PROV DPROV`i'
            ren DICT_CITY DCITY`i'
            tempfile d`i'
            save `d`i''
        restore
        merge m:1 PersonID`i' using `d`i'', keep(1 3) nogen keepusing(DPROV`i' DCITY`i')
    }
}

* ---------- 2b. 按审计年份匹配快照 (CPAYEAR: PersonID x 年 -> 当年城市) ----------
preserve
    use "$mid\CPAYEAR.dta", clear
    keep PersonID year CPACITY CPAPROV
    ren CPACITY YCITY
    ren CPAPROV YPROV
    duplicates drop PersonID year, force
    tempfile ymap
    save `ymap'
restore
foreach i in 1 2 3 {
    cap confirm variable PersonID`i'
    if _rc==0 {
        preserve
            use `ymap', clear
            ren PersonID PersonID`i'
            ren YCITY YCITY`i'
            ren YPROV YPROV`i'
            tempfile y`i'
            save `y`i''
        restore
        merge m:1 PersonID`i' year using `y`i'', keep(1 3) nogen keepusing(YCITY`i' YPROV`i')
    }
}

* ---------- 4. 最终审计师城市/省份 ----------
* 优先级: ① CPAYEAR 按审计年份匹配快照 (原始注册快照, 当年城市)
*          ② 字典 CPALOCATION / 分所表 (人级兜底)
*          ③ 其余接受缺失 (人工校正表已按需求删除)
foreach i in 1 2 3 {
    cap confirm variable PersonID`i'
    if _rc==0 {
        gen CPA`i'CITY = ""
        * ① 按审计年份匹配快照
        cap confirm variable YCITY`i'
        if _rc==0 replace CPA`i'CITY = YCITY`i' if !missing(YCITY`i') & YCITY`i'!=""
        * ② 人级字典兜底
        cap confirm variable DCITY`i'
        if _rc==0 replace CPA`i'CITY = DCITY`i' if (missing(CPA`i'CITY) | CPA`i'CITY=="") & !missing(DCITY`i') & DCITY`i'!=""
        gen CPA`i'PROV = ""
        cap confirm variable YPROV`i'
        if _rc==0 replace CPA`i'PROV = YPROV`i' if CPA`i'CITY==YCITY`i' & !missing(YPROV`i')
        cap confirm variable DPROV`i'
        if _rc==0 replace CPA`i'PROV = DPROV`i' if (missing(CPA`i'PROV) | CPA`i'PROV=="") & !missing(DPROV`i')
        replace CPA`i'CITY = trim(CPA`i'CITY) if !missing(CPA`i'CITY)
        replace CPA`i'CITY = subinstr(CPA`i'CITY, " ", "", .) if !missing(CPA`i'CITY)
        replace CPA`i'PROV = trim(CPA`i'PROV) if !missing(CPA`i'PROV)
        replace CPA`i'PROV = subinstr(CPA`i'PROV, " ", "", .) if !missing(CPA`i'PROV)
    }
}

* ---------- 5. 城市中心坐标 ----------
preserve
    import delimited "$mid\_citygeo.csv", clear varnames(1) case(preserve)
    ren city GEO_CITY
    ren lng GEO_LNG
    ren lat GEO_LAT
    duplicates drop GEO_CITY, force
    tempfile citygeo
    save `citygeo'
restore

preserve
    use `citygeo', clear
    ren GEO_CITY FOCITY
    ren GEO_LNG FOCLNG
    ren GEO_LAT FOCLAT
    tempfile cf
    save `cf'
restore
merge m:1 FOCITY using `cf', keep(1 3) nogen keepusing(FOCLNG FOCLAT)

preserve
    use `citygeo', clear
    ren GEO_CITY FRCITY
    ren GEO_LNG FRCLNG
    ren GEO_LAT FRCLAT
    tempfile cr
    save `cr'
restore
merge m:1 FRCITY using `cr', keep(1 3) nogen keepusing(FRCLNG FRCLAT)

foreach i in 1 2 3 {
    preserve
        use `citygeo', clear
        ren GEO_CITY CPA`i'CITY
        ren GEO_LNG CPA`i'LNG
        ren GEO_LAT CPA`i'LAT
        tempfile cc`i'
        save `cc`i''
    restore
    merge m:1 CPA`i'CITY using `cc`i'', keep(1 3) nogen keepusing(CPA`i'LNG CPA`i'LAT)
}

* ---------- 6. 逐审计师同城/同省 ----------
foreach i in 1 2 3 {
    gen byte SAMECITY`i'O = (FOCITY==CPA`i'CITY & CPA`i'CITY!="") if !missing(FOCITY)
    gen byte SAMECITY`i'R = (FRCITY==CPA`i'CITY & CPA`i'CITY!="") if !missing(FRCITY)
    gen byte SAMEPROV`i'O = (FOPROVINCE==CPA`i'PROV & CPA`i'PROV!="") if !missing(FOPROVINCE)
    gen byte SAMEPROV`i'R = (FRPROVINCE==CPA`i'PROV & CPA`i'PROV!="") if !missing(FRPROVINCE)
}

* ---------- 7. 组合指标 (同城/同省 x 办公地O/注册地R) ----------
foreach b in O R {
    * 同城
    egen LOCALNUM_`b' = anycount(SAMECITY1`b' SAMECITY2`b' SAMECITY3`b'), values(1)
    replace LOCALNUM_`b' = . if missing(SAMECITY1`b') & missing(SAMECITY2`b') & missing(SAMECITY3`b')
    gen byte LOCALDUM_`b' = (LOCALNUM_`b'>=1) if !missing(LOCALNUM_`b')
    egen CPA_N_`b' = rownonmiss(SAMECITY1`b' SAMECITY2`b' SAMECITY3`b')
    gen byte ALLLOCAL_`b' = (LOCALNUM_`b'==CPA_N_`b' & CPA_N_`b'>0) if !missing(LOCALNUM_`b')
    gen byte LEADLOCAL_`b' = (SAMECITY1`b'==1) if !missing(SAMECITY1`b')
    gen byte REMOTEDUM_`b' = (LOCALDUM_`b'==0) if !missing(LOCALDUM_`b')
    * 同省
    egen LOCALNUMP_`b' = anycount(SAMEPROV1`b' SAMEPROV2`b' SAMEPROV3`b'), values(1)
    replace LOCALNUMP_`b' = . if missing(SAMEPROV1`b') & missing(SAMEPROV2`b') & missing(SAMEPROV3`b')
    gen byte LOCALUMP_`b' = (LOCALNUMP_`b'>=1) if !missing(LOCALNUMP_`b')
    egen CPA_NP_`b' = rownonmiss(SAMEPROV1`b' SAMEPROV2`b' SAMEPROV3`b')
    gen byte ALLLOCALP_`b' = (LOCALNUMP_`b'==CPA_NP_`b' & CPA_NP_`b'>0) if !missing(LOCALNUMP_`b')
    gen byte LEADLOCALP_`b' = (SAMEPROV1`b'==1) if !missing(SAMEPROV1`b')
    gen byte REMOTEDUMP_`b' = (LOCALUMP_`b'==0) if !missing(LOCALUMP_`b')
}

* ---------- 8. 城市级 Haversine 距离 (公里, R=6371) ----------
foreach i in 1 2 3 {
    gen double AUDIST`i' = .
    replace AUDIST`i' = 2*6371*asin(sqrt( sin((FOCLAT-CPA`i'LAT)*_pi/360)^2 + cos(FOCLAT*_pi/180)*cos(CPA`i'LAT*_pi/180)*sin((FOCLNG-CPA`i'LNG)*_pi/360)^2 )) if !missing(FOCLNG,FOCLAT,CPA`i'LNG,CPA`i'LAT)
    gen double AUDISTCR`i' = .
    replace AUDISTCR`i' = 2*6371*asin(sqrt( sin((FRCLAT-CPA`i'LAT)*_pi/360)^2 + cos(FRCLAT*_pi/180)*cos(CPA`i'LAT*_pi/180)*sin((FRCLNG-CPA`i'LNG)*_pi/360)^2 )) if !missing(FRCLNG,FRCLAT,CPA`i'LNG,CPA`i'LAT)
}

* 办公地基准聚合
egen AUDIST_N = rownonmiss(AUDIST1 AUDIST2 AUDIST3)
egen AUDIST_MIN = rowmin(AUDIST1 AUDIST2 AUDIST3)
egen AUDIST_MAX = rowmax(AUDIST1 AUDIST2 AUDIST3)
egen AUDIST_SUM = rowtotal(AUDIST1 AUDIST2 AUDIST3)
gen double AUDIST_AVG = AUDIST_SUM/AUDIST_N if AUDIST_N>0
gen double LNAUDIST_MIN = ln(AUDIST_MIN+1)
gen double LNAUDIST_AVG = ln(AUDIST_AVG+1)

* 注册地基准聚合
egen AUDISTCR_N = rownonmiss(AUDISTCR1 AUDISTCR2 AUDISTCR3)
egen AUDISTCR_MIN = rowmin(AUDISTCR1 AUDISTCR2 AUDISTCR3)
egen AUDISTCR_MAX = rowmax(AUDISTCR1 AUDISTCR2 AUDISTCR3)
egen AUDISTCR_SUM = rowtotal(AUDISTCR1 AUDISTCR2 AUDISTCR3)
gen double AUDISTCR_AVG = AUDISTCR_SUM/AUDISTCR_N if AUDISTCR_N>0
gen double LNAUDISTCR_MIN = ln(AUDISTCR_MIN+1)
gen double LNAUDISTCR_AVG = ln(AUDISTCR_AVG+1)

* 删除辅助变量 (CPAYEAR/字典临时列)
cap drop DPROV1 DPROV2 DPROV3 DCITY1 DCITY2 DCITY3 YCITY1 YCITY2 YCITY3 YPROV1 YPROV2 YPROV3

order code year FOPROVINCE FOCITY FRPROVINCE FRCITY SignatureCPA AccountingFirmName InstitutionID
sort code year
compress
save "$mid\异地审计_地级市_2000-2024.dta", replace
di "==== 04 完成: 共 " _N " 个公司-年度 ===="
