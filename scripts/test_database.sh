#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
# An isolated disposable database; never uses application credentials.
container="liftcycle-integrity-test-$$"
image="public.ecr.aws/supabase/postgres:17.6.1.167"
# Hosted CI runners can hit the public ECR anonymous pull limit.
if ! docker image inspect "$image" >/dev/null 2>&1; then
  if ! docker pull "$image"; then
    image="supabase/postgres:17.6.1.167"
    docker pull "$image"
  fi
fi
docker run -d --name "$container" -e POSTGRES_PASSWORD=local-test "$image" postgres -c config_file=/etc/postgresql/postgresql.conf >/dev/null
trap 'docker rm -f "$container" >/dev/null' EXIT
for attempt in {1..30}; do
  if docker exec "$container" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
psql_local() { docker exec -i "$container" psql -h 127.0.0.1 -U supabase_admin -d postgres -v ON_ERROR_STOP=1 "$@"; }
psql_local <<'SQL'
CREATE SCHEMA IF NOT EXISTS auth;
CREATE TABLE IF NOT EXISTS auth.users (id UUID PRIMARY KEY, email TEXT);
CREATE OR REPLACE FUNCTION auth.uid() RETURNS UUID LANGUAGE sql STABLE AS
  $$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::UUID $$;
SQL
psql_local < "${1:-lib/supabase/supabase_tables.sql}"
psql_local < lib/supabase/supabase_policies.sql
for migration in lib/supabase/migrations/*.sql; do psql_local < "$migration"; done
# Reapplying must also be safe. Reapply all of them, in order: reapplying one
# alone would bring back older versions of functions that later ones replace.
for migration in lib/supabase/migrations/*.sql; do psql_local < "$migration"; done
psql_local < test/database_integrity.sql

psql_local < lib/supabase/migrations/20260923_150000_nutrition.sql
psql_local < test/nutrition_integrity.sql

psql_local < test/meal_planning_integrity.sql

psql_local < test/diet_integrity.sql

psql_local < test/nutrition_target_integrity.sql

psql_local < test/training_offline_integrity.sql

psql_local < test/account_integrity.sql
