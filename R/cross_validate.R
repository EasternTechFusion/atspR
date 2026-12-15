# =============================================================================
# atspR/R/cross_validate.R
# Step 6 - K-fold cross-validation on the training set
# =============================================================================

#' K-Fold Cross-Validation on the Training Set
#'
#' Performs walk-forward (time-ordered) k-fold cross-validation using a
#' user-supplied model function. Each validation fold is always preceded
#' only by past data, so no future information leaks into training.
#'
#' **What this validation measures.** The built-in models are evaluated as
#' *one-step-ahead* predictors: lag features of a validation row use the real
#' previous observations, and there is no gap between the training window and
#' the validation fold. Errors therefore describe one-step-ahead accuracy and
#' are optimistic for longer forecast horizons.
#'
#' **Units.** The target column is never rescaled inside the folds, so RMSE and
#' MAE are in the original units of the target and comparable across folds.
#' Features listed in `scale_result$cols` are re-scaled per fold using that
#' fold's training part only.
#'
#' Besides the model metrics, every fold reports `RMSE_naive` and `MAE_naive`
#' of the persistence baseline (predict "same as the previous observation").
#' A model that does not beat this baseline adds no information.
#'
#' A seed training set of size `min_train_size` is reserved from the start of
#' the data before folding, guaranteeing every fold (including fold 1) has
#' enough data to train on.
#'
#' @param scale_result The list returned by [scale_data()]. Its **unscaled**
#'   `train` element is what gets split into folds, and its `method` and
#'   `cols` tell the function how to re-fit the scaler on each fold's training
#'   part only (the already-scaled `train_scaled` is deliberately *not* used,
#'   otherwise the data would be scaled twice and every fold's scaling
#'   parameters would already contain information from later folds).
#'   Alternatively, supply a plain `data.frame` to `train`.
#' @param train A `data.frame`.  Used only when `scale_result` is `NULL`.
#' @param target_col Character.  Name of the response column.
#' @param model_fn Function with signature `function(train_fold, val_fold)`.
#'   Must return a named numeric vector / list that includes at least one
#'   performance metric (e.g. `c(RMSE = ..., MAE = ..., R2 = ...)`).
#'   When `NULL` (the default), a built-in model is used instead, chosen via
#'   `model_type`. Supplying `model_fn` overrides `model_type` entirely.
#' @param model_type Character. Which built-in default model to use when
#'   `model_fn` is `NULL`. One of:
#'   \describe{
#'     \item{`"lm"`}{(default) Plain linear regression via `stats::lm()`:
#'       numeric predictors enter additively (no smoothing), non-numeric
#'       predictors are coerced to `factor()`. A simple, fast baseline.}
#'     \item{`"rf"`}{Random Forest via `randomForest::randomForest()`.
#'       `ntree` is controlled by `rf_ntree` (default 500).}
#'     \item{`"dt"`}{Decision Tree via `rpart::rpart()`. Tree complexity is
#'       controlled by `dt_cp` (default 0.01).}
#'   }
#'   All three built-ins share the same predictor handling: date/POSIXct/
#'   difftime columns are coerced to numeric, and a `.time_index` fallback
#'   predictor is used if `target_col` is the only column present. The plain
#'   `"lm"` default may under-fit a clearly non-linear series; in that case
#'   try `"rf"` or `"dt"`, or supply your own `model_fn`.
#' @param rf_ntree Integer. Number of trees for `model_type = "rf"`
#'   (default 500). Ignored otherwise.
#' @param dt_cp Numeric. Complexity parameter for `model_type = "dt"`
#'   (default 0.01). Ignored otherwise.
#' @param lags Integer vector (or `NULL`). Only used in the univariate
#'   fallback case -- when `target_col` is the only column present, or every
#'   other column is a date/time stamp (e.g. a `WaterLevel` column plus its
#'   `DateTime`). Adds lagged copies of the target as extra predictors --
#'   e.g. `lags = 1` adds `.lag1` (the previous row's value); `lags = c(1,
#'   2, 3)` adds `.lag1`, `.lag2`, `.lag3`. Lags are computed across the
#'   seed + prior-fold data and the current validation fold together (a
#'   single continuous time series), so validation rows always get real
#'   historical values, never ones leaking from later in time. Rows in the
#'   training fold whose lag would reach before the start of the series are
#'   dropped (only affects the earliest `max(lags)` rows of the very first
#'   fold). Default `1L`; set to `NULL` to disable.
#' @param k Integer.  Number of folds (default 5).
#' @param min_train_size Numeric in (0, 1).  Fraction of rows reserved as seed
#'   training data before folding begins.  Default `0.2` (20 %).
#'   This ensures fold 1 always has training data available.
#' @param cor_threshold Numeric in (0, 1] (default `0.95`). Before fitting any
#'   built-in model, predictors that duplicate information already in the set
#'   are dropped (per fold, keeping the earlier-listed column of each
#'   redundant pair): (1) any two columns whose values are a 1-to-1 relabeling
#'   of each other (e.g. `StationID` alongside `Station`) are always treated
#'   as redundant, regardless of type; (2) two numeric columns whose absolute
#'   Pearson correlation is at or above `cor_threshold` are also treated as
#'   redundant.
#' @param imputed_mask Optional `data.frame` of logical flags with one row per
#'   training row (e.g. `imputed_mask` from [handle_missing()]). Validation rows
#'   whose **target** value was imputed are left out of the metrics of the
#'   built-in models (an interpolated value is smooth and easy to predict and
#'   would flatter the error). A custom `model_fn` receives all rows and has to
#'   do its own filtering.
#' @param verbose Logical (default `TRUE`).
#'
#' @return An invisible list with elements:
#' \describe{
#'   \item{`fold_results`}{A `data.frame` with one row per fold.}
#'   \item{`summary`}{A `data.frame` with mean and SD of each metric.}
#'   \item{`k`}{Number of folds requested.}
#'   \item{`k_evaluated`}{Number of folds actually evaluated.}
#'   \item{`min_train_size`}{Seed fraction used.}
#'   \item{`target_col`}{Response column name.}
#'   \item{`model_type`}{Which built-in model was used (`"custom"` if
#'     `model_fn` was supplied).}
#' }
#'
#' @examples
#' data(airquality)
#' clean <- airquality[complete.cases(airquality), ]
#' sp    <- split_data(clean, verbose = FALSE)
#' sc    <- scale_data(sp, verbose = FALSE)
#' cv    <- cross_validate(sc, target_col = "Ozone", k = 5)
#' cv$summary
#'
#' @export
cross_validate <- function(scale_result   = NULL,
                           train          = NULL,
                           target_col,
                           model_fn       = NULL,
                           model_type     = c("lm", "rf", "dt"),
                           rf_ntree       = 500L,
                           dt_cp          = 0.01,
                           lags           = 1L,
                           k              = 5L,
                           min_train_size = 0.2,
                           cor_threshold  = 0.95,
                           imputed_mask   = NULL,
                           verbose        = TRUE) {

  # -- Force k to integer ----------------------------------------------------
  k <- as.integer(k)

  # -- Validate lags -----------------------------------------------------------
  if (!is.null(lags)) {
    lags <- as.integer(lags)
    if (any(lags <= 0L) || anyNA(lags))
      rlang::abort("`lags` must be a positive integer vector, or `NULL` to disable.")
  }

  # -- Resolve model_type ------------------------------------------------------
  model_type <- match.arg(model_type)

  # -- Validate min_train_size -----------------------------------------------
  if (!is.numeric(min_train_size) || min_train_size <= 0 || min_train_size >= 1)
    rlang::abort("`min_train_size` must be a number strictly between 0 and 1.")

  # -- Validate cor_threshold --------------------------------------------------
  if (!is.numeric(cor_threshold) || cor_threshold <= 0 || cor_threshold > 1)
    rlang::abort("`cor_threshold` must be a number strictly between 0 and 1.")

  # -- Resolve training data -------------------------------------------------
  if (!is.null(scale_result)) {
    # Exact-name access ([[ ]]) on purpose: `$` partial-matches list names, and
    # `scale_result$train` would silently return `train_scaled`.
    train_data <- scale_result[["train"]]   # unscaled -- scaler re-fitted per fold
    if (is.null(train_data))
      rlang::abort(paste0(
        "`scale_result` has no unscaled `train` element. ",
        "Pass the list returned by scale_data() (atspR >= this version), ",
        "or supply an unscaled data.frame via `train`."))
    scale_method <- scale_result[["method"]]
    scale_cols   <- scale_result[["cols"]]
  } else if (!is.null(train)) {
    train_data   <- train
    scale_method <- NULL
    scale_cols   <- NULL
  } else {
    rlang::abort("Supply either `scale_result` or `train`.")
  }

  .check_df(train_data)

  if (!target_col %in% names(train_data))
    rlang::abort(sprintf("`target_col` '%s' not found in training data.", target_col))

  if (k < 2L || k > nrow(train_data))
    rlang::abort(sprintf("`k` must be between 2 and nrow(train) = %d.", nrow(train_data)))

  # -- Rows whose target was imputed (excluded from built-in metrics) ---------
  target_imputed <- rep(FALSE, nrow(train_data))
  if (!is.null(imputed_mask)) {
    if (is.data.frame(imputed_mask) && nrow(imputed_mask) == nrow(train_data)) {
      if (target_col %in% names(imputed_mask)) {
        target_imputed <- as.logical(imputed_mask[[target_col]])
        target_imputed[is.na(target_imputed)] <- FALSE
      }
    } else {
      warning("`imputed_mask` ignored: it must be a data.frame with one row per training row.",
              call. = FALSE)
    }
  }
  fold_mask <- NULL   # filled below once the seed size is known

  # -- Split seed train vs fold region ------------------------------------
  n         <- nrow(train_data)
  seed_n    <- max(1L, floor(n * min_train_size))
  seed_data <- train_data[seq_len(seed_n), , drop = FALSE]
  fold_data <- train_data[seq(seed_n + 1L, n), , drop = FALSE]
  n_fold    <- nrow(fold_data)

  if (n_fold < k)
    rlang::abort(sprintf(
      "After reserving seed train (%d rows), only %d rows remain for %d folds.\n  Reduce `k` or decrease `min_train_size`.",
      seed_n, n_fold, k
    ))

  fold_id   <- cut(seq_len(n_fold), breaks = k, labels = FALSE)
  fold_mask <- target_imputed[seq(seed_n + 1L, n)]

  # Backtick-quote names so columns such as `Temp (C)` or `Water Level` work
  # inside formulas.
  .q <- function(x) paste0("`", x, "`")

  # Rows of the current validation fold excluded from the metrics.
  cur_val_exclude <- logical(0)

  # -- Track whether model is default ---------------------------------------
  is_default_model <- is.null(model_fn)

  # -- Shared predictor prep (used by all built-in default models) -----------
  # - Falls back to a row-order .time_index predictor (plus lag features, if
  #   `lags` is set) if target_col is the only column present.
  # - Date/POSIXct/difftime columns are NOT is.numeric() == TRUE in base R,
  #   even though they're stored as numbers. Left unhandled, they'd get
  #   coerced to factor() and blow up with "new levels" errors the moment a
  #   validation fold contains a timestamp unseen in training (which is
  #   guaranteed for walk-forward CV on a date/time column). Coerce them to
  #   plain numeric here instead.
  # - Character columns are coerced to factor() so lm/rf/dt all handle them
  #   consistently; factor levels in val_fold are aligned to train_fold's
  #   levels so unseen categories become NA rather than erroring downstream.
  .prep_predictors <- function(train_fold, val_fold) {

    predictors <- setdiff(names(train_fold), target_col)
    time_like  <- c("Date", "POSIXct", "POSIXt", "difftime")

    # A series is "effectively univariate" when nothing except a date/time
    # stamp (or nothing at all) is available to predict from -- e.g. a
    # WaterLevel column plus its DateTime timestamp. This is the case lag
    # features are meant for; a plain timestamp carries no more information
    # than a row index, so its presence shouldn't block lags.
    non_time_predictors <- Filter(function(p) !inherits(train_fold[[p]], time_like), predictors)
    is_univariate        <- length(non_time_predictors) == 0

    if (length(predictors) == 0) {
      train_fold$.time_index <- seq_len(nrow(train_fold))
      val_fold$.time_index   <- nrow(train_fold) + seq_len(nrow(val_fold))
      predictors <- ".time_index"
    }

    # -- Lag features (univariate case only) -----------------------------------
    # train_fold and val_fold are two contiguous slices of the same time-
    # ordered series (val_fold starts exactly where train_fold ends), so we
    # can safely stitch the target column back together, compute lags on
    # the combined vector, then split the lag columns back out. Because
    # every lag looks strictly backwards, val_fold's lag values are always
    # real past observations -- never information from later in time.
    if (is_univariate && !is.null(lags) && length(lags) > 0) {
      n_train     <- nrow(train_fold)
      n_val       <- nrow(val_fold)
      full_target <- c(train_fold[[target_col]], val_fold[[target_col]])

      for (lag in lags) {
        lag_name <- paste0(".lag", lag)
        lag_vals <- c(rep(NA_real_, lag), utils::head(full_target, -lag))
        train_fold[[lag_name]] <- lag_vals[seq_len(n_train)]
        val_fold[[lag_name]]   <- lag_vals[n_train + seq_len(n_val)]
        predictors <- c(predictors, lag_name)
      }

      # Drop training rows whose lag reaches before the start of the series
      # (only the earliest max(lags) rows of the very first fold's seed
      # data). val_fold is never dropped: its lags are always filled from
      # train_fold's tail, which always exists.
      lag_cols   <- paste0(".lag", lags)
      keep_rows  <- stats::complete.cases(train_fold[, lag_cols, drop = FALSE])
      train_fold <- train_fold[keep_rows, , drop = FALSE]
    }

    for (p in predictors) {
      if (inherits(train_fold[[p]], time_like)) {
        train_fold[[p]] <- as.numeric(train_fold[[p]])
        val_fold[[p]]   <- as.numeric(val_fold[[p]])
      } else if (is.character(train_fold[[p]]) || is.factor(train_fold[[p]]) || is.logical(train_fold[[p]])) {
        train_fold[[p]] <- factor(train_fold[[p]])
        val_fold[[p]]   <- factor(as.character(val_fold[[p]]), levels = levels(train_fold[[p]]))
      }
    }

    # -- Drop qualitative predictors that are constant in this fold ------------
    # lm() errors out ("contrasts can be applied only to factors with 2
    # or more levels") whenever a factor column happens to take only one
    # value across train_fold -- common in walk-forward CV when e.g. a
    # Station/Region column is still constant in the early, smaller training
    # windows. Such a predictor carries no information in this fold anyway
    # (zero variance), so it's dropped from `predictors` here instead of
    # letting the whole fold fail.
    predictors <- Filter(function(p) {
      col <- train_fold[[p]]
      !is.factor(col) || nlevels(droplevels(col)) >= 2
    }, predictors)

    # -- Drop redundant / multicollinear predictors -----------------------------
    # Two columns are treated as redundant, and the later-listed one dropped,
    # keeping the earlier of each pair:
    #  (1) 1-to-1 relabeling -- one column's values are fully determined by
    #      the other's (e.g. `StationID` is just `Station` under a different
    #      label). Checked regardless of type by comparing how many unique
    #      (a, b) pairs occur against how many unique values each column has
    #      alone: if every distinct value of a lines up with exactly one
    #      value of b (and vice versa), they carry the same information.
    #  (2) numeric-numeric correlation -- if both columns are numeric and
    #      |cor()| >= cor_threshold, they're treated as redundant too.
    # Recomputed per fold (rather than once up front) since train_fold grows
    # across folds and a pair's correlation can shift slightly.
    if (length(predictors) >= 2) {
      dropped <- character(0)
      for (i in seq_along(predictors)) {
        a <- predictors[i]
        if (a %in% dropped) next
        col_a <- train_fold[[a]]

        for (j in seq_along(predictors)) {
          if (j <= i) next
          b <- predictors[j]
          if (b %in% dropped) next
          col_b <- train_fold[[b]]

          redundant <- FALSE

          if (is.numeric(col_a) && is.numeric(col_b) &&
              stats::sd(col_a, na.rm = TRUE) > 0 && stats::sd(col_b, na.rm = TRUE) > 0) {
            r <- suppressWarnings(stats::cor(col_a, col_b, use = "complete.obs"))
            redundant <- !is.na(r) && abs(r) >= cor_threshold
          }

          if (!redundant) {
            pair_key <- paste(as.character(col_a), as.character(col_b), sep = "\u0001")
            n_a      <- length(unique(col_a))
            n_b      <- length(unique(col_b))
            n_pairs  <- length(unique(pair_key))
            redundant <- n_a > 1 && n_b > 1 && n_pairs == n_a && n_pairs == n_b
          }

          if (redundant) dropped <- c(dropped, b)
        }
      }
      predictors <- setdiff(predictors, dropped)
    }

    list(train_fold = train_fold, val_fold = val_fold, predictors = predictors)
  }

  # -- Shared metric computation ---------------------------------------------
  .fold_metrics <- function(preds, actuals) {
    if (length(cur_val_exclude) == length(actuals) && any(cur_val_exclude)) {
      preds   <- preds[!cur_val_exclude]
      actuals <- actuals[!cur_val_exclude]
    }
    if (length(actuals) == 0)
      return(c(RMSE = NA_real_, MAE = NA_real_, R2 = NA_real_))
    resid  <- actuals - preds
    ss_res <- sum(resid^2, na.rm = TRUE)
    ss_tot <- sum((actuals - mean(actuals, na.rm = TRUE))^2, na.rm = TRUE)
    c(RMSE = sqrt(mean(resid^2, na.rm = TRUE)),
      MAE  = mean(abs(resid),   na.rm = TRUE),
      R2   = if (ss_tot == 0) NA_real_ else 1 - ss_res / ss_tot)
  }

  # -- Quantitative vs. qualitative predictor test ----------------------------
  # After .prep_predictors(), every predictor is either plain numeric
  # (quantitative) or factor/character/logical (qualitative). Checked
  # explicitly here -- rather than just "!is.numeric()" -- so a stray type
  # (e.g. complex, Date that slipped through) isn't silently treated as
  # qualitative. Used by "lm" to decide whether a predictor gets a linear
  # term (quantitative) or is wrapped in factor() (qualitative, one
  # coefficient per level).
  .is_qualitative <- function(x) is.factor(x) || is.character(x) || is.logical(x)

  # -- Default models: lm / rf / dt -------------------------------------------
  # "lm" (the default) fits the predictor set with plain stats::lm() -- a
  # simple, fast linear baseline. "rf" and "dt" use the same predictor prep
  # but fit randomForest::randomForest() / rpart::rpart() instead.
  if (is_default_model) {

    if (model_type == "rf") {

      if (!requireNamespace("randomForest", quietly = TRUE))
        rlang::abort("Package 'randomForest' is required for `model_type = \"rf\"`. Install it with install.packages('randomForest').")

      model_fn <- function(train_fold, val_fold) {
        p    <- .prep_predictors(train_fold, val_fold)
        train_fold <- p$train_fold; val_fold <- p$val_fold; predictors <- p$predictors

        fmla <- stats::as.formula(paste(.q(target_col), "~", paste(.q(predictors), collapse = " + ")))

        tryCatch({
          fit   <- randomForest::randomForest(fmla, data = train_fold, ntree = rf_ntree)
          preds <- as.numeric(stats::predict(fit, newdata = val_fold))
          .fold_metrics(preds, val_fold[[target_col]])
        }, error = function(e) {
          if (verbose)
            cat(sprintf("  [Fold failed] %s | formula: %s\n", conditionMessage(e), paste(deparse(fmla), collapse = " ")))
          warning("Fold failed: ", conditionMessage(e))
          c(RMSE = NA_real_, MAE = NA_real_, R2 = NA_real_)
        })
      }

    } else if (model_type == "dt") {

      if (!requireNamespace("rpart", quietly = TRUE))
        rlang::abort("Package 'rpart' is required for `model_type = \"dt\"`. Install it with install.packages('rpart').")

      model_fn <- function(train_fold, val_fold) {
        p    <- .prep_predictors(train_fold, val_fold)
        train_fold <- p$train_fold; val_fold <- p$val_fold; predictors <- p$predictors

        fmla <- stats::as.formula(paste(.q(target_col), "~", paste(.q(predictors), collapse = " + ")))

        tryCatch({
          fit   <- rpart::rpart(fmla, data = train_fold, method = "anova", control = rpart::rpart.control(cp = dt_cp))
          preds <- as.numeric(stats::predict(fit, newdata = val_fold))
          .fold_metrics(preds, val_fold[[target_col]])
        }, error = function(e) {
          if (verbose)
            cat(sprintf("  [Fold failed] %s | formula: %s\n", conditionMessage(e), paste(deparse(fmla), collapse = " ")))
          warning("Fold failed: ", conditionMessage(e))
          c(RMSE = NA_real_, MAE = NA_real_, R2 = NA_real_)
        })
      }

    } else if (model_type == "lm") {

      model_fn <- function(train_fold, val_fold) {
        p    <- .prep_predictors(train_fold, val_fold)
        train_fold <- p$train_fold; val_fold <- p$val_fold; predictors <- p$predictors

        # Plain additive terms: numeric predictors used as-is, non-numeric
        # wrapped in factor() -- same predictor handling as rf/dt, just
        # without a tree, so this is the simplest possible baseline to
        # compare the others against.
        terms <- vapply(predictors, function(v) {
          col <- train_fold[[v]]
          if (.is_qualitative(col)) sprintf("factor(%s)", .q(v)) else .q(v)
        }, character(1))

        fmla <- stats::as.formula(paste(.q(target_col), "~", paste(terms, collapse = " + ")))

        tryCatch({
          fit   <- stats::lm(fmla, data = train_fold)
          preds <- as.numeric(stats::predict(fit, newdata = val_fold))
          .fold_metrics(preds, val_fold[[target_col]])
        }, error = function(e) {
          if (verbose)
            cat(sprintf("  [Fold failed] %s | formula: %s\n", conditionMessage(e), paste(deparse(fmla), collapse = " ")))
          warning("Fold failed: ", conditionMessage(e))
          c(RMSE = NA_real_, MAE = NA_real_, R2 = NA_real_)
        })
      }
    }
  }

  if (verbose) {
    .header(paste0("Walk-Forward Cross-Validation  (k = ", k, ")"))
    cat(sprintf("  Target : %s  |  Model: %s  |  Seed: %d rows (%.0f%%)  |  Folds: %d (~%d rows each)\n\n",
                target_col, if (is_default_model) toupper(model_type) else "custom",
                seed_n, min_train_size * 100, k, floor(n_fold / k)))
    .subheader("Results per fold")
    cat("  RMSE / MAE = error (lower is better)  |  R2 = fit (closer to 1.0 is better)\n\n")
    cat(sprintf("  %-6s  %-10s  %-8s  %-8s  %-8s  %-8s\n",
                "Fold", "n_train", "n_val", "RMSE", "MAE", "R2"))
    cat(sprintf("  %s\n", strrep("-", 56)))
  }

  fold_results <- vector("list", k)

  for (i in seq_len(k)) {

    # -- Walk-forward: seed + all prior folds ----------------------------
    prior_fold_idx <- which(fold_id < i)
    val_idx        <- which(fold_id == i)

    if (length(prior_fold_idx) > 0) {
      prior_rows <- fold_data[prior_fold_idx, , drop = FALSE]
      fold_train <- rbind(seed_data, prior_rows)
    } else {
      fold_train <- seed_data   # fold 1: train = seed only
    }

    fold_val <- fold_data[val_idx, , drop = FALSE]

    cur_val_exclude <- fold_mask[val_idx]

    # -- Persistence baseline (previous observation), original units ----------
    actual_v  <- fold_val[[target_col]]
    naive_m   <- c(RMSE_naive = NA_real_, MAE_naive = NA_real_)
    if (is.numeric(actual_v) && is.numeric(fold_train[[target_col]])) {
      naive_pred <- c(utils::tail(fold_train[[target_col]], 1),
                      utils::head(actual_v, -1))
      nres       <- (actual_v - naive_pred)[!cur_val_exclude]
      if (length(nres) > 0 && any(!is.na(nres)))
        naive_m <- c(RMSE_naive = sqrt(mean(nres^2, na.rm = TRUE)),
                     MAE_naive  = mean(abs(nres),   na.rm = TRUE))
    }

    # -- Re-fit scaler on fold_train, apply to fold_val --------------------
    # The target is never rescaled, so error metrics stay in original units.
    if (!is.null(scale_method) && !is.null(scale_cols)) {
      num_cols <- setdiff(intersect(scale_cols, names(fold_train)), target_col)
      if (length(num_cols) > 0) {
        fold_params    <- .fit_scaler(fold_train[, num_cols, drop = FALSE], scale_method)
        fold_train[, num_cols] <- .apply_scaler(fold_train[, num_cols, drop = FALSE],
                                                fold_params, scale_method)
        fold_val[, num_cols]   <- .apply_scaler(fold_val[, num_cols, drop = FALSE],
                                                fold_params, scale_method)
      }
    }

    metrics <- tryCatch(
      as.list(model_fn(fold_train, fold_val)),
      error = function(e) {
        warning(sprintf("Fold %d failed: %s", i, conditionMessage(e)))
        list(RMSE = NA_real_, MAE = NA_real_, R2 = NA_real_)
      }
    )

    fold_results[[i]] <- c(fold    = i,
                           n_train = nrow(fold_train),
                           n_val   = length(val_idx),
                           metrics,
                           as.list(naive_m))

    if (verbose) {
      m <- as.list(metrics)
      cat(sprintf("  %-6d  %-10d  %-8d  %-8s  %-8s  %-8s\n",
                  i,
                  nrow(fold_train),
                  length(val_idx),
                  if (!is.null(m$RMSE) && !is.na(m$RMSE)) sprintf("%.4f", m$RMSE) else "  NA  ",
                  if (!is.null(m$MAE)  && !is.na(m$MAE))  sprintf("%.4f", m$MAE)  else "  NA  ",
                  if (!is.null(m$R2)   && !is.na(m$R2))   sprintf("%.4f", m$R2)   else "  NA  "))
    }

  }  # end for loop

  # -- Remove NULL entries ---------------------------------------------------
  fold_results <- Filter(Negate(is.null), fold_results)

  fold_df <- as.data.frame(do.call(rbind, lapply(fold_results, function(x)
    as.data.frame(x, stringsAsFactors = FALSE))))

  metric_cols <- setdiff(names(fold_df), c("fold", "n_train", "n_val"))
  fold_df[metric_cols] <- lapply(fold_df[metric_cols], as.numeric)

  k_evaluated <- nrow(fold_df)

  # -- Summary statistics ----------------------------------------------------
  summary_df <- do.call(rbind, lapply(metric_cols, function(m) {
    vals <- fold_df[[m]]
    data.frame(metric = m,
               mean   = round(mean(vals, na.rm = TRUE), 4),
               sd     = round(stats::sd(vals, na.rm = TRUE), 4),
               min    = round(min(vals,  na.rm = TRUE), 4),
               max    = round(max(vals,  na.rm = TRUE), 4),
               stringsAsFactors = FALSE)
  }))

  # -- Build fold_df with Mean row appended --------------------------------
  # Keep fold + metric columns only (drop n_train, n_val)
  show_cols <- c("fold", metric_cols)

  fold_df_show <- fold_df[, show_cols, drop = FALSE]
  fold_df_show[metric_cols] <- lapply(fold_df_show[metric_cols], function(x)
    sprintf("%.4f", round(as.numeric(x), 4))
  )
  fold_df_show[["fold"]] <- as.character(fold_df_show[["fold"]])

  mean_row <- as.data.frame(
    c(list(fold = "Mean"),
      stats::setNames(
        lapply(metric_cols, function(m)
          sprintf("%.4f", round(mean(fold_df[[m]], na.rm = TRUE), 4))
        ),
        metric_cols
      )
    ),
    stringsAsFactors = FALSE
  )

  fold_df_display <- rbind(fold_df_show, mean_row)

  if (verbose) {
    cat("\n")
    .subheader(paste0("Summary  (", k_evaluated, "/", k, " folds)"))
    cat("  mean = avg across folds  |  sd = consistency (lower = more stable)\n\n")
    cat(sprintf("  %-12s  %-8s  %-8s  %-8s  %-8s\n", "metric", "mean", "sd", "min", "max"))
    cat(sprintf("  %s\n", strrep("-", 50)))
    for (i in seq_len(nrow(summary_df))) {
      r <- summary_df[i, ]
      cat(sprintf("  %-12s  %-8s  %-8s  %-8s  %-8s\n",
                  r$metric,
                  sprintf("%.4f", r$mean),
                  sprintf("%.4f", r$sd),
                  sprintf("%.4f", r$min),
                  sprintf("%.4f", r$max)))
    }
    cat("\n")
  }

  invisible(list(
    fold_results   = fold_df,
    summary        = summary_df,
    k              = k,
    k_evaluated    = k_evaluated,
    min_train_size = min_train_size,
    target_col     = target_col,
    model_type     = if (is_default_model) model_type else "custom"
  ))
}
