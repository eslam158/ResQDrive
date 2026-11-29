/// Epoch milliseconds in UTC.
///
/// The database stores every time as an `int` epoch-ms value (docs/01 §7).
/// `DateTime.now().millisecondsSinceEpoch` is already UTC-based, so no local
/// time is ever persisted.
int nowMs() => DateTime.now().millisecondsSinceEpoch;
