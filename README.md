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

Both apicast and mapping-service docker images are built on top of the productized apicast image (quay.io/3scale/rh-apicast). In the top Makefile of this project, `BASE_IMAGE_TAG` and `BASE_IMAGE_DIGEST` pin the engineering build the derived images are built from.

The daily `bump-base-image` workflow does this automatically: when a newer build **from the supported stream** appears, or the pinned tag's digest changes because Brew rebuilt it in place, it opens a pull request that moves both values, labelled `automated/base-image-bump`. The stream is the hardcoded `SUPPORTED_BRANCH` (`3scale-2.16-stable`); every build above the pin is checked against its `upstream_ref` label, so a build from another stream is reported and skipped instead of becoming a pull request. `BUILD_INFO` goes to `001` for a new base tag and advances by one when only the digest changed, so every derived tag is new. The `apicast-test` and `mapping-service-test` checks build and test both images; when they pass, Tide merges the pull request without a review approval. A newer build closes any older bump pull request first, and `/hold` on the pull request stops the merge.

Changes by hand are still possible:

* Move `BASE_IMAGE_TAG` to another engineering build (for example from 3scale 2.15 to 3scale 2.16 images) and `BASE_IMAGE_DIGEST` to that tag's digest.
* Increase the build number by changing the Makefile variable `BUILD_INFO`. This is used to force a rebuild of the image within the same apicast version.

## Pipelines

Pipelines are configured in GitHub Actions. There are two workflows.

* With every PR to the main branch, the test workflow will run.
* With each push to main, the release workflow will run. It will create new apicast-cloud-hosted images and a new release in the repo if a release with the same name does not yet exist, and mark it as the repository's latest release. The releases are named as `<apicast_productized_tag>-<build_info>`.

**Published tags are immutable.** Before pushing, `release.yaml` asks the registry whether the tag already exists (`hack/image-published.sh`); an existing tag is never overwritten, and a registry answer other than "present" or "absent" fails the job instead of guessing. A digest-only base change therefore has to move `BUILD_INFO`, which the bump workflow does.

Images are tagged as follows:

* APIcast gateway: `quay.io/3scale-sre/apicast-cloud-hosted:apicast-<base_image_tag>-<build_info>`
* Mapping Service: `quay.io/3scale-sre/apicast-cloud-hosted:mapping-service-<base_image_tag>-<build_info>`

## Base image

Both images are built `FROM` the APIcast product image produced by engineering. Three
variables in the top-level `Makefile` control it:

| Variable | Default | Meaning |
|---|---|---|
| `BASE_IMAGE_REPO` | `brew.registry.redhat.io/rh-osbs/3scale-amp2-apicast-gateway-rhel8` | engineering build registry (`rh-osbs`) |
| `BASE_IMAGE_TAG` | `1.26.0-87` | the engineering build to derive from |
| `BASE_IMAGE_DIGEST` | `sha256:97d82baf…` | digest of that build; Brew tags can be rebuilt in place |
| `REGISTRY` | `quay.io/3scale-sre` | where the derived images are pushed |

The images come from **OSBS/brew**, i.e. the `/rh-osbs` namespace, which is the same source
the 3scale SaaS clusters already pull product images from. `brew.registry.redhat.io` is the
publicly resolvable name of that registry, so it is the default and works from
GitHub-hosted runners. On the corporate network the same backend is also served as
`registry-proxy.engineering.redhat.com`, which has no public DNS record; to use it, set the
repository variable `BASE_IMAGE_REPO`:

```
BASE_IMAGE_REPO=registry-proxy.engineering.redhat.com/rh-osbs/3scale-amp2-apicast-gateway-rhel8
```

`make base-image-ref` prints the effective base reference, and both workflows refuse to run
without credentials for it.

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
