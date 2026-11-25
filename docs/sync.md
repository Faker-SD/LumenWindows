# Vesper accounts and sync

A Vesper account keeps every device signed in to it the same: profiles (names,
pictures, PIN lock), settings, each profile's addons, Library, Continue
watching, follows, and Live TV sources. Code: `lib/core/sync/`.

## The server: a Supabase project

1. Make a free project at https://supabase.com.
2. SQL Editor, run:

```sql
create table public.vesper_sync (
  user_id uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  data jsonb not null,
  device text,
  updated_at timestamptz not null default now()
);
alter table public.vesper_sync enable row level security;
create policy "Each account reads and writes only its own copy"
  on public.vesper_sync for all
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);
```

3. Authentication, Sign In / Providers, Email: turn off "Confirm email".
   Accounts are made with a username (2026-11-24), which Vesper turns into an
   address on `users.vesper.invalid`, a domain that can never take mail, so
   there is nothing to confirm. Left on, a username cannot sign up.
4. Project Settings, API: copy the Project URL and the `anon` `public` key.

## Putting the server in Vesper

Either paste both in Settings, You, Account on each device, or build them in so
nobody types anything:

```
flutter build windows --release --no-tree-shake-icons --dart-define=VESPER_SYNC_URL=https://xxxx.supabase.co --dart-define=VESPER_SYNC_KEY=eyJ...
```

The anon key is public by design: the policy above is what keeps each account
to its own row.

## How merging works

Each device keeps the copy it last agreed with the account in
`sync_base.json`, beside the database. A change made on one side only wins,
removals included; a change made on both takes the newer, or the account's.
Another profile's things are merged when that profile is opened. Live TV
sources are only ever added by sync; a source removed on one device stays
removed there.

Never sent: downloads, kept addon replies, file paths, window places, hardware
choices, keys for other sites (TMDB, MDBList, Trakt) and the PIN.
