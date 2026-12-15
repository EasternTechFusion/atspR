# =============================================================================
# atspR/R/ts_preprocess.R
# Master orchestrator
# =============================================================================

#' Run the Full Preprocessing Pipeline
#'
#' Executes the pipeline steps in order:
#' \enumerate{
#'   \item [standardize_na()]  - convert custom missing indicators to NA
#'   \item [coerce_numeric()]  - auto-convert character cols to numeric
#'   \item [split_data()]      - temporal train/test split (before imputation)
#'   \item [missing_analysis()] - assess missing values on train only
#'   \item [handle_missing()]   - impute/drop train; forward-fill test from train tail
#'   \item [visualize_data()]   - scatter plots per variable vs index
#'   \item [scale_data()]       - feature scaling (fit on train only; the target
#'     column is not scaled)
#'   \item [cross_validate()]   - walk-forward CV on the training set (optional)
#' }
#' [combine_datetime()] and [fill_time_gaps()] are **not** called here; run
#' them beforehand and pass the result as `data`.
#'
#' The data are assumed to be a single, time-ordered series (one row per time
#' step). Panel data with several stations need to be processed per station.
#'
#' @param data A `data.frame` with rows ordered by time.
#' @param na_strings Character vector. Extra strings to treat as `NA`,
#'   e.g. `c("-", "Missing", "N/A")`. Built-in defaults already cover
#'   common patterns. Default `character(0)`.
#' @param na_numbers Numeric vector. Numeric sentinel values to treat as `NA`,
#'   e.g. `c(-999, 9999)`. Default `NULL`.
#' @param min_success_rate Numeric in (0, 1]. Minimum fraction of non-NA values
#'   that must parse as numbers for a character column to be converted to numeric.
#'   Default `0.8`.
#' @param train_ratio Numeric in (0, 1). Default `0.8`.
#' @param impute_method `"linear"` (default) or `"knn"`.
#' @param causal_impute Logical (default `TRUE`). Only for
#'   `impute_method = "linear"`. `TRUE` fills the training set with
#'   last-observation-carried-forward, i.e. with past values only (the same rule
#'   as for the test set), so that no future value leaks into the walk-forward
#'   validation. `FALSE` interpolates between the previous and the next
#'   observation (see [handle_missing()]). Leading NAs are back-filled with the
#'   first observed value in either case.
#' @param impute_tail_n Integer (default `10`). Only used when
#'   `impute_method = "linear"`. The last `impute_tail_n` rows of the (already
#'   imputed) training set are placed in front of the test set before it is
#'   forward-filled, so NA values at the start of the test set are filled from
#'   the end of the training set rather than left empty. Ignored for `"knn"`.
#' @param scale_method `"auto"` (default) auto-selects based on outlier detection,
#'   or one of `"minmax"`, `"zscore"`, `"robust"`.
#' @param target_col Character. Response column for cross-validation.
#'   If `NULL` (default), CV is skipped.
#' @param k_folds Integer. Number of CV folds. Default `5`.
#' @param model_fn Optional custom model function for CV.
#' @param model_type Character. Which built-in default CV model to use when
#'   `model_fn` is `NULL`: `"lm"` (default, plain linear regression), `"rf"`
#'   (Random Forest), or `"dt"` (Decision Tree). Passed straight through to
#'   [cross_validate()].
#' @param rf_ntree Integer. Number of trees when `model_type = "rf"`
#'   (default 500).
#' @param dt_cp Numeric. Complexity parameter when `model_type = "dt"`
#'   (default 0.01).
#' @param lags Integer vector (or `NULL`). Only used in CV's single-variable
#'   fallback case (`target_col` is the only predictor available). Adds
#'   lagged copies of the target as extra predictors -- e.g. `lags = 1`
#'   (default) adds `.lag1`, the previous row's value. Passed straight
#'   through to [cross_validate()]; see its docs for details. Set to `NULL`
#'   to disable and fall back to `.time_index` only.
#' @param verbose Logical (default `TRUE`).
#' @param plot Logical (default `TRUE`). If `TRUE` the diagnostic plots
#'   (boxplots and scatter plots) are printed to the active graphics device.
#'   Set `FALSE` for batch / non-interactive use: nothing is drawn, but the
#'   plot objects are still built and returned in `result$plots`.
#'
#' @return An invisible list with elements:
#' \describe{
#'   \item{`data_clean`}{Cleaned (unscaled) train and test sets stacked in
#'     time order.}
#'   \item{`train`}{Unscaled training set.}
#'   \item{`test`}{Unscaled test set.}
#'   \item{`train_idx`, `test_idx`}{Row positions (in `data` after steps 1-2)
#'     of the rows kept in `train` / `test`; rows removed by deletion are absent.}
#'   \item{`imputed_mask`}{Logical data.frame marking imputed cells of
#'     `train` (`NULL` when rows were deleted instead).}
#'   \item{`train_scaled`}{Scaled training set -- ready for modelling.}
#'   \item{`test_scaled`}{Scaled test set.}
#'   \item{`scale_params`}{Scaling parameters (fitted on train only).}
#'   \item{`scale_method`}{Scaling method used.}
#'   \item{`missing_report`}{Per-variable NA summary table.}
#'   \item{`imputation_report`}{String describing the action taken.}
#'   \item{`cv_summary`}{CV summary data.frame, or NULL if skipped.}
#'   \item{`cv_folds`}{Per-fold CV results, or NULL if skipped.}
#'   \item{`cv_model_type`}{Which CV model was used (`"custom"` if `model_fn`
#'     was supplied), or NULL if CV was skipped.}
#'   \item{`plots`}{Named list: boxplot, scatter.}
#'   \item{`before_after`}{Before/after imputation sample, or NULL.}
#' }
#'
#' @examples
#' data(airquality)
#'
#' # Basic usage
#' result <- ts_preprocess(
#'   data         = airquality,
#'   train_ratio  = 0.8,
#'   scale_method = "minmax"
#' )
#' head(result$train_scaled)
#'
#' # With custom NA indicators
#' result <- ts_preprocess(
#'   data       = airquality,
#'   na_strings = c("-", "Missing"),
#'   na_numbers = c(-999),
#'   scale_method = "minmax"
#' )
#'
#' @export
ts_preprocess <- function(data,
                          na_strings    = character(0),
                          na_numbers    = NULL,
                          min_success_rate = 0.8,
                          train_ratio   = 0.8,
                          impute_method = "linear",
                          impute_tail_n = 10L,
                          causal_impute = TRUE,
                          scale_method  = "auto",
                          target_col    = NULL,
                          k_folds       = 5L,
                          model_fn      = NULL,
                          model_type    = c("lm", "rf", "dt"),
                          rf_ntree      = 500L,
                          dt_cp         = 0.01,
                          lags          = 1L,
                          verbose       = TRUE,
                          plot          = TRUE) {

  .check_df(data)

  model_type <- match.arg(model_type)

  if (verbose) {
    .header("atspR  |  Automated Time Series Preprocessing")
    cat(sprintf("  Input : %d rows, %d cols  |  Train/Test: %.0f%%/%.0f%%  |  Impute: %s  |  Scale: %s\n",
                nrow(data), ncol(data),
                train_ratio * 100, (1 - train_ratio) * 100,
                impute_method, scale_method))
    cat(sprintf("  CV    : target = %s,  k = %d,  model = %s\n",
                if (!is.null(target_col)) target_col else "none (skipped)", k_folds,
                if (is.null(model_fn)) toupper(model_type) else "custom"))
    cat(strrep("-", 60), "\n", sep = "")
  }

  # Step 1: Standardise missing indicators
  data <- standardize_na(data,
                         na_strings = na_strings,
                         na_numbers = na_numbers,
                         verbose    = FALSE)

  # Step 2: Coerce character columns to numeric
  data <- coerce_numeric(data,
                         min_success_rate = min_success_rate,
                         verbose          = FALSE)

  # Step 3: Split FIRST -- before any imputation to prevent leakage
  sp_raw <- split_data(data, train_ratio = train_ratio, verbose = FALSE)

  # Step 4: Missing analysis on TRAIN only
  ana <- missing_analysis(sp_raw$train, plot = plot, verbose = FALSE)

  # Step 5: Impute / drop TRAIN only
  clean_train <- handle_missing(ana, method = impute_method,
                                causal = causal_impute,
                                target_col = target_col, verbose = FALSE)

  # Step 6: Impute TEST without leakage:
  #         linear -> forward-fill anchored on the train tail
  #         knn    -> VIM::kNN (same as train) with train rows as only donors
  #         Drop rows when action was "drop" (mirror train decision on test)
  if (clean_train$action == "drop") {
    test_clean <- sp_raw$test[stats::complete.cases(sp_raw$test), ]
  } else {
    test_clean <- .impute_test_with_train_tail(
      test   = sp_raw$test,
      train  = clean_train$data_clean,
      method = impute_method,
      tail_n = impute_tail_n,
      knn_exclude = target_col
    )
  }

  # Row positions that survived (rows are only removed in the "drop" branch)
  if (clean_train$action == "drop") {
    keep_train <- stats::complete.cases(sp_raw$train)
    keep_test  <- stats::complete.cases(sp_raw$test)
  } else {
    keep_train <- rep(TRUE, nrow(sp_raw$train))
    keep_test  <- rep(TRUE, nrow(sp_raw$test))
  }

  # Reassemble a split-result-like object for downstream steps
  sp <- list(
    train     = clean_train$data_clean,
    test      = test_clean,
    train_idx = sp_raw$train_idx[keep_train],
    test_idx  = sp_raw$test_idx[keep_test],
    ratio     = sp_raw$ratio
  )

  # Step 7: Visualise (on cleaned train)
  viz <- visualize_data(clean_train, raw_data = sp_raw$train, verbose = FALSE,
                         plot = plot)

  # Step 8: Scale -- fit on train only, apply to test. The target is left in
  #         original units so that CV errors are interpretable.
  sc <- scale_data(sp, method = scale_method, exclude_cols = target_col,
                   verbose = FALSE)

  # -- Print unified pipeline summary ----------------------------------------
  if (verbose) {
    miss_cols  <- sum(ana$summary$n_missing > 0)
    n_train    <- nrow(sp_raw$train)
    n_train_clean <- nrow(clean_train$data_clean)
    n_test     <- nrow(test_clean)

    miss_reason <- .should_impute(sp_raw$train, ana$overall_pct)$reason
    miss_action <- if (clean_train$action == "drop") "DROP" else paste0("IMPUTE (", toupper(clean_train$method), ")")

    cat(sprintf("  [1/8] Standardise NA indicators  -- done\n\n"))

    cat(sprintf("  [2/8] Coerce character cols to numeric  -- done\n\n"))

    cat(sprintf("  [3/8] Train / Test Split  (before imputation)\n"))
    cat(sprintf("        Train: %d rows (%.0f%%)  |  Test: %d rows (%.0f%%)\n\n",
                nrow(sp_raw$train), sp_raw$ratio["train"] * 100,
                nrow(sp_raw$test),  sp_raw$ratio["test"]  * 100))

    cat(sprintf("  [4/8] Missing Value Analysis  (train only)\n"))
    cat(sprintf("        %.2f%%  |  %d / %d cols  |  %s  -- %s\n\n",
                ana$overall_pct * 100, miss_cols,
                ncol(sp_raw$train) - length(.time_cols(sp_raw$train)),
                miss_action, miss_reason))

    cat(sprintf("  [5/8] Handle Missing Values  (train)\n"))
    if (clean_train$action == "drop") {
      cat(sprintf("        %d -> %d rows  (-%d dropped)\n\n",
                  n_train, n_train_clean, n_train - n_train_clean))
    } else {
      cat(sprintf("        %d cells imputed", clean_train$n_imputed))
      imp_cols <- colSums(as.matrix(clean_train$imputed_mask))
      imp_cols <- sort(imp_cols[imp_cols > 0], decreasing = TRUE)
      if (length(imp_cols) > 0)
        cat(sprintf("  [%s]",
                    paste(sprintf("%s:%d", names(imp_cols), imp_cols), collapse = "  ")))
      cat("\n\n")
    }

    n_test_na_before <- sum(is.na(sp_raw$test))
    n_test_na_after  <- sum(is.na(test_clean))
    if (clean_train$action == "drop") {
      cat(sprintf("  [6/8] Handle Missing Values  (test -- rows with NA dropped)\n"))
      cat(sprintf("        %d -> %d rows  (-%d dropped)\n\n",
                  nrow(sp_raw$test), n_test, nrow(sp_raw$test) - n_test))
    } else if (clean_train$method == "knn") {
      cat(sprintf("  [6/8] Handle Missing Values  (test -- KNN, donors from train only)\n"))
      cat(sprintf("        %d NA cells filled\n\n",
                  n_test_na_before - n_test_na_after))
    } else {
      cat(sprintf("  [6/8] Handle Missing Values  (test -- forward-fill from train tail)\n"))
      cat(sprintf("        %d NA cells filled  |  tail_n = %d rows used\n\n",
                  n_test_na_before - n_test_na_after, impute_tail_n))
    }

    cat(sprintf("  [7/8] Visualise\n"))
    cat(sprintf("        %d scatter page(s) generated\n\n", length(viz$scatter_plots)))

    cat(sprintf("  [8/8] Feature Scaling  [%s]\n", toupper(sc$method)))
    if (!is.null(sc$method_reason))
      cat(sprintf("        Auto-selected : %s\n", sc$method_reason))
    n_scaled   <- length(sc$cols)
    out_cols   <- sc$outlier_ratio[sc$outlier_ratio > 0]
    out_sorted <- sort(out_cols, decreasing = TRUE)
    cat(sprintf("        Columns scaled : %d  (%s)\n",
                n_scaled,
                if (n_scaled <= 4) paste(sc$cols, collapse = ", ")
                else paste(c(sc$cols[1:3], "..."), collapse = ", ")))
    if (length(out_sorted) > 0) {
      cat(sprintf("        Outliers       : %s\n",
                  paste(sprintf("%s(%.1f%%)", names(out_sorted), out_sorted * 100),
                        collapse = "  ")))
      if (toupper(sc$method) == "ROBUST") {
        cat(sprintf("        [OK] Outlier(s) detected -> robust scaling applied\n"))
      } else {
        cat(sprintf("        [!]  Outlier(s) detected but method = \"%s\" was forced\n",
                    sc$method))
        cat(sprintf("             -> set scale_method = \"auto\" or \"robust\" to handle correctly\n"))
      }
    } else {
      cat("        [OK] No outliers detected\n")
    }
    cat("\n")
    cat(strrep("-", 60), "\n", sep = "")
  }

  # Step 9: Cross-validate (optional)
  cv_summary    <- NULL
  cv_folds      <- NULL
  cv_model_type <- NULL

  if (!is.null(target_col)) {
    cv            <- cross_validate(sc,
                                    target_col = target_col,
                                    model_fn   = model_fn,
                                    model_type = model_type,
                                    rf_ntree   = rf_ntree,
                                    dt_cp      = dt_cp,
                                    lags       = lags,
                                    k          = k_folds,
                                    imputed_mask = if (clean_train$action == "impute")
                                      clean_train$imputed_mask else NULL,
                                    verbose    = verbose)
    cv_summary    <- cv$summary
    cv_folds      <- cv$fold_results
    cv_model_type <- cv$model_type
  }

  invisible(list(
    data_clean        = rbind(sp$train, sp$test),
    train             = sp$train,
    test              = sp$test,
    train_idx         = sp$train_idx,
    test_idx          = sp$test_idx,
    imputed_mask      = if (clean_train$action == "impute") clean_train$imputed_mask else NULL,
    train_scaled      = sc$train_scaled,
    test_scaled       = sc$test_scaled,
    scale_params      = sc$params,
    scale_method      = sc$method,
    missing_report    = ana$summary,
    imputation_report = clean_train$report,
    cv_summary        = cv_summary,
    cv_folds          = cv_folds,
    cv_model_type     = cv_model_type,
    plots = list(
      boxplot = ana$plot,
      scatter = viz$scatter_plots
    ),
    before_after = viz$before_after
  ))
}
