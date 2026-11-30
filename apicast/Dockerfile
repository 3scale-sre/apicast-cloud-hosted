ARG IMAGE
FROM ${IMAGE} AS common

USER root
WORKDIR /opt/app-root/src/

RUN rm -rfv /opt/app-root/src/src/apicast/policy/{rate_limit,token_introspection,3scale_batcher,conditional,logging,retry,upstream_connection,liquid_context_debug,request_unbuffered}/apicast-policy.json
# libyaml-devel is required to build the lyaml rock during `rover install`; the
# product image does not ship it. make is required by several rock builds.
RUN dnf install -y perl-App-cpanminus gcc git make libyaml-devel

COPY cpanfile cpanfile
RUN cpanm --notest --installdeps /opt/app-root/src/ || exit 0

# NOTE: the base image ships Roverfile/Roverfile.lock that install the apicast rockspec
# and its dependencies. Overwriting them installs only the SaaS extra and leaves
# lua_modules without the apicast modules, so `bin/apicast --test` cannot start.
COPY policies policies
COPY config config

RUN git config --global url.https://github.com/.insteadOf git://github.com/
# Only the production group: the base Roverfile also declares testing (busted, luacov,
# jsonschema) and development (ldoc, lua-resty-repl, fifo) groups, which must not ship.
RUN rover install --only production

ENV APICAST_LOADED_ENVIRONMENTS=cloud_hosted

# Image used by the test targets: production dependencies plus the testing and
# development groups, and the Perl test suite.
FROM common AS dev

COPY t t
RUN rover install
RUN chown -R 1001:0 /opt/app-root/src/lua_modules && \
    chmod -R g+w /opt/app-root/src/lua_modules

# Image that is published: production dependencies only. Last stage, so it is the default.
FROM common AS production

# Strip the build toolchain. It is only needed to compile the rocks and install the perl
# dependencies, and every package present is a package that can be signalled for a CVE.
#
# `make` deliberately stays: the base image's `perl` metapackage requires it through
# perl-ExtUtils-MakeMaker and openresty-resty requires that metapackage, so removing make
# takes ~125 perl packages and resty with it. Dropping `git` is safe because the metapackage
# keeps perl-interpreter in place, which `bin/apicast` needs.
RUN dnf -y --disablerepo='*' remove gcc git libyaml-devel perl-App-cpanminus && \
    dnf clean all -y && rm -rf /var/cache/dnf

# Guard: fail the build if the toolchain comes back or if the runtime went missing.
RUN set -eux; \
    for p in gcc git libyaml-devel perl-App-cpanminus; do \
      if rpm -q "$p" >/dev/null 2>&1; then echo "FATAL: build-only package shipped: $p"; exit 1; fi; \
    done; \
    for p in perl-interpreter openresty-resty libyaml; do \
      rpm -q "$p" >/dev/null || { echo "FATAL: required package missing: $p"; exit 1; }; \
    done; \
    echo "no build-only packages present"

RUN chown -R 1001:0 /opt/app-root/src/lua_modules

CMD ["bin/apicast"]
