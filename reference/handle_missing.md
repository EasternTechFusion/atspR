# Handle Missing Values

Automatically chooses between **imputation** and **row deletion** based
on dataset size (`n`), the overall missing rate and the worst single
column.

## Usage

``` r
handle_missing(
  analysis_result = NULL,
  data = NULL,
  method = c("linear", "knn"),
  knn_k = 5L,
  causal = FALSE,
  target_col = NULL,
  verbose = TRUE
)
```

## Arguments

- analysis_result:

  The list returned by
  [`missing_analysis()`](https://easterntechfusion.github.io/atspR/reference/missing_analysis.md).
  Alternatively, pass a plain `data.frame` to `data`.

- data:

  A `data.frame`. Used only when `analysis_result` is `NULL`.

- method:

  Character. Imputation method: `"linear"` (default) or `"knn"`.

- knn_k:

  Integer. Number of neighbours for KNN (default 5).

- causal:

  Logical (default `FALSE`). Only for `method = "linear"`. `FALSE`
  interpolates between the previous and the **next** observed value,
  which looks into the future. That is acceptable for descriptive work
  but leaks future information into any later walk-forward validation.
  `TRUE` uses last-observation-carried-forward only (the same rule that
  [`ts_preprocess()`](https://easterntechfusion.github.io/atspR/reference/ts_preprocess.md)
  applies to the test set); leading NAs have no past value and are
  back-filled with the first observed value.

- target_col:

  Character or `NULL`. Response column; it is excluded from the KNN
  distance so the target never influences how features are imputed.

- verbose:

  Logical. Print progress messages (default `TRUE`).

## Value

An invisible list with elements:

- `data_clean`:

  The cleaned `data.frame`.

- `action`:

  Character: `"drop"` or `"impute"`.

- `method`:

  Imputation method used (or `"none"`).

- `imputed_mask`:

  Logical `data.frame` marking imputed cells (same dimensions as
  `data_clean`). All `FALSE` when action is `"drop"`.

- `n_imputed`:

  Integer. Number of cells that were imputed.

- `report`:

  A short character string summarising the action taken.

## Details

Decision rules:

- `n <= 50` -\> always impute (data too small to lose rows)

- `n > 50` and overall `missing > 5%` -\> impute

- `n > 50`, overall `<= 5%` but some column `> 5%` missing -\> impute

- otherwise -\> drop rows with NA

For time series, row deletion breaks the regular time spacing that lags
rely on, so prefer imputation (e.g. by making sure a column is above the
threshold, or by calling
[`fill_time_gaps()`](https://easterntechfusion.github.io/atspR/reference/fill_time_gaps.md)
first, which inserts NA rows that then get imputed).

When imputing, linear interpolation is the default; KNN imputation
([`VIM::kNN`](https://rdrr.io/pkg/VIM/man/kNN.html)) is available as an
alternative. The same [`VIM::kNN`](https://rdrr.io/pkg/VIM/man/kNN.html)
call is used for the training set and (inside
[`ts_preprocess()`](https://easterntechfusion.github.io/atspR/reference/ts_preprocess.md))
for the test set; test rows are imputed one at a time using training
rows as the only donors, so no test information leaks into any imputed
value.

## Examples

``` r
data(airquality)
ana  <- missing_analysis(airquality, plot = FALSE)
#> 
#> ============================================================
#>   Missing Value Analysis
#> ============================================================
#> 
#>   Rows    : 153  |  Value cols: 6  |  Total cells: 918  (datetime excluded)
#>   Missing : 4.79%  (44 cells)  |  2 / 6 cols affected
#>   Action  : IMPUTE  -- overall missing = 4.79% <= 5% but column 'Ozone' has 24.18% > 5% -> impute
#> 
#> ------------------------------------------------------------
#>   Missing per column
#> ------------------------------------------------------------
#>  variable n_missing pct_missing
#>     Ozone        37      24.18%
#>   Solar.R         7       4.58%
#> 
clean <- handle_missing(ana)
#> 
#> ============================================================
#>   Handle Missing Values  [IMPUTE]
#> ============================================================
#> 
#>   Method  : LINEAR  |  Missing: 4.79%
#>   Reason  : overall missing = 4.79% <= 5% but column 'Ozone' has 24.18% > 5% -> impute
#> 
#>     [linear] imputed column: Ozone
#>     [linear] imputed column: Solar.R
#> ------------------------------------------------------------
#>   Imputation result
#> ------------------------------------------------------------
#>   Cells filled : 44
#>   column imputed
#>    Ozone      37
#>  Solar.R       7
#> 
clean$report
#> [1] "Action: IMPUTATION (linear)  |  44 cells imputed  |  overall missing = 4.79% <= 5% but column 'Ozone' has 24.18% > 5% -> impute"
```
