test_that("ts_preprocess runs end-to-end and keeps the target unscaled", {
  res <- ts_preprocess(airquality, target_col = "Ozone", k_folds = 3L,
                       scale_method = "zscore", plot = FALSE, verbose = FALSE)

  expect_false(anyNA(res$train))
  expect_false(anyNA(res$test))
  expect_equal(nrow(res$data_clean), nrow(res$train) + nrow(res$test))
  expect_equal(res$train_scaled$Ozone, res$train$Ozone)
  expect_true(is.data.frame(res$imputed_mask))
  expect_equal(nrow(res$imputed_mask), nrow(res$train))
  expect_true(all(c("RMSE", "MAE", "RMSE_naive") %in% res$cv_summary$metric))
})

test_that("nothing computed on train depends on the test rows (pipeline level)", {
  res1 <- ts_preprocess(airquality, plot = FALSE, verbose = FALSE)

  aq2 <- airquality
  aq2[123:153, c("Wind", "Temp")] <- aq2[123:153, c("Wind", "Temp")] * 10
  res2 <- ts_preprocess(aq2, plot = FALSE, verbose = FALSE)

  expect_equal(res1$scale_method, res2$scale_method)
  expect_equal(res1$scale_params, res2$scale_params)
  expect_equal(res1$train_scaled, res2$train_scaled)
})

test_that("row indices follow the rows that survive deletion", {
  set.seed(4)
  df <- data.frame(t = as.numeric(1:100), x = rnorm(100))
  df$x[10] <- NA

  res <- ts_preprocess(df, scale_method = "zscore", plot = FALSE, verbose = FALSE)

  expect_equal(res$imputed_mask, NULL)
  expect_false(10 %in% res$train_idx)
  expect_equal(length(res$train_idx), nrow(res$train))
  expect_equal(length(res$test_idx),  nrow(res$test))
})

test_that("ts_export writes data_clean (train + test) and scale parameters", {
  res <- ts_preprocess(airquality, plot = FALSE, verbose = FALSE)
  out <- ts_export(res, dir = file.path(tempdir(), "atspR_export_test"),
                   prefix = "t", export_report = TRUE, verbose = FALSE)

  expect_true(all(file.exists(out)))
  expect_true(all(c("train_scaled", "test_scaled", "data_clean", "scale_params") %in% names(out)))
  expect_equal(nrow(utils::read.csv(out[["data_clean"]])), nrow(airquality))
})
