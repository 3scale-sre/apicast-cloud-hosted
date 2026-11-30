# Base image the derived images (apicast and mapping-service) are built on. It is the
# APIcast product image as built by engineering.
#
# registry-proxy.engineering.redhat.com is an internal name: it does not resolve from
# GitHub-hosted runners or from an un-VPN'd workstation. The same backend is reachable as
# brew.registry.redhat.io, so set the repository variable BASE_IMAGE_REPO to that alias
# wherever the internal name does not resolve. Nothing else changes.
BASE_IMAGE_REPO ?= $(or $(BASE_IMAGE_REPO_OVERRIDE),registry-proxy.engineering.redhat.com/rh-osbs/3scale-amp2-apicast-gateway-rhel8)
BASE_IMAGE_TAG ?= 1.26.0-84
BUILD_INFO ?= 001
IMAGE_NAME ?= apicast-cloud-hosted
DOCKER ?= docker
REGISTRY ?= quay.io/3scale-sre
LOCAL_IMAGE_NAME ?= $(IMAGE_NAME):$(IMAGE_TAG)

# Effective base image reference; used by the CI preflight.
base-image-ref:
	@echo $(BASE_IMAGE_REPO):$(BASE_IMAGE_TAG)

get-new-release:
	@hack/new-release.sh $(BASE_IMAGE_TAG)-$(BUILD_INFO)