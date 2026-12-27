test_that("integer64 uses BIGINT on MySQL and PostgreSQL", {
  for (driver in c("MySQL", "PostgreSQL")) {
    con <- new(driver)
    expect_identical(odbcDataType(con, bit64::integer64()), "BIGINT")
    expect_identical(odbcDataType(con, integer()), "INTEGER")
  }
})
