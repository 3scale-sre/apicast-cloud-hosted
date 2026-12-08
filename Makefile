# Base image the derived images (apicast and mapping-service) are built on: the APIcast
# product image as built by engineering (OSBS/brew, rh-osbs namespace).
#
# The default is the publicly resolvable name so builds work from GitHub-hosted runners.
# On the corporate network the same backend is also served as
# registry-proxy.engineering.redhat.com, which does not resolve publicly; set the
# repository variable BASE_IMAGE_REPO to that name if you prefer it there.
BASE_IMAGE_REPO ?= $(or $(BASE_IMAGE_REPO_OVERRIDE),brew.registry.redhat.io/rh-osbs/3scale-amp2-apicast-gateway-rhel8)
BASE_IMAGE_TAG ?= 1.26.0-88
BASE_IMAGE_DIGEST ?= sha256:7ded550a737cf7bc729b7f18cfcd8b99329f88ee9520572f49abd694e7168bb5
# The tag is a build counter that can be rebuilt in place; the digest is what ships.
BASE_IMAGE ?= $(BASE_IMAGE_REPO):$(BASE_IMAGE_TAG)@$(BASE_IMAGE_DIGEST)
BUILD_INFO ?= 001
IMAGE_NAME ?= apicast-cloud-hosted
DOCKER ?= docker
REGISTRY ?= quay.io/3scale-sre
LOCAL_IMAGE_NAME ?= $(IMAGE_NAME):$(IMAGE_TAG)

# Effective base image reference; used by the CI preflight.
base-image-ref:
	@echo $(BASE_IMAGE)

# Echo the release name; release.yaml creates a GitHub release with this name when it is
# absent. Whether anything is published is decided by the registry tag (image-ref), not by
# this name.
release-name:
	@echo $(BASE_IMAGE_TAG)-$(BUILD_INFO)