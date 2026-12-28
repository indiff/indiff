FROM ubuntu:26.04

LABEL maintainer="indiff"
LABEL description="Ubuntu 26.04 build environment for MySQL-family projects"

ARG BUILD_TARGET
ARG CACHE_KEY
ENV DEBIAN_FRONTEND=noninteractive

COPY ubuntu.sh /tmp/ubuntu.sh
RUN bash /tmp/ubuntu.sh "${BUILD_TARGET}" && rm /tmp/ubuntu.sh

WORKDIR /workspace
ENV PATH=/opt/gcc-indiff/bin:$PATH
ENV LD_LIBRARY_PATH=/opt/gcc-indiff/lib64:/opt/gcc-indiff/lib
ENV CC=/opt/gcc-indiff/bin/gcc
ENV CXX=/opt/gcc-indiff/bin/g++
SHELL ["/bin/bash", "-c"]
CMD ["/bin/bash"]
