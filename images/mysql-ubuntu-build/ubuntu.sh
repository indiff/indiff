#!/bin/bash
set -euxo pipefail

target="$1"
case "$target" in
    mysql|fbmysql|percona|mariadb|alisql|maxscale|demo) ;;
    *) echo "Unsupported build target: $target" >&2; exit 1 ;;
esac

apt-get update
apt-get install -y --no-install-recommends \
    autoconf autoconf-archive automake autopoint bc bison build-essential \
    bzip2 ca-certificates curl file flex gawk gcc-16 g++-16 gettext git gperf \
    help2man libaio-dev libcap-dev libexpat1-dev libgmp-dev libicu-dev \
    libjemalloc-dev libltdl-dev liblzma-dev libmpc-dev libmpfr-dev \
    libncurses-dev libnuma-dev libpam0g-dev libreadline-dev libssl-dev \
    libsystemd-dev libtirpc-dev libtool libtool-bin libudev-dev m4 \
    ninja-build patch perl pkg-config python3 python3-pip rsync \
    tar tcl texinfo tree unzip wget xz-utils zip zlib1g-dev zstd groff-base

curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal
export PATH="$HOME/.cargo/bin:$PATH"
cargo install mold
ln -sf mold "$HOME/.cargo/bin/ld.mold"
ln -sf mold "$HOME/.cargo/bin/ld64.mold"

# https://github.com/indiff/gcc-build/releases/download/gcc-17.0.0-202612280904/gcc-ubuntu-x86-20261228_082332.tar.xz

# curl -sLo /opt/gcc-ubuntu-x86-20261229_090345.tar.xz https://github.com/indiff/gcc-build/releases/download/gcc-17.0.0-202612290938/gcc-ubuntu-x86-20261229_090345.tar.xz
# tar -xvf /opt/gcc-ubuntu-x86-20261229_090345.tar.xz -C /opt

mkdir -p /opt/gcc-indiff/{bin,include,lib,lib64} /opt/mold/bin
ln -s /usr/bin/gcc-16 /opt/gcc-indiff/bin/gcc
ln -s /usr/bin/g++-16 /opt/gcc-indiff/bin/g++
ln -s "$HOME/.cargo/bin/mold" /opt/gcc-indiff/bin/mold
ln -s "$HOME/.cargo/bin/ld.mold" /opt/gcc-indiff/bin/ld.mold
ln -s "$HOME/.cargo/bin/mold" /opt/mold/bin/mold
cp -aL /usr/lib/x86_64-linux-gnu/libstdc++.so.6* /usr/lib/x86_64-linux-gnu/libgcc_s.so.1 /opt/gcc-indiff/lib64/

export PATH="/opt/gcc-indiff/bin:$PATH"
export CC=/opt/gcc-indiff/bin/gcc CXX=/opt/gcc-indiff/bin/g++
export LD_LIBRARY_PATH=/opt/gcc-indiff/lib64

printf 'int main() { return 0; }\n' | "$CXX" -x c++ - -fuse-ld=mold -o /tmp/compiler-check
/tmp/compiler-check
rm /tmp/compiler-check

curl -fsSL https://github.com/Kitware/CMake/releases/download/v4.5.1/cmake-4.5.1-linux-x86_64.tar.gz | tar -xz -C /opt
ln -s /opt/cmake-4.5.1-linux-x86_64/bin/cmake /usr/local/bin/cmake
ln -s /opt/cmake-4.5.1-linux-x86_64/bin/ctest /usr/local/bin/ctest
ln -s /opt/cmake-4.5.1-linux-x86_64/bin/cpack /usr/local/bin/cpack

git clone --filter=blob:none --depth 1 https://github.com/microsoft/vcpkg.git /opt/vcpkg
/opt/vcpkg/bootstrap-vcpkg.sh
export VCPKG_ROOT=/opt/vcpkg
mkdir -p /opt/vcpkg/downloads
# #10 2050.5 error: Reached maximum number of attempts, won't retry download from https://codeberg.org/jmoyer/libaio/releases/download/libaio-0.3.113/libaio-0.3.113.tar.gz.
# wget 'https://sourceforge.net/projects/chinamao/files/libaio-0.3.113.tar.gz/download' -O /opt/vcpkg/downloads/libaio-0.3.113.tar.gz
wget 'https://codeberg.org/jmoyer/libaio/releases/download/libaio-0.3.113/libaio-0.3.113.tar.gz' -O /opt/vcpkg/downloads/libaio-0.3.113.tar.gz

if [ "$target" = demo ]; then
    "$VCPKG_ROOT/vcpkg" install libedit readline rapidjson --triplet x64-linux --clean-after-build
elif [ "$target" = maxscale ]; then
    apt-get install -y --no-install-recommends unixodbc-dev
    curl -fsSL https://unofficial-builds.nodejs.org/download/release/v26.8.1/node-v26.8.1-linux-x64-glibc-217.tar.xz | tar -xJ -C /opt
    ln -s /opt/node-v26.8.1-linux-x64-glibc-217/bin/node /usr/local/bin/node
    ln -s /opt/node-v26.8.1-linux-x64-glibc-217/bin/npm /usr/local/bin/npm
    ln -s /opt/node-v26.8.1-linux-x64-glibc-217/bin/npx /usr/local/bin/npx
    "$VCPKG_ROOT/vcpkg" install openssl libaio --triplet x64-linux --clean-after-build
    "$VCPKG_ROOT/vcpkg" install \
        openssl 'curl[core,http2,http3,ssl,openssl,zstd]' 'libgnutls[nls,openssl]' \
        sqlite3 krb5 zstd libedit libuuid avro-c libssh pcre2 jansson \
        boost-system boost-filesystem boost-program-options boost-spirit boost-fusion boost-mpl \
        --triplet x64-linux-dynamic --clean-after-build
else
    "$VCPKG_ROOT/vcpkg" install \
        openssl 'curl[core,http2,http3,ssl,openssl,zstd]' snappy \
        'protobuf[core,libprotoc]' rapidjson numactl lmdb \
        --triplet x64-linux-dynamic --clean-after-build
    "$VCPKG_ROOT/vcpkg" install \
        ncurses zlib lz4 zstd bzip2 lzo libxml2 'libevent[openssl]' pcre2 \
        pkgconf mecab libaio libedit --triplet x64-linux --clean-after-build
fi

if [ "$target" = percona ]; then
    mkdir -p /opt/fbjemalloc/include /opt/fbjemalloc/lib
    cp -a /usr/include/jemalloc /opt/fbjemalloc/include/
    cp -aL /usr/lib/x86_64-linux-gnu/libjemalloc.so* /opt/fbjemalloc/lib/
fi

if [ "$target" != demo ]; then
    # https://github.com/unicode-org/icu/releases
    # https://github.com/unicode-org/icu/releases/download/release-79.1rc/icu4c-79.1rc-sources.tgz
    curl -fsSL https://github.com/unicode-org/icu/releases/download/release-79.1rc/icu4c-79.1rc-sources.tgz | tar -xz -C /tmp
    cd /tmp/icu/source
    ./configure --prefix=/usr/local/icu
    make -j"$(nproc)"
    make install
fi

apt-get clean
rm -rf /var/lib/apt/lists/* /tmp/icu
