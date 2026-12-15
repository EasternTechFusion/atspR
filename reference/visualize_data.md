# Visualise Data After Missing-Value Handling

Produces scatter plots of each numeric column vs row index (time order).
At most 4 subplots are shown per page – if there are more than 4 numeric
columns, multiple plots are printed sequentially. When imputation was
performed, imputed points are highlighted in red.

## Usage

``` r
visualize_data(
  handle_result,
  raw_data = NULL,
  cols_per_page = 4L,
  n_sample = 10L,
  verbose = TRUE,
  time_col = NULL,
  x_col = NULL,
  y_col = NULL,
  plot = TRUE,
  point_size = 1.2,
  imputed_size = 1.6,
  point_alpha = 0.85,
  imputed_shape = 1L
)
```

## Arguments

- handle_result:

  The list returned by
  [`handle_missing()`](https://easterntechfusion.github.io/atspR/reference/handle_missing.md).

- raw_data:

  `data.frame`. The original (pre-cleaning) dataset. Required when
  `handle_result$action == "impute"`.

- cols_per_page:

  Integer. Maximum subplots per page. Default `4`.

- n_sample:

  Integer. Rows to show in before/after console table. Default `10`.

- verbose:

  Logical (default `TRUE`).

- time_col:

  Character. Name of the datetime column to use as x-axis. If `NULL`
  (default), row index is used instead.

- x_col, y_col:

  Ignored. Kept for backward compatibility.

- plot:

  Logical. If `TRUE` (default) each page is printed to the active
  graphics device. The ggplot objects are built and returned in
  `$scatter_plots` either way, so `plot = FALSE` only suppresses
  drawing.

- point_size:

  Numeric \> 0. Size of the original (non-imputed) points. Default
  `1.2`.

- imputed_size:

  Numeric \> 0. Size of the imputed points. Default `1.6` (previously a
  fixed `2.8`). Lower it (e.g. `0.8`) when a large share of the points
  is imputed and they hide the original data.

- point_alpha:

  Numeric in (0, 1\]. Opacity of the points. Default `0.85`.

- imputed_shape:

  Shape of the imputed points: an integer `0`-`25` (see
  [`?ggplot2::shape`](https://ggplot2.tidyverse.org/reference/aes_linetype_size_shape.html))
  or a single character. Default `1` (hollow circle), which lets the
  original points underneath stay visible. Other useful choices: `4`
  (cross), `3` (plus), `5` (hollow diamond), `21` (filled circle).

  Original points are drawn on top of the imputed points, so the real
  data are never hidden when most of the series is imputed.

## Value

An invisible list with elements `scatter_plots` (a list of ggplot
objects, one per page) and `before_after` (data.frame or NULL).

## Examples

``` r
data(airquality)
ana   <- missing_analysis(airquality, plot = FALSE, verbose = FALSE)
clean <- handle_missing(ana, verbose = FALSE)
viz   <- visualize_data(clean, raw_data = airquality)

#>   [Plot 1/2] columns: Ozone, Solar.R, Wind, Temp

#>   [Plot 2/2] columns: Month, Day
#> 
#> 
#> ============================================================
#>   IMPUTATION - BEFORE vs AFTER (sample)
#> ============================================================
#> 
#>  row Ozone_before Solar.R_before Wind_before Temp_before Month_before
#>    5           NA             NA        14.3          56            5
#>    6           28             NA        14.9          66            5
#>   10           NA            194         8.6          69            5
#>   11            7             NA         6.9          74            5
#>   25           NA             66        16.6          57            5
#>   26           NA            266        14.9          58            5
#>   27           NA             NA         8.0          57            5
#>   32           NA            286         8.6          78            6
#>   33           NA            287         9.7          74            6
#>   34           NA            242        16.1          67            6
#>  Day_before Ozone_after Solar.R_after Wind_after Temp_after Month_after
#>           5    23.00000      308.3333       14.3         56           5
#>           6    28.00000      303.6667       14.9         66           5
#>          10     7.50000      194.0000        8.6         69           5
#>          11     7.00000      225.0000        6.9         74           5
#>          25    29.75000       66.0000       16.6         57           5
#>          26    27.50000      266.0000       14.9         58           5
#>          27    25.25000      139.5000        8.0         57           5
#>           1    35.85714      286.0000        8.6         78           6
#>           2    34.71429      287.0000        9.7         74           6
#>           3    33.57143      242.0000       16.1         67           6
#>  Day_after
#>          5
#>          6
#>         10
#>         11
#>         25
#>         26
#>         27
#>          1
#>          2
#>          3
#> 
```
