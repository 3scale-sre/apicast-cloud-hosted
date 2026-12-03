.DEFAULT_GOAL := help

include ../Makefile

IMAGE_TAG ?= apicast-$(BASE_IMAGE_TAG)-$(BUILD_INFO)
DEV_IMAGE_TAG ?= $(IMAGE_TAG)-dev
LOCAL_IMAGE_NAME_DEV ?= $(IMAGE_NAME):$(DEV_IMAGE_TAG)


image-ref: ## echo the fully qualified image reference (release.yaml checks it before pushing)
	@echo $(REGISTRY)/$(LOCAL_IMAGE_NAME)


help: ## Print this help
	@awk 'BEGIN {FS = ":.*?## "} /^[a-zA-Z_-]+:.*?## / {printf "\033[36m%-30s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

build: ## build the published image (production dependencies only)
	$(DOCKER) build --build-arg IMAGE=$(BASE_IMAGE) --target production -t $(LOCAL_IMAGE_NAME) .

build-dev: ## build the image with the testing/development dependency groups
	$(DOCKER) build --build-arg IMAGE=$(BASE_IMAGE) --target dev -t $(LOCAL_IMAGE_NAME_DEV) .

test: build-dev ## Run the image
	$(DOCKER) run --rm $(LOCAL_IMAGE_NAME_DEV) bin/apicast --test --lazy

prove: build-dev ## Run blacklist tests
	$(DOCKER) run --rm -e TEST_NGINX_BINARY=openresty -e TEST_NGINX_SERVROOT=/tmp/servroot $(LOCAL_IMAGE_NAME_DEV) prove

push: build ## Push image to container registry
	$(DOCKER) tag $(LOCAL_IMAGE_NAME) $(REGISTRY)/$(LOCAL_IMAGE_NAME)
	$(DOCKER) push $(REGISTRY)/$(LOCAL_IMAGE_NAME)

help: ## Print this help
	@awk 'BEGIN {FS = ":.*?## "} /^[a-zA-Z_-]+:.*?## / {printf "\033[36m%-30s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

clean:
	rm -rf lua_modules .cache t/servroot .cpanm perl5 tmp
