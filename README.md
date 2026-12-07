<h1 align="center">Bottled-water and medicine purchase data</h1>

<p align="justify"><code>process_data.R</code> builds household shopping-date purchases, store-week sales, and annual characteristics from the original NielsenIQ files. It includes bottled water (1487), antacids (8412), diarrhea remedies (8422), and children's liquid pain remedies (8514). Filter products are excluded. Expenditure is in nominal US dollars; quantities count UPC packages. Bottled-water volume is in US fluid ounces (128 fl oz = 1 US gallon). No inflation adjustment or projection weights are applied.</p>

<h2 align="center">1. Household daily data</h2>

<p align="justify">The Consumer Panel source files cover <strong>2004-2019</strong>; recorded shopping dates run from <strong>2003-12-28 to 2019-12-28</strong>. The output has <strong>94,992,374 rows and 13 columns</strong>, covering 48 states and DC and 2,986 reported county FIPS codes. Each row is a household shopping date within a source year. Shopping dates without a purchase in a selected category have zero spending and quantity; dates without a recorded trip are absent. This is an unbalanced panel.</p>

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
| `bottled_water_quantity` | Bottled-water packages purchased | UPC packages |
| `antacid_quantity` | Antacid packages purchased | UPC packages |
| `diarrhea_remedy_quantity` | Diarrhea-remedy packages purchased | UPC packages |
| `children_liquid_pain_quantity` | Children's liquid pain-remedy packages purchased | UPC packages |
| `bottled_water_oz` | Purchased bottled-water volume | US fl oz |

<p align="justify">Spending sums <code>total_price_paid</code> without separately subtracting <code>coupon_value</code>. Water volume sums <code>quantity * multi * size1_amount</code> for products with valid OZ package sizes. If any purchased water line has an unknown capacity, that shopping date's total water volume is missing; spending and package quantity are retained.</p>

<h3 align="center">Merge household characteristics</h3>

<p align="justify">Use <code>household_code + panel_year</code>. The characteristics file includes household size, income, male/female head education, projection factors, residence geography, and market identifiers. Income and education are NielsenIQ category codes. Run the examples from the project root; all paths below are relative to that directory.</p>

```r
library(arrow)
library(dplyr)

household <- read_parquet("processed/bottled_water_medicine/output_clean/household_daily.parquet")
characteristics <- read_parquet("crosswalk/data/panelists.parquet")

household <- household %>%
  left_join(characteristics %>% select(-county_fips),
    by = c("household_code", "panel_year"), relationship = "many-to-one")
```

<h2 align="center">2. Store-week data</h2>

<p align="justify">Retail Scanner source files cover <strong>2006-2020</strong>, with reported week-ending labels from <strong>2006-01-07 to 2020-12-26</strong>. The output has <strong>28,551,345 rows and 16 columns</strong>, covering 50 states and DC and 2,764 reported county FIPS codes. Each row is a store-week appearing in at least one selected category. Unreported category sales remain missing; this is an unbalanced panel.</p>

| Variable | Description | Unit or format |
| :---: | :---: | :---: |
| `store_code_uc` | Store identifier | Character ID |
| `source_year` | Original movement-file year | Integer year |
| `week_end` | Reported Saturday week-ending label | Date |
| `iso_year` | ISO week-numbering year | Integer year |
| `iso_week` | ISO week number | 1-53 |
| `iso_week_index` | Sequential ISO week index; 1970-W02 = 0 | Integer weeks |
| `county_fips` | Reported store county | Five-character FIPS |
| `bottled_water_expenditure` | Bottled-water sales | Nominal USD |
| `antacid_expenditure` | Antacid sales | Nominal USD |
| `diarrhea_remedy_expenditure` | Diarrhea-remedy sales | Nominal USD |
| `children_liquid_pain_expenditure` | Children's liquid pain-remedy sales | Nominal USD |
| `bottled_water_quantity` | Bottled-water packages sold | UPC packages |
| `antacid_quantity` | Antacid packages sold | UPC packages |
| `diarrhea_remedy_quantity` | Diarrhea-remedy packages sold | UPC packages |
| `children_liquid_pain_quantity` | Children's liquid pain-remedy packages sold | UPC packages |
| `bottled_water_oz` | Sold bottled-water volume | US fl oz |

<p align="justify">Sales equal <code>sum(units * price / prmult)</code>; package counts equal <code>sum(units)</code>. Water volume sums <code>units * multi * size1_amount</code> after annual UPC/version matching. Unknown sizes make the store-week water volume missing. For 2006-2010, products flagged as having a historical size change also have uncertain volume. Sales and package counts are retained. ISO labels standardize the reported weeks; they do not establish identical retailer trading days.</p>

<h3 align="center">Merge store characteristics</h3>

<p align="justify">Use <code>store_code_uc + source_year</code>. The characteristics file includes parent/retailer codes, channel, ZIP3, state/county codes and names, and DMA identifiers. These fields do not provide verified street addresses. Use <code>source_year</code> for annual characteristics and UPC versions; use <code>iso_year + iso_week</code> for ISO-week comparisons.</p>

```r
store <- read_parquet("processed/bottled_water_medicine/output_clean/store_weekly.parquet")
characteristics <- read_parquet("crosswalk/data/stores.parquet")

store <- store %>%
  left_join(characteristics %>% select(-county_fips),
    by = c("store_code_uc", "source_year"), relationship = "many-to-one")
```

<h2 align="center">3. Files and reproduction</h2>

<p align="justify">Install <code>dplyr</code>, <code>tidyr</code>, <code>readr</code>, <code>readxl</code>, <code>stringr</code>, <code>lubridate</code>, and <code>arrow</code>. Set <code>root</code> in <code>process_data.R</code>, then run the script. Previously generated Parquet files are not required. The script reads extracted original files; archive extraction is a separate step.</p>

<p align="justify">Purchase files follow the extracted <code>raw_data/HMS</code> and <code>raw_data/RMS</code> directories. Original characteristics, products, and documentation are under <code>crosswalk/source</code>; the script specifies their subdirectories.</p>

| Original file | Purpose |
| :---: | :---: |
| `trips_<year>.tsv` | Household shopping dates, 2004-2019 |
| `purchases_<year>.tsv` | Household purchase lines, 2004-2019 |
| `panelists_<year>.tsv` | Annual household characteristics |
| `products.tsv` | Shared product descriptions, modules, versions, and sizes |
| `<module>_<year>.tsv` | Store sales for the four selected categories, 2006-2020 |
| `rms_versions_<year>.tsv` | Annual movement UPC/version mapping |
| `stores_<year>.tsv` | Annual store characteristics |
| `Corrected_UPC_Version_Files_2006-2017.xlsx` | Official UPC/version corrections |

<p align="justify">The paper comparisons also read 2016 HMS trips and purchases to recover calendar-2015 boundary observations. RMS annual version files cover 2006-2020; the correction workbook covers 2006-2017. Products match on UPC plus version, with annual corrections applied to RMS. Household records already report their product version.</p>

<p align="justify">Product keys and characteristics are written to <code>crosswalk/data</code>. Household, store, and summary outputs are written to <code>processed/bottled_water_medicine/output_clean</code>.</p>

| Generated file | Purpose |
| :---: | :---: |
| `selected_products_water_medicine.parquet` | Selected product attributes and package sizes |
| `upc_corrections.parquet` | Official correction keys |
| `rms_upc_year.parquet` | Corrected RMS product keys by source year |
| `panelists.parquet` | Household-year characteristics |
| `stores.parquet` | Store-year characteristics |
| `household/household_<year>.parquet` | Annual household daily files |
| `household_daily.parquet` | Combined household daily file |
| `store/store_<year>.parquet` | Annual store-week files |
| `store_weekly.parquet` | Combined store-week file |
| `summary/annual_summary.csv` | Annual N, missing/positive counts, totals, means, SDs, minima, and maxima |
| `summary/marcus_comparison.csv` | Marcus comparison statistics |
| `summary/zheng_comparison.csv` | Zheng comparison statistics |

<h2 align="center">4. Descriptive statistics and comparisons</h2>

<h3 align="center">4.1 Our data</h3>

<p align="justify">Unweighted full-period means use recorded household shopping dates or reported store-category-weeks. The denominators and frequencies differ across levels; their means are not directly comparable. The annual summary CSV contains the complete distribution statistics for all nine measures.</p>

| Metric; mean (SD) | Household shopping date | Store-week |
| :---: | :---: | :---: |
| Rows | 94,992,374 | 28,551,345 |
| Bottled-water spending/sales (USD) | 0.291 (1.764) | 1,794.787 (3,120.454) |
| Antacid spending/sales (USD) | 0.124 (1.594) | 419.610 (444.612) |
| Diarrhea-remedy spending/sales (USD) | 0.012 (0.366) | 62.278 (72.184) |
| Children's liquid pain-remedy spending/sales (USD) | 0.007 (0.259) | 109.081 (144.255) |
| Bottled-water quantity (packages) | 0.138 (0.868) | 846.450 (1,266.452) |
| Antacid quantity (packages) | 0.015 (0.155) | 54.123 (52.842) |
| Diarrhea-remedy quantity (packages) | 0.002 (0.055) | 8.610 (9.869) |
| Children's liquid pain-remedy quantity (packages) | 0.001 (0.047) | 17.747 (21.748) |
| Bottled-water volume (fl oz) | 25.638 (146.230) | 140,771.506 (303,511.952) |

<p align="justify">Household summaries use <code>panel_year</code>; store summaries use <code>iso_year</code>. ISO years can allocate boundary weeks differently from calendar years. Missing store-category observations and unknown water volumes are excluded from the corresponding means.</p>

<h3 align="center">4.2 Marcus: North Carolina, calendar 2004-2015</h3>

<p align="justify">Comparison with Table A2 of the November 16, 2020 version of <em>Testing the Water: Drinking Water Quality, Public Notification, and Averting Behavior</em>. Values are means (SD) unless labeled otherwise. Our diagnostic follows the original preparation code's product-size p99 screen, quantity multiplication, and calendar-month aggregation; the current screen is 640. The primary purchase files retain the full selected modules.</p>

| Metric | Our data | Marcus |
| :---: | :---: | :---: |
| Monthly volume (fl oz) | 186.485 (496.054) | 115.000 (384.000) |
| Monthly spending (USD) | 2.156 (5.719) | 1.270 (4.230) |
| Positive-volume month (share) | 0.290 (0.454) | 0.197 (0.398) |
| Positive-spending month (share) | 0.289 (0.454) | 0.197 (0.398) |
| Volume per positive-volume month (fl oz) | 643.729 (745.030) | 585.000 (687.000) |
| Spending per positive-spending month (USD) | 7.448 (8.578) | 6.430 (7.590) |
| Monthly volume, min-max (fl oz) | 0.00 - 21,909.60 | 0.00 - 13,312.00 |
| Monthly spending, min-max (USD) | 0.00 - 281.98 | 0.00 - 282.00 |
| Observed household-months | 283,598 | 219,666 |
| Positive-volume household-months | 82,157 | 43,315 |
| Positive-spending household-months | 82,099 | 43,287 |

<p align="justify"><strong>Difference:</strong> Marcus subsequently restricts the analytical sample using <code>samp == 1</code>. Our preparation sample is broader and does not reproduce that final selection, so the comparison is not a full replication. The additional sample restrictions may contribute to the gaps; they have not been shown to explain all of them. The medicine files contain raw category spending and package counts, rather than the paper's standardized medicine index.</p>

<h3 align="center">4.3 Zheng et al.: national quantities, 2011</h3>

<p align="justify">Comparison with Table 3 of the 2015 conference paper. Our volume uses the bottled-water module and known OZ package sizes; the paper describes non-sparkling water, and an identical UPC universe has not been verified.</p>

| Metric | Our data | Zheng et al. |
| :---: | :---: | :---: |
| Households | 62,092 | 62,092 |
| Buying households (%) | 74.090 | 74.000 |
| Annual gallons per household | 18.585 | 12.120 |
| Annual gallons per positive-volume buyer | 25.084 | 16.440 |

<p align="justify"><strong>Difference:</strong> multiplying purchase quantity gives 18.585 gallons per household. A diagnostic omitting that multiplier gives 12.165 gallons, close to the paper's 12.12. This suggests a possible difference in quantity construction or calculation convention; it does not establish an error in the paper. The primary data retain the quantity multiplier.</p>

<h2 align="center">5. Validation</h2>

<p align="justify">All 16 household years and 15 store years were checked. The annual and combined files agree in row counts, missing counts, and measure totals. All four expenditure columns and county identifiers match the previous full-period release in row-level comparisons (expenditure tolerance: 1e-7 USD). Annual purchase keys and characteristic keys are unique; every purchaser-year matches its characteristic file, without adding rows. ISO week labels and indices were checked against reported dates. The complete 2006 raw-file reconstruction and earlier independent checks on 1.2 million movement rows also passed.</p>
