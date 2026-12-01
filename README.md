# Classic Forum

Classic Forum is the software behind the [SELFHTML Forum](https://forum.selfhtml.org/). Besides the
threaded forum itself it contains a blog, an event calendar, private messages, a collection of
quotes, the advent calendar, Atom/RSS feeds and an admin area.

Technically it is a single Rust binary built on [axum](https://github.com/tokio-rs/axum),
[sqlx](https://github.com/launchbadge/sqlx) and [askama](https://github.com/askama-rs/askama)
templates, with PostgreSQL as the only data store (background jobs run from a queue in the
database as well). The frontend is TypeScript and CSS, bundled with [Vite](https://vite.dev/)
into `static/`.

## Development setup (Ubuntu 26.04)

System packages:

```sh
sudo apt install build-essential pkg-config libssl-dev postgresql just
```

Install Rust via [rustup](https://rustup.rs/), then add the nightly toolchain (only needed for
`rustfmt`, the code itself builds on stable) and the sqlx CLI:

```sh
rustup toolchain install nightly --component rustfmt
cargo install sqlx-cli --no-default-features --features postgres,rustls
```

Install a current Node.js LTS, e.g. with [nvm](https://github.com/nvm-sh/nvm). For `just dev`
you also need [watchexec](https://github.com/watchexec/watchexec).

Create a database role for your user and the development database. The role needs `CREATEDB`
because the tests create their own databases:

```sh
sudo -u postgres createuser --createdb "$USER"
createdb cforum_dev
```

Create a `.env` in the repository root (it is ignored by git and read on startup):

```sh
echo "DATABASE_URL=postgresql:///cforum_dev?host=/var/run/postgresql
COOKIE_KEY=$(openssl rand -hex 32)
MAIL_TRANSPORT=file" > .env
```

`DATABASE_URL` points to the Unix socket so that Postgres' peer authentication is used; the
built-in default (`postgresql://localhost/cforum_dev`) goes through TCP and asks for a password.
`COOKIE_KEY` is required and must be at least 64 bytes long. With `MAIL_TRANSPORT=file` mails
are written to `./mails/` instead of being sent.

## Build and run

```sh
sqlx migrate run   # once, and again after pulling new migrations
just deps          # npm ci
just build         # frontend assets + cargo build
cargo run
```

Because `DATABASE_URL` is set, sqlx checks the queries against that database at compile
time, so the schema has to exist before the first build. On an empty database the build
fails with errors like `relation "jobs" does not exist`; run `sqlx migrate run` (it reads
`DATABASE_URL` from `.env`) to fix that. The server also applies pending migrations on
startup.

The forum is then available at <http://localhost:4001/>.
Set environment variables `PORT`, `LISTEN` and `BASE_URL` to change where it listens;
see `crates/core/src/config.rs` for all settings.

`just dev` does the same but rebuilds assets and restarts the server on changes.

For a release build use `just release`. The binary ends up in `target/release/cforum`; templates
are compiled in, but it expects the built assets in `./static` (`STATIC_DIR`) and stores uploads
in `./uploads` (`UPLOADS_DIR`).

## Creating an admin user

```sh
cargo run --bin cf-create-user -- <username> <email> --admin
```

The password (at least 12 characters) is prompted for interactively. Without `--admin` a regular
user is created, `--inactive` creates a deactivated one. Forums are then set up in the admin
area at `/admin`.

## Working on features

- Format Rust code with `cargo +nightly fmt` and frontend code with `npm run fmt`.
- `just check` runs clippy and the frontend checks (oxfmt, oxlint, TypeScript). CI treats
  clippy warnings as errors.
- `just test` runs the Rust tests (they need `DATABASE_URL`) and the vitest suite.
- New migrations: `sqlx migrate add -r <name>`, then fill in the `.up.sql` and `.down.sql`.
- sqlx checks queries against the database at compile time. CI builds without a database,
  so after adding or changing a query run `cargo sqlx prepare --workspace -- --all-targets`
  and commit the changes in `.sqlx/`.
- `scripts/pre-push.sh` runs all of the above. To run it before every push:

  ```sh
  ln -s ../../scripts/pre-push.sh .git/hooks/pre-push
  ```

## License

AGPL-3.0-or-later, see [LICENSE](LICENSE).
