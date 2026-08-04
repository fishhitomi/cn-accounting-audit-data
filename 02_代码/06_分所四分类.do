*======================================================================
* 06 分所四分类 (总/分所 x 本地/异地)
* 输入: 中间数据/异地审计_办公室级_2000-2024.dta + CPAOFFICE.dta (Branch)
* 输出: 中间数据/异地审计_全变量_2000-2024.dta
* 口径:
*   s=L 首席(第1签字) / s=A 任意(至少一位本地; 异地时取距离最小审计师)
*   l=P 省级 / l=C 地级市
*   b=R 注册地 / b=O 办公地
*======================================================================
clear all
set more off

* 自动定位项目根目录 (本 do 文件所在目录的上一级)
global root = subinstr(subinstr("`c(filename)'", "\", "/", .), "/02_code/06_*.do", "", .)
if "$root" == "" global root "."
global mid  "$root\01_中间数据"

use "$mid\异地审计_办公室级_2000-2024.dta", clear

* ---------- 1. 逐审计师是否分所 ----------
preserve
    use "$mid\CPAOFFICE.dta", clear
    keep PersonID Branch
    duplicates drop PersonID, force
    tempfile b
    save `b'
restore
foreach i in 1 2 3 {
    preserve
        use `b', clear
        ren PersonID PersonID`i'
        ren Branch Branch`i'
        tempfile b`i'
        save `b`i''
    restore
    merge m:1 PersonID`i' using `b`i'', keep(1 3) nogen keepusing(Branch`i')
}

* ---------- 1b. 按审计年份匹配快照的分所标识 (CPAYEAR: PersonID x 年) ----------
preserve
    use "$mid\CPAYEAR.dta", clear
    keep PersonID year Branch
    ren Branch YBR
    duplicates drop PersonID year, force
    tempfile yb
    save `yb'
restore
foreach i in 1 2 3 {
    preserve
        use `yb', clear
        ren PersonID PersonID`i'
        ren YBR YBR`i'
        tempfile yb`i'
        save `yb`i''
    restore
    merge m:1 PersonID`i' year using `yb`i'', keep(1 3) nogen keepusing(YBR`i')
    replace Branch`i' = YBR`i' if !missing(YBR`i')
}

* 删除 CPAYEAR 辅助列
cap drop YBR1 YBR2 YBR3

* ---------- 2. 四分类 ----------
foreach lb in P_R C_R P_O C_O {
    local l = substr("`lb'", 1, 1)
    local b = substr("`lb'", 3, 1)
    local same1 = cond("`l'"=="P", "SAMEPROV1`b'", "SAMECITY1`b'")
    local same2 = cond("`l'"=="P", "SAMEPROV2`b'", "SAMECITY2`b'")
    local same3 = cond("`l'"=="P", "SAMEPROV3`b'", "SAMECITY3`b'")
    local anyf  = cond("`l'"=="P", "LOCALUMP_`b'", "LOCALDUM_`b'")
    local d1 = cond("`b'"=="R", "AUDISTCR1", "AUDIST1")
    local d2 = cond("`b'"=="R", "AUDISTCR2", "AUDIST2")
    local d3 = cond("`b'"=="R", "AUDISTCR3", "AUDIST3")

    * ---- 首席 (第1签字) ----
    gen byte SAME_L_`l'_`b' = `same1'
    gen byte HEAD_SAME_L_`l'_`b' = (`same1'==1 & Branch1==0) if !missing(`same1', Branch1)
    gen byte BRANCH_SAME_L_`l'_`b' = (`same1'==1 & Branch1==1) if !missing(`same1', Branch1)
    gen byte HEAD_DIFF_L_`l'_`b' = (`same1'==0 & Branch1==0) if !missing(`same1', Branch1)
    gen byte BRANCH_DIFF_L_`l'_`b' = (`same1'==0 & Branch1==1) if !missing(`same1', Branch1)

    * ---- 任意 (至少一位本地) ----
    gen byte SAME_A_`l'_`b' = `anyf'
    gen byte _hl_`lb' = (`same1'==1 & Branch1==0) | (`same2'==1 & Branch2==0) | (`same3'==1 & Branch3==0)
    gen byte _bl_`lb' = (`same1'==1 & Branch1==1) | (`same2'==1 & Branch2==1) | (`same3'==1 & Branch3==1)
    gen byte HEAD_SAME_A_`l'_`b' = (`anyf'==1 & _hl_`lb'==1) if !missing(`anyf')
    gen byte BRANCH_SAME_A_`l'_`b' = (`anyf'==1 & _bl_`lb'==1) if !missing(`anyf')

    * 异地时代表审计师 = 城市级距离最小者 (全部缺失取第1签字)
    gen double _rd1 = `d1'
    gen double _rd2 = `d2'
    gen double _rd3 = `d3'
    gen byte _rep_`lb' = 1
    replace _rep_`lb' = 2 if !missing(_rd2) & (missing(_rd1) | _rd2 < _rd1)
    replace _rep_`lb' = 3 if !missing(_rd3) & (missing(_rd1) | _rd3 < _rd1) & (missing(_rd2) | _rd3 < _rd2)
    gen byte _repb_`lb' = .
    replace _repb_`lb' = Branch1 if _rep_`lb'==1 & !missing(Branch1)
    replace _repb_`lb' = Branch2 if _rep_`lb'==2 & !missing(Branch2)
    replace _repb_`lb' = Branch3 if _rep_`lb'==3 & !missing(Branch3)
    gen byte HEAD_DIFF_A_`l'_`b' = (`anyf'==0 & _repb_`lb'==0) if !missing(`anyf') & !missing(_repb_`lb')
    gen byte BRANCH_DIFF_A_`l'_`b' = (`anyf'==0 & _repb_`lb'==1) if !missing(`anyf') & !missing(_repb_`lb')
    drop _rd1 _rd2 _rd3 _rep_`lb' _repb_`lb' _hl_`lb' _bl_`lb'
}

sort code year
compress
save "$mid\异地审计_全变量_2000-2024.dta", replace
di "==== 06 完成: 共 " _N " 个公司-年度 ===="
