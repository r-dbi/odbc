# Extracted from test-driver-sqlite.R:56

# setup ------------------------------------------------------------------------
library(testthat)
test_env <- simulate_test_env(package = "odbc", path = "..")
attach(test_env, warn.conflicts = FALSE)

# prequel ----------------------------------------------------------------------
skip_if_no_unixodbc()

# test -------------------------------------------------------------------------
DBItest::make_context(
  odbc(),
  test_connection_string("SQLITE"),
  tweaks = DBItest::tweaks(
    placeholder_pattern = "?",
    strict_identifier = TRUE,
    dbitest_version = "1.8.3.6"
  ),
  name = "SQLite"
)
DBItest::test_getting_started(c(
  "package_name", # Not an error
  NULL
))
DBItest::test_driver(c(
  "connect_format",
  "connect_bigint_numeric",
  "connect_bigint_character",
  "connect_bigint_integer64",
  NULL
))
DBItest::test_connection(c(
  "data_type_connection",
  NULL
))
DBItest::test_result(c(
  "data_logical$", # Not an error
  "data_64_bit.*", # TODO
  "data_integer", # These tests are returned as strings by SQLite (bug?)
  "data_raw.*", # cast(1 bytea) is not valid `cannot cast type integer to bytea`
  "^data_time$",
  "^data_time_.*", # time objects not supported
  "^data_timestamp.*", # SQLite doesn't do timestamps
  "^data_date.*", # SQLite doesn't do dates
  "send_query_params", # TODO
  "fetch_n_bad", # TODO
  "fetch_n_good_after_bad", # TODO
  "fetch_no_return_value", # TODO
  "fetch_n_multi_row_inf", # TODO
  "get_query_n_bad", # TODO
  "get_query_good_after_bad_n", # TODO
  "get_query_n_multi_row_inf", # TODO
  "get_query_n_zero_rows", # TODO
  "get_query_n_incomplete", # TODO
  "get_query_params", # TODO
  "send_statement_params", # TODO
  "execute_params", # TODO
  "data_numeric", # TODO
  "clear_result_return_statement",
  "cannot_clear_result_twice_statement",
  NULL
))
