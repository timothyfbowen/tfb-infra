# Improvements

Features and fixes we've decided we want but haven't built yet. Each entry
says why, and what exists today.

## Isolate apps on the shared PostgreSQL instance (before a second app)

**Why:** `pg-prod` (`live/prod`) is meant to host every app's database, but
nothing separates them yet. Users created through Cloud SQL's API are members
of `cloudsqlsuperuser`, and PostgreSQL lets every user connect to every
database by default, so one app's credentials could read another's data.

**Today:** no app uses the instance yet. tfblog is the first, with its own
database and user in a planned `live/tfblog` stack.

**Required before a second app joins:** give each app a non-superuser role
that owns only its database, and `REVOKE CONNECT ON DATABASE ... FROM
PUBLIC` on every database. Cloud SQL's API can't create non-superuser roles,
so this needs SQL run as an admin user (a migration step or a one-off job).
