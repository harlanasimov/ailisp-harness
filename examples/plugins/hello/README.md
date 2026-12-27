# Hello Reference Plugin

`ailh-plugin-hello` is the reference example for the AILisp Harness plugin
protocol. It depends only on `ailh-kernel` and demonstrates:

- declarative plugin configuration (`:greeting`, `:recipient`, `:punctuation`)
  with string type checking and defaults;
- lifecycle hooks (`plugin-initialize`, `plugin-activate`, `plugin-deactivate`,
  `plugin-stop`, `plugin-unload`) and health reporting (`plugin-health`);
- named service registration (`:hello/greeting`, contract version `"1.0"`) in
  the kernel service registry;
- a scoped contribution (`:hello`/`:greeting`) attached to the plugin scope;
- typed event handling for `:hello/greet` events with optional `:recipient`
  data;
- a complete `plugin.sexp` manifest with version and Kernel compatibility,
  lifecycle entry points, dependencies, provided/consumed services and events,
  configuration requirements, capabilities, and permissions.

## Files

- `package.lisp` — package boundary and public exports.
- `hello.lisp` — plugin class, configuration, greeting service, lifecycle,
  contribution, event listener, health, and disposal.
- `plugin.sexp` — loadable manifest.

## Load through the bootstrap host plugin tree

The preferred composition model activates external plugins through a
bootstrap-host plugin tree row rather than manual catalog/kernel assembly:

```lisp
(asdf:load-system "ailh-plugin-hello")

(let* ((catalog (ailh-kernel:make-plugin-catalog
                 :descriptors
                 (ailh-kernel:discover-plugin-descriptors #P"examples/plugins/")))
       (manager (ailh-boot:make-composition-manager
                 :catalog catalog :seed-core-bundles nil))
       (profile (ailh-boot:make-profile
                 :id :hello-profile :version "1.0.0"
                 :bundles '()
                 :plugins (list (list :id :hello-row
                                      :plugin :hello
                                      :config '(:greeting "Hi"
                                                :recipient "Ada"
                                                :punctuation "?")))))
       (composition (ailh-boot:resolve-composition
                     manager profile :schema-domain :profile))
       (host (ailh-boot:make-bootstrap-host
              :catalog catalog
              :composition-manager manager
              :active-composition composition)))
  (unwind-protect
       (progn
         (ailh-boot:activate-composition manager composition :host host :start t)
         (let* ((kernel (ailh-boot:bootstrap-host-kernel host)))
           ;; Service registry resolution:
           (ailh-kernel:service-registry-resolve
            (ailh-kernel:kernel-service-registry kernel)
            ailh-plugin-hello:+greeting-service-id+)
           ;; Typed event response:
           (ailh-kernel:event-context-results
            (ailh-kernel:kernel-dispatch-event
             kernel ailh-plugin-hello:+greet-event-type+
             :data '(:recipient "Grace")))))
    (ailh-boot:bootstrap-shutdown host)))
```

The default greeting is `"Hello, AILisp Harness!"`. Override configuration in
the plugin row `:config` (`:greeting`, `:recipient`, `:punctuation`).

## Install and reference from a profile plugin row

Install the example into the local plugin store:

```sh
plugin_dir="$HOME/.ailisp-harness/plugins"  # or "$XDG_DATA_HOME/ailisp-harness/plugins"
ailisp-harness --plugin-dir "$plugin_dir" plugin add ./examples/plugins/hello
ailisp-harness --plugin-dir "$plugin_dir" plugin why hello
```

Reference it from a profile using the all-plugin composition model. Explicit
plugin-tree profiles discover external manifests from the default per-user
plugin store, while only active `:plugins` rows are loaded:

```lisp
(:id "hello-profile"
 :version "1.0.0"
 :configuration
 (:workspace-root "/path/to/workspace"
  :workspace-directory "/path/to/workspace"
  :session-directory "/path/to/sessions/"
  :start-plugins t)
 :bundles (:core-base)
 :plugins
 ((:id :hello-row
   :plugin :hello
   :config (:greeting "Hi" :recipient "Ada" :punctuation "?")
   :service-binding :hello/greeting)))
```

For an external plugin that replaces a protected service (security, execution,
approval, policy, capability, audit, session persistence, or execution backend
providers), add its plugin id to `:governance (:trusted-plugins (...))` and
declare the required permissions in `plugin.sexp`; otherwise composition/activation fails closed.
Publish a versioned kernel service contract from the plugin manifest. See
[`examples/mini-harness-profile/`](../../mini-harness-profile/README.md) for a
runnable profile-driven composition that binds this plugin's
`:hello/greeting` service and demonstrates protected-service fail-closed vs.
trusted-plugin authorization.

## Copying as a new plugin

Start a new example by copying this directory to `examples/plugins/<name>/` and
updating:

1. the package name in `package.lisp` and source files;
2. the ASDF system, `:pathname`, and component names in `ailh-*.asd` and
   `ailh.asd`/`ailh-tests.asd` if the new plugin is part of the repository test
   suite;
3. the `:id`, `:system`, `:factory`, description, version, Kernel compatibility, dependencies, lifecycle entry
   points, provided/consumed services and events, configuration requirements,
   capabilities, and permissions in `plugin.sexp`;
4. exported symbols and tests. Keep `:system` and `:dependencies` aligned with
   the systems whose APIs the plugin actually imports.
5. a profile `:plugins` row (with `:service-binding`, `:config`, and
   `:governance (:trusted-plugins (...))` when protected services are involved) to activate it
   through the bootstrap-host plugin tree.
