# Analyse Missing Values in a Time-Series Dataset

Computes a per-variable missing-value summary table and builds boxplots
for every numeric column. Results are returned invisibly as a list so
they can be passed directly into
[`handle_missing()`](https://easterntechfusion.github.io/atspR/reference/handle_missing.md).

## Usage

``` r
missing_analysis(data, plot = TRUE, verbose = TRUE)
```

## Arguments

- data:

  A `data.frame` or tibble.

- plot:

  Logical. If `TRUE` (default) the boxplots are printed to the active
  graphics device. The plot objects are built and returned in `$plot`
  either way, so `plot = FALSE` only suppresses drawing.

- verbose:

  Logical. If `TRUE` (default) the summary table is printed.

## Value

An invisible list with elements:

- `summary`:

  A `data.frame` with columns `variable`, `n_missing`, `pct_missing`,
  and `pct_missing_num`.

- `overall_pct`:

  Overall fraction of missing cells in the value columns, i.e. excluding
  datetime columns (numeric 0-1).

- `plot`:

  A list of `ggplot` objects (boxplots, one per page), or `NULL` when
  there are no numeric columns.

- `data`:

  The original `data` passed in (unchanged).

## Details

The overall missing rate (`overall_pct`) is computed over the **value
columns only**: datetime columns (`Date`/`POSIXct`) are excluded from
both the numerator and the denominator.

## Examples

``` r
data(airquality)
result <- missing_analysis(airquality)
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


result$summary
#>         variable n_missing pct_missing_num pct_missing
#> Ozone      Ozone        37      0.24183007      24.18%
#> Solar.R  Solar.R         7      0.04575163       4.58%
#> Wind        Wind         0      0.00000000          0%
#> Temp        Temp         0      0.00000000          0%
#> Month      Month         0      0.00000000          0%
#> Day          Day         0      0.00000000          0%
```
