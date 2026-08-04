*======================================================================
* 08 QC 检查: 覆盖率 / 一致性 / 描述统计 / 分所四分类 / 标签完整性
* 仅依赖最终输出总表(03_输出), 不读取中间产物
* 输出: 输出/QC_检查_2000-2024.log
*======================================================================
clear all
set more off

* 自动定位项目根目录 (本 do 文件所在目录的上一级)
global root = subinstr(subinstr("`c(filename)'", "\", "/", .), "/02_code/08_*.do", "", .)
if "$root" == "" global root "."
global mid  "$root\01_中间数据"
global out  "$root\03_输出"

log using "$out\QC_检查_2000-2024.log", replace text

di _newline(2) "==================== 1. 主数据集覆盖 ===================="
use "$out\异地审计_地理距离_2000-2024.dta", clear
di "总样本量: " _N
di "样本期间: " 
tab year
di "公司办公城市缺失: " 
count if FOCITY==""
di "公司注册城市缺失: "
count if FRCITY==""
di "城市坐标覆盖 (FOCLNG 非缺失): "
count if !missing(FOCLNG)
foreach i in 1 2 3 {
    quietly count if !missing(PersonID`i')
    di "审计师`i' 有签字样本: " r(N)
    quietly count if !missing(PersonID`i') & CPA`i'CITY!=""
    di "审计师`i' 城市匹配: " r(N)
    quietly count if !missing(PersonID`i') & !missing(CPA`i'_LNG)
    di "审计师`i' 办公室坐标(含城市兜底): " r(N)
}
di "办公地坐标降级标记 (FOC_CORRECTED==1): "
count if FOC_CORRECTED==1
di "注册地坐标降级标记 (FRC_CORRECTED==1): "
count if FRC_CORRECTED==1

di _newline(2) "==================== 2. 一致性检查 ===================="
* 同城样本城市级距离应为0
count if SAMECITY1O==1 & AUDIST1>0.001 & !missing(AUDIST1)
di "-> 办公地同城(SAMECITY1O=1)但城市级距离>0.001km 的样本数(应为0)"
count if SAMECITY1R==1 & AUDISTCR1>0.001 & !missing(AUDISTCR1)
di "-> 注册地同城(SAMECITY1R=1)但城市级距离>0.001km 的样本数(应为0)"
* 办公室级与城市级距离不嵌套(办公室为精确点, 城市级为中心点), 仅报告差异分布
gen double _diff = AUDIST1_1 - AUDIST1
summarize _diff if !missing(_diff), detail
count if _diff < -0.001 & !missing(_diff)
di "-> 办公室级距离小于城市级距离的样本数(两点距离可比中心点距离更近, 属正常)"
drop _diff
* 同城样本的办公室级距离应显著小于跨城样本
gen byte _samecity1 = (SAMECITY1O==1) if !missing(SAMECITY1O)
di "---- 同城(SAMECITY1O=1) vs 非同城: 办公室级距离分布 ----"
tabstat AUDIST1_1, s(N mean p50 p90 max) c(s) f(%9.2f) by(_samecity1)
drop _samecity1
* 城市级与办公室级距离相关性
corr AUDIST_MIN OFF_MIN

di _newline(2) "==================== 3. 描述统计 (主样本 2008+) ===================="
tabstat AUDIST_MIN LNAUDIST_MIN AUDIST_AVG AUDISTCR_MIN ///
    OFF_MIN LNOFF_MIN REG_MIN ///
    LOCALNUM_O LOCALDUM_O LOCALNUM_R LOCALDUM_R ///
    LOCALNUMP_O LOCALUMP_O LOCALNUMP_R LOCALUMP_R if year>=2008, ///
    s(N mean sd min p50 max) c(s) f(%9.3f)
di _newline "---- 分年度 城市级最小距离均值 ----"
tabstat AUDIST_MIN if year>=2008, s(N mean p50 max) c(s) f(%9.2f) by(year)

di _newline(2) "==================== 4. 分所四分类占比 (2008+) ===================="
foreach v in HEAD_SAME_L_P_R BRANCH_SAME_L_P_R HEAD_DIFF_L_P_R BRANCH_DIFF_L_P_R ///
    HEAD_SAME_L_C_O BRANCH_SAME_L_C_O HEAD_DIFF_L_C_O BRANCH_DIFF_L_C_O ///
    HEAD_SAME_A_P_R BRANCH_SAME_A_P_R HEAD_DIFF_A_P_R BRANCH_DIFF_A_P_R {
    di _newline "---- `v' (2008+) ----"
    tab `v' if year>=2008
}
di _newline "---- Branch1 (2008+) ----"
tab Branch1 if year>=2008

di _newline(2) "==================== 5. 标签完整性检查 ===================="
* 在已保存的总表上检查 (避免 QC 辅助变量干扰)
preserve
    use "$out\异地审计_地理距离_2000-2024.dta", clear
    foreach v of varlist _all {
        local l : var label `v'
        if "`l'"=="" {
            di "缺变量标签: `v'"
        }
    }
    di "==== 标签检查完毕 ===="
restore

log close
di "==== 08 QC 完成 ===="
