# =============================================================================
# atspR/R/utils.R
# Internal utility functions (not exported)
# =============================================================================

# -- Declare global variables used in ggplot2 aes() -------------------------
# Suppresses "no visible binding for global variable" NOTE in R CMD check
utils::globalVariables(c("variable", "value", "index", "point_type"))

# -- Colour palette used across all plots ------------------------------------
.pp_palette <- c(
  original  = "#2C7BB6",
  imputed   = "#D7191C",
  train     = "#1A9641",
  test      = "#FDAE61",
  highlight = "#762A83",
  neutral   = "#636363"
)

# -- Check that input is a data.frame (or tibble) ----------------------------
.check_df <- function(data, arg = "data") {
  if (!is.data.frame(data)) {
    rlang::abort(
      paste0("`", arg, "` must be a data.frame or tibble, not ",
             class(data)[1], "."),
      call = rlang::caller_env()
    )
  }
  invisible(data)
}

# -- Datetime-like columns (Date / POSIXct / POSIXlt) -------------------------
.time_cols <- function(data) {
  names(data)[vapply(data, function(x)
    inherits(x, c("Date", "POSIXct", "POSIXlt")), logical(1))]
}

# -- Overall missing rate over VALUE columns only -----------------------------
# Datetime columns are excluded from both the numerator and the denominator so
# that a (complete) timestamp column does not dilute the missing rate.
.missing_rate <- function(data) {
  val_cols <- setdiff(names(data), .time_cols(data))
  n_cells  <- nrow(data) * length(val_cols)
  if (n_cells == 0) return(0)
  sum(is.na(data[, val_cols, drop = FALSE])) / n_cells
}

# -- Decide between imputation and row deletion -------------------------------
# Impute when ANY of these holds:
#   * n <= 50 (too few rows to lose any)
#   * overall missing rate over value columns > 5 %
#   * at least one value column has > 5 % missing (a single sparse column
#     would otherwise be "averaged away" in a wide table and cost many rows)
# Otherwise (n > 50 and everything <= 5 %) rows with NA are dropped.
.should_impute <- function(data, overall_pct, threshold = 0.05) {
  n_rows   <- nrow(data)
  val_cols <- setdiff(names(data), .time_cols(data))
  col_pct  <- if (n_rows > 0 && length(val_cols) > 0)
    vapply(data[val_cols], function(x) mean(is.na(x)), numeric(1)) else numeric(0)
  worst    <- if (length(col_pct) > 0) max(col_pct) else 0

  if (n_rows <= 50) {
    list(impute = TRUE,
         reason = sprintf("n = %d <= 50 -> always impute regardless of missing rate", n_rows))
  } else if (overall_pct > threshold) {
    list(impute = TRUE,
         reason = sprintf("n = %d > 50 and missing = %.2f%% > 5%% -> impute",
                          n_rows, overall_pct * 100))
  } else if (worst > threshold) {
    list(impute = TRUE,
         reason = sprintf("overall missing = %.2f%% <= 5%% but column '%s' has %.2f%% > 5%% -> impute",
                          overall_pct * 100, names(which.max(col_pct)), worst * 100))
  } else {
    list(impute = FALSE,
         reason = sprintf("n = %d > 50 and missing = %.2f%% <= 5%% in every column -> drop rows",
                          n_rows, overall_pct * 100))
  }
}

# -- Columns used for KNN distances (never the target, never timestamps) -------
.knn_dist_vars <- function(data, exclude = NULL) {
  v <- setdiff(names(data), c(exclude, .time_cols(data)))
  if (length(v) == 0) names(data) else v
}

# -- Select only numeric columns ---------------------------------------------
.numeric_cols <- function(data) {
  names(Filter(is.numeric, data))
}

# -- Pretty percentage string ------------------------------------------------
.pct <- function(x, digits = 2) {
  paste0(round(x * 100, digits), "%")
}

# -- Console section header --------------------------------------------------
.header <- function(title, width = 60) {
  line <- strrep("=", width)
  cat("\n", line, "\n", sep = "")
  cat("  ", title, "\n", sep = "")
  cat(line, "\n\n", sep = "")
}

# -- Console sub-header ------------------------------------------------------
.subheader <- function(title, width = 60) {
  line <- strrep("-", width)
  cat(line, "\n", sep = "")
  cat("  ", title, "\n", sep = "")
  cat(line, "\n", sep = "")
}
