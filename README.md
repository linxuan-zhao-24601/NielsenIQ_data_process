<h1 align="center">Bottled-water and medicine purchase data</h1>

<p align="justify">This project processes NielsenIQ purchases of bottled water (1487), antacids (8412), diarrhea remedies (8422), and children's liquid pain remedies (8514). Spending and sales are in nominal US dollars; quantities count product packages. Bottled-water volume is measured in US fluid ounces (128 fl oz = 1 US gallon). No inflation adjustment or projection weights are applied.</p>

<h2 align="center">1. Household daily data</h2>

<p align="justify"><code>household_daily.parquet</code> uses Consumer Panel source files for <strong>2004-2019</strong>. Recorded shopping dates run from <strong>2003-12-28 to 2019-12-28</strong>. The file contains <strong>94,992,374 rows and 13 columns</strong>, covering 48 states and DC and 2,986 reported county FIPS codes. Each row is a household shopping date within a source year. On a recorded shopping date, no purchase in a selected category is recorded as zero spending and quantity. Dates without a recorded shopping trip are absent, so this is an unbalanced panel.</p>

| Variable | Description | Unit or format |
| :---: | :---: | :---: |
| `household_code` | Household identifier | Numeric ID |
| `purchase_date` | Recorded shopping date | Date |
| `panel_year` | Original annual file year | Integer year |
| `county_fips` | Annual household residence county | Five-character FIPS |
| `bottled_water_expenditure` | Bottled-water spending | Nominal USD |
| `antacid_expenditure` | Antacid spending | Nominal USD |
| `diarrhea_remedy_expenditure` | Diarrhea-remedy spending | Nominal USD |
| `children_liquid_pain_expenditure` | Children's liquid pain-remedy spending | Nominal USD |
| `bottled_water_quantity` | Bottled-water packages purchased | Packages |
| `antacid_quantity` | Antacid packages purchased | Packages |
| `diarrhea_remedy_quantity` | Diarrhea-remedy packages purchased | Packages |
| `children_liquid_pain_quantity` | Children's liquid pain-remedy packages purchased | Packages |
| `bottled_water_oz` | Purchased bottled-water volume | US fl oz |

<p align="justify">Spending sums the recorded purchase amounts, with no additional deduction for coupons. Water volume sums <strong>quantity * containers per package * container size (fl oz)</strong> across purchased products. If a purchased water product has an unknown package volume, that shopping date's total water volume is missing; spending and package counts are retained.</p>

<h3 align="center">Merge household characteristics</h3>

<p align="justify"><code>panelists.parquet</code> provides annual household size, income, male/female head education, projection factors, residence geography, and market identifiers. Income and education are NielsenIQ category codes. Match households by <code>household_code + panel_year</code>.</p>

```r
library(arrow)
library(dplyr)

household <- read_parquet("household_daily.parquet")
characteristics <- read_parquet("panelists.parquet")

household <- household %>%
  left_join(characteristics %>% select(-county_fips),
    by = c("household_code", "panel_year"), relationship = "many-to-one")
```

<h2 align="center">2. Store-week data</h2>

<p align="justify"><code>store_weekly.parquet</code> uses the reported <strong>Saturday as the week-ending date</strong>; the ISO year and week number are calculated from that date. Retail Scanner source files cover <strong>2006-2020</strong>, with week-ending dates from <strong>2006-01-07 to 2020-12-26</strong>. The file contains <strong>28,551,345 rows and 16 columns</strong>, covering 50 states and DC and 2,764 reported county FIPS codes. Each row is a store-week appearing in at least one selected category. Unreported category sales remain missing, so this is an unbalanced panel.</p>

| Variable | Description | Unit or format |
| :---: | :---: | :---: |
| `store_code_uc` | Store identifier | Character ID |
| `source_year` | Original movement-file year | Integer year |
| `week_end` | Reported Saturday week-ending date | Date |
| `iso_year` | ISO week-numbering year | Integer year |
| `iso_week` | ISO week number | 1-53 |
| `iso_week_index` | Sequential ISO week index; 1970-W02 = 0 | Integer weeks |
| `county_fips` | Reported store county | Five-character FIPS |
| `bottled_water_expenditure` | Bottled-water sales | Nominal USD |
| `antacid_expenditure` | Antacid sales | Nominal USD |
| `diarrhea_remedy_expenditure` | Diarrhea-remedy sales | Nominal USD |
| `children_liquid_pain_expenditure` | Children's liquid pain-remedy sales | Nominal USD |
| `bottled_water_quantity` | Bottled-water packages sold | Packages |
| `antacid_quantity` | Antacid packages sold | Packages |
| `diarrhea_remedy_quantity` | Diarrhea-remedy packages sold | Packages |
| `children_liquid_pain_quantity` | Children's liquid pain-remedy packages sold | Packages |
| `bottled_water_oz` | Sold bottled-water volume | US fl oz |

<p align="justify">Sales are the store-week sum of <strong>packages sold * price per package</strong>; multi-buy prices are converted to a per-package price. Quantities sum the packages sold. Water volume sums <strong>quantity * containers per package * container size (fl oz)</strong> across products. Unknown package volumes make total store-week water volume missing. Water-volume missingness is higher in <strong>2006-2010 and 2016</strong>, especially 2009-2010. The Saturday date is the reported weekly label; individual retailers' trading calendars may differ.</p>

<h3 align="center">Merge store characteristics</h3>

<p align="justify"><code>stores.parquet</code> provides annual parent/retailer codes, channel, ZIP3, state/county codes and names, and DMA identifiers. These are geographic and retail identifiers rather than street addresses. Match stores by <code>store_code_uc + source_year</code>. Use the original source year for annual characteristics and ISO year/week for weekly comparisons.</p>

```r
store <- read_parquet("store_weekly.parquet")
characteristics <- read_parquet("stores.parquet")

store <- store %>%
  left_join(characteristics %>% select(-county_fips),
    by = c("store_code_uc", "source_year"), relationship = "many-to-one")
```

<h2 align="center">3. Files and reproduction</h2>

<p align="justify">The source data are NielsenIQ <strong>HMS Consumer Panel</strong> trips and purchase records and <strong>RMS Retail Scanner</strong> store-week sales. Annual panelist and store files provide descriptive characteristics; the product master, annual UPC-version files, and official correction workbook provide product matches and package sizes. Set the data root in <code>process_data.R</code> and run it from the extracted original files.</p>

| Repository file | Description |
| :---: | :---: |
| `process_data.R` | Builds household daily purchases, store-week sales, annual characteristics, and summary tables from the original files |
| `README.md` | Describes data coverage, variables, characteristic merges, and comparisons with published statistics |

<h2 align="center">4. Descriptive statistics and comparisons</h2>

<h3 align="center">4.1 Summary statistics</h3>

<p align="justify">The tables report unweighted full-period statistics. Household observations are recorded shopping dates during source years 2004-2019; store observations are reported store-weeks during 2006-2020. Missing values are excluded separately for each variable. The two observation frequencies have different interpretations.</p>

<h4 align="center">Household shopping-date purchases</h4>

| Variable | Mean (SD) | Min-max | N |
| :---: | :---: | :---: | :---: |
| Bottled-water spending (USD) | 0.291 (1.764) | 0 - 998.97 | 94,992,374 |
| Antacid spending (USD) | 0.124 (1.594) | 0 - 939 | 94,992,374 |
| Diarrhea-remedy spending (USD) | 0.012 (0.366) | 0 - 305.83 | 94,992,374 |
| Children's liquid pain-remedy spending (USD) | 0.007 (0.259) | 0 - 140.82 | 94,992,374 |
| Bottled-water quantity (packages) | 0.138 (0.868) | 0 - 216 | 94,992,374 |
| Antacid quantity (packages) | 0.015 (0.155) | 0 - 60 | 94,992,374 |
| Diarrhea-remedy quantity (packages) | 0.002 (0.055) | 0 - 36 | 94,992,374 |
| Children's liquid pain-remedy quantity (packages) | 0.001 (0.047) | 0 - 22 | 94,992,374 |
| Bottled-water volume (fl oz) | 25.638 (146.230) | 0 - 25,096.5 | 94,989,684 |

<h4 align="center">Store-week sales</h4>

| Variable | Mean (SD) | Min-max | N |
| :---: | :---: | :---: | :---: |
| Bottled-water sales (USD) | 1,794.787 (3,120.454) | 0.01 - 209,416.46 | 28,540,433 |
| Antacid sales (USD) | 419.610 (444.612) | 0.01 - 137,283.5 | 28,204,750 |
| Diarrhea-remedy sales (USD) | 62.278 (72.184) | 0.01 - 147,367.96 | 24,629,720 |
| Children's liquid pain-remedy sales (USD) | 109.081 (144.255) | 0.01 - 123,134.65 | 25,040,202 |
| Bottled-water quantity (packages) | 846.450 (1,266.452) | 1 - 63,531 | 28,540,433 |
| Antacid quantity (packages) | 54.123 (52.842) | 1 - 6,632 | 28,204,750 |
| Diarrhea-remedy quantity (packages) | 8.610 (9.869) | 1 - 19,644 | 24,629,720 |
| Children's liquid pain-remedy quantity (packages) | 17.747 (21.748) | 1 - 12,059 | 25,040,202 |
| Bottled-water volume (fl oz) | 140,771.506 (303,511.952) | 6 - 23,073,809.4 | 28,059,235 |

<h3 align="center">4.2 Marcus: North Carolina, 2004-2015</h3>

<p align="justify">Both samples cover household-months in <strong>North Carolina from January 2004 through December 2015</strong>. The comparison uses Marcus's Table A2. Entries are means (SDs) unless otherwise indicated.</p>

| Metric | Our data | Marcus |
| :---: | :---: | :---: |
| Monthly volume (fl oz) | 186.485 (496.054) | 115.000 (384.000) |
| Monthly spending (USD) | 2.156 (5.719) | 1.270 (4.230) |
| Positive-volume month (share) | 0.290 (0.454) | 0.197 (0.398) |
| Positive-spending month (share) | 0.289 (0.454) | 0.197 (0.398) |
| Volume per positive-volume month (fl oz) | 643.729 (745.030) | 585.000 (687.000) |
| Spending per positive-spending month (USD) | 7.448 (8.578) | 6.430 (7.590) |
| Monthly volume, min-max (fl oz) | 0 - 21,909.6 | 0 - 13,312 |
| Monthly spending, min-max (USD) | 0 - 281.98 | 0 - 282 |
| Observed household-months | 283,598 | 219,666 |
| Positive-volume household-months | 82,157 | 43,315 |
| Positive-spending household-months | 82,099 | 43,287 |

<p align="justify"><strong>Difference: Marcus further restricts the North Carolina purchase sample to match other datasets, including water-system geography, water-quality and notification records, and other regression inputs. Our comparison uses a broader purchase sample, so the analytical samples differ.</strong> The final matching and estimation-sample restrictions have not yet been fully reproduced. Both sets of descriptive means are unweighted.</p>

<h3 align="center">4.3 Zheng et al.: national quantities, 2011</h3>

<p align="justify">Both samples contain <strong>62,092 US households in 2011</strong>. The comparison uses Table 3 of the 2015 conference paper.</p>

| Metric | Our data | Zheng et al. |
| :---: | :---: | :---: |
| Households | 62,092 | 62,092 |
| Buying households (%) | 74.090 | 74.000 |
| Annual gallons per household | 18.585 | 12.120 |
| Annual gallons per positive-volume buyer | 25.084 | 16.440 |

<p align="justify"><strong>Difference:</strong> the reported volumes are consistent with omitting the <strong>number of packages purchased</strong>: omitting this multiplier gives 12.165 gallons per household and 16.420 gallons per buyer, close to the paper's 12.12 and 16.44. Correct annual purchased volume is <strong>sum(quantity * containers per package * container size in fl oz) / 128</strong>, giving 18.585 gallons per household and 25.084 per buyer in our data. The paper describes non-sparkling water; an identical product list has not been verified.</p>
