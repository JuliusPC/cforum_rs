UPDATE users SET admin = false WHERE admin IS NULL;

ALTER TABLE users
  ALTER COLUMN admin SET DEFAULT false,
  ALTER COLUMN admin SET NOT NULL;
