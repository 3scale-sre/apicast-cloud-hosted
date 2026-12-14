#!/bin/bash
# Gate a candidate before it is published: run the image's own configuration test.
#
# The shared image-release producer runs this after building the production image, with
# IMAGE_REF pointing at the locally built tag, so the check exercises exactly what would be
# pushed. `make test` runs the same command on the development image; running it on the
# production target catches a dependency that only the dev target happens to carry.
#
#   IMAGE_REF=quay.io/3scale-sre/apicast-cloud-hosted:twemproxy-ci-1-abcdef123456 \
#     VARIANT=apicast hack/check-image.sh
set -euo pipefail

IMAGE=${IMAGE_REF:-${IMAGE:-}}
VARIANT=${VARIANT:-apicast}
if [ -z "${IMAGE}" ]; then
	echo "IMAGE_REF (or IMAGE) is required" >&2
	exit 1
fi

echo "checking ${VARIANT} image ${IMAGE}"
docker run --rm "${IMAGE}" bin/apicast --test --lazy
echo "${VARIANT} image answered its configuration test"
