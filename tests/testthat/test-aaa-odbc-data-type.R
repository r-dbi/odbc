test_that("integer64 uses BIGINT on drivers with 32-bit integers", {
  integers <- c(
    OdbcConnection = "INTEGER",
    Hive = "INT",
    Impala = "INT",
    MySQL = "INTEGER",
    PostgreSQL = "INTEGER",
    Redshift = "INTEGER",
    `Spark SQL` = "INT",
    Teradata = "INTEGER"
  )
  for (driver in names(integers)) {
    con <- new(driver)
    expect_identical(odbcDataType(con, bit64::integer64()), "BIGINT")
    expect_identical(odbcDataType(con, integer()), integers[[driver]])
  }
})
