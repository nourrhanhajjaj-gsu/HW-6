/*********************************
*ECON 8840 Homework 6 Do File
* Name: Zenab Okolo
* Panther ID: 002873689
*********************************/

clear all

*** Change working directory ***
cd "/Users/zenabokolo/Desktop/ECON 8840 Applied Stats"


/***********************************
Building the Main Dataset by Merging
************************************/


*** First We'll start with cleaning the price data ***
import delimited "/Users/zenabokolo/Desktop/ECON 8840 Applied Stats/RTH-DAH.csv", clear

describe

*** Rename Variables ***
rename v1 node
rename v2 dt
rename v3 pricetype
rename v4 price 

drop if node == "Price Node Name"
** The dataset had a header row that was read as an observation, this removes it ***

*** Convert price to numeric ***
gen price_num = real(price)
drop price
rename price_num price

summ price

*** Convert datetime ***
gen double datetime = clock(dt, "MDYhm")
format datetime %tc

list dt datetime in 1/5

*** Create time variable ***
gen date = dofc(datetime)
format date %td

gen year = year(date)
gen month = month(date)
gen hour = hh(datetime)
gen dow = dow(date)

*** Separate Day-Ahead and Real-time ***
gen da_price = .
replace da_price = price if pricetype == "NY-DAH LMP"

gen rt_price = .
replace rt_price = price if pricetype == "NY-RTH LMP"

*** Make to one observation per hour ***
collapse (mean) da_price rt_price, by(datetime date year month hour dow)
*** We just transformed the dataset from long format to wide format by separating DA and RT prices and collaopsing to hourly observations****


count if missing(da_price)
count if missing(rt_price)

drop if missing(rt_price)

save "clean_prices.dta", replace


*** To visualize the difference between DA and RT prices, we'll do a graph ***
tsset datetime

tsline da_price rt_price if _n <= 500, ///
    legend(label(1 "Day-Ahead") label(2 "Real-Time")) ///
	title("Day-Ahead vs Real-Time Electricity Prices") ///
	ytitle("Price ($/MWh)") ///
	xtitle("Time")

	
gen spread = rt_price - da_price
summ spread

tsline spread if _n <= 500, ///
    title("RT - DA Price Spread") ///
	ytitle("Spread")
	
summ da_price rt_price spread


*** Clean LOAD Data ***

import excel "Load.xlsx", firstrow clear

rename TransmissionZoneName zone
rename LocalDatetimeHourEnding load_datetime
rename LoadMW load

keep if zone == "New York Zone J - NY City"


gen double datetime = round(load_datetime, 3600000)
format datetime %tc

keep datetime load

collapse (mean) load, by(datetime)

save "clean_load.dta", replace


** Merge w/ clean price dataset **
use "clean_prices.dta", clear

** Make sure price datetime is also rounded to exact hour **
replace datetime = round(datetime, 3600000)
format datetime %tc

merge 1:1 datetime using "clean_load.dta"

tab _merge

** Keep matched observations only for modeling **
keep if _merge == 3
drop _merge

summ load rt_price da_price

save "mergedprice_load.dta", replace


***** Let's Clean and Merge Weather dataset ********
import delimited "NYC-weather-historical.csv", clear

describe 
list in 1/5

rename v1 station
rename v2 weather_dt
rename v3 temp
rename v4 dewpoint
rename v5 humidity
rename v6 sky
rename v7 feel

drop if station == "station"

*** Convert to numeric ***
gen temp_num = real(temp)
gen dewpoint_num = real(dewpoint)
gen humidity_num = real(humidity)
gen feel_num = real(feel)

drop temp dewpoint humidity feel

rename temp_num temp
rename dewpoint_num dewpoint
rename humidity_num humidity
rename feel_num feel

sum temp dewpoint humidity feel 


*** Convert datetime ***

gen double datetime = clock(weather_dt, "MDYhm")
format datetime %tc

gen double datetime_hour = round(datetime, 3600000)
format datetime_hour %tc

collapse (mean) temp humidity feel, by(datetime_hour)

rename datetime_hour datetime

save "weather_clean.dta", replace


*** Merge Weather with main dataset *****
use "mergedprice_load.dta", clear 

merge 1:1 datetime using "weather_clean.dta"

tab _merge
keep if _merge == 3
drop _merge

save "mergedprice_load_wea.dta", replace


reg rt_price da_price load temp i.hour i.month, vce(robust)


********** Let's Clean and merge Load forecast data ********
import delimited "Load forecast_Filtered.csv", clear

describe 
list in 1/5

rename timestamp dt
rename value load_forecast

drop schedule

*** Convert datetime ***
gen double datetime = clock(dt, "MDYhm")
format datetime %tc

list dt datetime load_forecast in 1/5

collapse (mean) load_forecast, by(datetime)

save "load_forecast_clean.dta", replace

* Merge to main dataset
use "mergedprice_load_wea.dta", clear

merge 1:1 datetime using "load_forecast_clean.dta"

tab _merge

drop _merge

save "mergedprice_load_wea_forecast.dta", replace


***** Let's clean and merge gas prices from Historical and Forecast *****
import excel "Historical Gas prices.xlsx", firstrow clear

describe
list in 1/5

keep if PriceHub == "New York Citygate"

rename FlowDate date
rename AvgPriceUSmmBtu gas_price

*** Convert to datetime (hourly) ***
gen double datetime = dhms(date, 0, 0, 0)
format datetime %tc

*** Expand to hourly ***
expand 24
bysort datetime: gen hour = _n - 1

replace datetime = datetime + hour*3600000
drop hour 

save "gas_hist_clean.dta", replace

*** Import Gas Forecast dataset ***
import excel "Gas Forecast 10yr.xlsx", firstrow clear

describe 
list in 1/5

keep if PriceHub == "Hitachi Energy New York/Long Island"

rename Date date_str
rename Price gas_price

*** Convert monthly string to monthly data ***
gen mdate = monthly(date_str, "YM")
format mdate %tm

*** convert to daily date ***
gen date = dofm(mdate)
format date %td

*** expand monthly -> daily ***
expand 30 
bysort mdate: gen day = _n - 1 
replace date = date + day 
drop day 

*** Convert daily to hourly ***
gen double datetime = dhms(date, 0, 0, 0)

expand 24 
bysort datetime: gen hour = _n - 1
replace datetime = datetime + hour*3600000
drop hour

save "gas_forecast_clean.dta", replace

*** Combine with historical gas ***
use "gas_hist_clean.dta", clear
append using "gas_forecast_clean.dta"

sort datetime
duplicates drop datetime, force

save "gas_combined.dta", replace


*** Merge with main dataset
use "mergedprice_load_wea_forecast.dta", clear

merge 1:1 datetime using "gas_combined.dta"

tab _merge
keep if _merge == 3
drop _merge

summ gas_price

count if gas_price > 50

replace gas_price = . if gas_price > 50

summ gas_price

save "final_ds.dta", replace

reg rt_price da_price load temp gas_price i.hour i.month, vce(robust)


*** Create load variable ***
use "final_ds.dta", clear 

gen model_load = load
replace model_load = load_forecast if missing(load)

save "final_ds.dta", replace


*** Create temp averages from real observed temp only
use "final_ds.dta", clear

replace month = month(dofc(datetime)) if missing(month)
replace hour = hh(datetime) if missing(hour)

save "final_ds.dta", replace


use "final_ds.dta", clear

keep if !missing(temp)
collapse (mean) avg_temp=temp, by(month)
save "temp_avg_month.dta", replace

use "final_ds.dta", clear
merge m:1 month using "temp_avg_month.dta"
tab _merge
drop _merge

replace temp = avg_temp if missing(temp)
count if missing(temp)


count if year > 2025 & missing(model_load)
count if year > 2025 & missing(temp)
count if year > 2025 & missing(gas_price)

sort datetime

replace gas_price = gas_price[_n-1] if missing(gas_price)

count if year > 2025 & missing(gas_price)

* Fill in forecasted values for year *
sort datetime

replace year = year(dofc(datetime)) if missing(year)
replace month = month(dofc(datetime)) if missing(month)
replace hour = hh(datetime) if missing(hour)

***** Forecast DA prices
reg da_price model_load temp gas_price i.hour i.month, vce(robust)
predict da_hat


* Use forecasted DA for RT model *
gen da_for_model = da_price
replace da_for_model = da_hat if missing(da_price)

reg rt_price da_for_model model_load temp gas_price i.hour i.month, vce(robust)
predict rt_hat

count if missing(da_hat)
count if missing(rt_hat)

save "final_ds.dta", replace


******* Section 5: Graphs for dashboard ******

* Graph 1: Forecasted DA & RT Prices
use "final_ds.dta", clear

collapse (mean) da_hat rt_hat, by(year)

twoway ///
     (line da_hat year, lwidth(medthick)) ///
	 (line rt_hat year, lwidth(medthick)), ///
	 legend(label(1 "Day-Ahead Price") label(2 "Real-Time Price") size(small)) ///
	 title("Forecasted DA and RT Prices", size(medsmall)) ///
	 ytitle("Average Price ($MWh)") ///
	 xtitle("Year") ///
	 name(g1_forecast_prices, replace)


* Graph 2: Actual vs Forecasted RT Prices
use "final_ds.dta", clear

keep if !missing(rt_price, rt_hat)

collapse (mean) rt_price rt_hat, by(year)

twoway ///
    (line rt_price year, lwidth(medthick)) ///
	(line rt_hat year, lwidth(medthick)), ///
	legend(label(1 "Actual RT Price") label(2 "Forecasted RT Price") size(small)) ///
	title("Actual vs Forecasted Real-Time Prices", size(medsmall)) ///
	ytitle("Average Price ($/MWh)") ///
	xtitle("Year") ///
	name(g2_actual_forecast_rt, replace)

	
* Graph 3: RT and DA Forecast Spread
use "final_ds.dta", clear

capture drop spread_hat
gen spread_hat = rt_hat - da_hat

collapse (mean) spread_hat, by(year)

twoway ///
    (line spread_hat year, lwidth(medthick)) ///
	(function y=0, range(year) lpattern(dash) lcolor(gs8)), ///
	legend(label(1 "RT to DA Spread") label(2 "Zero Line") size(small)) ///
	title("Forecasted RT to DA Price Spread", size(medsmall)) ///
	ytitle("Average Spread ($/MWh)") ///
	xtitle("Year") ///
	name(g3_forecast_spread, replace)


* Graph 4: Hourly Seasonal Pattern
use "final_ds.dta", clear

collapse (mean) da_hat rt_hat, by(hour)

twoway ///
    (line da_hat hour, lwidth(medthick) lcolor(blue)) ///
	(line rt_hat hour, lwidth(medthick) lcolor(red)), ///
	legend(label(1 "Day-Ahead Price") label(2 "Real-Time Price") size(small)) ///
	title("Average Hourly Electricity Price Pattern", size(medsmall)) ///
	ytitle("Average Price ($/MWh)") ///
	xtitle("Hour of the Day") ///
	xlabel(0(2)23) ///
	name(g4_hourly_pattern, replace)
	

*** Combine into one dashboard ***\
graph combine g1_forecast_prices ///
              g2_actual_forecast_rt ///
              g3_forecast_spread ///
			  g4_hourly_pattern, ///
	col(2) ///
	imargin(2 2 2 2) ///
	title("Electricity Price Forecasting Dashboard", size(medium)) ///
	graphregion(color(white))
	
graph export "Electricity_DahsboardHW6.png", replace

