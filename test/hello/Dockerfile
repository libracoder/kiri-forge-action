FROM public.ecr.aws/docker/library/alpine:3.21
RUN echo hello-from-forge > /hello
COPY hello.txt /hello.txt
CMD ["cat", "/hello", "/hello.txt"]
