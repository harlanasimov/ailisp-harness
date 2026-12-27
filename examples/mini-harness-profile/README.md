# Mini Harness Profile — Profile-Driven Host and Governance Demo

`mini-harness-profile` is the profile-driven variant of
[`mini-harness`](../mini-harness/README.md). Instead of passing bundles to
`bootstrap-load-core-plugin-bundles`, it composes the host from a validated
Profile and Composition Manager:

```lisp
(ailh-boot:make-profile
 :id :mini-harness-profile
 :version "1.0.0"
 :bundles '(:core-base :core-tools :core-model :core-observability)
 :plugins (list
           ;; external plugin row with configuration + service binding
           (list :id :hello-row
                 :plugin :hello
                 :config '(:greeting "Hi" :recipient "Mini Harness" :punctuation "!")
                 :service-binding :hello/greeting)
           ;; disable a row that a selected bundle enables
           (list :id :core/observability
                 :plugin :core/observability
                 :disabled t)
           ;; replace an in-memory backend row with the file backend
           (list :id :provider/content-memory
                 :plugin :provider/content-file
                 :replace t
                 :config '(:directory "/tmp/...")))
 :governance '(:trusted-plugins (:hello)))
(ailh-boot:resolve-composition manager profile)
(ailh-boot:activate-composition manager composition :host host :start t)
```

The `:hello` external descriptor is discovered from `examples/plugins/` with
`ailh-kernel:discover-plugin-descriptors`; `ailh-boot:make-composition-manager`
seeds the built-in core bundles while the catalog carries the external
descriptor.

## What it demonstrates

1. **Profile rows:** `:bundles`, `:plugins` rows, `:config`, and
   `:service-binding` (`:hello-row` binds `:hello/greeting`).
2. **`:disabled t`:** `:core/observability` is enabled by the
   `:core-observability` bundle but the profile row disables it, so it is not
   activated.
3. **`:replace t`:** `:provider/content-memory` is replaced by
   `:provider/content-file` with a `:directory` config, and the resolved
   `:content-store-backend` is a file content store.
4. **`:governance` and protected services:** an external descriptor providing
   the protected `:approval-service` contract with `:permissions (:approval)`
   is attempted twice:
   - without `:governance (:trusted-plugins ...)`, resolution/activation fails
     closed with `invalid-bootstrap-profile` /
     `bootstrap-protected-service-error`;
   - with `:governance (:trusted-plugins (:mini-harness-profile/protected-demo))`,
     the plugin activates and publishes the protected service.
5. **Real core services:** the main profile activates the core bundles and
   external hello plugin, resolves `:hello/greeting` and
   `:content-store-backend`, and then shuts the host down cleanly.

## Files

- `mini-harness-profile.asd` — ASDF system `mini-harness-profile`.
- `src/package.lisp` — package `mini-harness-profile` and public exports.
- `src/profile.lisp` — `mini-harness-profile-error`, `make-mini-profile`
  (`:bundles`/`:plugins` rows with `:disabled`, `:replace`,
  `:service-binding`, `:governance`), composition/host assembly, and
  `run-main-profile`.
- `src/protected.lisp` — external protected-service demo plugin, descriptor,
  profile with/without trusted governance, `run-protected-service-demo`.
- `src/main.lisp` — `run-app`.
- `run.lisp` — runnable SBCL script (registers ASDF definitions, loads the
  example, runs both demos, and removes its temporary artifact directory).

## Run

From the repository root:

```sh
sbcl --noinform --non-interactive --load examples/mini-harness-profile/run.lisp
```

Expected output:

```text
== profile-driven mini-harness ==
profile id: :MINI-HARNESS-PROFILE
plugins: 38
hello greeting: "Hi, Mini Harness!"
content backend type: AILH-CONTENT:FILE-CONTENT-STORE
disabled :core/observability loaded: NIL
trusted plugins: (:HELLO)
main profile host state after shutdown: :SHUTDOWN
== protected service governance ==
untrusted external protected plugin: FAIL-CLOSED (:COMPOSITION-VALIDATION)
  condition: AILH-BOOT:INVALID-BOOTSTRAP-PROFILE
  plugin: :MINI-HARNESS-PROFILE/PROTECTED-DEMO
  service: :APPROVAL-SERVICE (:APPROVAL)
  required permission: :APPROVAL
  trusted-p: NIL
  reason: Plugin row :PROTECTED-DEMO-ROW: External plugin :MINI-HARNESS-PROFILE/PROTECTED-DEMO requires explicit profile :TRUSTED-PLUGINS authorization to provide or replace protected service :APPROVAL-SERVICE.
trusted external protected plugin: AUTHORIZED
  governance trusted-plugins: (:MINI-HARNESS-PROFILE/PROTECTED-DEMO)
  plugin state: :ACTIVATED
  service: :APPROVAL-SERVICE (MINI-HARNESS-PROFILE:PROTECTED-APPROVAL-SERVICE)
profile mini-harness completed
```

## Customizing

- **Different external plugin:** add its descriptor directory to
  `discover-plugin-descriptors` and reference it with a `:plugins` row.
- **Different bundle set:** change `:bundles` in `make-mini-profile`; the
  composition fails closed when required services are missing.
- **Protected-service trust:** add an external plugin id to
  `:governance '(:trusted-plugins (...))` only after reviewing its
  `plugin.sexp` permissions. Built-in core plugins are trusted by construction.
