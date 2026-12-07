library(dplyr)
library(tidyr)
library(readr)
library(readxl)
library(stringr)
library(lubridate)
library(arrow)

## ---- 1. Paths, products, and annual characteristics ----

root <- "D:/Nielsen IQ"
output <- paste0(root, "/processed/bottled_water_medicine/output_clean")
crosswalk_output <- paste0(root, "/crosswalk/data")
household_years <- 2004:2019
store_years <- 2006:2020

selected_goods <- tribble(
  ~goods,                  ~product_module_code,
  "bottled_water",                         1487L,
  "antacid",                               8412L,
  "diarrhea_remedy",                        8422L,
  "children_liquid_pain",                   8514L
)

expenditures <- paste0(selected_goods$goods, "_expenditure")
quantities <- paste0(selected_goods$goods, "_quantity")
measures <- c(expenditures, quantities)

for (folder in c("household", "store", "summary")) {
  dir.create(paste0(output, "/", folder), recursive = TRUE, showWarnings = FALSE)
}
dir.create(crosswalk_output, recursive = TRUE, showWarnings = FALSE)

## ---- 1.1 Product attributes from the original master file ----

products <- read_tsv(
  paste0(root, "/crosswalk/source/HMS/Master_Files/Latest/products.tsv"),
  col_select = c(
    upc, upc_ver_uc, product_module_code, upc_descr, product_module_descr,
    multi, size1_amount, size1_units, size1_change_flag_uc
  ),
  col_types = cols(upc = col_character(), upc_ver_uc = col_integer()),
  locale = locale(encoding = "latin1"),
  quote = "", show_col_types = FALSE, progress = FALSE
) %>%
  mutate(upc = str_pad(upc, 12, pad = "0")) %>%
  inner_join(selected_goods, by = "product_module_code", relationship = "many-to-one") %>%
  mutate(
    package_oz = if_else(size1_units != "CT", multi * size1_amount, NA_real_),
    water_package_oz = if_else(
      goods == "bottled_water" & size1_units == "OZ" & multi > 0 & size1_amount > 0,
      multi * size1_amount,
      NA_real_
    )
  )

stopifnot(!anyDuplicated(products[c("upc", "upc_ver_uc")]))
write_parquet(
  products,
  paste0(crosswalk_output, "/selected_products_water_medicine.parquet"),
  compression = "zstd"
)

## ---- 1.2 Official UPC corrections from the original workbook ----

correction_path <- paste0(
  root,
  "/crosswalk/source/Reference_Documentation/2004-2020_Documentation/Corrected_UPC_Version_Files_2006-2017.xlsx"
)
correction_parts <- list()

for (sheet in excel_sheets(correction_path)) {
  x <- read_excel(correction_path, sheet = sheet, col_types = "text") %>%
    select(1:5)
  names(x) <- c("upc", "original_version", "source_year", "corrected_upc", "corrected_version")
  
  correction_parts[[sheet]] <- x %>%
    mutate(
      across(c(upc, corrected_upc), ~str_pad(.x, 12, pad = "0")),
      across(c(original_version, source_year, corrected_version), as.integer)
    )
}

corrections <- bind_rows(correction_parts) %>% distinct()
stopifnot(!anyDuplicated(corrections[c("upc", "original_version", "source_year")]))
write_parquet(
  corrections,
  paste0(crosswalk_output, "/upc_corrections.parquet"),
  compression = "zstd"
)
rm(correction_parts, x)

## ---- 1.3 RMS annual UPC versions and store characteristics ----

version_parts <- list()
store_parts <- list()

for (year in store_years) {
  annual <- paste0(root, "/crosswalk/source/RMS/", year, "/Annual_Files/")
  
  version_parts[[as.character(year)]] <- read_tsv(
    paste0(annual, "rms_versions_", year, ".tsv"),
    col_types = cols(upc = col_character(), .default = col_integer()),
    quote = "", show_col_types = FALSE, progress = FALSE
  ) %>%
    transmute(
      upc = str_pad(upc, 12, pad = "0"),
      original_version = upc_ver_uc,
      source_year = panel_year
    ) %>%
    left_join(
      corrections,
      by = c("upc", "original_version", "source_year"),
      relationship = "many-to-one"
    ) %>%
    transmute(
      upc, source_year, original_version,
      product_upc = coalesce(corrected_upc, upc),
      upc_ver_uc = coalesce(corrected_version, original_version),
      correction_applied = !is.na(corrected_version)
    )
  
  store_parts[[as.character(year)]] <- read_tsv(
    paste0(annual, "stores_", year, ".tsv"),
    col_types = cols(
      store_code_uc = col_character(),
      store_zip3 = col_character(),
      .default = col_guess()
    ),
    locale = locale(encoding = "latin1"),
    quote = "", show_col_types = FALSE, progress = FALSE
  ) %>%
    rename(source_year = year) %>%
    mutate(
      source_year = as.integer(source_year),
      store_zip3 = na_if(str_pad(store_zip3, 3, pad = "0"), "000"),
      county_fips = if_else(
        fips_state_code > 0 & fips_county_code > 0,
        sprintf("%02d%03d", as.integer(fips_state_code), as.integer(fips_county_code)),
        NA_character_
      )
    )
}

versions <- bind_rows(version_parts)
stores <- bind_rows(store_parts)
stopifnot(
  !anyDuplicated(versions[c("upc", "source_year")]),
  !anyDuplicated(stores[c("store_code_uc", "source_year")])
)
write_parquet(versions, paste0(crosswalk_output, "/rms_upc_year.parquet"), compression = "zstd")
write_parquet(stores, paste0(crosswalk_output, "/stores.parquet"), compression = "zstd")
rm(version_parts, store_parts, versions, stores, corrections)

## ---- 1.4 Household characteristics from annual panelist files ----

panel_parts <- list()

for (year in household_years) {
  panel_parts[[as.character(year)]] <- read_tsv(
    paste0(root, "/crosswalk/source/HMS/", year, "/Annual_Files/panelists_", year, ".tsv"),
    col_select = c(
      Household_Cd, Panel_Year, Projection_Factor, Household_Size, Household_Income,
      Male_Head_Education, Female_Head_Education, Fips_State_Cd, Fips_County_Cd,
      Panelist_ZipCd, DMA_Cd, Scantrack_Market_Identifier_Cd, Region_Cd
    ),
    col_types = cols(Panelist_ZipCd = col_character(), .default = col_double()),
    locale = locale(encoding = "latin1"),
    quote = "", show_col_types = FALSE, progress = FALSE
  ) %>%
    transmute(
      household_code = Household_Cd,
      panel_year = as.integer(Panel_Year),
      projection_factor = Projection_Factor,
      household_size = as.integer(Household_Size),
      household_income = as.integer(Household_Income),
      male_head_education = as.integer(Male_Head_Education),
      female_head_education = as.integer(Female_Head_Education),
      fips_state = as.integer(Fips_State_Cd),
      fips_county = as.integer(Fips_County_Cd),
      zip5 = na_if(str_pad(Panelist_ZipCd, 5, pad = "0"), "00000"),
      dma_code = as.integer(DMA_Cd),
      scantrack_market = as.integer(Scantrack_Market_Identifier_Cd),
      region = as.integer(Region_Cd),
      fips5 = if_else(
        fips_state > 0 & fips_county > 0,
        fips_state * 1000L + fips_county,
        NA_integer_
      ),
      county_fips = if_else(
        !is.na(fips5), sprintf("%05d", fips5), NA_character_
      )
    )
}

panelists <- bind_rows(panel_parts)
stopifnot(!anyDuplicated(panelists[c("household_code", "panel_year")]))
write_parquet(panelists, paste0(crosswalk_output, "/panelists.parquet"), compression = "zstd")
rm(panel_parts, panelists)

## ---- 2. Household daily data ----

household_dir <- paste0(output, "/household")
product_table <- products %>%
  select(upc, upc_ver_uc, goods, package_oz = water_package_oz) %>%
  Table$create()

for (year in household_years) {
  
  ## ---- 2.1 Read annual trips, purchases, and residence ----
  
  annual <- paste0(root, "/raw_data/HMS/", year, "/Annual_Files/")
  
  trips <- read_delim_arrow(
    paste0(annual, "trips_", year, ".tsv"),
    delim = "\t", quote = "",
    col_select = c(trip_code_uc, household_code, purchase_date),
    col_types = schema(
      trip_code_uc = float64(),
      household_code = float64(),
      purchase_date = date32()
    )
  )
  
  panelists <- open_dataset(paste0(crosswalk_output, "/panelists.parquet")) %>%
    filter(panel_year == !!year) %>%
    select(household_code, county_fips) %>%
    collect()
  
  purchases <- read_delim_arrow(
    paste0(annual, "purchases_", year, ".tsv"),
    delim = "\t", quote = "", as_data_frame = FALSE,
    col_select = c(trip_code_uc, upc, upc_ver_uc, quantity, total_price_paid),
    col_types = schema(
      trip_code_uc = float64(),
      upc = string(),
      upc_ver_uc = int32(),
      quantity = float64(),
      total_price_paid = float64()
    )
  ) %>%
    inner_join(product_table, by = c("upc", "upc_ver_uc")) %>%
    collect() %>%
    inner_join(trips, by = "trip_code_uc", relationship = "many-to-one")
  
  ## ---- 2.2 Aggregate expenditure, package quantity, and water volume ----
  
  daily_purchases <- purchases %>%
    group_by(household_code, purchase_date, goods) %>%
    summarise(
      expenditure = sum(total_price_paid),
      quantity = sum(quantity),
      .groups = "drop"
    ) %>%
    mutate(goods = factor(goods, levels = selected_goods$goods)) %>%
    pivot_wider(
      names_from = goods,
      values_from = c(expenditure, quantity),
      names_glue = "{goods}_{.value}",
      names_expand = TRUE,
      values_fill = 0
    ) %>%
    mutate(selected_purchase = TRUE)
  
  daily_volume <- purchases %>%
    filter(goods == "bottled_water") %>%
    group_by(household_code, purchase_date) %>%
    summarise(
      bottled_water_oz = sum(quantity * package_oz),
      .groups = "drop"
    )
  
  daily <- trips %>%
    distinct(household_code, purchase_date) %>%
    left_join(daily_purchases, by = c("household_code", "purchase_date")) %>%
    mutate(
      panel_year = as.integer(year),
      across(all_of(measures), ~if_else(is.na(selected_purchase), 0, .x))
    ) %>%
    left_join(daily_volume, by = c("household_code", "purchase_date")) %>%
    mutate(
      bottled_water_oz = if_else(bottled_water_quantity == 0, 0, bottled_water_oz)
    ) %>%
    left_join(panelists, by = "household_code", relationship = "many-to-one") %>%
    select(
      household_code, purchase_date, panel_year, county_fips,
      all_of(expenditures), all_of(quantities), bottled_water_oz
    )
  
  ## ---- 2.3 Save the annual household file ----
  
  write_parquet(
    daily,
    paste0(household_dir, "/household_", year, ".parquet"),
    compression = "zstd"
  )
  rm(trips, panelists, purchases, daily_purchases, daily_volume, daily)
}

## ---- 2.4 Combine annual household files ----

household_all <- open_dataset(
  paste0(household_dir, "/household_", household_years, ".parquet"),
  format = "parquet"
) %>%
  collect()

write_parquet(household_all, paste0(output, "/household_daily.parquet"), compression = "zstd")
rm(household_all)

## ---- 3. Store-week data ----

store_dir <- paste0(output, "/store")
water_products <- products %>%
  filter(goods == "bottled_water") %>%
  select(
    product_upc = upc, upc_ver_uc,
    package_oz = water_package_oz, size1_change_flag_uc
  )

for (year in store_years) {
  
  ## ---- 3.1 Match annual UPC versions and water package sizes ----
  
  water_lookup <- open_dataset(paste0(crosswalk_output, "/rms_upc_year.parquet")) %>%
    filter(source_year == !!year) %>%
    select(upc, product_upc, upc_ver_uc) %>%
    collect() %>%
    inner_join(water_products, by = c("product_upc", "upc_ver_uc"), relationship = "many-to-one") %>%
    mutate(
      package_oz = if_else(
        year <= 2010 & coalesce(size1_change_flag_uc == 1, FALSE),
        NA_real_, package_oz
      )
    ) %>%
    select(upc, package_oz) %>%
    Table$create()
  
  ## ---- 3.2 Aggregate movement records by store and week ----
  
  files <- list.files(
    paste0(root, "/raw_data/RMS/", year, "/Movement_Files"),
    pattern = "\\.tsv$", recursive = TRUE, full.names = TRUE
  )
  parts <- list()
  
  for (i in seq_len(nrow(selected_goods))) {
    module <- selected_goods$product_module_code[i]
    path <- files[basename(files) == paste0(module, "_", year, ".tsv")]
    
    movement <- read_delim_arrow(
      path,
      delim = "\t", quote = "", as_data_frame = FALSE,
      col_select = c(store_code_uc, upc, week_end, units, price, prmult),
      col_types = schema(
        store_code_uc = string(),
        upc = string(),
        week_end = int32(),
        units = float64(),
        price = float64(),
        prmult = float64()
      )
    )
    
    if (module == 1487L) {
      movement <- movement %>% left_join(water_lookup, by = "upc")
    } else {
      movement <- movement %>% mutate(package_oz = NA_real_)
    }
    
    parts[[i]] <- movement %>%
      group_by(store_code_uc, week_end) %>%
      summarise(
        expenditure = sum(units * price / prmult),
        quantity = sum(units),
        bottled_water_oz = sum(units * package_oz),
        .groups = "drop"
      ) %>%
      collect() %>%
      mutate(goods = selected_goods$goods[i])
  }
  
  ## ---- 3.3 Attach geography and ISO week labels ----
  
  stores <- open_dataset(paste0(crosswalk_output, "/stores.parquet")) %>%
    filter(source_year == !!year) %>%
    select(store_code_uc, county_fips) %>%
    collect()
  
  annual_sales <- bind_rows(parts)
  weekly_volume <- annual_sales %>%
    filter(goods == "bottled_water") %>%
    select(store_code_uc, week_end, bottled_water_oz)
  
  weekly <- annual_sales %>%
    select(-bottled_water_oz) %>%
    mutate(goods = factor(goods, levels = selected_goods$goods)) %>%
    pivot_wider(
      names_from = goods,
      values_from = c(expenditure, quantity),
      names_glue = "{goods}_{.value}",
      names_expand = TRUE
    ) %>%
    left_join(weekly_volume, by = c("store_code_uc", "week_end")) %>%
    mutate(
      source_year = as.integer(year),
      week_end = as.Date(as.character(week_end), "%Y%m%d"),
      iso_year = as.integer(isoyear(week_end)),
      iso_week = as.integer(isoweek(week_end)),
      iso_week_index = as.integer(as.numeric(week_end - 5 - as.Date("1970-01-05")) / 7)
    ) %>%
    left_join(stores, by = "store_code_uc", relationship = "many-to-one") %>%
    select(
      store_code_uc, source_year, week_end, iso_year, iso_week, iso_week_index, county_fips,
      all_of(expenditures), all_of(quantities), bottled_water_oz
    )
  
  ## ---- 3.4 Save the annual store file ----
  
  write_parquet(
    weekly,
    paste0(store_dir, "/store_", year, ".parquet"),
    compression = "zstd"
  )
  rm(water_lookup, movement, files, parts, stores, annual_sales, weekly_volume, weekly)
}

## ---- 3.5 Combine annual store files ----

store_all <- open_dataset(
  paste0(store_dir, "/store_", store_years, ".parquet"),
  format = "parquet"
) %>%
  collect()

write_parquet(store_all, paste0(output, "/store_weekly.parquet"), compression = "zstd")
rm(store_all)




## ---- 4. Summary statistics ----

summary_variables <- c(measures, "bottled_water_oz")
summaries <- list()

for (level in c("household", "store")) {
  filename <- if (level == "household") "household_daily.parquet" else "store_weekly.parquet"
  year_column <- if (level == "household") "panel_year" else "iso_year"
  dataset <- open_dataset(paste0(output, "/", filename))

  summary_table <- dataset %>%
    summarise(across(all_of(summary_variables), list(
      n = ~sum(!is.na(.x)),
      mean = ~mean(.x, na.rm = TRUE),
      sd = ~sd(.x, na.rm = TRUE),
      min = ~min(.x, na.rm = TRUE),
      max = ~max(.x, na.rm = TRUE)
    ), .names = "{.col}__{.fn}")) %>%
    collect() %>%
    pivot_longer(
      everything(),
      names_to = c("variable", ".value"),
      names_pattern = "(.*)__(.*)"
    )

  write_csv(summary_table, paste0(output, "/summary/", level, "_summary.csv"))

  summaries[[level]] <- dataset %>%
    mutate(year = .data[[year_column]]) %>%
    group_by(year) %>%
    summarise(across(all_of(summary_variables), list(
      n = ~sum(!is.na(.x)),
      missing = ~sum(is.na(.x)),
      positive = ~sum(.x > 0, na.rm = TRUE),
      total = ~sum(.x, na.rm = TRUE),
      mean = ~mean(.x, na.rm = TRUE),
      sd = ~sd(.x, na.rm = TRUE),
      min = ~min(.x, na.rm = TRUE),
      max = ~max(.x, na.rm = TRUE)
    ), .names = "{.col}__{.fn}")) %>%
    collect() %>%
    pivot_longer(
      -year,
      names_to = c("variable", ".value"),
      names_pattern = "(.*)__(.*)"
    ) %>%
    mutate(level = level, .before = 1)
}

write_csv(bind_rows(summaries), paste0(output, "/summary/annual_summary.csv"))

## ---- 5. Prepare monthly water measures for the two paper comparisons ----

comparison_years <- 2004:2016

water_products <- products %>%
  filter(goods == "bottled_water") %>%
  select(upc, upc_ver_uc, multi, size1_amount, size1_units, package_oz)

water_cutoff <- quantile(
  water_products$package_oz,
  probs = 0.99, na.rm = TRUE, type = 2, names = FALSE
)

water_products <- water_products %>%
  mutate(screened = coalesce(package_oz <= water_cutoff, FALSE)) %>%
  Table$create()

water_values <- c(
  "water_dollars", "water_oz", "one_unit_oz",
  "screened_dollars", "screened_oz"
)

monthly_parts <- list()

for (year in comparison_years) {
  annual <- paste0(root, "/raw_data/HMS/", year, "/Annual_Files/")
  
  trips <- read_delim_arrow(
    paste0(annual, "trips_", year, ".tsv"),
    delim = "\t", quote = "",
    col_select = c(trip_code_uc, household_code, purchase_date),
    col_types = schema(
      trip_code_uc = float64(),
      household_code = float64(),
      purchase_date = date32()
    )
  ) %>%
    filter(purchase_date >= as.Date("2004-01-01"), purchase_date < as.Date("2016-01-01")) %>%
    mutate(month = floor_date(purchase_date, "month"))
  
  panelists <- read_tsv(
    paste0(root, "/crosswalk/source/HMS/", year, "/Annual_Files/panelists_", year, ".tsv"),
    col_select = c(Household_Cd, Fips_State_Cd),
    col_types = cols(.default = col_double()),
    locale = locale(encoding = "latin1"),
    quote = "", show_col_types = FALSE, progress = FALSE
  ) %>%
    transmute(
      household_code = Household_Cd,
      state = as.integer(Fips_State_Cd)
    )
  
  water <- read_delim_arrow(
    paste0(annual, "purchases_", year, ".tsv"),
    delim = "\t", quote = "", as_data_frame = FALSE,
    col_select = c(trip_code_uc, upc, upc_ver_uc, quantity, total_price_paid),
    col_types = schema(
      trip_code_uc = float64(),
      upc = string(),
      upc_ver_uc = int32(),
      quantity = float64(),
      total_price_paid = float64()
    )
  ) %>%
    inner_join(water_products, by = c("upc", "upc_ver_uc")) %>%
    collect() %>%
    inner_join(trips, by = "trip_code_uc") %>%
    mutate(
      known_volume = coalesce(size1_units == "OZ" & multi > 0 & size1_amount > 0, FALSE),
      water_oz = if_else(known_volume, quantity * multi * size1_amount, 0),
      one_unit_oz = if_else(known_volume, multi * size1_amount, 0)
    ) %>%
    group_by(household_code, month) %>%
    summarise(
      water_dollars = sum(total_price_paid),
      water_oz = sum(water_oz),
      one_unit_oz = sum(one_unit_oz),
      screened_dollars = sum(total_price_paid[screened]),
      screened_oz = sum(quantity[screened] * multi[screened] * size1_amount[screened]),
      .groups = "drop"
    )
  
  monthly_parts[[as.character(year)]] <- trips %>%
    distinct(household_code, month) %>%
    left_join(water, by = c("household_code", "month")) %>%
    mutate(
      across(all_of(water_values), ~replace_na(.x, 0)),
      source_year = as.integer(year)
    ) %>%
    left_join(panelists, by = "household_code")
  
  rm(trips, panelists, water)
}

monthly <- bind_rows(monthly_parts)
rm(monthly_parts)

boundary <- monthly %>%
  filter(source_year != year(month)) %>%
  distinct(household_code, month)

combined <- monthly %>%
  semi_join(boundary, by = c("household_code", "month")) %>%
  arrange(source_year) %>%
  group_by(household_code, month) %>%
  summarise(
    across(all_of(water_values), sum),
    state = first(na.omit(state)),
    .groups = "drop"
  )

monthly <- bind_rows(
  monthly %>%
    anti_join(boundary, by = c("household_code", "month")) %>%
    select(-source_year),
  combined
)

rm(boundary, combined)

## ---- 6. Marcus: North Carolina household-months, 2004-2015 ----

nc <- monthly %>% filter(state == 37)

paper <- tribble(
  ~metric,            ~unit,       ~paper_mean, ~paper_sd, ~paper_min, ~paper_max, ~paper_n,
  "water_oz",          "fl oz",             115,       384,          0,      13312,   219666,
  "water_dollars",     "USD",              1.27,      4.23,          0,        282,   219666,
  "any_oz",            "share",           0.197,     0.398,          0,          1,   219666,
  "any_dollars",       "share",           0.197,     0.398,          0,          1,   219666,
  "positive_oz",       "fl oz",             585,       687,       4.05,      13312,    43315,
  "positive_dollars",  "USD",              6.43,      7.59,       0.03,        282,    43287
)

ours <- nc %>%
  transmute(
    water_oz = screened_oz,
    water_dollars = screened_dollars,
    any_oz = as.double(screened_oz > 0),
    any_dollars = as.double(screened_dollars > 0),
    positive_oz = if_else(screened_oz > 0, screened_oz, NA_real_),
    positive_dollars = if_else(screened_dollars > 0, screened_dollars, NA_real_)
  ) %>%
  pivot_longer(everything(), names_to = "metric", values_to = "value") %>%
  group_by(metric) %>%
  summarise(
    our_mean = mean(value, na.rm = TRUE),
    our_sd = sd(value, na.rm = TRUE),
    our_min = min(value, na.rm = TRUE),
    our_max = max(value, na.rm = TRUE),
    our_n = sum(!is.na(value)),
    .groups = "drop"
  )

write_csv(left_join(paper, ours, by = "metric"), paste0(output, "/summary/marcus_comparison.csv"))

## ---- 7. Zheng: national household-year quantities, 2011 ----

annual_water <- monthly %>%
  filter(year(month) == 2011) %>%
  group_by(household_code) %>%
  summarise(
    gallons = sum(water_oz) / 128,
    gallons_without_quantity = sum(one_unit_oz) / 128,
    .groups = "drop"
  )

zheng_comparison <- tibble(
  metric = c("households", "buying_households", "annual_gallons", "positive_annual_gallons"),
  unit = c("households", "percent", "gallons/household/year", "gallons/buyer/year"),
  paper_value = c(62092, 74, 12.12, 16.44),
  our_value = c(
    nrow(annual_water),
    100 * mean(annual_water$gallons > 0),
    mean(annual_water$gallons),
    mean(annual_water$gallons[annual_water$gallons > 0])
  ),
  our_without_quantity = c(
    nrow(annual_water),
    100 * mean(annual_water$gallons_without_quantity > 0),
    mean(annual_water$gallons_without_quantity),
    mean(annual_water$gallons_without_quantity[annual_water$gallons_without_quantity > 0])
  )
)

write_csv(zheng_comparison, paste0(output, "/summary/zheng_comparison.csv"))
