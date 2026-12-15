# =============================================================================
# atspR/R/scale_data.R
# Feature scaling with (optional) auto-selection based on outlier detection
# =============================================================================

# -- Internal: detect outlier ratio per column using IQR method ----------------
.outlier_ratio <- function(x) {
  x   <- x[!is.na(x)]
  if (length(x) < 4) return(0)
  q1  <- stats::quantile(x, 0.25, names = FALSE)
  q3  <- stats::quantile(x, 0.75, names = FALSE)
  iqr <- q3 - q1
  if (iqr == 0) return(0)
  sum(x < (q1 - 1.5 * iqr) | x > (q3 + 1.5 * iqr)) / length(x)
}

# -- Internal: auto-select scaling method -------------------------------------
# Rule (deterministic, no random sampling, no normality test):
#   * robust : at least one column has MORE than `outlier_threshold` of its
#              values outside the Tukey fences (Q1 - 1.5 IQR, Q3 + 1.5 IQR).
#              The threshold avoids switching to robust scaling because of a
#              handful of stray points (the Tukey rule flags ~0.7 % of a
#              perfectly normal sample, so "any outlier" would trigger almost
#              always for large n).
#   * zscore : otherwise. Z-scoring does not require normality, so no
#              normality test is used.
.auto_select_method <- function(df, outlier_threshold = 0.05) {
  ratios       <- vapply(df, .outlier_ratio, numeric(1))
  flagged_cols <- names(ratios[ratios > outlier_threshold])

  if (length(flagged_cols) > 0) {
    list(method = "robust",
         reason = sprintf(
           "> %.0f%% outliers (IQR rule) in %d column(s) [%s] -> robust",
           outlier_threshold * 100, length(flagged_cols),
           paste(flagged_cols, collapse = ", ")))
  } else {
    list(method = "zscore",
         reason = sprintf(
           "no column has > %.0f%% outliers (IQR rule) -> zscore",
           outlier_threshold * 100))
  }
}

# -- Internal: safe denominator ------------------------------------------------
# A zero (or missing) spread would otherwise force every value to 0 and hide
# real variation that appears later in the test set. Use 1 instead, i.e. the
# column is only centred.
.safe_denom <- function(d) {
  if (is.null(d) || length(d) != 1L || is.na(d) || !is.finite(d) || d == 0) 1 else d
}

# -- Internal: denominators actually used for one column ----------------------
# robust: IQR; if IQR == 0 (zero-inflated columns such as rainfall) fall back
#         to the standard deviation, and only centre if that is 0 as well.
.scale_parts <- function(p, method) {
  switch(method,
         minmax = list(center = p$min,    denom = .safe_denom(p$max - p$min)),
         zscore = list(center = p$mean,   denom = .safe_denom(p$sd)),
         robust = list(center = p$median,
                       denom  = if (!is.na(p$iqr) && p$iqr > 0) p$iqr
                                else .safe_denom(p$sd)),
         stop("Unknown scaling method: ", method))
}

#' Scale Numeric Features (Auto-Select Method)
#'
#' Fits a scaler on the **training** set and applies the same parameters
#' to both train and test sets, preventing data leakage.
#'
#' When `method = "auto"` (default), the scaling method is chosen from the
#' **training** data only, using the Tukey (IQR) outlier rule:
#' \itemize{
#'   \item **robust**  -- at least one column has more than
#'     `outlier_threshold` (default 5 percent) of its values outside the IQR fences
#'   \item **zscore**  -- otherwise
#' }
#' No normality test is used (z-scoring does not require normality) and no
#' random sampling is involved, so the choice is reproducible.
#'
#' Columns with zero spread are handled without collapsing the test set:
#' for `"robust"` a zero IQR falls back to the standard deviation, and if the
#' spread is still zero (or the range / SD for the other methods) the column
#' is only centred, so values that vary in the test set stay visible. A warning
#' lists such columns.
#'
#' @param split_result The list returned by [split_data()].
#' @param method Character. One of `"auto"` (default), `"minmax"`,
#'   `"zscore"`, or `"robust"`. Use `"auto"` to let the function choose.
#' @param cols Character vector. Names of numeric columns to scale.
#'   `NULL` (default) scales all numeric columns.
#' @param exclude_cols Character vector. Columns that must **not** be scaled,
#'   e.g. the response variable (so that model errors stay in original units),
#'   circular variables such as wind direction, or numeric codes / IDs.
#'   Default `NULL`. [ts_preprocess()] passes `target_col` here automatically.
#' @param outlier_threshold Numeric in `[0, 1)`. Used by `method = "auto"`:
#'   minimum share of outliers in a column before robust scaling is chosen.
#'   Default `0.05`.
#' @param verbose Logical (default `TRUE`).
#'
#' @section Methods:
#' \describe{
#'   \item{`minmax`}{Scales each feature to \eqn{[0, 1]} on the training set.}
#'   \item{`zscore`}{Standardises to zero mean and unit variance.}
#'   \item{`robust`}{Uses median and IQR, robust to outliers.}
#' }
#'
#' @return An invisible list with elements:
#' \describe{
#'   \item{`train_scaled`}{Scaled training `data.frame`.}
#'   \item{`test_scaled`}{Scaled test `data.frame`.}
#'   \item{`train`}{The training `data.frame` exactly as received, i.e.
#'     **before** scaling. [cross_validate()] needs it so that the scaler can
#'     be re-fitted inside every fold (no future information leaks into a
#'     fold's scaling parameters).}
#'   \item{`test`}{The test `data.frame` exactly as received (unscaled).}
#'   \item{`params`}{Per-column scaling parameters (fitted on train only).}
#'   \item{`method`}{The scaling method used.}
#'   \item{`method_reason`}{Why the method was selected (auto mode only).}
#'   \item{`outlier_ratio`}{Named numeric vector of outlier ratios per column.}
#'   \item{`cols`}{Character vector of scaled column names.}
#'   \item{`exclude_cols`}{Columns that were explicitly left unscaled.}
#' }
#'
#' @examples
#' data(airquality)
#' clean <- airquality[complete.cases(airquality), ]
#' sp    <- split_data(clean, verbose = FALSE)
#' sc    <- scale_data(sp, exclude_cols = "Ozone")
#' sc$method
#' sc$method_reason
#'
#' @export
scale_data <- function(split_result,
                       method            = "auto",
                       cols              = NULL,
                       exclude_cols      = NULL,
                       outlier_threshold = 0.05,
                       verbose           = TRUE) {

  train <- split_result$train
  test  <- split_result$test

  .check_df(train, "split_result$train")
  .check_df(test,  "split_result$test")

  method <- match.arg(method, c("auto", "minmax", "zscore", "robust"))

  if (!is.numeric(outlier_threshold) || length(outlier_threshold) != 1L ||
      is.na(outlier_threshold) || outlier_threshold < 0 || outlier_threshold >= 1)
    rlang::abort("`outlier_threshold` must be a single number in [0, 1).")

  # -- Determine columns to scale --------------------------------------------
  all_num <- .numeric_cols(train)
  if (is.null(cols)) cols <- all_num
  cols <- setdiff(intersect(cols, all_num), exclude_cols)

  if (length(cols) == 0)
    rlang::abort("No numeric columns found to scale.")

  train_num <- train[, cols, drop = FALSE]

  # -- Auto-select method ----------------------------------------------------
  method_reason <- NULL
  outlier_ratio <- vapply(train_num, .outlier_ratio, numeric(1))

  if (method == "auto") {
    auto          <- .auto_select_method(train_num, outlier_threshold)
    method        <- auto$method
    method_reason <- auto$reason
  }

  # -- Fit scaler on TRAIN ---------------------------------------------------
  params <- .fit_scaler(train_num, method)

  # -- Warn about degenerate columns -----------------------------------------
  degenerate <- names(Filter(function(p) {
    switch(method,
           minmax = isTRUE(p$max - p$min == 0),
           zscore = isTRUE(p$sd == 0) || is.na(p$sd),
           robust = isTRUE(p$iqr == 0) || is.na(p$iqr))
  }, params))
  if (length(degenerate) > 0)
    warning(sprintf(
      "Zero spread on the training set for [%s] with method = \"%s\"; %s",
      paste(degenerate, collapse = ", "), method,
      if (method == "robust") "IQR = 0, falling back to SD (or centring only)."
      else "these columns are only centred."), call. = FALSE)

  # -- Apply to train and test -----------------------------------------------
  train_scaled <- train
  test_scaled  <- test

  train_scaled[, cols] <- .apply_scaler(train_num, params, method)
  test_scaled[, cols]  <- .apply_scaler(test[, cols, drop = FALSE], params, method)

  # -- Console output --------------------------------------------------------
  if (verbose) {
    cols_with_outlier  <- names(outlier_ratio[outlier_ratio > 0])

    .header(paste0("Feature Scaling  [", toupper(method), "]"))
    if (!is.null(method_reason))
      cat(sprintf("  Auto-selected : %s\n", method_reason))
    cat(sprintf("  Columns : %d  (%s)\n",
                length(cols),
                if (length(cols) <= 4) paste(cols, collapse = ", ")
                else paste(c(cols[1:3], "..."), collapse = ", ")))
    if (length(exclude_cols) > 0)
      cat(sprintf("  Not scaled : %s\n", paste(exclude_cols, collapse = ", ")))
    cat(sprintf("  Fitted on TRAIN only  |  Columns with outliers: %d / %d\n\n",
                length(cols_with_outlier), length(cols)))

    if (length(cols_with_outlier) > 0) {
      out_df <- data.frame(
        column      = names(outlier_ratio),
        outlier_pct = outlier_ratio * 100,
        stringsAsFactors = FALSE
      )
      out_df <- out_df[order(-out_df$outlier_pct), ]
      out_df <- out_df[out_df$outlier_pct > 0, , drop = FALSE]
      out_df$outlier_pct <- paste0(sprintf("%.2f", out_df$outlier_pct), "%")
      .subheader("Outlier ratio per column  (IQR)")
      print(out_df, row.names = FALSE)
      if (method == "robust") {
        cat(sprintf("\n  [OK] robust scaling applied (outliers in [%s])\n",
                    paste(cols_with_outlier, collapse = ", ")))
      } else {
        cat(sprintf("\n  [!] Outliers found in [%s] but method = \"%s\" was used\n      -> consider method = \"robust\" if they are not errors\n",
                    paste(cols_with_outlier, collapse = ", "), method))
      }
      cat("\n")
    } else {
      cat("  [OK] No outliers detected\n\n")
    }
  }

  invisible(list(
    train         = train,          # unscaled -- consumed by cross_validate()
    test          = test,
    train_scaled  = train_scaled,
    test_scaled   = test_scaled,
    params        = params,
    method        = method,
    method_reason = method_reason,
    outlier_ratio = outlier_ratio,
    cols          = cols,
    exclude_cols  = exclude_cols
  ))
}

# -- Internal: fit scaler parameters ------------------------------------------
# The first two elements of each parameter list are kept in the original order
# (min/max, mean/sd, median/iqr) because ts_export() and user code rely on it.
# `robust` additionally stores `sd` for the IQR == 0 fallback.
.fit_scaler <- function(df, method) {
  lapply(df, function(x) {
    switch(method,
           minmax = list(min    = min(x,              na.rm = TRUE),
                         max    = max(x,              na.rm = TRUE)),
           zscore = list(mean   = mean(x,             na.rm = TRUE),
                         sd     = stats::sd(x,        na.rm = TRUE)),
           robust = list(median = stats::median(x,    na.rm = TRUE),
                         iqr    = stats::IQR(x,       na.rm = TRUE),
                         sd     = stats::sd(x,        na.rm = TRUE)),
           stop("Unknown scaling method: ", method)
    )
  })
}

# -- Internal: apply pre-fitted scaler ----------------------------------------
.apply_scaler <- function(df, params, method) {
  for (col in names(df)) {
    s <- .scale_parts(params[[col]], method)
    df[[col]] <- (df[[col]] - s$center) / s$denom
  }
  df
}

#' Inverse-Transform Scaled Data
#'
#' Reverses the scaling applied by [scale_data()] to recover original units.
#'
#' @param scaled_data A `data.frame` of scaled values.
#' @param scale_result The list returned by [scale_data()].
#'
#' @return A `data.frame` with the scaled columns back in their original units.
#'
#' @examples
#' data(airquality)
#' clean <- airquality[complete.cases(airquality), ]
#' sp    <- split_data(clean, verbose = FALSE)
#' sc    <- scale_data(sp, verbose = FALSE)
#' original_train <- inverse_scale(sc$train_scaled, sc)
#'
#' @export
inverse_scale <- function(scaled_data, scale_result) {
  .check_df(scaled_data)

  params <- scale_result$params
  method <- scale_result$method
  cols   <- intersect(scale_result$cols, names(scaled_data))
  out    <- scaled_data

  for (col in cols) {
    s <- .scale_parts(params[[col]], method)
    out[[col]] <- out[[col]] * s$denom + s$center
  }
  out
}
