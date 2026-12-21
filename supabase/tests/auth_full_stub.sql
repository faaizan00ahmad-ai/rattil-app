-- Test only: the parts of Supabase Auth that supabase/demo_people.sql writes
-- (password columns, identities, pgcrypto in the extensions schema), added to
-- supabase_stub.sql's minimal auth.users. A real project already has them.
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
alter table auth.users
  add column instance_id uuid, add column aud text, add column role text,
  add column encrypted_password text, add column email_confirmed_at timestamptz,
  add column raw_app_meta_data jsonb, add column created_at timestamptz, add column updated_at timestamptz,
  add column confirmation_token text, add column email_change text,
  add column email_change_token_new text, add column recovery_token text;
create table auth.identities (
  id uuid primary key, user_id uuid not null references auth.users (id) on delete cascade,
  provider_id text not null, identity_data jsonb not null, provider text not null,
  last_sign_in_at timestamptz, created_at timestamptz, updated_at timestamptz,
  unique (provider_id, provider)
);
