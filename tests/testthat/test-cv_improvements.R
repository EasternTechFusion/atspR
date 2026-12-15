prep_aq <- function(method = "zscore") {
  clean <- airquality[complete.cases(airquality), ]
  sp    <- split_data(clean, verbose = FALSE)
  scale_data(sp, method = method, verbose = FALSE)
}

test_that("CV never rescales the target (metrics stay in original units)", {
  sc <- prep_aq("zscore")
  ok <- logical(0)

  probe <- function(train_fold, val_fold) {
    ok <<- c(ok, isTRUE(all.equal(train_fold$Ozone,
                                  sc$train$Ozone[seq_len(nrow(train_fold))])))
    c(RMSE = 1, MAE = 1)
  }
  cross_validate(sc, target_col = "Ozone", model_fn = probe, k = 3L, verbose = FALSE)

  expect_equal(length(ok), 3L)
  expect_true(all(ok))
})

test_that("CV re-fits the scaler on each fold's training part only", {
  sc  <- prep_aq("zscore")
  mus <- numeric(0)

  probe <- function(train_fold, val_fold) {
    mus <<- c(mus, mean(train_fold$Wind))      # ~0 only if re-fitted on this fold
    c(RMSE = 1, MAE = 1)
  }
  cross_validate(sc, target_col = "Ozone", model_fn = probe, k = 3L, verbose = FALSE)

  expect_true(all(abs(mus) < 1e-8))
})

test_that("CV reports persistence-baseline metrics", {
  sc <- prep_aq()
  cv <- cross_validate(sc, target_col = "Ozone", k = 3L, verbose = FALSE)

  expect_true(all(c("RMSE_naive", "MAE_naive") %in% names(cv$fold_results)))
  expect_true(all(c("RMSE_naive", "MAE_naive") %in% cv$summary$metric))
  expect_false(anyNA(cv$fold_results$RMSE_naive))
})

test_that("rows with an imputed target are excluded from built-in metrics", {
  sc    <- prep_aq()
  plain <- cross_validate(sc, target_col = "Ozone", k = 3L, verbose = FALSE)

  mask   <- data.frame(Ozone = rep(c(TRUE, FALSE), length.out = nrow(sc$train)))
  masked <- cross_validate(sc, target_col = "Ozone", k = 3L,
                           imputed_mask = mask, verbose = FALSE)

  expect_equal(masked$k_evaluated, 3L)
  expect_false(isTRUE(all.equal(plain$fold_results$RMSE, masked$fold_results$RMSE)))
})

test_that("a mask with the wrong number of rows is ignored with a warning", {
  sc <- prep_aq()
  expect_warning(
    cross_validate(sc, target_col = "Ozone", k = 3L,
                   imputed_mask = data.frame(Ozone = TRUE), verbose = FALSE),
    "ignored"
  )
})

test_that("column names with spaces and parentheses work in built-in models", {
  set.seed(11)
  temp <- rnorm(120)
  df <- data.frame(`Temp (C)` = temp,
                   `Water Level` = 0.5 * temp + rnorm(120, sd = 0.2),
                   check.names = FALSE)
  sc <- scale_data(split_data(df, verbose = FALSE), verbose = FALSE)
  cv <- cross_validate(sc, target_col = "Water Level", k = 3L, verbose = FALSE)

  expect_false(anyNA(cv$fold_results$RMSE))
})
