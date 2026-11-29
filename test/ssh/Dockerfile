FROM mirror.gcr.io/library/alpine:3.21
RUN apk add --no-cache openssh-client
# The build can list the keys in the runner's SSH agent, for this step only.
RUN --mount=type=ssh ssh-add -l | grep -q forge-action-test-key && echo ssh-ok > /ssh-check
CMD ["cat", "/ssh-check"]
