FROM public.ecr.aws/docker/library/alpine:3.21 AS base
ARG GREETING=unset
RUN echo "$GREETING" > /greeting

FROM base AS checked
RUN --mount=type=secret,id=token test "$(cat /run/secrets/token)" = "s3cret-from-env" && echo secret-ok > /secret-check
CMD ["cat", "/greeting", "/secret-check"]

FROM base AS unused
RUN echo this-stage-is-not-built > /unused
