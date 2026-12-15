# APIcast Cloud Hosted

APIcast Cloud Hosted is the modified [APIcast](https://github.com/3scale/apicast) that is used as the [3scale SaaS](3scale.net) gateway. It also has an extra component, the *mapping-service*, a microservice used to fetch configuration from the API and serve them to the gateway. This extra microservice is required to lazy-load confgurations on use, due to the high number of tenants and services that exist in the 3scale SaaS.

## APIcast gateway

### Features

* IP Blacklist: Blacklist access to internal IP addresses to avoid users from accessing internal services.

* Disabled policies: Some policies are disabled in SaaS due to security or performance. The list of removed policies is:
  * rate_limit
  * token_introspection
  * 3scale_batcher
  * conditional
  * logging
  * retry
  * upstream_connection
  * liquid_context_debug
  * request_unbuffered

### Gateway Configuration

The SaaS APIcast gateway is configured like any installaton of APIcast, using [available configuration options](https://github.com/3scale/APIcast/blob/master/doc/parameters.md). The only special configuration is that `THREESCALE_PORTAL_ENDPOINT` needs to be pointed to the `mapping-service` microservice instead of the usual 3scale Portal API.

### Gateway exposed ports

The usual APIcast ports: 8080 for the gateway, 8090 for management and 9421 for metrics.

## Mapping Service

Mapping Service is a microservice that fetches configuration from the 3scale Portal API and serves it to the APIcast gateway.

### Mapping Service Configuration

| Varible                       | Default               | Purpose                                                                              |
|-------------------------------|-----------------------|--------------------------------------------------------------------------------------|
| API_HOST                      | N/A                   | The 3scale Portal endpoint. Defaults to `multitenant-admin.3scale.net`.              |
| MASTER_ACCESS_TOKEN           | N/A                   | Master token used to fetch APIcast configurations from 3scale Portal API.            |

As the Mapping Service is built on top of an APIcast, the APIcast config options for logging level, etc, are available.

### Mapping Service exposed ports

The Mapping Service exposes the service port on 8093 and the metrics port on 9421.

## Development

### Local test execution with docker

Within each directory (apicast/mappong-service) there is a Makefile with targets to execute tests locally inside a docker container to avoid having to install test dependencies on the local host

* Unit tests: `make busted`
* Integration tests: `make prove`

### Change the base APIcast image

Both images are built on the productized APIcast image that engineering builds (OSBS/brew).
`.github/image-recipe.json` is the only pin: `images[].base_inputs.IMAGE` holds the complete
reference — tag **and** digest — for both variants, and the top-level `Makefile` reads it, so a
local build and a published candidate cannot disagree.

The daily `base-inputs-bump` workflow does this automatically, through the shared
`3scale-sre/release-workflows` bump: when a newer build **from the supported stream** appears,
or the pinned tag's digest changes because Brew rebuilt it in place, it opens one pull request
that moves the pin in both images, labelled `automated/base-image-bump`. The recipe's
`base-image` update is `all_images`, so the two images cannot end up on different bases. The
stream is declared in the recipe (`3scale-2.16-stable`); every build above the pin is checked
against its `upstream_ref` label, so a build from another stream is reported and skipped
instead of becoming a pull request. `BREW_PULL_SECRET` is passed as the workflow's
`BASE_PULL_CONFIG`, which is what lets the selector read the product registry.
`apicast-test` and `mapping-service-test` build and test both images; when they pass, Tide
merges the pull request without a review approval.

There is no build counter: the shared producer tags candidates
`<variant>-ci-<run number>-<sha12>`, so a rebuild of the same base still gets a new, immutable
tag.

Changes by hand are still possible — edit `base_inputs.IMAGE` in the recipe (both images) with
the new tag and digest, for example when moving to another product stream.

## Pipelines

* A pull request runs `test.yaml` (`script-test`, `apicast-test`, `mapping-service-test`).
* A merge to `main` runs `image-release.yaml`, the shared `3scale-sre/release-workflows`
  producer. It publishes `apicast-ci-<run number>-<sha12>` and
  `mapping-service-ci-<run number>-<sha12>` after the recipe's check
  (`hack/check-image.sh`) passes against each built image. The Brew base is pulled with
  `BREW_PULL_SECRET`, passed to the producer as its `BASE_PULL_CONFIG`.
* A schedule runs `base-inputs-bump.yaml`, described above.

There are no `vX.Y.Z` release tags: delivery consumes the candidate, and production promotion
is the reviewed `ok-to-prod` path in `3scale-sre/3scale-saas`. Every candidate carries the base
it was built from in its `io.github.release-workflows.base-inputs` label, which is what the
promotion pull request shows as its `Base image` row (`IMAGE=1.26.0-89`).

## Base image

Both images are built `FROM` the reference in `.github/image-recipe.json`:

| Field | Default | Meaning |
|---|---|---|
| `base_inputs.IMAGE` | `brew.registry.redhat.io/rh-osbs/3scale-amp2-apicast-gateway-rhel8:1.26.0-89@sha256:83b9aa67…` | the engineering build to derive from, tag and digest |
| `REGISTRY` (Makefile) | `quay.io/3scale-sre` | where the derived images are published |

The images come from **OSBS/brew**, i.e. the `/rh-osbs` namespace, which is the same source the
3scale SaaS clusters already pull product images from. `brew.registry.redhat.io` is the
publicly resolvable name of that registry, which is why it is the pinned repository.

`make base-image-ref` prints the effective base reference, and every workflow that builds or
inspects it refuses to run without credentials for it.

## Build targets

Each image is built in two profiles from the same Dockerfile:

| Target | Contents | Used by |
|---|---|---|
| `build` (`--target production`, default) | the `production` Roverfile group only, the build toolchain removed, and no `t/` | `make push`, published images |
| `build-dev` (`--target dev`) | production plus the `testing`/`development` groups and the test suite | `make test`, `make prove`, `make busted` |

The base Roverfile declares all three groups and `rover install` installs every one of them
by default, so without the split the gateway image ships test tooling it never uses. The
production image is verified to start (`bin/apicast --test --lazy`) with the production group
alone.

The production stage also removes `gcc`, `git`, `libyaml-devel` and `perl-App-cpanminus`,
which drops the image from 394 to 367 RPMs — every package present is a package that can be
signalled for a CVE. `make` stays on purpose: the base image's `perl` metapackage requires it
(via perl-ExtUtils-MakeMaker) and `openresty-resty` requires that metapackage, so removing it
takes ~125 perl packages and `resty` with it. A build guard fails if the toolchain returns or
if `perl-interpreter`, `openresty-resty` or `libyaml` goes missing.

Note this changes what the image *contains*, not its compressed size: removing packages in a
later layer leaves whiteouts, so the image does not get smaller.

## Required repository secrets

| Secret | Used for |
|---|---|
| `BREW_PULL_SECRET` | pulling the base image from the engineering registry |
| `REGISTRY_USER`, `REGISTRY_PASSWORD` | pushing to `quay.io/3scale-sre` |

`BREW_PULL_SECRET` holds a docker config for `brew.registry.redhat.io`, not a
username/password pair; the workflows write it to `~/.docker/config.json`. One credential
works for every image built from an `rh-osbs` base.

The former `DOCKERHUB_USERNAME` / `DOCKERHUB_TOKEN` secrets are no longer used; they held
quay credentials and are superseded by `REGISTRY_USER` / `REGISTRY_PASSWORD`.

The engineering registry is not reachable with the standard Red Hat pull secret that
`console.redhat.com` hands out, so a credential with access to the `rh-osbs` namespace is
required; it is provided as `BREW_PULL_SECRET`.

## Images

The apicast-cloud-hosted images are pushed to
[quay.io/3scale-sre/apicast-cloud-hosted](https://quay.io/repository/3scale-sre/apicast-cloud-hosted?tab=tags).
