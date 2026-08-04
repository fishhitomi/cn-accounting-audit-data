*======================================================================
* 02 公司省市与坐标 (无手工表: 省市来自原始字段 + 地址解析)
* 输入: 00_原始数据/STK_LISTEDCOINFOANL.dta (注册地省市/坐标 + 办公地址)
*       中间数据/_citygeo.csv (城市坐标 + 城市名词典)
* 输出: 中间数据/FIRMCITY00-24.dta
* 规则: 注册地省市 = CSMAR 原始字段 PROVINCE/CITY (县级市/历史名归一化至地级市);
*       办公地省市 = 从办公地址字符串解析 (取地址中最早出现的城市/省份名), 解析失败以注册地兜底;
*       人工核对表已删除, 无法归一化的地区/境外城市接受缺失(坐标缺失, 距离自动缺失)。
*======================================================================
clear all
set more off

* 自动定位项目根目录 (本 do 文件所在目录的上一级)
global root = subinstr(subinstr("`c(filename)'", "\", "/", .), "/02_code/02_*.do", "", .)
if "$root" == "" global root "."
global raw  "$root\00_原始数据"
global mid  "$root\01_中间数据"

use "$raw\STK_LISTEDCOINFOANL.dta", clear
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
duplicates drop code year, force

* ---- 注册地省市: CSMAR 原始字段 ----
gen str30 FRPROVINCE = PROVINCE
gen str30 FRCITY = CITY
replace FRCITY = trim(FRCITY) if !missing(FRCITY)
replace FRCITY = subinstr(FRCITY, " ", "", .) if !missing(FRCITY)
replace FRPROVINCE = trim(FRPROVINCE) if !missing(FRPROVINCE)
replace FRPROVINCE = subinstr(FRPROVINCE, " ", "", .) if !missing(FRPROVINCE)

* 城市归一化 (县级市/历史名 -> _citygeo 地级市, 便于坐标匹配)
replace FRCITY = "苏州市" if FRCITY=="吴江市"
replace FRCITY = "襄阳市" if FRCITY=="襄樊市"
replace FRCITY = "威海市" if FRCITY=="文登市"
replace FRCITY = "杭州市" if FRCITY=="富阳市"
replace FRCITY = "佛山市" if FRCITY=="顺德市" | FRCITY=="南海市"
replace FRCITY = "南平市" if FRCITY=="建阳市"
replace FRCITY = "广州市" if FRCITY=="增城市"
replace FRCITY = "盐城市" if FRCITY=="大丰市"
replace FRCITY = "安庆市" if FRCITY=="桐城市"
replace FRCITY = "济宁市" if FRCITY=="兖州市"
replace FRCITY = "烟台市" if FRCITY=="蓬莱市"
replace FRCITY = "济南市" if FRCITY=="章丘市"
replace FRCITY = "鄂尔多斯市" if FRCITY=="东胜市"
replace FRCITY = "遂宁市" if FRCITY=="射洪市"
replace FRCITY = "宣城市" if FRCITY=="广德市"
replace FRCITY = "常州市" if FRCITY=="武进市"
replace FRCITY = "泰州市" if FRCITY=="姜堰市"
replace FRCITY = "扬州市" if FRCITY=="江都市"
replace FRCITY = "肇庆市" if FRCITY=="高要市"
replace FRCITY = "滨州市" if FRCITY=="邹平市"
replace FRCITY = "蚌埠市" if FRCITY=="怀远市"
replace FRCITY = "芜湖市" if FRCITY=="无为市"
replace FRCITY = "江门市" if FRCITY=="新会市"
replace FRCITY = "乌鲁木齐市" if FRCITY=="米泉市"
replace FRCITY = "鸡西市" if FRCITY=="虎林市"
replace FRCITY = "迪庆藏族自治州" if FRCITY=="香格里拉市"
replace FRCITY = "阿坝藏族羌族自治州" if FRCITY=="马尔康市"
replace FRCITY = "山南地区" if FRCITY=="山南市"
replace FRCITY = "普洱市" if FRCITY=="思茅市" | FRCITY=="思茅地区"
replace FRCITY = "南通市" if FRCITY=="通州市"
replace FRCITY = "哈尔滨市" if FRCITY=="阿城市"
replace FRCITY = "泉州市" if FRCITY=="石狮市"
replace FRCITY = "文山壮族苗族自治州" if FRCITY=="文山市"
replace FRCITY = "荆州市" if FRCITY=="洪湖市"
replace FRCITY = "荆门市" if FRCITY=="京山市"
replace FRCITY = "贵阳市" if FRCITY=="清镇市"
replace FRCITY = "红河哈尼族彝族自治州" if FRCITY=="弥勒市"

* ---- 办公地省市: 地址解析 ----
* 城市词典: _citygeo + CSMAR 城市 + 直辖市/港澳短名
preserve
    keep CITY
    drop if missing(CITY) | CITY==""
    ren CITY _C
    duplicates drop _C, force
    tempfile c1
    save `c1'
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
    import delimited "$mid\_citygeo.csv", clear varnames(1) case(preserve)
    ren city _C
    keep _C
    append using `c1'
    append using `muni'
    duplicates drop _C, force
    gen long _len = -strlen(_C)
    sort _len _C
    drop _len
    tempfile cdict
    save `cdict'
restore

* 办公城市: 地址中最早出现的城市名 (词典按名称长度降序, 同位置取最长名)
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
gen str30 FOCITY = ""
gen long _pos = .
foreach c of local cities {
    quietly gen long _sp = strpos(OfficeAddress, "`c'")
    quietly replace FOCITY = "`c'" if _sp > 0 & (_sp < _pos | missing(_pos))
    quietly replace _pos = _sp if _sp > 0 & (_sp < _pos | missing(_pos))
    drop _sp
}
* 直辖市/港澳短名 -> 标准名
replace FOCITY = "北京市" if FOCITY=="北京"
replace FOCITY = "上海市" if FOCITY=="上海"
replace FOCITY = "天津市" if FOCITY=="天津"
replace FOCITY = "重庆市" if FOCITY=="重庆"
replace FOCITY = "香港特别行政区" if FOCITY=="香港"
replace FOCITY = "澳门特别行政区" if FOCITY=="澳门"
* 办公城市归一化 (同注册地规则)
replace FOCITY = "苏州市" if FOCITY=="吴江市"
replace FOCITY = "襄阳市" if FOCITY=="襄樊市"
replace FOCITY = "威海市" if FOCITY=="文登市"
replace FOCITY = "杭州市" if FOCITY=="富阳市"
replace FOCITY = "佛山市" if FOCITY=="顺德市" | FOCITY=="南海市"
replace FOCITY = "南平市" if FOCITY=="建阳市"
replace FOCITY = "广州市" if FOCITY=="增城市"
replace FOCITY = "盐城市" if FOCITY=="大丰市"
replace FOCITY = "安庆市" if FOCITY=="桐城市"
replace FOCITY = "济宁市" if FOCITY=="兖州市"
replace FOCITY = "烟台市" if FOCITY=="蓬莱市"
replace FOCITY = "济南市" if FOCITY=="章丘市"
replace FOCITY = "鄂尔多斯市" if FOCITY=="东胜市"
replace FOCITY = "遂宁市" if FOCITY=="射洪市"
replace FOCITY = "宣城市" if FOCITY=="广德市"
replace FOCITY = "常州市" if FOCITY=="武进市"
replace FOCITY = "泰州市" if FOCITY=="姜堰市"
replace FOCITY = "扬州市" if FOCITY=="江都市"
replace FOCITY = "肇庆市" if FOCITY=="高要市"
replace FOCITY = "滨州市" if FOCITY=="邹平市"
replace FOCITY = "蚌埠市" if FOCITY=="怀远市"
replace FOCITY = "芜湖市" if FOCITY=="无为市"
replace FOCITY = "江门市" if FOCITY=="新会市"
replace FOCITY = "乌鲁木齐市" if FOCITY=="米泉市"
replace FOCITY = "鸡西市" if FOCITY=="虎林市"
replace FOCITY = "迪庆藏族自治州" if FOCITY=="香格里拉市"
replace FOCITY = "阿坝藏族羌族自治州" if FOCITY=="马尔康市"
replace FOCITY = "山南地区" if FOCITY=="山南市"
replace FOCITY = "普洱市" if FOCITY=="思茅市" | FOCITY=="思茅地区"
replace FOCITY = "南通市" if FOCITY=="通州市"
replace FOCITY = "哈尔滨市" if FOCITY=="阿城市"
replace FOCITY = "泉州市" if FOCITY=="石狮市"
replace FOCITY = "文山壮族苗族自治州" if FOCITY=="文山市"
replace FOCITY = "荆州市" if FOCITY=="洪湖市"
replace FOCITY = "荆门市" if FOCITY=="京山市"
replace FOCITY = "贵阳市" if FOCITY=="清镇市"
replace FOCITY = "红河哈尼族彝族自治州" if FOCITY=="弥勒市"
replace FOCITY = trim(FOCITY) if !missing(FOCITY)
replace FOCITY = subinstr(FOCITY, " ", "", .) if !missing(FOCITY)
* 解析失败 -> 注册地兜底
replace FOCITY = FRCITY if missing(FOCITY) | FOCITY==""
drop _pos

* ---- 办公地省份: 地址中最早出现的省份名 ----
gen str30 FOPROVINCE = ""
gen long _ppos = .
foreach p in 北京市 天津市 上海市 重庆市 河北省 山西省 辽宁省 吉林省 黑龙江省 江苏省 浙江省 安徽省 福建省 江西省 山东省 河南省 湖北省 湖南省 广东省 海南省 四川省 贵州省 云南省 陕西省 甘肃省 青海省 台湾省 内蒙古自治区 广西壮族自治区 西藏自治区 宁夏回族自治区 新疆维吾尔自治区 香港特别行政区 澳门特别行政区 北京 上海 天津 重庆 内蒙古 广西 西藏 宁夏 新疆 香港 澳门 {
    quietly gen long _pp = strpos(OfficeAddress, "`p'")
    quietly replace FOPROVINCE = "`p'" if _pp > 0 & (_pp < _ppos | missing(_ppos))
    quietly replace _ppos = _pp if _pp > 0 & (_pp < _ppos | missing(_ppos))
    drop _pp
}
replace FOPROVINCE = "北京市" if FOPROVINCE=="北京"
replace FOPROVINCE = "上海市" if FOPROVINCE=="上海"
replace FOPROVINCE = "天津市" if FOPROVINCE=="天津"
replace FOPROVINCE = "重庆市" if FOPROVINCE=="重庆"
replace FOPROVINCE = "新疆维吾尔自治区" if FOPROVINCE=="新疆"
replace FOPROVINCE = "内蒙古自治区" if FOPROVINCE=="内蒙古"
replace FOPROVINCE = "广西壮族自治区" if FOPROVINCE=="广西"
replace FOPROVINCE = "西藏自治区" if FOPROVINCE=="西藏"
replace FOPROVINCE = "宁夏回族自治区" if FOPROVINCE=="宁夏"
replace FOPROVINCE = "香港特别行政区" if FOPROVINCE=="香港"
replace FOPROVINCE = "澳门特别行政区" if FOPROVINCE=="澳门"
drop _ppos

* 办公省缺失 -> 城市->省份映射 (由 CSMAR 注册省市 + 硬编码)
preserve
    keep FRCITY FRPROVINCE
    drop if missing(FRCITY) | FRCITY=="" | missing(FRPROVINCE) | FRPROVINCE==""
    duplicates drop FRCITY, force
    ren FRCITY FOCITY
    tempfile cpmap
    save `cpmap'
restore
merge m:1 FOCITY using `cpmap', keep(1 3) nogen keepusing(FRPROVINCE)
replace FOPROVINCE = FRPROVINCE if missing(FOPROVINCE) | FOPROVINCE==""
replace FOPROVINCE = "香港特别行政区" if FOCITY=="香港特别行政区" & (missing(FOPROVINCE) | FOPROVINCE=="")
replace FOPROVINCE = "澳门特别行政区" if FOCITY=="澳门特别行政区" & (missing(FOPROVINCE) | FOPROVINCE=="")
replace FOPROVINCE = "西藏自治区" if FOCITY=="山南地区" & (missing(FOPROVINCE) | FOPROVINCE=="")
replace FOPROVINCE = "西藏自治区" if FOCITY=="林芝地区" & (missing(FOPROVINCE) | FOPROVINCE=="")
replace FOPROVINCE = "青海省" if FOCITY=="海东地区" & (missing(FOPROVINCE) | FOPROVINCE=="")
replace FOPROVINCE = "云南省" if FOCITY=="昭通地区" & (missing(FOPROVINCE) | FOPROVINCE=="")
replace FOPROVINCE = "云南省" if FOCITY=="普洱市" & (missing(FOPROVINCE) | FOPROVINCE=="")
replace FOPROVINCE = "新疆维吾尔自治区" if FOCITY=="可克达拉市" & (missing(FOPROVINCE) | FOPROVINCE=="")
replace FOPROVINCE = "新疆维吾尔自治区" if FOCITY=="霍尔果斯市" & (missing(FOPROVINCE) | FOPROVINCE=="")
replace FOPROVINCE = "新疆维吾尔自治区" if FOCITY=="双河市" & (missing(FOPROVINCE) | FOPROVINCE=="")
replace FOPROVINCE = "新疆维吾尔自治区" if FOCITY=="哈密市" & (missing(FOPROVINCE) | FOPROVINCE=="")
replace FOPROVINCE = "新疆维吾尔自治区" if FOCITY=="博乐市" & (missing(FOPROVINCE) | FOPROVINCE=="")
replace FOPROVINCE = "黑龙江省" if FOCITY=="绥化市" & (missing(FOPROVINCE) | FOPROVINCE=="")
replace FOPROVINCE = "吉林省" if FOCITY=="延吉市" & (missing(FOPROVINCE) | FOPROVINCE=="")
replace FOPROVINCE = trim(FOPROVINCE) if !missing(FOPROVINCE)
replace FOPROVINCE = subinstr(FOPROVINCE, " ", "", .) if !missing(FOPROVINCE)

* ---- 坐标: CSMAR 自带 (GCJ-02) ----
ren Lng FOC_LNG
ren Lat FOC_LAT
ren RegisterLongitude FRC_LNG
ren RegisterLatitude FRC_LAT
foreach v in FOC_LNG FOC_LAT FRC_LNG FRC_LAT {
    cap confirm string variable `v'
    if _rc==0 destring `v', replace force
}

keep code year FOPROVINCE FOCITY FRPROVINCE FRCITY FOC_LNG FOC_LAT FRC_LNG FRC_LAT
order code year FOPROVINCE FOCITY FRPROVINCE FRCITY FOC_LNG FOC_LAT FRC_LNG FRC_LAT
compress
save "$mid\FIRMCITY00-24.dta", replace
quietly count if missing(FOPROVINCE) | FOPROVINCE==""
di "==== 02 完成: 共 " _N " 个公司-年度; 省市缺失 " r(N) " ===="
