ARG IMAGE
FROM ${IMAGE}

USER root
WORKDIR /opt/app-root/src/

# libyaml-devel is required to build the lyaml rock during `rover install`; make is
# required by several rock builds. The product image ships neither.
RUN dnf install -y perl-App-cpanminus gcc git make libyaml-devel

COPY cpanfile cpanfile
RUN cpanm --notest --installdeps /opt/app-root/src/ || exit 0

# Keep the base image's Roverfile: it installs the apicast rockspec and its
# dependencies (including busted) into lua_modules. Overwriting it leaves the image
# unable to start `bin/apicast` and without the test dependencies.
COPY t t
COPY main.d main.d
COPY sites.d sites.d
COPY src src

RUN rover install

# `make busted` runs the image as uid 1001 and installs the test dependencies into
# lua_modules at run time. The tree is created by root above, so hand it over.
RUN chown -R 1001:0 /opt/app-root/src/lua_modules && \
    chmod -R g+w /opt/app-root/src/lua_modules

CMD ["bin/apicast"]
