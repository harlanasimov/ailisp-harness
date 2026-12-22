# Configuration and Priority (Chinese Overview)

This article is the Chinese entrance to [configuration.md](configuration.md). complete schema,
Domains, fields and merge rules are subject to the English document.

Configuration is verified by a declarative schema, usually with the following priorities:

1. schema default value;
2. shipped composition；
3. `:extends` parent profile;
4. current profile;
5. profile-local patches；
6. CLI `--patch` overlays。

Credentials must not be written to the profile as a raw secret; an environment variable reference or credential provider should be used.
Relative paths are resolved according to the directory where the referenced profile/patch is located, and explicit CLI patches are usually resolved according to the current directory.
