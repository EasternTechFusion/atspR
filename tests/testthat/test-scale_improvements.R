mk <- function(train, test = train[1:5, , drop = FALSE]) list(train = train, test = test)

test_that("scale_data leaves exclude_cols untouched and reports them", {
  set.seed(1)
  df <- data.frame(x = 1:100, y = rnorm(100))
  sp <- split_data(df, verbose = FALSE)
  sc <- scale_data(sp, method = "zscore", exclude_cols = "y", verbose = FALSE)

  expect_equal(sc$train_scaled$y, sp$train$y)
  expect_equal(sc$test_scaled$y,  sp$test$y)
  expect_false("y" %in% sc$cols)
  expect_equal(sc$exclude_cols, "y")
})

test_that("auto picks zscore without outliers and robust with many outliers", {
  clean <- data.frame(x = as.numeric(1:100))
  expect_equal(scale_data(mk(clean), verbose = FALSE)$method, "zscore")

  heavy <- data.frame(x = c(as.numeric(1:80), rep(1000, 20)))   # 20 % outliers
  expect_equal(scale_data(mk(heavy), verbose = FALSE)$method, "robust")
})

test_that("auto ignores a handful of stray outliers (below threshold)", {
  few <- data.frame(x = c(as.numeric(1:99), 1000))               # 1 % outliers
  sc  <- scale_data(mk(few), verbose = FALSE)
  expect_equal(sc$method, "zscore")

  sc2 <- scale_data(mk(few), outlier_threshold = 0, verbose = FALSE)
  expect_equal(sc2$method, "robust")
})

test_that("auto selection is deterministic for large n (no random sampling)", {
  set.seed(7)
  big <- data.frame(x = rnorm(6000), y = rexp(6000))
  m1 <- scale_data(mk(big), verbose = FALSE)$method
  m2 <- scale_data(mk(big), verbose = FALSE)$method
  expect_equal(m1, m2)
})

test_that("robust scaling with IQR = 0 does not collapse the test set", {
  tr <- data.frame(x = c(rep(0, 80), as.numeric(1:20)))        # zero-inflated
  te <- data.frame(x = c(0, 5, 10))
  expect_warning(
    sc <- scale_data(mk(tr, te), method = "robust", verbose = FALSE),
    "Zero spread"
  )
  expect_true(any(sc$test_scaled$x != 0))
  expect_equal(inverse_scale(sc$test_scaled, sc)$x, te$x)
})

test_that("constant training column is only centred", {
  tr <- data.frame(x = rep(5, 10))
  te <- data.frame(x = c(5, 6))
  expect_warning(
    sc <- scale_data(mk(tr, te), method = "zscore", verbose = FALSE),
    "Zero spread"
  )
  expect_equal(sc$test_scaled$x, c(0, 1))
})

test_that("inverse_scale recovers train and test for every method", {
  set.seed(3)
  df <- data.frame(x = rnorm(100, 5, 2), y = rexp(100))
  sp <- split_data(df, verbose = FALSE)
  for (m in c("minmax", "zscore", "robust")) {
    sc <- scale_data(sp, method = m, verbose = FALSE)
    expect_equal(inverse_scale(sc$train_scaled, sc)$x, sp$train$x, tolerance = 1e-8)
    expect_equal(inverse_scale(sc$test_scaled,  sc)$y, sp$test$y,  tolerance = 1e-8)
  }
})

test_that("changing the test set never changes anything fitted on train", {
  set.seed(5)
  df <- data.frame(x = rnorm(100), y = rnorm(100))
  sp1 <- split_data(df, verbose = FALSE)
  sp2 <- sp1
  sp2$test$x <- sp2$test$x * 100 + 50
  sc1 <- scale_data(sp1, verbose = FALSE)
  sc2 <- scale_data(sp2, verbose = FALSE)

  expect_equal(sc1$method, sc2$method)
  expect_equal(sc1$params, sc2$params)
  expect_equal(sc1$train_scaled, sc2$train_scaled)
})

test_that("scale_data rejects an invalid method or threshold", {
  df <- data.frame(x = 1:20)
  expect_error(scale_data(mk(df), method = "bogus", verbose = FALSE))
  expect_error(scale_data(mk(df), outlier_threshold = 1, verbose = FALSE))
})
