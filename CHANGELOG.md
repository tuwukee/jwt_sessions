## Unreleased

Changes:

 - warn when the HMAC signing key is shorter than 32 bytes
 - deprecate the `none` algorithm, which disables the signature verification; it will be removed in 4.0
 - add opt-in refresh token rotation: `rotate_refresh_tokens`, `refresh_token_grace_period` and `flush_on_refresh_token_reuse`
 - custom store adapters: for the refresh token rotation, implement `rotate_refresh` and return `refresh_version` from `fetch_refresh`
 - with the rotation on, a downgrade to an older version accepts the already used refresh tokens again
 - `refresh_version` is a reserved claim, it is no longer taken from `refresh_payload`

Docs:

 - README: quick start, setup guide, security checklist, all settings; API docs as YARD comments; SECURITY.md

## 3.5.1 (December 24, 2026)

Fixes:

 - remove trailing slashes from the Redis URL in linear time (a regex took quadratic time on a long run of slashes with Ruby < 3.2)

## 3.5.0 (December 24, 2026)

Security:

 - **Security fix** (severity: Medium). Refresh by access accepted an already used access token. See the [GitHub security advisory](https://github.com/tuwukee/jwt_sessions/security/advisories/GHSA-5qv4-9p7f-j7hj).

Changes:

 - `refresh_by_access_payload` rejects an already used access token, including retries and concurrent refreshes
 - after `flush_namespaced_access_tokens`, a session can be refreshed only with its refresh token
 - `flush_by_access_payload` rejects an already used access token
 - store adapters: `update_refresh` accepts `expected_access_uid:` (adapters without it keep working, without the concurrency check)
 - the Redis store finds the refresh token of a session without a namespace by its key, instead of scanning the database
 - the Redis store stops scanning once it finds the refresh token of a namespaced session
 - add the `scan_count` option of the Redis store (default 1000)
 - add `benchmark/sessions.rb`, a local benchmark of the session operations with Redis

Fixes:

 - return the token's own namespace when a refresh token is looked up across all namespaces in the memory store
 - `Session#valid_access_request?` looks up the refresh token in the session's store

## 3.4.3 (December 23, 2026)

Security:

 - **Security fix** (severity: Low). With the memory token store, `Session.flush_all` did not revoke refresh tokens of namespaced sessions. See the [GitHub security advisory](https://github.com/tuwukee/jwt_sessions/security/advisories/GHSA-mfgg-9wqv-c5hw) for details.

Fixes:

 - return the namespace of each refresh token from `all_refresh_tokens` of the memory store, the same way the Redis store does
 - do not raise `NameError` when the memory store drops an expired refresh token while listing the tokens

## 3.4.2 (December 21, 2026)

Fixes:

 - build a valid Redis URL when `JWTSessions.redis_url` or `REDIS_URL` ends with a slash after the database number
 - set Redis keys and their expiration in one step, so a key is never left without a TTL
 - escape glob characters in namespaces when scanning Redis keys
 - return the token's own namespace when a refresh token is looked up across all namespaces in Redis
 - point to `JWTSessions.token_store=` in the error raised when `redis-client` is missing

Support:

 - the Redis store adapter uses `HSET` with multiple fields instead of `HMSET`, which requires Redis 4.0 or newer

## 3.4.1 (December 1, 2026)

Security:

 - **Security fix** (severity: High). Affects versions up to 3.4.0. See the [GitHub security advisory](https://github.com/tuwukee/jwt_sessions/security/advisories/GHSA-57rx-5599-pcjv) for details.
 - `claimless_payload` must only be used with signature-verified tokens, which is now enforced by the gem

## 3.4.0 (November 16, 2026)

Support:

 - allow `jwt` 3.x (`>= 2.9, < 4`)
 - with `jwt` 3.x, HS512256 is not supported and ED25519 requires the `jwt-eddsa` gem; keep `jwt` below 3 to use HS512256

## 3.3.0 (October 13, 2026)

Fixes:

 - do not restore a flushed refresh token during a refresh; a refresh racing a flush now raises `Unauthorized`

Support:

 - `update_refresh` of a store adapter returns `false` when the refresh token no longer exists
 - test against Ruby 4.0 and Rails 8.0 / 8.1

## 3.2.4 (Septemper 21, 2024)

Support:

 - always pass token claims when verifying session

## 3.2.3 (Septemper 18, 2024)

Support:

 - add support for `jwt` to 2.9 version

## 3.2.2 (March 5, 2024)

Support:

 - upgrade `jwt` to 2.8 in dependencies
 - upgrade development dependencies

## 3.2.1 (September 11, 2023)

Support:

 - switched the positions of #should_check_csrf? and @_csrf_check in the code logic for the sake of minor perf improvement.

## 3.2.0 (June 20, 2023)

Features:

 - payload can be accessed without auth - it's going to be resolved into an empty hash.

## 3.1.1 (May 6, 2023)

Bugfixes:

- fix bug with flushing empty refresh tokens (Unsupported command argument type: NilClass (TypeError))

## 3.1.0 (February 18, 2023)

Features:

- rename `encryption_key=` to `signing_key=` (keep the alias for backward compatibility)

## 3.0.1 (December 28, 2022)

Support:

- fix bug with expire/expireat

## 3.0.0 (December 27, 2022)

Features:

- replace `redis` with `redis-client`
- add `pool_size` setting to support concurrency within `redis-client`'s connection pool

Support:

- upgrade `jwt` to 2.6 in dependencies

## 2.7.4 (August 31, 2022)

Support:

- compatibility with redis 5.0

## 2.7.3 (August 26, 2022)

Support:

- compatibility with jwt 2.5
- add rspec to development deps

## 2.7.2 (January 24, 2022)

Bugfixes:

- 2.7.1 version didn't include the correct patch

## 2.7.1 (January 22, 2022)

Bugfixes:

- Correctly init namespaced refresh tokens when fetching all tokens from Redis

## 2.7.0 (October 05, 2021)

Features:

- added redis_client setting to JWTSessions::StoreAdapters::RedisStoreAdapter

## 2.6.0 (June 01, 2021)

Features:

- added support for all Redis settings

Support:

- updated jwt to '>= 2.2.3'
- switched to redis scan when looking for keys
- removed extra gems from gemspec deps
- updated gems in dummy apps

## 2.5.2 (July 06, 2020)

Bugfixes:

- fixed `Using the last argument as keyword parameters is deprecated;` warnings

## 2.5.1 (April 20, 2020)

Features:

- added changelog

Bugfixes:

- fixed double exp key in payload

Support:

- moved decode error text to a constant within token class

## 2.5.0 (April 12, 2020)

Features:

- added new error class `JWTSessions::Errors::Expired`

## 2.4.3 (September 19, 2019)

Bugfixes:

- fixed lookup for refresh token for namespaced sessions

Support:

- updated sqlite to ~> 1.4 in `dummy_api`
- added 2.6.3 Ruby to CI
