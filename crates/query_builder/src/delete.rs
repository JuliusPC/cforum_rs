use sqlx::error::BoxDynError;
use sqlx::postgres::PgArguments;
use sqlx::{SqlSafeStr, SqlStr};

use crate::{HasArgs, assert_sql_safe, sql_string};

#[derive(Default, Debug)]
pub struct DeleteStatement {
    pub table: String,
    pub conditions: Vec<String>,

    pub args: PgArguments,
    pub args_count: usize,
}

impl HasArgs for DeleteStatement {
    fn args_mut(&mut self) -> (&mut PgArguments, &mut usize) {
        (&mut self.args, &mut self.args_count)
    }
}

impl DeleteStatement {
    pub fn new() -> Self {
        Default::default()
    }

    pub fn from(mut self, table: impl SqlSafeStr) -> Self {
        self.table = sql_string(table);
        self
    }

    pub fn and_where(mut self, condition: impl SqlSafeStr) -> Self {
        self.conditions.push(sql_string(condition));
        self
    }

    pub fn and_where_with_args<'q, T>(mut self, cond: impl SqlSafeStr, args: Vec<T>) -> Result<Self, BoxDynError>
    where
        T: sqlx::encode::Encode<'q, sqlx::Postgres> + sqlx::Type<sqlx::Postgres> + Send,
    {
        let cond = self.bind_placeholders(cond, args)?;

        self.conditions.push(cond);

        Ok(self)
    }

    pub fn build(&self) -> SqlStr {
        assert_sql_safe(self.build_string())
    }

    pub(crate) fn build_string(&self) -> String {
        let mut query = String::from("DELETE FROM ");
        query.push_str(&self.table);

        if !self.conditions.is_empty() {
            query.push_str(" WHERE ");
            query.push_str(&self.conditions.join(" AND "));
        }

        query
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::resolve_args;

    #[test]
    fn delete_without_condition() {
        let stmt = DeleteStatement::new().from("users").build();
        assert_eq!(stmt.as_str(), "DELETE FROM users");
    }

    #[test]
    fn delete_with_condition() {
        let stmt = DeleteStatement::new().from("users").and_where("name = 'John'").build();
        assert_eq!(stmt.as_str(), "DELETE FROM users WHERE name = 'John'");
    }

    #[test]
    fn delete_with_multiple_conditions() {
        let stmt = DeleteStatement::new()
            .from("users")
            .and_where("name = 'John'")
            .and_where("age > 25")
            .build();

        assert_eq!(stmt.as_str(), "DELETE FROM users WHERE name = 'John' AND age > 25");
    }

    #[test]
    fn delete_resolve_args_macro() {
        let mut stmt = DeleteStatement::new().from("users");
        let cond = resolve_args!(stmt, "name = $1 AND age > $2", "John", 25i32).unwrap();
        let stmt = stmt.and_where(cond);

        assert_eq!(stmt.build().as_str(), "DELETE FROM users WHERE name = $1 AND age > $2");
    }

    #[test]
    fn delete_with_condition_and_argument() {
        let stmt = DeleteStatement::new()
            .from("users")
            .and_where_with_args("name = $n", vec!["John"])
            .unwrap();

        assert_eq!(stmt.build().as_str(), "DELETE FROM users WHERE name = $1");
    }

    #[test]
    fn delete_where_with_args_multiple() {
        let stmt = DeleteStatement::new()
            .from("users")
            .and_where_with_args("name = $n AND city = $n", vec!["John", "Kiel"])
            .unwrap();

        assert_eq!(stmt.build().as_str(), "DELETE FROM users WHERE name = $1 AND city = $2");
    }

    #[test]
    fn delete_where_with_args_counter_runs_across_calls() {
        let stmt = DeleteStatement::new()
            .from("users")
            .and_where_with_args("name = $n AND city = $n", vec!["John", "Kiel"])
            .unwrap()
            .and_where_with_args("state = $n AND kind = $n", vec!["open", "call"])
            .unwrap();

        assert_eq!(
            stmt.build().as_str(),
            "DELETE FROM users WHERE name = $1 AND city = $2 AND state = $3 AND kind = $4"
        );
        assert_eq!(stmt.args_count, 4);
    }

    #[test]
    fn delete_where_with_args_rejects_mismatch() {
        let result = DeleteStatement::new()
            .from("users")
            .and_where_with_args("name = $n AND city = $n", vec!["John"]);

        assert!(result.is_err());
    }
}
