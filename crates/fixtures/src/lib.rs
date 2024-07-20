use jiff::Timestamp;
use jiff::tz::TimeZone;
use jiff_sqlx::DateTime;

mod accounts;
pub use accounts::UserBuilder;

fn now() -> DateTime {
    Timestamp::now().to_zoned(TimeZone::UTC).datetime().into()
}
