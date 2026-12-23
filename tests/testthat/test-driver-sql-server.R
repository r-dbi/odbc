skip_if_no_unixodbc()

test_that("SQLServer", {
  DBItest::make_context(
    odbc(),
    test_connection_string("SQLSERVER"),
    tweaks = DBItest::tweaks(temporary_tables = FALSE),
    name = "SQLServer"
  )

  DBItest::test_getting_started(c(
    "package_name", # Not an error
    NULL
  ))
  DBItest::test_driver(c(
    "connect_bigint_integer",
    "connect_bigint_character",
    "connect_bigint_integer64",
    NULL
  ))
  DBItest::test_connection(c(
    NULL
  ))
  DBItest::test_result(c(
    "get_query_n_zero_rows",
    "get_query_n_incomplete",
    # TODO: fails with Pro Driver due to no "good" results returned
    "fetch_n_good_after_bad",
    "fetch_no_return_value", # TODO
    "clear_result_return_statement",
    "cannot_clear_result_twice_statement",
    "send_statement.*", # Invalid CTAS syntax
    "execute_atomic", # Invalid CTAS syntax
    "execute_immediate", # Invalid CTAS syntax
    "data_character", # I think the test is bad
    "data_64_bit_numeric_warning", # Test does not explicitly set 64 bit columns
    "data_64_bit_lossless", # Test does not explicitly set 64 bit columns
    "data_date.*", # Date not a builtin function name
    "data_raw.*", # cast(1 bytea) is not valid `cannot cast type integer to bytea`
    "^data_time$",
    "^data_time_.*", # time objects not supported
    "^data_timestamp.*", # syntax not supported
    NULL
  ))
  DBItest::test_sql(c(
    "append_roundtrip_.*", # TODO
    "quote_string_na_is_null", # Invalid syntax
    "remove_table_missing_succeed",
    "roundtrip_character", # #10
    "roundtrip_character_native", # Possible false positive
    "roundtrip_factor", # #10
    "roundtrip_time", # TODO
    "roundtrip_timestamp", # We explicitly want to set tzone to UTC regardless of input
    "write_table_error", # TODO
    "quote_string_roundtrip",
    "quote_literal_roundtrip",
    "quote_literal_na_is_null",
    "quote_literal_na_is_null",
    "create_table_error",
    "roundtrip_64_bit_roundtrip",
    "write_table_row_names_default",
    "list_fields_wrong_table",
    "list_fields_quoted",
    "list_fields_object",
    "list_objects_features",
    NULL
  ))
  DBItest::test_meta(c(
    "column_info_consistent", # TODO
    "bind_empty",
    "rows_affected_query",
    "rows_affected_statement",
    "has_completed_statement",
    "get_statement_statement",
    "row_count_statement",
    NULL
  ))
  DBItest::test_transaction(c(
    NULL
  ))
  DBItest::test_compliance(c(
    "compliance", # We are defining additional subclasses for OdbcConnections
    "reexport",
    NULL
  ))
})

test_that("works with schemas (#197)", {
  con <- test_con("SQLSERVER")
  dbExecute(con, "DROP SCHEMA IF EXISTS testSchema")
  dbExecute(con, "CREATE SCHEMA testSchema")
  on.exit({
    dbExecute(con, "DROP TABLE testSchema.iris")
    dbExecute(con, "DROP SCHEMA testSchema")
  })

  ir <- iris
  ir$Species <- as.character(ir$Species)

  table_id <- Id(schema = "testSchema", table = "iris")
  dbWriteTable(conn = con, name = table_id, value = ir)
  dbWriteTable(conn = con, name = table_id, value = ir, append = TRUE)

  res <- dbReadTable(con, table_id)
  expect_equal(res, rbind(ir, ir))

  dbWriteTable(conn = con, name = table_id, value = ir, overwrite = TRUE)
  res <- dbReadTable(con, table_id)
  expect_equal(res, ir)

  # Test: We can enumerate schemas out of catalog ( #527 )
  # Part 1: Make sure we can see the schema we created in the
  # current catalog.
  res <- odbcConnectionSchemas(con)
  expect_true("testSchema" %in% res)
  # Part 2: Make sure we don't see that schema in the tempdb
  # listing ( out of catalog schema listing )
  res <- odbcConnectionSchemas(con, catalog_name = "tempdb")
  # Should, at least, have INFORMATION_SCHEMA and sys
  expect_true(length(res) > 1)
  expect_false("testSchema" %in% res)
})

test_that("can enumerate stored procedures", {
  con <- test_con("SQLSERVER")
  proc <- "odbc_test_proc"
  dbExecute(con, paste0("DROP PROCEDURE IF EXISTS dbo.", proc))
  dbExecute(
    con,
    paste0(
      "CREATE PROCEDURE dbo.",
      proc,
      " @x int AS SELECT @x AS val"
    )
  )
  on.exit(dbExecute(con, paste0("DROP PROCEDURE IF EXISTS dbo.", proc)))

  procs <- odbcConnectionProcedures(con, paste0(proc, "%"), schema_name = "dbo")
  expect_s3_class(procs, "data.frame")
  expect_true(proc %in% procs$procedure_name)
  expect_false(any(grepl(";", procs$procedure_name)))

  objs <- odbcListObjects(con, catalog = "master", schema = "dbo")
  expect_true(proc %in% objs$name[objs$type == "procedure"])

  tbls <- odbcListObjects(
    con,
    catalog = "master",
    schema = "dbo",
    type = "table"
  )
  expect_false(any(tbls$type == "procedure"))
})

test_that("can enumerate stored procedure parameters", {
  con <- test_con("SQLSERVER")
  proc <- "odbc_param_proc"
  dbExecute(con, paste0("DROP PROCEDURE IF EXISTS dbo.", proc))
  dbExecute(
    con,
    paste0(
      "CREATE PROCEDURE dbo.",
      proc,
      " @x int, @label varchar(50), @y int OUTPUT AS SET @y = @x"
    )
  )
  on.exit(dbExecute(con, paste0("DROP PROCEDURE IF EXISTS dbo.", proc)))

  params <- odbcConnectionProcedureColumns(con, proc, schema_name = "dbo")
  expect_s3_class(params, "data.frame")
  expect_true(all(c("@x", "@label", "@y") %in% params$column_name))
  expect_true(is.numeric(params$ordinal_position))

  flds <- odbcListColumns(
    con,
    procedure = proc,
    schema = "dbo",
    catalog = "master"
  )
  expect_named(flds, c("name", "type"))
  expect_true("@x" %in% flds$name)
  expect_match(flds$type[flds$name == "@x"], "(in)", fixed = TRUE)
  # SQL Server reports OUTPUT parameters as inout
  expect_match(flds$type[flds$name == "@y"], "(inout)", fixed = TRUE)
})

test_that("procedure and parameter names support Latin-1 search patterns", {
  con <- test_con("SQLSERVER")
  proc <- "odbcGr\u00fcn"
  param <- "@gr\u00f6sse"
  dbExecute(
    con,
    paste0(
      "CREATE PROCEDURE dbo.[",
      proc,
      "] ",
      param,
      " int AS SELECT ",
      param
    )
  )
  on.exit(dbExecute(con, paste0("DROP PROCEDURE dbo.[", proc, "]")))

  pattern <- iconv(paste0(proc, "%"), "UTF-8", "latin1")
  procs <- odbcConnectionProcedures(con, pattern, schema_name = "dbo")
  expect_in(proc, procs$procedure_name)

  params <- odbcConnectionProcedureColumns(
    con,
    iconv(proc, "UTF-8", "latin1"),
    schema_name = "dbo",
    column_name = iconv(param, "UTF-8", "latin1")
  )
  expect_identical(params$column_name, param)
  expect_identical(Encoding(params$column_name), "UTF-8")
})

test_that("functions are listed separately from stored procedures", {
  con <- test_con("SQLSERVER")
  proc <- "odbc_kind_proc"
  fn <- "odbc_kind_fn"
  dbExecute(con, paste0("DROP PROCEDURE IF EXISTS dbo.", proc))
  dbExecute(con, paste0("DROP FUNCTION IF EXISTS dbo.", fn))
  dbExecute(con, paste0("CREATE PROCEDURE dbo.", proc, " AS SELECT 1 AS x"))
  dbExecute(
    con,
    paste0(
      "CREATE FUNCTION dbo.",
      fn,
      " (@x int) RETURNS int AS BEGIN RETURN @x END"
    )
  )
  on.exit({
    dbExecute(con, paste0("DROP PROCEDURE IF EXISTS dbo.", proc))
    dbExecute(con, paste0("DROP FUNCTION IF EXISTS dbo.", fn))
  })

  objs <- odbcListObjects(con, catalog = "master", schema = "dbo")
  expect_equal(objs$type[objs$name == proc], "procedure")
  expect_equal(objs$type[objs$name == fn], "function")

  fns <- odbcListObjects(
    con,
    catalog = "master",
    schema = "dbo",
    type = "function"
  )
  expect_in(fn, fns$name)
  expect_equal(unique(fns$type), "function")

  flds <- odbcListColumns(
    con,
    `function` = fn,
    schema = "dbo",
    catalog = "master"
  )
  expect_equal(flds$type[flds$name == "@x"], "int (in)")
})

test_that("can enumerate table-valued function parameters", {
  con <- test_con("SQLSERVER")
  fn <- "odbc_tvf_param_fn"
  dbExecute(con, paste0("DROP FUNCTION IF EXISTS dbo.", fn))
  dbExecute(
    con,
    paste0(
      "CREATE FUNCTION dbo.",
      fn,
      " (@x int) RETURNS TABLE AS RETURN (SELECT @x AS x)"
    )
  )
  on.exit(dbExecute(con, paste0("DROP FUNCTION IF EXISTS dbo.", fn)))

  # SQL Server reports a NULL DATA_TYPE for the table return value.
  flds <- odbcListColumns(
    con,
    procedure = fn,
    schema = "dbo",
    catalog = "master"
  )
  expect_equal(flds$name, c("@TABLE_RETURN_VALUE", "@x"))
  expect_equal(flds$type, c("table (result)", "int (in)"))
})

test_that("works with dbAppendTable (#215)", {
  con <- test_con("SQLSERVER")

  ir <- iris
  ir$Species <- as.character(ir$Species)

  tbl <- local_table(con, "iris", ir)
  dbAppendTable(con, tbl, ir)

  res <- dbReadTable(con, tbl)
  expect_equal(res, rbind(ir, ir))
})

test_that("Subseconds are retained upon insertion (#208)", {
  con <- test_con("SQLSERVER")
  data <- data.frame(time = Sys.time())
  tbl <- local_table(con, "time", data)

  res <- dbReadTable(con, tbl)
  expect_equal(as.double(res$time), as.double(data$time))
})

test_that("dbWriteTable errors if field.types don't exist (#271)", {
  con <- test_con("SQLSERVER")

  expect_snapshot(
    sqlCreateTable(con, "foo", iris, field.types = list(bar = "[int]"))
  )
})

test_that("blobs can be retrieved out of order", {
  con <- test_con("SQLSERVER")
  values <- data.frame(
    c1 = 1,
    c2 = "this is varchar max",
    c3 = 11,
    c4 = "this is text"
  )
  tbl <- local_table(con, "test_out_of_order_blob", values)

  received <- DBI::dbReadTable(con, tbl)
  expect_equal(received, values)

  # Also test retrival using a prepared statement
  received2 <- dbGetQuery(
    con,
    paste0("SELECT * FROM ", tbl, "  WHERE c1 = ?"),
    params = list(1L)
  )
  expect_equal(received2, values)
})

test_that("XML is read in full, including NULLs and following columns", {
  con <- test_con("SQLSERVER")
  res <- dbGetQuery(
    con,
    paste(
      "SELECT CAST(doc AS XML) AS doc, id FROM (VALUES",
      "(1, N'<x>' + REPLICATE(N'a', 73) + N'</x>'),",
      "(2, N'<x>' + REPLICATE(N'\u00fc', 1200) + N'</x>'),",
      "(3, NULL)) AS t(id, doc) ORDER BY id"
    )
  )
  expect_identical(
    res$doc,
    c(
      paste0("<x>", strrep("a", 73), "</x>"),
      paste0("<x>", strrep("\u00fc", 1200), "</x>"),
      NA_character_
    )
  )
  expect_identical(res$id, 1:3)
})

test_that("XML is read in full after advancing to the next result set", {
  con <- test_con("SQLSERVER")
  res <- dbSendQuery(
    con,
    paste(
      "SELECT CAST(N'<x>first</x>' AS XML) AS doc;",
      "SELECT CAST(N'<x>' + REPLICATE(N'b', 1100) + N'</x>' AS XML) AS doc"
    ),
    immediate = TRUE
  )
  on.exit(dbClearResult(res))

  expect_identical(dbFetch(res, n = 1)$doc, "<x>first</x>")
  expect_identical(dbFetch(res)$doc, paste0("<x>", strrep("b", 1100), "</x>"))
})

test_that("can bind NA values", {
  con <- test_con("SQLSERVER")
  # With SELECT ing with the OEM SQL Server driver, everything
  # after the first column should be unbound. Test null detection for
  # unbound columns (NULL is registered after a call to nanodbc::result::get)
  values <- data.frame(
    c1 = c("this is varchar max", NA_character_),
    c2 = c(1L, NA_integer_),
    c3 = c(1.0, NA_real_),
    c4 = c(TRUE, NA),
    c5 = c(Sys.Date(), NA),
    c6 = c(Sys.time(), NA)
  )
  tbl <- local_table(con, "test_na", values)

  received <- DBI::dbReadTable(con, tbl)
  expect_equal(values[-6], received[-6])
  expect_equal(as.double(values[[6]]), as.double(received[[6]]))
})

test_that("dbBind preserves mixed encodings, empty strings and NULLs across batches", {
  con <- test_con("SQLSERVER")
  dbExecute(con, "CREATE TABLE dbo.odbc_bound_text (id int, txt nvarchar(200))")
  on.exit(dbExecute(con, "DROP TABLE dbo.odbc_bound_text"))

  values <- c(
    iconv("M\u00fcller", "UTF-8", "latin1"),
    NA_character_,
    "",
    "\u6771\u4eac",
    strrep("\U0001f415", 50)
  )
  rs <- dbSendStatement(con, "INSERT INTO dbo.odbc_bound_text VALUES (?, ?)")
  tryCatch(
    dbBind(rs, list(seq_along(values), values), batch_rows = 2),
    finally = dbClearResult(rs)
  )

  res <- dbGetQuery(con, "SELECT txt FROM dbo.odbc_bound_text ORDER BY id")
  expect_identical(res$txt, enc2utf8(values))
})

test_that("can parse SQL server identifiers", {
  con <- test_con("SQLSERVER")
  input <- DBI::SQL(c(
    "testtable",
    "[testtable]",
    "[\"testtable\"]",
    "testta[ble",
    "testta]ble",
    "[testschema].[testtable]",
    "[testschema].testtable",
    "[testdb].[testschema].[testtable]",
    "[testdb].[testschema].testtable"
  ))
  expected <- c(
    DBI::Id("testtable"),
    DBI::Id("testtable"),
    DBI::Id("testtable"),
    DBI::Id("testta[ble"),
    DBI::Id("testta]ble"),
    DBI::Id("testschema", "testtable"),
    DBI::Id("testschema", "testtable"),
    DBI::Id("testdb", "testschema", "testtable"),
    DBI::Id("testdb", "testschema", "testtable")
  )
  expect_identical(DBI::dbUnquoteIdentifier(con, input), expected)
})

test_that("odbcPreviewObject doesn't warn about pending rows", {
  con <- test_con("SQLSERVER")
  tbl <- local_table(con, "test_preview", data.frame(a = 1:10L))

  # There should be no "Pending rows" warning
  expect_no_warning({
    res <- odbcPreviewObject(con, rowLimit = 3, table = tbl)
  })
  expect_equal(nrow(res), 3)
})

test_that("odbcPreviewObject() lists a routine's parameters", {
  con <- test_con("SQLSERVER")
  proc <- "odbc_preview_proc"
  fn <- "odbc_preview_fn"
  dbExecute(con, paste0("DROP PROCEDURE IF EXISTS dbo.", proc))
  dbExecute(con, paste0("DROP FUNCTION IF EXISTS dbo.", fn))
  dbExecute(
    con,
    paste0(
      "CREATE PROCEDURE dbo.",
      proc,
      " @x int, @y decimal(10, 2) OUTPUT AS SET @y = @x"
    )
  )
  dbExecute(
    con,
    paste0(
      "CREATE FUNCTION dbo.",
      fn,
      " (@x int) RETURNS int AS BEGIN RETURN @x END"
    )
  )
  on.exit({
    dbExecute(con, paste0("DROP PROCEDURE IF EXISTS dbo.", proc))
    dbExecute(con, paste0("DROP FUNCTION IF EXISTS dbo.", fn))
  })

  res <- odbcPreviewObject(
    con,
    rowLimit = 10,
    procedure = proc,
    schema = "dbo",
    catalog = "master"
  )
  expect_equal(res$parameter, c("@RETURN_VALUE", "@x", "@y"))
  expect_equal(res$direction, c("return", "in", "inout"))
  expect_equal(res$type, c("int", "int", "decimal"))
  expect_equal(res$digits[3], 2)

  res <- odbcPreviewObject(
    con,
    rowLimit = 1,
    `function` = fn,
    schema = "dbo",
    catalog = "master"
  )
  expect_equal(res$parameter, "@RETURN_VALUE")
})

test_that("a failing SQLProcedureColumns yields no parameters", {
  con <- test_con("SQLSERVER")
  # An unfetched result leaves the connection busy, so catalog calls fail.
  res <- dbSendQuery(con, "SELECT * FROM sys.all_objects")
  on.exit(suppressWarnings(dbClearResult(res)))

  flds <- odbcListColumns(con, procedure = "x", schema = "dbo")
  expect_equal(nrow(flds), 0)
  preview <- odbcPreviewObject(
    con,
    rowLimit = 5,
    procedure = "x",
    schema = "dbo"
  )
  expect_equal(nrow(preview), 0)
})

test_that("dates should always be interpreted in the system time zone (#398)", {
  con <- test_con("SQLSERVER")
  # TODO: resolve the issue requiring this skip
  skip_if(
    grepl("RStudio", dbGetInfo(con)$drivername),
    "Pro Drivers fail this test."
  )
  res <- dbGetQuery(
    con,
    "SELECT CAST(? AS date)",
    params = as.Date("2019-01-01")
  )
  expect_equal(res[[1]], as.Date("2019-01-01"))
})

test_that("table and column filters respect Latin-1 input", {
  con <- test_con("SQLSERVER")
  table <- "odbcM\u00fcller"
  column <- "Gr\u00f6sse"
  dbExecute(con, paste0("CREATE TABLE dbo.[", table, "] ([", column, "] int)"))
  on.exit(dbExecute(con, paste0("DROP TABLE dbo.[", table, "]")))

  pattern <- iconv(table, "UTF-8", "latin1")
  expect_identical(dbExistsTable(con, pattern, schema_name = "dbo"), TRUE)
  tables <- odbcConnectionTables(con, pattern, schema_name = "dbo")
  expect_identical(tables$table_name, table)
  expect_identical(Encoding(tables$table_name), "UTF-8")

  cols <- odbcConnectionColumns(
    con,
    pattern,
    schema_name = "dbo",
    column_name = iconv(column, "UTF-8", "latin1")
  )
  expect_identical(cols$name, column)
  expect_identical(Encoding(cols$name), "UTF-8")
})

test_that("dbColumnInfo and dbFetch mark non-ASCII names as UTF-8", {
  con <- test_con("SQLSERVER")
  expected <- c("M\u00fcller", "\u6771\u4eac")
  res <- dbSendQuery(con, "SELECT 1 AS [M\u00fcller], 2 AS [\u6771\u4eac]")
  on.exit(dbClearResult(res))

  info <- dbColumnInfo(res)$name
  expect_identical(info, expected)
  expect_identical(Encoding(info), c("UTF-8", "UTF-8"))
  expect_identical(names(dbFetch(res, n = 0)), expected)
  cols <- names(dbFetch(res))
  expect_identical(cols, expected)
  expect_identical(Encoding(cols), c("UTF-8", "UTF-8"))
})

test_that("UTF in VARCHAR is not truncated", {
  con <- test_con("SQLSERVER")
  values <- c("gr\u00FCn", "100\u20ac")
  for (value in values) {
    res <- dbGetQuery(
      con,
      paste0("SELECT '", value, "' AS colone")
    )
    expect_equal(value, res[[1]])
  }
})

test_that("UTF in NVARCHAR is not truncated", {
  con <- test_con("SQLSERVER")
  values <- c("gr\u00F8nn", "\u00C5lesund", "\U1F415")
  for (value in values) {
    res <- dbGetQuery(
      con,
      paste0("SELECT N'", value, "' AS colone")
    )
    expect_equal(value, res[[1]])
  }
})

test_that("VARCHAR and NVARCHAR handle special characters correctly", {
  con <- test_con("SQLSERVER")

  df <- data.frame(
    varchar_col = "\u20ac", # €
    nvarchar_col = "\u00c5", # Å
    emoji_col = "\U1F415", # 🐕
    stringsAsFactors = FALSE
  )

  tbl <- local_table(
    con,
    "test_varchar_nvarchar_special",
    df,
    field.types = c(
      varchar_col = "VARCHAR(10)",
      nvarchar_col = "NVARCHAR(10)",
      emoji_col = "NVARCHAR(10)"
    )
  )
  res <- DBI::dbReadTable(con, tbl)
  expect_equal(res$varchar_col, df$varchar_col)
  expect_equal(res$nvarchar_col, df$nvarchar_col)
  expect_equal(res$emoji_col, df$emoji_col)
})

# Same test but use dbExecute and dbGetQuery to verify that the special characters are handled correctly in both cases.
test_that("VARCHAR and NVARCHAR handle special characters correctly with dbExecute and dbGetQuery", {
  con <- test_con("SQLSERVER")

  df <- data.frame(
    varchar_col = character(),
    nvarchar_col = character(),
    emoji_col = character(),
    stringsAsFactors = FALSE
  )

  tbl <- local_table(
    con,
    "test_varchar_nvarchar_special_execute",
    df,
    field.types = c(
      varchar_col = "VARCHAR(10)",
      nvarchar_col = "NVARCHAR(10)",
      emoji_col = "NVARCHAR(10)"
    )
  )

  # Use dbExecute to insert data into the table
  dbExecute(
    con,
    paste(
      "INSERT INTO",
      tbl,
      "(varchar_col, nvarchar_col, emoji_col) VALUES (N'\u20ac', N'\u00c5', N'\U1F415')"
    )
  )

  # Use dbGetQuery to retrieve data from the table
  res <- dbGetQuery(con, paste0("SELECT * FROM ", tbl))
  expect_equal(res$varchar_col, '\u20ac')
  expect_equal(res$nvarchar_col, '\u00c5')
  expect_equal(res$emoji_col, '\U1F415')
})

test_that("Zero-row-fetch does not move cursor", {
  con <- test_con("SQLSERVER")
  tbl <- local_table(con, "test_zero_row_fetch", mtcars[1:2, ])

  rs <- dbSendStatement(con, paste0("SELECT * FROM ", tbl))
  expect_equal(nrow(dbFetch(rs, n = 0)), 0)
  expect_equal(nrow(dbFetch(rs, n = 10)), 2)
  dbClearResult(rs)
})

test_that("isTempTable handles variety of temporary specifications", {
  con <- test_con("SQLSERVER")
  expect_true(isTempTable(con, "#myTmp"))
  expect_true(isTempTable(con, "#myTmp", catalog_name = "tempdb"))
  expect_true(isTempTable(con, "#myTmp", catalog_name = "%"))
  expect_true(isTempTable(con, "#myTmp", catalog_name = NULL))
  expect_true(!isTempTable(con, "##myTmp"))
  expect_true(!isTempTable(con, "#myTmp", catalog_name = "abc"))
})

test_that("dbExistsTable accounts for local temp tables", {
  con <- test_con("SQLSERVER")
  tbl_name <- "#myTemp"
  tbl_name2 <- "##myTemp"
  tbl_name3 <- "#myTemp2"
  DBI::dbExecute(
    con,
    paste0(
      "CREATE TABLE ",
      tbl_name,
      " (
    id int not null,
    primary key (id) )"
    ),
    immediate = TRUE
  )
  expect_true(dbExistsTable(con, tbl_name))
  expect_true(dbExistsTable(con, tbl_name, catalog_name = "tempdb"))
  # Fail because not recognized as temp table ( catalog not tempdb )
  expect_true(!dbExistsTable(con, tbl_name, catalog_name = "abc"))
  # Fail because not recognized as temp table ( second char "#" )
  expect_true(!dbExistsTable(con, tbl_name2, catalog_name = "tempdb"))
  # Fail because table not actually present
  expect_true(!dbExistsTable(con, tbl_name3, catalog_name = "tempdb"))

  # fail because table was created in another live session
  con2 <- test_con("SQLSERVER")
  expect_true(!dbExistsTable(con2, tbl_name))
})

test_that("can create / write to temp table", {
  con <- test_con("SQLSERVER")
  locTblName <- "#myloctmp"

  df <- data.frame(name = c("one", "two"), value = c(1, 2))
  values <- sqlData(con, row.names = FALSE, df[,, drop = FALSE])

  nm <- dbQuoteIdentifier(con, locTblName)
  fields <- createFields(con, values, row.names = FALSE, field.types = NULL)
  expected <- DBI::SQL(paste0(
    "CREATE TABLE ",
    nm,
    " (\n",
    "  ",
    paste(fields, collapse = ",\n  "),
    "\n)\n"
  ))

  ret1 <- sqlCreateTable(con, locTblName, values, temporary = TRUE)
  expect_equal(ret1, expected)

  ret2 <- sqlCreateTable(con, locTblName, values, temporary = FALSE)
  expect_equal(ret2, expected)

  dbWriteTable(con, locTblName, mtcars, row.names = TRUE)
  res <- dbGetQuery(con, paste0("SELECT * FROM ", locTblName))
  expect_equal(mtcars$mpg, res$mpg)
  dbAppendTable(con, locTblName, mtcars)
  res <- dbGetQuery(con, paste0("SELECT * FROM ", locTblName))
  expect_equal(nrow(res), 2 * nrow(mtcars))

  globTblName <- "##myglobtmp"
  expect_snapshot_warning(sqlCreateTable(
    con,
    globTblName,
    values,
    temporary = TRUE
  ))
  expect_no_warning(sqlCreateTable(con, globTblName, values, temporary = FALSE))
  # ensure we include global temp tables in dbListTables output (#509)
  local_table(con, globTblName, mtcars)
  expect_true(globTblName %in% dbListTables(con))

  notTempTblName <- "nottemp"
  expect_snapshot_warning(sqlCreateTable(
    con,
    notTempTblName,
    values,
    temporary = TRUE
  ))
  expect_no_warning(sqlCreateTable(
    con,
    notTempTblName,
    values,
    temporary = FALSE
  ))
})

test_that("varchar and column names round-trip as UTF-8 (#834)", {
  # The Pro driver does not support AutoTranslate.
  skip_if(Sys.getenv("ODBC_DRIVERS_VINTAGE") != "OEM")

  df <- data.frame(
    var_char_col = c("kanin", "r\u00e6ven", "\u00e5lens", "\u00f8rred"),
    col = 1
  )
  names(df)[2] <- "b\u00f8vs"

  conn <- test_con("SQLSERVER")
  withr::defer(dbDisconnect(conn))
  dbExecute(
    conn,
    "CREATE DATABASE deleteme_Danish_Norwegian_CI_AS COLLATE Danish_Norwegian_CI_AS"
  )
  withr::defer({
    dbExecute(conn, "USE tempdb")
    dbExecute(conn, "DROP DATABASE deleteme_Danish_Norwegian_CI_AS")
  })
  dbExecute(conn, "USE deleteme_Danish_Norwegian_CI_AS")
  dbExecute(conn, "CREATE SCHEMA testschema")

  check_roundtrip <- function(con, table) {
    id <- DBI::Id(
      catalog = "deleteme_Danish_Norwegian_CI_AS",
      schema = "testschema",
      table = table
    )
    dbWriteTable(con, id, df, field.types = c(var_char_col = "varchar(5)"))
    expect_identical(dbReadTable(con, id), df)

    # DBI's default make.names() converts names to the native encoding.
    res <- dbReadTable(con, id, check.names = FALSE)
    expect_identical(Encoding(names(res)[2]), "UTF-8")
    expect_identical(Encoding(res$var_char_col[-1]), rep("UTF-8", 3))

    # Also exercise SQLDescribeParam without dbWriteTable()'s column metadata.
    # Convert on the server to check which characters were actually stored.
    name <- dbQuoteIdentifier(con, id)
    dbExecute(
      con,
      paste("INSERT INTO", name, "VALUES (?, 2)"),
      params = list("r\u00e6ven")
    )
    sql <- paste(
      "SELECT CAST(var_char_col AS nvarchar(5)) FROM",
      name,
      "WHERE [b\u00f8vs] = 2"
    )
    expect_identical(dbGetQuery(con, sql)[[1]], "r\u00e6ven")
  }

  check_roundtrip(conn, "defaults")

  legacy <- test_con("SQLSERVER", encoding = "latin1", AutoTranslate = "no")
  withr::defer(dbDisconnect(legacy))
  dbExecute(legacy, "USE deleteme_Danish_Norwegian_CI_AS")
  check_roundtrip(legacy, "legacy")
})

test_that("DATETIME2 precision (#790)", {
  con <- test_con("SQLSERVER")

  seed <- as.POSIXlt("2025-01-25 18:45:39.395682")
  val <- seed + runif(500, min = 0, max = 1)
  df <- data.frame(dtm = val, dtm2 = val)

  tbl <- local_table(
    con,
    "test_datetime2_precision",
    df,
    field.types = list("dtm" = "DATETIME", "dtm2" = "DATETIME2(6)")
  )
  res <- DBI::dbReadTable(con, tbl)
  expect_equal(
    as.POSIXlt(df[[2]])$sec,
    as.POSIXlt(res[[2]])$sec,
    tolerance = 1E-7
  )
})

test_that("DATETIMEOFFSET", {
  con <- test_con("SQLSERVER")
  # Relies on DATETIMEOFFSET handling present in the PRO engineering build
  # (1.5.44.0044) where issue related to `DATETIMEOFFSET` handling was
  # specifically addressed
  drv <- DBI::dbGetInfo(con)$driver.version
  skip_if(
    identical(Sys.getenv("ODBC_DRIVERS_VINTAGE"), "PRO") &&
      length(drv) == 1 &&
      nzchar(drv) &&
      numeric_version(drv) < numeric_version("1.5.44.0044"),
    sprintf("PRO driver %s is older than engineering build 1.5.44.0044", drv)
  )

  # Test writing strings to a `DATETIMEOFFSET` target and reading it back as
  # POSIXct with properly recorded offset.
  df <- data.frame(
    tz_char = rep("2025-05-10 19:35:03.123 -02:00", 3),
    tz = rep("2025-05-10 19:35:03.123 -02:00", 3)
  )

  tbl_name <- "test_datetimeoffset"
  tbl <- local_table(
    con,
    tbl_name,
    df,
    field.types = list("tz_char" = "VARCHAR(50)", "tz" = "DATETIMEOFFSET"),
    overwrite = TRUE
  )
  res <- DBI::dbReadTable(con, tbl)
  expect_s3_class(res[[2]], "POSIXct")
  expect_equal(
    as.double(res[[2]][1] - as.POSIXct(res[[1]][1]), units = "hours"),
    2,
    tolerance = 1E-4
  )

  # Test writing POSIXct to a `DATETIMEOFFSET` target
  tbl_name <- "test_datetimeoffset2"
  df <- data.frame(
    tz = c(
      as.POSIXct("2022-04-01 12:00:00", tz = "Europe/Stockholm"),
      as.POSIXct("2022-04-01 13:00:00", tz = "Europe/Stockholm")
    )
  )
  tbl <- local_table(
    con,
    tbl_name,
    df,
    field.types = list("tz" = "DATETIMEOFFSET"),
    overwrite = TRUE
  )
  # This result comes back as POSIXct in the timezone of the connection --- UTC in this case
  # However difftime can handle subtracting POSIXct with different timezones.
  res <- DBI::dbReadTable(con, tbl)
  expect_true(all(df$tz - res$tz == 0))
})

test_that("package:odbc roundtrip test", {
  test_roundtrip(test_con("SQLSERVER"))
})

test_that("Mixed success multiple result-sets (#924)", {
  con <- test_con("SQLSERVER")

  df <- data.frame(ID = LETTERS[1:10])

  tbl <- local_table(con, "test_mixed_success_param_retrieval", df)
  res <- DBI::dbGetQuery(
    con,
    "SELECT * FROM test_mixed_success_param_retrieval WHERE ID = ?",
    params = list(c("A", "B", "C"))
  )
  expect_equal(nrow(res), 3)
  res <- DBI::dbGetQuery(
    con,
    "SELECT * FROM test_mixed_success_param_retrieval WHERE ID = ?",
    params = list(c("Z", "A", "B", "C"))
  )
  expect_equal(nrow(res), 3)
  res <- DBI::dbGetQuery(
    con,
    "SELECT * FROM test_mixed_success_param_retrieval WHERE ID = ?",
    params = list(c("A", "Z", "B", "C"))
  )
  expect_equal(nrow(res), 3)
  res <- DBI::dbGetQuery(
    con,
    "SELECT * FROM test_mixed_success_param_retrieval WHERE ID = ?",
    params = list(c("A", "B", "C", "Z"))
  )
  expect_equal(nrow(res), 3)
})

test_that("Table-valued parameters", {
  # PRO Driver does not, at this time, handle TVPs.
  # In particular, `SQLDescribeParam`
  # applied to the TVP param does *not* return
  # SQL_SS_TABLE
  skip_if(Sys.getenv("ODBC_DRIVERS_VINTAGE") != "OEM")
  con <- test_con("SQLSERVER")
  dbExecute(
    con,
    "CREATE TYPE tvp_param AS TABLE (col0 INT, col1 BIGINT, col2 VARCHAR(MAX), col3 VARCHAR(MAX), col4 VARCHAR(MAX));"
  )
  # tvp is second argument to sproc
  dbExecute(
    con,
    "CREATE PROCEDURE tvp_test(@p0 INT, @p1 tvp_param READONLY, @p2 NVARCHAR(MAX)) AS
                  BEGIN
                    SET NOCOUNT ON;
                    SELECT @p0 as p0, col0, col1, col2, col3, col4, @p2 as p2
                    FROM @p1
                    ORDER BY col0;
                    RETURN 0;
                  END"
  )
  # a second sproc that takes the tvp as the first argument
  dbExecute(
    con,
    "CREATE PROCEDURE tvp_test2(@p0 tvp_param READONLY, @p1 INT, @p2 NVARCHAR(MAX)) AS
                  BEGIN
                    SET NOCOUNT ON;
                    SELECT @p1 as p0, col0, col1, col2, col3, col4, @p2 as p2
                    FROM @p0
                    ORDER BY col0;
                    RETURN 0;
                  END"
  )
  on.exit({
    dbExecute(con, "DROP PROCEDURE tvp_test")
    dbExecute(con, "DROP PROCEDURE tvp_test2")
    dbExecute(con, "DROP TYPE tvp_param")
  })

  df.param <- data.frame(
    int = 1:10,
    bigint = 1:10,
    vrchr = rownames(mtcars)[1:10],
    vrchr2 = as.character(iris$Species[1:10]),
    vrchr3 = LETTERS[1:10]
  )
  res <- dbGetQuery(
    con,
    "{ CALL tvp_test(?, ?, ?) }",
    params = list(100, df.param, "Lorem ipsum dolor sit amet")
  )

  expected <- cbind(
    data.frame("p0" = as.integer(100)),
    df.param,
    data.frame("p2" = "Lorem ipsum dolor sit amet")
  )
  colnames(expected) <- c("p0", "col0", "col1", "col2", "col3", "col4", "p2")
  expected$col1 <- bit64::as.integer64(expected$col1)
  expect_identical(res, expected)

  res <- dbGetQuery(
    con,
    "{ CALL tvp_test2(?, ?, ?) }",
    params = list(df.param, 100, "Lorem ipsum dolor sit amet")
  )
  expect_identical(res, expected)
})

# #952: Binding date types that may have INTSXP OR REALSXP storage
test_that("Variable date type storage", {
  con <- test_con("SQLSERVER")
  tbl_name <- "datevariablestoragetest"
  # INTSXP storage
  data <- data.frame(
    "dates" = seq.Date(
      from = as.Date("2020-01-01"),
      to = as.Date("2020-01-02"),
      by = "1 day"
    ),
    "dtms" = seq.POSIXt(
      from = as.POSIXct("2020-01-01", tz = "UTC"),
      to = as.POSIXct("2020-01-02", tz = "UTC"),
      length.out = 2L
    )
  )
  # REALSXP storage
  data_real <- data.frame(
    "dates" = c(as.Date("2020-01-01"), as.Date("2020-01-02")),
    "dtms" = c(
      as.POSIXct("2020-01-01", tz = "UTC"),
      as.POSIXct("2020-01-02", tz = "UTC")
    )
  )
  # 1. Writing both should succeed
  # 2. They should both come back with REALSXP storage
  local_table(con, tbl_name, data)
  res <- dbReadTable(con, tbl_name)
  expect_identical(data_real, res)

  DBI::dbWriteTable(con, tbl_name, data_real, overwrite = TRUE)
  res <- dbReadTable(con, tbl_name)
  expect_identical(data_real, res)
})

test_that("Recycling in dbBind works (#491)", {
  dat_in <- data.frame(
    id = 1000:1004,
    timestamp = sprintf("2022-04-01 12:00:%02d -04:00", 1:5)
  )
  dat_expect <- subset(dat_in, id %in% 1003:1004) |>
    transform(timestamp = as.POSIXct(timestamp, tz = "America/New_York"))
  rownames(dat_expect) <- NULL

  con <- test_con("SQLSERVER")
  # Relies on the PRO engineering build (1.5.49.0049) fix for binding multiple
  # parameters of length > 1 (parameter recycling, #491).
  drv <- DBI::dbGetInfo(con)$driver.version
  skip_if(
    identical(Sys.getenv("ODBC_DRIVERS_VINTAGE"), "PRO") &&
      length(drv) == 1 &&
      nzchar(drv) &&
      numeric_version(drv) < numeric_version("1.5.49.0049"),
    sprintf("PRO driver %s is older than engineering build 1.5.49.0049", drv)
  )
  tbl_name <- local_table(
    con,
    "recyclingtemptable",
    dat_in,
    field.types = c(id = "int", timestamp = "DATETIMEOFFSET")
  )

  res <- dbSendStatement(
    con,
    paste(
      "select * from ",
      tbl_name,
      " where id = ? and timestamp > ? order by id"
    )
  )
  expect_silent(dbBind(
    res,
    list(1003:1004, "2022-04-01 12:00:02.000000 +00:00")
  ))
  expect_silent(ret <- dbFetch(res))
  dbClearResult(res)
  attr(ret$timestamp, "tzone") <- attr(dat_expect$timestamp, "tzone")
  expect_equal(ret, dat_expect)

  res <- dbSendStatement(
    con,
    paste(
      "select * from ",
      tbl_name,
      " where id = ? and timestamp > ? order by id"
    )
  )
  expect_error(
    # different lengths: 3 and 2
    dbBind(res, list(1003:1005, rep("2022-04-01 12:00:02.000000 +00:00", 2))),
    "Can't recycle .*"
  )
  dbClearResult(res)
})
