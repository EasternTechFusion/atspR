# K-Fold Cross-Validation on the Training Set

Performs walk-forward (time-ordered) k-fold cross-validation using a
user-supplied model function. Each validation fold is always preceded
only by past data, so no future information leaks into training.

## Usage

``` r
cross_validate(
  scale_result = NULL,
  train = NULL,
  target_col,
  model_fn = NULL,
  model_type = c("lm", "rf", "dt"),
  rf_ntree = 500L,
  dt_cp = 0.01,
  lags = 1L,
  k = 5L,
  min_train_size = 0.2,
  cor_threshold = 0.95,
  imputed_mask = NULL,
  verbose = TRUE
)
```

## Arguments

- scale_result:

  The list returned by
  [`scale_data()`](https://easterntechfusion.github.io/atspR/reference/scale_data.md).
  Its **unscaled** `train` element is what gets split into folds, and
  its `method` and `cols` tell the function how to re-fit the scaler on
  each fold's training part only (the already-scaled `train_scaled` is
  deliberately *not* used, otherwise the data would be scaled twice and
  every fold's scaling parameters would already contain information from
  later folds). Alternatively, supply a plain `data.frame` to `train`.

- train:

  A `data.frame`. Used only when `scale_result` is `NULL`.

- target_col:

  Character. Name of the response column.

- model_fn:

  Function with signature `function(train_fold, val_fold)`. Must return
  a named numeric vector / list that includes at least one performance
  metric (e.g. `c(RMSE = ..., MAE = ..., R2 = ...)`). When `NULL` (the
  default), a built-in model is used instead, chosen via `model_type`.
  Supplying `model_fn` overrides `model_type` entirely.

- model_type:

  Character. Which built-in default model to use when `model_fn` is
  `NULL`. One of:

  `"lm"`

  :   (default) Plain linear regression via
      [`stats::lm()`](https://rdrr.io/r/stats/lm.html): numeric
      predictors enter additively (no smoothing), non-numeric predictors
      are coerced to [`factor()`](https://rdrr.io/r/base/factor.html). A
      simple, fast baseline.

  `"rf"`

  :   Random Forest via
      [`randomForest::randomForest()`](https://rdrr.io/pkg/randomForest/man/randomForest.html).
      `ntree` is controlled by `rf_ntree` (default 500).

  `"dt"`

  :   Decision Tree via
      [`rpart::rpart()`](https://rdrr.io/pkg/rpart/man/rpart.html). Tree
      complexity is controlled by `dt_cp` (default 0.01).

  All three built-ins share the same predictor handling: date/POSIXct/
  difftime columns are coerced to numeric, and a `.time_index` fallback
  predictor is used if `target_col` is the only column present. The
  plain `"lm"` default may under-fit a clearly non-linear series; in
  that case try `"rf"` or `"dt"`, or supply your own `model_fn`.

- rf_ntree:

  Integer. Number of trees for `model_type = "rf"` (default 500).
  Ignored otherwise.

- dt_cp:

  Numeric. Complexity parameter for `model_type = "dt"` (default 0.01).
  Ignored otherwise.

- lags:

  Integer vector (or `NULL`). Only used in the univariate fallback case
  – when `target_col` is the only column present, or every other column
  is a date/time stamp (e.g. a `WaterLevel` column plus its `DateTime`).
  Adds lagged copies of the target as extra predictors – e.g. `lags = 1`
  adds `.lag1` (the previous row's value); `lags = c(1, 2, 3)` adds
  `.lag1`, `.lag2`, `.lag3`. Lags are computed across the seed +
  prior-fold data and the current validation fold together (a single
  continuous time series), so validation rows always get real historical
  values, never ones leaking from later in time. Rows in the training
  fold whose lag would reach before the start of the series are dropped
  (only affects the earliest `max(lags)` rows of the very first fold).
  Default `1L`; set to `NULL` to disable.

- k:

  Integer. Number of folds (default 5).

- min_train_size:

  Numeric in (0, 1). Fraction of rows reserved as seed training data
  before folding begins. Default `0.2` (20 %). This ensures fold 1
  always has training data available.

- cor_threshold:

  Numeric in (0, 1\] (default `0.95`). Before fitting any built-in
  model, predictors that duplicate information already in the set are
  dropped (per fold, keeping the earlier-listed column of each redundant
  pair): (1) any two columns whose values are a 1-to-1 relabeling of
  each other (e.g. `StationID` alongside `Station`) are always treated
  as redundant, regardless of type; (2) two numeric columns whose
  absolute Pearson correlation is at or above `cor_threshold` are also
  treated as redundant.

- imputed_mask:

  Optional `data.frame` of logical flags with one row per training row
  (e.g. `imputed_mask` from
  [`handle_missing()`](https://easterntechfusion.github.io/atspR/reference/handle_missing.md)).
  Validation rows whose **target** value was imputed are left out of the
  metrics of the built-in models (an interpolated value is smooth and
  easy to predict and would flatter the error). A custom `model_fn`
  receives all rows and has to do its own filtering.

- verbose:

  Logical (default `TRUE`).

## Value

An invisible list with elements:

- `fold_results`:

  A `data.frame` with one row per fold.

- `summary`:

  A `data.frame` with mean and SD of each metric.

- `k`:

  Number of folds requested.

- `k_evaluated`:

  Number of folds actually evaluated.

- `min_train_size`:

  Seed fraction used.

- `target_col`:

  Response column name.

- `model_type`:

  Which built-in model was used (`"custom"` if `model_fn` was supplied).

## Details

**What this validation measures.** The built-in models are evaluated as
*one-step-ahead* predictors: lag features of a validation row use the
real previous observations, and there is no gap between the training
window and the validation fold. Errors therefore describe one-step-ahead
accuracy and are optimistic for longer forecast horizons.

**Units.** The target column is never rescaled inside the folds, so RMSE
and MAE are in the original units of the target and comparable across
folds. Features listed in `scale_result$cols` are re-scaled per fold
using that fold's training part only.

Besides the model metrics, every fold reports `RMSE_naive` and
`MAE_naive` of the persistence baseline (predict "same as the previous
observation"). A model that does not beat this baseline adds no
information.

A seed training set of size `min_train_size` is reserved from the start
of the data before folding, guaranteeing every fold (including fold 1)
has enough data to train on.

## Examples

``` r
data(airquality)
clean <- airquality[complete.cases(airquality), ]
sp    <- split_data(clean, verbose = FALSE)
sc    <- scale_data(sp, verbose = FALSE)
cv    <- cross_validate(sc, target_col = "Ozone", k = 5)
#> 
#> ============================================================
#>   Walk-Forward Cross-Validation  (k = 5)
#> ============================================================
#> 
#>   Target : Ozone  |  Model: LM  |  Seed: 17 rows (20%)  |  Folds: 5 (~14 rows each)
#> 
#> ------------------------------------------------------------
#>   Results per fold
#> ------------------------------------------------------------
#>   RMSE / MAE = error (lower is better)  |  R2 = fit (closer to 1.0 is better)
#> 
#>   Fold    n_train     n_val     RMSE      MAE       R2      
#>   --------------------------------------------------------
#> Warning: prediction from rank-deficient fit; attr(*, "non-estim") has doubtful cases
#>   1       17          15        25.6925   15.9761   0.0692  
#>   2       32          14        38.7796   29.0576   -0.1023 
#>   3       46          14        19.1186   15.3204   0.3811  
#>   4       60          14        23.4033   18.8651   0.5408  
#>   5       74          14        28.8688   15.1348   0.3935  
#> 
#> ------------------------------------------------------------
#>   Summary  (5/5 folds)
#> ------------------------------------------------------------
#>   mean = avg across folds  |  sd = consistency (lower = more stable)
#> 
#>   metric        mean      sd        min       max     
#>   --------------------------------------------------
#>   RMSE          27.1726   7.3971    19.1186   38.7796 
#>   MAE           18.8708   5.8888    15.1348   29.0576 
#>   R2            0.2565    0.2641    -0.1023   0.5408  
#>   RMSE_naive    41.8977   6.8134    32.8664   49.3370 
#>   MAE_naive     31.5810   4.4570    24.3333   36.0000 
#> 
cv$summary
#>       metric    mean     sd     min     max
#> 1       RMSE 27.1726 7.3971 19.1186 38.7796
#> 2        MAE 18.8708 5.8888 15.1348 29.0576
#> 3         R2  0.2565 0.2641 -0.1023  0.5408
#> 4 RMSE_naive 41.8977 6.8134 32.8664 49.3370
#> 5  MAE_naive 31.5810 4.4570 24.3333 36.0000
```
