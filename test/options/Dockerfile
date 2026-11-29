FROM mirror.gcr.io/library/alpine:3.21 AS base
ARG GREETING=unset
RUN echo "$GREETING" > /greeting

FROM base AS checked
# The secret's value is not written here: the step compares its SHA-256.
RUN --mount=type=secret,id=token test "$(sha256sum < /run/secrets/token | cut -c1-64)" = "d7e3ac7a4edbc4ba03dcaab39cab7fbf7070484722d4e49caa89f58368a1a226" && echo secret-ok > /secret-check
RUN --mount=type=secret,id=filetoken test "$(sha256sum < /run/secrets/filetoken | cut -c1-64)" = "fbf0eb904a9c292c896836dad71759d0f7a09aaf370145386f5c46c13eb33ccb" && echo file-secret-ok >> /secret-check
CMD ["cat", "/greeting", "/secret-check"]

FROM base AS unused
RUN echo this-stage-is-not-built > /unused
