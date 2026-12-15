test_that("linear imputation can be causal (past values only)", {
  df <- data.frame(x = c(1, NA, NA, 10, 5, NA, 7, 8, 9, 10), y = 1:10)

  interp <- handle_missing(data = df, method = "linear", verbose = FALSE)
  expect_equal(interp$data_clean$x[2:3], c(4, 7))             # looks ahead

  causal <- handle_missing(data = df, method = "linear", causal = TRUE,
                           verbose = FALSE)
  expect_equal(causal$data_clean$x[2:3], c(1, 1))             # past only
  expect_equal(sum(is.na(causal$data_clean)), 0)
})

test_that("causal imputation back-fills leading NAs only", {
  df <- data.frame(x = c(NA, 2, 3, NA, 5, 6, 7, 8, 9, 10), y = 1:10)
  res <- handle_missing(data = df, method = "linear", causal = TRUE, verbose = FALSE)
  expect_equal(res$data_clean$x[1], 2)
  expect_equal(res$data_clean$x[4], 3)
})

test_that("a single sparse column triggers imputation instead of row deletion", {
  set.seed(2)
  df <- as.data.frame(matrix(rnorm(500), nrow = 100, ncol = 5))
  df$V1[seq(10, 100, by = 10)] <- NA        # 10 % of V1, 2 % overall

  ana <- missing_analysis(df, plot = FALSE, verbose = FALSE)
  expect_lt(ana$overall_pct, 0.05)

  res <- handle_missing(ana, verbose = FALSE)
  expect_equal(res$action, "impute")
  expect_equal(nrow(res$data_clean), 100)
})

test_that(".should_impute follows the documented rules", {
  small <- data.frame(x = c(1, NA, 3))
  expect_true(.should_impute(small, 1 / 3)$impute)                 # n <= 50

  ok <- data.frame(x = c(1:99, NA), y = 1:100)
  expect_false(.should_impute(ok, 1 / 200)$impute)                 # all <= 5 %
})

test_that("test-set forward fill uses only the train tail and earlier test rows", {
  train <- data.frame(x = as.numeric(1:10))
  test1 <- data.frame(x = c(NA, 12, NA))
  test2 <- data.frame(x = c(NA, 999, NA))      # different future values

  r1 <- .impute_test_with_train_tail(test1, train, method = "linear", tail_n = 3L)
  r2 <- .impute_test_with_train_tail(test2, train, method = "linear", tail_n = 3L)

  expect_equal(r1$x, c(10, 12, 12))
  expect_equal(r1$x[1], r2$x[1])               # unaffected by later test values
})
