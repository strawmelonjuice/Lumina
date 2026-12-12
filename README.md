# Lumina(/peonies) server

> Notice:
> This project lives on [Radicle](https://radicle.network/nodes/rosa.radicle.network/rad%3Az3KozhW4C7ykQoe65DX8yUUGEHcdA), it is mirrored to [a few places](https://sites.wisp.place/did:plc:jgtfsmv25thfs4zmydtbccnn/lumina-documentation/development/mirrors.html), but the main development happens on Radicle.
>
> Please report issues and contribute on Radicle or Tangled, you may also send me patches personally over email, adress listed on each commit sign-off I do.

Lumina is a project in development, as the short description says "Just trying out an old concept.". It is not in any
way ready for you to try. However, you are encouraged to contribute in any way!

Currently, as no stable is produced yet, code in the `main` branch can move fast, for bigger changes, feature branches
and forks are still prefered.


## Developing info

### Developing

Using the nix dev shell is recommended, as this ensures the environment is properly set.

> TIP:
>
> If you save a lot and prefer not to have the OTP Observer be restarted every time you save a file, try `unset LUMINA_DEBUG`.

```sh
lumina-dev:dev # Prepares your environment and builds/runs the server with file watching.
```

From `nix develop`, run `lumina-dev:test` for both SPA and instance tests (`lumina-dev:test-spa` / `lumina-dev:test-instance` individually), `lumina-dev:into-shipment` to export the Erlang shipment, and `lumina-dev:clean` to clean the backend and SPA build artifacts (not the database). Run `lumina-dev:list` to see all available flake scripts.

When running Lumina server in development mode, it automatically creates two accounts for you and one of those has an attached
post on the global timeline.

| Username  | Email             | Password         |
| --------- | ----------------- | ---------------- |
| testuser1 | test@lumina123.co | MyTestPassw9292! |
| testuser2 | test@lumina234.co | MyTestPassw9292! |


### Where to start

- [`lumina/backend/`](lumina/backend/) — the Gleam/Erlang server, including
  server-rendered components and PostgreSQL access.
- [`lumina/web/initialiser/`](lumina/web/initialiser/) — the browser app,
  built with Gleam and Lustre and compiled to JavaScript.
- [`db/migrations/`](db/migrations/) — the PostgreSQL schema and migrations.

The [documentation preview](https://sites.wisp.place/did:plc:jgtfsmv25thfs4zmydtbccnn/lumina-documentation/)

(tracks unmerged protocol refactorings, and may describe work not yet on `main`)

