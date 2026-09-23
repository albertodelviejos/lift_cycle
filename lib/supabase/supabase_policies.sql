-- Enable Row Level Security
ALTER TABLE IF EXISTS users ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS exercises ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS programs ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS session_types ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS workout_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS set_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS body_metrics ENABLE ROW LEVEL SECURITY;

-- Re-runnable: drop policies if they already exist
DROP POLICY IF EXISTS "Users can view own profile" ON users;
DROP POLICY IF EXISTS "Users can insert own profile" ON users;
DROP POLICY IF EXISTS "Users can update own profile" ON users;
DROP POLICY IF EXISTS "Users can delete own profile" ON users;
DROP POLICY IF EXISTS "Users can perform all operations on own exercises" ON exercises;
DROP POLICY IF EXISTS "Users can perform all operations on own programs" ON programs;
DROP POLICY IF EXISTS "Users can perform all operations on own session types" ON session_types;
DROP POLICY IF EXISTS "Users can perform all operations on own workout logs" ON workout_logs;
DROP POLICY IF EXISTS "Users can perform all operations on own set logs" ON set_logs;
DROP POLICY IF EXISTS "Users can perform all operations on own body metrics" ON body_metrics;

-- Users table policies
CREATE POLICY "Users can view own profile"
  ON users FOR SELECT
  USING (auth.uid() = id);

CREATE POLICY "Users can insert own profile"
  ON users FOR INSERT
  WITH CHECK (auth.uid() = id);

CREATE POLICY "Users can update own profile"
  ON users FOR UPDATE
  USING (auth.uid() = id)
  WITH CHECK (auth.uid() = id);

CREATE POLICY "Users can delete own profile"
  ON users FOR DELETE
  USING (auth.uid() = id);

-- Exercises table policies
CREATE POLICY "Users can perform all operations on own exercises"
  ON exercises FOR ALL
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

-- Programs table policies
CREATE POLICY "Users can perform all operations on own programs"
  ON programs FOR ALL
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

-- Session types table policies
CREATE POLICY "Users can perform all operations on own session types"
  ON session_types FOR ALL
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

-- Workout logs table policies
CREATE POLICY "Users can perform all operations on own workout logs"
  ON workout_logs FOR ALL
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

-- Set logs table policies
CREATE POLICY "Users can perform all operations on own set logs"
  ON set_logs FOR ALL
  USING (auth.uid() = (SELECT user_id FROM workout_logs WHERE id = workout_log_id))
  WITH CHECK (auth.uid() = (SELECT user_id FROM workout_logs WHERE id = workout_log_id));

-- Body metrics table policies
CREATE POLICY "Users can perform all operations on own body metrics"
  ON body_metrics FOR ALL
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);
