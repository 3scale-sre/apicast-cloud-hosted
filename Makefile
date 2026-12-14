# Base image the derived images (apicast and mapping-service) are built on: the APIcast
# product image as built by engineering (OSBS/brew, rh-osbs namespace).
#
# The pin lives in .github/image-recipe.json, which is what the shared image-release producer
# builds from and what the bump workflow rewrites; the Makefile reads it so a local build and
# a published candidate cannot disagree.
RECIPE ?= $(dir $(lastword $(MAKEFILE_LIST))).github/image-recipe.json
BASE_IMAGE := $(shell jq -r '.images[0].base_inputs.IMAGE' $(RECIPE))
IMAGE_NAME ?= apicast-cloud-hosted
DOCKER ?= docker
REGISTRY ?= quay.io/3scale-sre
IMAGE_TAG ?= dev
LOCAL_IMAGE_NAME ?= $(IMAGE_NAME):$(IMAGE_TAG)

# Effective base image reference; used by the CI preflight.
base-image-ref:
	@echo $(BASE_IMAGE)