# Scale Numeric Features (Auto-Select Method)

Fits a scaler on the **training** set and applies the same parameters to
both train and test sets, preventing data leakage.

## Usage

``` r
scale_data(
  split_result,
  method = "auto",
  cols = NULL,
  exclude_cols = NULL,
  outlier_threshold = 0.05,
  verbose = TRUE
)
```

## Arguments

- split_result:

  The list returned by
  [`split_data()`](https://easterntechfusion.github.io/atspR/reference/split_data.md).

- method:

  Character. One of `"auto"` (default), `"minmax"`, `"zscore"`, or
  `"robust"`. Use `"auto"` to let the function choose.

- cols:

  Character vector. Names of numeric columns to scale. `NULL` (default)
  scales all numeric columns.

- exclude_cols:

  Character vector. Columns that must **not** be scaled, e.g. the
  response variable (so that model errors stay in original units),
  circular variables such as wind direction, or numeric codes / IDs.
  Default `NULL`.
  [`ts_preprocess()`](https://easterntechfusion.github.io/atspR/reference/ts_preprocess.md)
  passes `target_col` here automatically.

- outlier_threshold:

  Numeric in `[0, 1)`. Used by `method = "auto"`: minimum share of
  outliers in a column before robust scaling is chosen. Default `0.05`.

- verbose:

  Logical (default `TRUE`).

## Value

An invisible list with elements:

- `train_scaled`:

  Scaled training `data.frame`.

- `test_scaled`:

  Scaled test `data.frame`.

- `train`:

  The training `data.frame` exactly as received, i.e. **before**
  scaling.
  [`cross_validate()`](https://easterntechfusion.github.io/atspR/reference/cross_validate.md)
  needs it so that the scaler can be re-fitted inside every fold (no
  future information leaks into a fold's scaling parameters).

- `test`:

  The test `data.frame` exactly as received (unscaled).

- `params`:

  Per-column scaling parameters (fitted on train only).

- `method`:

  The scaling method used.

- `method_reason`:

  Why the method was selected (auto mode only).

- `outlier_ratio`:

  Named numeric vector of outlier ratios per column.

- `cols`:

  Character vector of scaled column names.

- `exclude_cols`:

  Columns that were explicitly left unscaled.

## Details

When `method = "auto"` (default), the scaling method is chosen from the
**training** data only, using the Tukey (IQR) outlier rule:

- **robust** – at least one column has more than `outlier_threshold`
  (default 5 percent) of its values outside the IQR fences

- **zscore** – otherwise

No normality test is used (z-scoring does not require normality) and no
random sampling is involved, so the choice is reproducible.

Columns with zero spread are handled without collapsing the test set:
for `"robust"` a zero IQR falls back to the standard deviation, and if
the spread is still zero (or the range / SD for the other methods) the
column is only centred, so values that vary in the test set stay
visible. A warning lists such columns.

## Methods

- `minmax`:

  Scales each feature to \\\[0, 1\]\\ on the training set.

- `zscore`:

  Standardises to zero mean and unit variance.

- `robust`:

  Uses median and IQR, robust to outliers.

## Examples

``` r
data(airquality)
clean <- airquality[complete.cases(airquality), ]
sp    <- split_data(clean, verbose = FALSE)
sc    <- scale_data(sp, exclude_cols = "Ozone")
#> 
#> ============================================================
#>   Feature Scaling  [ZSCORE]
#> ============================================================
#> 
#>   Auto-selected : no column has > 5% outliers (IQR rule) -> zscore
#>   Columns : 5  (Solar.R, Wind, Temp, ...)
#>   Not scaled : Ozone
#>   Fitted on TRAIN only  |  Columns with outliers: 1 / 5
#> 
#> ------------------------------------------------------------
#>   Outlier ratio per column  (IQR)
#> ------------------------------------------------------------
#>  column outlier_pct
#>    Wind       3.41%
#> 
#>   [!] Outliers found in [Wind] but method = "zscore" was used
#>       -> consider method = "robust" if they are not errors
#> 
sc$method
#> [1] "zscore"
sc$method_reason
#> [1] "no column has > 5% outliers (IQR rule) -> zscore"
```
