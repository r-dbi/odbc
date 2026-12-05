#pragma once

#include <Rcpp.h>

#include "Iconv.h"
#include "condition.h"
#include "nanodbc.h"
#include "odbc_connection.h"
#include "r_types.h"

namespace odbc {

inline void signal_unknown_field_type(short type, const std::string& name) {
  const unsigned int BUFF_SIZE( 100 );
  char buf[ BUFF_SIZE ];
  std::snprintf(buf, BUFF_SIZE, "Unknown field type (%i) in column (%s)", type, name.c_str());
  signal_condition(buf, "odbc_unknown_field_type");
}

class odbc_error : public Rcpp::exception {
public:
  odbc_error(
      const nanodbc::database_error& e,
      const std::string& sql,
      Iconv& output_encoder)
      : Rcpp::exception("", false) {
    std::string m = std::string(e.what());
    if (sql != "") {
      m += "\n<SQL> '" + sql + "'";
    }
    // #432: [R] expects UTF-8 encoded strings but both nanodbc and sql are
    // encoded in the database encoding, which may differ from UTF-8
    message = Rf_translateChar(
        output_encoder.makeSEXP(m.c_str(), m.c_str() + m.length()));
  }
  const char* what() const NANODBC_NOEXCEPT { return message.c_str(); }

private:
  // #432: must be native encoded, as R expects native encoded chars for error msg
  std::string message;
};

class odbc_result {
public:
  struct param_data {
    std::map<short, std::vector<std::string>> strings_;
    std::map<short, std::vector<std::vector<uint8_t>>> raws_;
    std::map<short, std::vector<nanodbc::time>> times_;
    std::map<short, std::vector<nanodbc::timestamp>> timestamps_;
    std::map<short, std::vector<nanodbc::timestampoffset>> timestampoffsets_;
    std::map<short, std::vector<nanodbc::date>> dates_;
    std::map<short, std::vector<uint8_t>> nulls_;

    void push_back(short i, const nanodbc::timestamp& ts) {
      timestamps_[i].push_back(ts);
    };
    void push_back(short i, const nanodbc::timestampoffset& tso) {
      timestampoffsets_[i].push_back(tso);
    };
  };
  odbc_result(
      std::shared_ptr<odbc_connection> c, std::string sql, bool immediate);
  std::shared_ptr<odbc_connection> connection() const;
  std::shared_ptr<nanodbc::statement> statement() const;
  std::shared_ptr<nanodbc::result> result() const;
  void prepare();
  void describe_parameters(Rcpp::List const& x);
  void bind_list(Rcpp::List const& x, bool use_transaction, size_t batch_rows);
  Rcpp::DataFrame fetch(int n_max = -1);

  int rows_fetched();

  bool complete();

  bool active();

  void mark_user_cleared(); // dbClearResult(), as opposed to GC

  ~odbc_result();

private:
  std::shared_ptr<odbc_connection> c_;
  std::shared_ptr<nanodbc::statement> s_;
  std::shared_ptr<nanodbc::result> r_;
  std::string sql_;
  static const int seconds_in_day_ = 24 * 60 * 60;
  static const int seconds_in_hour_ = 60 * 60;
  static const int seconds_in_minute_ = 60;
  size_t rows_fetched_;
  int num_columns_;
  bool complete_;
  bool bound_;
  bool immediate_;
  bool user_cleared_;
  std::shared_ptr<Iconv> output_encoder_;
  std::shared_ptr<Iconv> column_name_encoder_;

  param_data buffers_;
  std::map<short, param_data> tvp_buffers_;

  void clear_buffers();
  void unbind_if_needed();

  // Private method - use only in constructor.
  // It will allocate nanodbc resources ( statement, result )
  // and call execute.
  void execute();

  template<typename T>
  void bind_columns(
      T& obj,
      r_type type,
      Rcpp::List const& data,
      short column,
      size_t start,
      size_t size,
      param_data& buffers);

  template<typename T>
  void bind_logical(
      T& obj,
      Rcpp::List const& data,
      short column,
      size_t start,
      size_t size,
      param_data& buffers);

  template<typename T>
  void bind_integer(
      T& obj,
      Rcpp::List const& data,
      short column,
      size_t start,
      size_t size,
      param_data& buffers);

  // We cannot use a sentinel for doubles becuase NaN != NaN for all values
  // of NaN, even if the bits are the same.
  template<typename T>
  void bind_double(
      T& obj,
      Rcpp::List const& data,
      short column,
      size_t start,
      size_t size,
      param_data& buffers);

  template<typename T>
  void bind_string(
      T& obj,
      Rcpp::List const& data,
      short column,
      size_t start,
      size_t size,
      param_data& buffers);

  template<typename T>
  void bind_raw(
      T& obj,
      Rcpp::List const& data,
      short column,
      size_t start,
      size_t size,
      param_data& buffers);

  template<typename T, typename SourceType>
  void bind_datetime(
      T& obj,
      Rcpp::List const& data,
      short column,
      size_t start,
      size_t size,
      param_data& buffers);

  template<typename T, typename SourceType>
  void bind_date(
      T& obj,
      Rcpp::List const& data,
      short column,
      size_t start,
      size_t size,
      param_data& buffers);

  template<typename T>
  void bind_time(
      T& obj,
      Rcpp::List const& data,
      short column,
      size_t start,
      size_t size,
      param_data& buffers);

  // When binding data.frames to
  // table valued parameters the `start` and `size`
  // arguments are ignored.  Instead, we bind each
  // column in a single SQLBindParameter operation.
  template<typename T>
  void bind_df(
      T& obj,
      Rcpp::List const& data,
      short column,
      size_t start,
      size_t size,
      param_data& buffers);

  // Convert the `double` value [R] timestamp into
  // a `nanodbc::timestamp` struct.  Will use
  // `cctz` library to make the conversion to
  // civil time.
  //
  // Returns the offset of the target timezone in
  // seconds *that is relevant at the time of the
  // converted value* (think daylight savings, etc).
  int as_timestamp(double value, unsigned long long factor, unsigned long long pad, const cctz::time_zone& tz, nanodbc::timestamp& ts);

  nanodbc::date as_date(double value);

  nanodbc::time as_time(double value);

  std::vector<std::string> column_names(nanodbc::result const& r);

  double as_double(nanodbc::timestampoffset const& ts);

  double as_double(nanodbc::timestamp const& ts);

  double as_double(nanodbc::date const& dt);

  Rcpp::List create_dataframe(
      std::vector<r_type> types, std::vector<std::string> names, int n);

  Rcpp::List resize_dataframe(Rcpp::List df, int n);

  void add_classes(Rcpp::List& df, const std::vector<r_type>& types);

  std::vector<r_type> column_types(Rcpp::List const& list);

  std::vector<r_type> column_types(nanodbc::result const& r);

  /// \brief Advance the `nanodbc::result` using `next_result`
  /// until we encounter a non-trivial (sub-)result.
  ///
  /// This is a compound operation.  It will iterate through
  /// all result sets in the `result`, via `next_result`, until we
  /// encounted one that has both a non trivial set of
  /// columns, as well as non trivial number of rows.  To establish the
  /// second we call `result::next()`.  Therefore when returning to the
  /// caller, the cursor has moved to the first row in the result
  /// set.
  /// \param r nanodbc::result Cursor is advanced in-situ.
  bool nextResultSet(nanodbc::result& r);

  Rcpp::List result_to_dataframe(nanodbc::result& r, int n_max = -1);

  /// \brief Safely gets data from the given column of the current rowset.
  ///
  /// There is a bug/limitation in ODBC drivers for SQL Server (and
  /// possibly others) which causes SQLBindCol() to never write
  /// SQL_NOT_NULL to the length/indicator buffer unless you also bind the
  /// data column. Since, any column can be unbound (think, for example
  /// columns coming after LONG data in the case of Microsoft's OEM
  /// ODBC driver) we also have to check for nullity after an attempt to
  /// nanodbc::get - this is when the null indicator gets set for unbound
  /// columns.  In the case when the null fallback is the same type
  /// as the data we are attempting to retrieve (int/NA_INTEGER,
  /// int64/NA_INTEGER64, double/NA_REAL, logical/NA_INTEGER), we can
  /// use the safe_get template below.  With others, for example
  /// std::string / NA_STRING, where the fallback is a SEXP, this
  /// check-for-nullity-after-get is coded directly in the assign_
  /// function.
  /// \param column short int position.
  /// \param fallback typename T value to use as fallback in case of null
  /// \param value nanodbc::result
  template <typename T>
  T safe_get(short column, T fallback, nanodbc::result& value);

  void assign_integer(
      Rcpp::List& out, size_t row, short column, nanodbc::result& value);
  void assign_integer64(
      Rcpp::List& out, size_t row, short column, nanodbc::result& value);
  void assign_double(
      Rcpp::List& out, size_t row, short column, nanodbc::result& value);

  // Strings may be in the server's internal code page, so we need to re-encode
  // in UTF-8 if necessary.
  void assign_string(
      Rcpp::List& out, size_t row, short column, nanodbc::result& value);

  // unicode strings are converted to UTF-8 by nanodbc, so we just need to
  // mark the encoding.
  void assign_ustring(
      Rcpp::List& out, size_t row, short column, nanodbc::result& value);

  void assign_datetime(
      Rcpp::List& out, size_t row, short column, nanodbc::result& value);
  void assign_date(
      Rcpp::List& out, size_t row, short column, nanodbc::result& value);
  void assign_time(
      Rcpp::List& out, size_t row, short column, nanodbc::result& value);

  void assign_logical(
      Rcpp::List& out, size_t row, short column, nanodbc::result& value);

  void
  assign_raw(Rcpp::List& out, size_t row, short column, nanodbc::result& value);

  /// \brief Helper method to infer the parameter length from a list
  /// of one or more parameters.
  ///
  /// Historically, we have used the length of the first parameter.  However
  /// with the introduction of TVPs, we can no longer do this, as in the event
  /// of a `data.frame` parameter, `Rf_length` is actually the number of columns.
  /// In addition, when the list of parameters includes a `data.frame`/TVP, the
  /// "number of rows" must be equal to one.
  ///
  /// To retain the historical behavior, we return the length of the first non
  /// `data.frame` parameter.
  /// \param x List of query parameters
  size_t get_parameter_rows(Rcpp::List const& x);

  /// \brief Interogate a (datetime) input column for time-zone and
  /// information.
  ///
  /// Method is used to determine if the data should be bound as
  /// `nanodbc::timestampoffset` (This is a SQL Server extended datatype), or
  /// `nanodbc::timestamp` (ODBC datatype).
  ///
  /// To be bound as the former, the target must be of SQL type `DATETIMEOFFSET`,
  /// and the input data must carry an accessible time-zone.
  /// \param obj This is a nanodbc object (statement or TVP) that carries
  ///            information about the target for the bound buffer.
  /// \param data This is [R] data.frame
  /// \param column The column number in the data frame that is to be bound
  /// \return A pair with the first element a boolean signifying if buffer
  ///         should be bound as `timestampoffset` and the second element the
  ///         timezone to be used.
  template<typename T>
  std::pair<bool, cctz::time_zone> get_tz_bind_info(
      T& obj,
      Rcpp::List const& data,
      short column);
};
} // namespace odbc
