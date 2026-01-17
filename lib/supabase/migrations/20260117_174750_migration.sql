-- Add user profile fields to users table
-- These are optional fields so existing rows remain valid.

ALTER TABLE IF EXISTS users
  ADD COLUMN IF NOT EXISTS sex TEXT,
  ADD COLUMN IF NOT EXISTS birth_date DATE,
  ADD COLUMN IF NOT EXISTS height_cm NUMERIC(6, 2);

-- Helpful indexes (optional, but nice for filtering/reporting later)
CREATE INDEX IF NOT EXISTS idx_users_birth_date ON users(birth_date);
