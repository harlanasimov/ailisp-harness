# Configuration and Priority

This document summarizes the configuration schema, domains, fields, and merge precedence.

Configuration is validated by a declarative schema. Precedence, from lowest to highest:

1. schema default value;
2. shipped composition;
3. `:extends` parent profile;
4. current profile;
5. profile-local patches;
6. CLI `--patch` overlays.

Credentials must not be written to a profile as raw secrets; use environment variable references or a credential provider. Relative paths resolve from the directory containing the referenced profile or patch; explicit CLI patches typically resolve from the current directory.
