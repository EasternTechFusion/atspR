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
```
