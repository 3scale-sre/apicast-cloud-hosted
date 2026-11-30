ARG IMAGE
FROM ${IMAGE}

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
# The SaaS-only rock is added additively instead.
COPY policies policies
COPY t t
COPY config config

RUN git config --global url.https://github.com/.insteadOf git://github.com/
RUN rover install

ENV APICAST_LOADED_ENVIRONMENTS=cloud_hosted

CMD ["bin/apicast"]
