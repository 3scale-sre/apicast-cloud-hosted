ARG IMAGE
FROM ${IMAGE} AS common

USER root
WORKDIR /opt/app-root/src/

# libyaml-devel is required to build the lyaml rock during `rover install`; make is
# required by several rock builds. The product image ships neither.
RUN dnf install -y perl-App-cpanminus gcc git make libyaml-devel

COPY cpanfile cpanfile
RUN cpanm --notest --installdeps /opt/app-root/src/ || exit 0

# Keep the base image's Roverfile: it installs the apicast rockspec and its
# dependencies into lua_modules. Overwriting it leaves the image unable to start
# `bin/apicast`.
COPY main.d main.d
COPY sites.d sites.d
COPY src src

RUN git config --global url.https://github.com/.insteadOf git://github.com/
# Only the production group; testing (busted) and development groups must not ship.
RUN rover install --only production

# Image used by the test targets: adds the testing/development groups that `make busted`
# needs, and the spec/minimal test material.
FROM common AS dev

# `make busted` mounts spec/.busted/bin at run time; only the prove suite ships here.
COPY t t
RUN rover install
RUN chown -R 1001:0 /opt/app-root/src/lua_modules && \
    chmod -R g+w /opt/app-root/src/lua_modules

# Image that is published: production dependencies only. Last stage, so it is the default.
FROM common AS production

RUN chown -R 1001:0 /opt/app-root/src/lua_modules

CMD ["bin/apicast"]
