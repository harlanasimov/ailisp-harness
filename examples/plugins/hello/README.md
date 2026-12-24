# Hello Reference Plugin

`ailh-plugin-hello` is the reference example for the AILisp Harness plugin
protocol. It depends only on `ailh-kernel` and demonstrates:

- declarative plugin configuration (`:greeting`, `:recipient`, `:punctuation`)
  with string type checking and defaults;
- lifecycle hooks (`plugin-initialize`, `plugin-start`, `plugin-stop`,
  `plugin-dispose`) and health reporting (`plugin-health`);
- context publication under `+greeting-service-key+` with a reversible effect;
- named service registration (`:hello/greeting`, contract version `"1.0"`) in
  the kernel service registry;
- a scoped contribution (`:hello`/`:greeting`) attached to the plugin scope;
- typed event handling for `:hello/greet` events with optional `:recipient`
  data;
- a complete `plugin.sexp` manifest with version, runtime minimum,
  manifest version, and service contract metadata.

## Files

- `package.lisp` — package boundary and public exports.
- `hello.lisp` — plugin class, configuration, greeting service, lifecycle,
  contribution, event listener, health, and disposal.
- `plugin.sexp` — loadable manifest.

## Load and use

From the repository root:

```lisp
(asdf:load-system "ailh-plugin-hello")

(let* ((catalog (ailh-kernel:make-plugin-catalog
                 :descriptors
                 (ailh-kernel:discover-plugin-descriptors #P"examples/plugins/")))
       (kernel (ailh-kernel:make-kernel)))
  (ailh-kernel:catalog-load-plugin catalog :hello :kernel kernel)
  (ailh-kernel:kernel-start kernel)
  ;; Context publication:
  (ailh-kernel:context-get (ailh-kernel:kernel-context kernel)
                           ailh-plugin-hello:+greeting-service-key+)
  ;; Service registry resolution:
  (ailh-kernel:service-registry-resolve
   (ailh-kernel:kernel-service-registry kernel)
   ailh-plugin-hello:+greeting-service-id+)
  ;; Typed event response:
  (ailh-kernel:event-context-results
   (ailh-kernel:kernel-dispatch-event
    kernel ailh-plugin-hello:+greet-event-type+
    :data '(:recipient "Ada"))))
```

The default greeting is `"Hello, AILisp Harness!"`. Override configuration with
`:initargs`:

```lisp
(ailh-kernel:catalog-load-plugin
 catalog :hello
 :initargs '(:greeting "Hi" :recipient "Ada" :punctuation "?"))
```

Or install the bundle into a local plugin store:

```sh
plugin_dir="${XDG_DATA_HOME:-$HOME/.local/share}/ailisp-harness/plugins"
ailisp-harness --plugin-dir "$plugin_dir" plugin add ./examples/plugins/hello
ailisp-harness --plugin-dir "$plugin_dir" plugin why hello
```

## Copying as a new plugin

Start a new example by copying this directory to `examples/plugins/<name>/` and
updating:

1. the package name in `package.lisp` and source files;
2. the ASDF system, `:pathname`, and component names in `ailh-*.asd` and
   `ailh.asd`/`ailh-tests.asd` if the new plugin is part of the repository test
   suite;
3. the `:id`, `:system`, `:factory`, description, version, service contracts,
   and source metadata in `plugin.sexp`;
4. exported symbols and tests. Keep `:depends-on` aligned with the systems whose
   APIs the plugin actually imports.
