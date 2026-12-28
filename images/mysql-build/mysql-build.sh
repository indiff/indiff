#!/bin/bash
# author: indiff
set -xe

find /opt/vcpkg/installed -name "*.so*"
find /opt/vcpkg/installed -name "*.a*"
PROTOC_BASENAME=$(basename $(find /opt/vcpkg/installed/x64-linux-dynamic/tools/protobuf -maxdepth 1 -name "protoc-*" | head -1))
#PROTOC_LIB_BASENAME=$(basename $(find /opt/vcpkg/installed/x64-linux-dynamic/lib -maxdepth 1 -name "libprotoc*.so*" | head -1))
LIBPROTOBUF_BASENAME=libprotobuf.so
chmod +x /opt/vcpkg/installed/x64-linux-dynamic/tools/protobuf/${PROTOC_BASENAME}

if [[ -z "$MYSQL_BRANCH" ]]; then
    git clone --filter=blob:none --depth 1 https://github.com/mysql/mysql-server.git server
else
    git clone --filter=blob:none --depth 1 https://github.com/mysql/mysql-server.git  -b $MYSQL_BRANCH server
fi

cd server
# git submodule update --init --recursive
# wget https://archives.boost.io/release/1.89.0/source/boost_1_89_0.tar.bz2
# cp boost_1_89_0.tar.bz2 extra/boost/
# grep -n 'BOOST_PACKAGE_NAME' cmake/boost.cmake || true
# sed -i 's/^SET(BOOST_PACKAGE_NAME.*)$/SET(BOOST_PACKAGE_NAME "boost_1_89_0")/' cmake/boost.cmake
# grep -n 'BOOST_PACKAGE_NAME' cmake/boost.cmake

#sed -i '/^[[:space:]]*#include[[:space:]]*<vector>[[:space:]]*$/a #include <cstdint>' extra/libcno/cno_huffman_generator.cc
# patch fix /workspace/server/strings/collations_internal.cc:553:22: error: no matching function for call t
# sed -i 's/hash\.find(\s*\(key\)\s*)/hash.find(std::to_string(\1))/g' /workspace/server/strings/collations_internal.cc
#sed -i 's/enum class Gtid_format : uint8_t {/enum Gtid_format {/g' /workspace/server/libs/mysql/gtid/gtid_format.h

DEPS_SRC="$VCPKG_ROOT/installed/x64-linux"
DEPS_DST="$MYSQL_INSTALL_PREFIX"
mkdir -p "$DEPS_DST"/{include,lib,lib64,tools}

# sync icu
rsync -a "/usr/local/icu/include/" "$DEPS_DST/include/" || true
rsync -a "/usr/local/icu/lib/"    "$DEPS_DST/lib/"    || true

# 2) 复制头文件与动态库（.so 与 .so.*）及 pkgconfig
rsync -a "$DEPS_SRC/include/" "$DEPS_DST/include/"
rsync -a --copy-links "$DEPS_SRC/lib/"      "$DEPS_DST/lib/"      || true
rsync -a --copy-links "$DEPS_SRC/lib64/"    "$DEPS_DST/lib64/"    || true
rsync -a --copy-links "$DEPS_SRC/tools/protobuf/"    "$DEPS_DST/tools/"    || true

DEPS_SRC="$VCPKG_ROOT/installed/x64-linux-dynamic"

rsync -a "$DEPS_SRC/include/" "$DEPS_DST/include/"
rsync -a --copy-links "$DEPS_SRC/lib/"      "$DEPS_DST/lib/"      || true
rsync -a --copy-links "$DEPS_SRC/lib64/"    "$DEPS_DST/lib64/"    || true
rsync -a --copy-links "$DEPS_SRC/tools/protobuf/"    "$DEPS_DST/tools/"    || true
        
rsync -a "/opt/gcc-indiff/include/" "$DEPS_DST/include/"
rsync -a --copy-links "/opt/gcc-indiff/lib64/"    "$DEPS_DST/lib64/"    || true

# 如果宿主镜像/系统有 /lib64/libjemalloc.so.1 同步到目标目录
if [ -f /lib64/libjemalloc.so.1 ]; then
    echo "Found /lib64/libjemalloc.so.1 on build host, copying to $DEPS_DST/lib64"
    mkdir -p "$DEPS_DST/lib64"
    cp -a /lib64/libjemalloc.so* "$DEPS_DST/lib64/" || true
    chmod 644 "$DEPS_DST/lib64"/libjemalloc.so* 2>/dev/null || true
fi

for d in lib lib64; do
    [[ -d "$DEPS_DST/$d/pkgconfig" ]] || mkdir -p "$DEPS_DST/$d/pkgconfig"
    rsync -a "$DEPS_SRC/$d/pkgconfig/" "$DEPS_DST/$d/pkgconfig/" 2>/dev/null || true
done

export CC="/opt/gcc-indiff/bin/gcc"
export CXX="/opt/gcc-indiff/bin/g++"
export CPPFLAGS="-I$DEPS_DST/include"
export LDFLAGS="-L/opt/gcc-indiff/lib64 -L$DEPS_DST/lib -L$DEPS_DST/lib64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH} -fuse-ld=mold"
export ACLOCAL_PATH=/usr/share/aclocal:${ACLOCAL_PATH:-}
git clone --filter=blob:none --depth 1 https://github.com/cyrusimap/cyrus-sasl.git
cd cyrus-sasl
autoreconf -fi
./configure --with-openssl="$DEPS_DST" --prefix="$DEPS_DST"
make -j$(nproc)
make install
cd ..

wget https://thrysoee.dk/editline/libedit-20260512-3.1.tar.gz
tar -zxvf libedit-20260512-3.1.tar.gz
cd libedit-20260512-3.1

./configure \
  --prefix=$DEPS_DST \
  --enable-readline-compat \
  --enable-static \
  --enable-shared

make -j$(nproc)
make install





unset CPPFLAGS
unset LDFLAGS



# 显示一下目录接口查看是否存在相关的 lib 和 include
# tree "$DEPS_DST"/{include,lib,lib64} | tee /workspace/deps_dst_tree.txt
tree "$DEPS_DST"/{include,lib,lib64} > /workspace/deps_mysql_dst_tree.txt

# build persona mysql
mkdir -p /workspace/server/build /workspace/server/boost
cd /workspace/server/build

# 供 CMake/ld 查找 vcpkg 拷贝到 /opt 的头文件与库
export CMAKE_PREFIX_PATH="$DEPS_DST${CMAKE_PREFIX_PATH:+:$CMAKE_PREFIX_PATH}"
export CMAKE_LIBRARY_PATH="$DEPS_DST/lib:$DEPS_DST/lib64${CMAKE_LIBRARY_PATH:+:$CMAKE_LIBRARY_PATH}"
export CMAKE_INCLUDE_PATH="$DEPS_DST/include${CMAKE_INCLUDE_PATH:+:$CMAKE_INCLUDE_PATH}"
export PKG_CONFIG_PATH="/usr/lib64/pkgconfig:/usr/share/pkgconfig:$DEPS_DST/lib/pkgconfig:$DEPS_DST/lib64/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"

# 链接期搜索路径(关键修复 -ljemalloc not found)
export LIBRARY_PATH="/opt/gcc-indiff/lib64:$DEPS_DST/lib:$DEPS_DST/lib64${LIBRARY_PATH:+:$LIBRARY_PATH}"
export LD_LIBRARY_PATH="/opt/gcc-indiff/lib64:$DEPS_DST/lib:$DEPS_DST/lib64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

rm -f /usr/bin/ld.mold
rm -f /usr/local/bin/ld.mold
ln -sf /opt/gcc-indiff/bin/mold /usr/bin/ld.mold
ln -sf /opt/gcc-indiff/bin/mold /usr/local/bin/ld.mold

# 避免外部 protobuf 干扰
# cmake ../server -DCONC_WITH_{UNITTEST,SSL}=OFF 
# -DWITH_UNIT_TESTS=OFF 
# -DCMAKE_BUILD_TYPE=Debug 
# -DWITHOUT_DYNAMIC_PLUGIN=ON -DWITH_SAFEMALLOC=OFF -DWITH_SSL=bundled -DMYSQL_MAINTAINER_MODE=OFF -G Ninja

# WITH_PROTOBUF 调整 bundle
# -DCMAKE_TOOLCHAIN_FILE=/opt/vcpkg/scripts/buildsystems/vcpkg.cmake
# /opt/vcpkg/installed/x64-linux-dynamic/lib:
# -DCMAKE_CXX_FLAGS="-include cstdint -include cstddef
# -Uin_range
# remove -march=native
rsync -a /opt/vcpkg/installed/x64-linux/include/ $DEPS_DST/include/
rsync -a /opt/vcpkg/installed/x64-linux-dynamic/include/ $DEPS_DST/include/
unset PROTOC
cmake .. -G Ninja \
    -DCMAKE_INSTALL_PREFIX=$DEPS_DST \
    -DCMAKE_C_FLAGS=" -D__NO_STRING_INLINES -I$DEPS_DST/include -O2 -pipe -fPIC -DPIC " \
    -DCMAKE_CXX_FLAGS="-std=c++23 -Uin_range -include cstdint -include cstddef -D__NO_STRING_INLINES -I$DEPS_DST/include -O2 -pipe -fPIC -DPIC " \
    -DCMAKE_CXX_EXTENSIONS=OFF \
    -DCMAKE_EXE_LINKER_FLAGS="-L/opt/vcpkg/installed/x64-linux/lib -L/usr/lib64 -L$DEPS_DST/lib -L$DEPS_DST/lib64 -Wl,--strip-all -Wl,--gc-sections -Wl,--no-as-needed -ldl" \
    -DCMAKE_SHARED_LINKER_FLAGS="-L/usr/lib64 -L$DEPS_DST/lib -L$DEPS_DST/lib64 -Wl,--strip-all -Wl,--gc-sections -Wl,--no-as-needed -ldl" \
    -DCMAKE_MODULE_LINKER_FLAGS="-L/usr/lib64 -L$DEPS_DST/lib -L$DEPS_DST/lib64 -Wl,--strip-all -Wl,--gc-sections -Wl,--no-as-needed -ldl" \
    -DCMAKE_LINKER_TYPE=MOLD \
    -DCMAKE_TOOLCHAIN_FILE="/opt/vcpkg/scripts/buildsystems/vcpkg.cmake" \
    -DVCPKG_TARGET_TRIPLET="x64-linux" \
    -DDEFAULT_CHARSET="utf8mb4" \
    -DDEFAULT_COLLATION="utf8mb4_0900_ai_ci" \
    -DFORCE_INSOURCE_BUILD=ON \
    -DWITH_LTO=ON \
    -DBUILD_CONFIG="mysql_release" \
    -DCMAKE_BUILD_TYPE="Release" \
    -DWITH_DEBUG=0 -DENABLE_GCOV=0 -DWITH_ASAN=0 -DWITH_TSAN=0 -DINSTALL_LAYOUT=STANDALONE -DWITH_EMBEDDED_SERVER=0 -DWITH_EXTRA_CHARSETS=all -DWITH_UNIT_TESTS=0 \
    -DMYSQL_MAINTAINER_MODE=0 \
    -DENABLED_LOCAL_INFILE=1 \
    -DENABLE_DTRACE=0 \
    -DWITH_GFLAGS=OFF \
    -DWITH_TOOLS=OFF \
    -DWITH_BENCHMARK_TOOLS=OFF \
    -DWITH_CORE_TOOLS=OFF \
    -DWITH_MYISAM_STORAGE_ENGINE=1 \
    -DWITH_ARCHIVE_STORAGE_ENGINE=OFF \
    -DWITH_BLACKHOLE_STORAGE_ENGINE=OFF \
    -DWITH_FEDERATED_STORAGE_ENGINE=OFF \
    -DWITH_EXAMPLE_STORAGE_ENGINE=ON \
    -DWITH_INNODB_MEMCACHED=ON \
    -DWITH_PERFORMANCE_SCHEMA=ON \
    -DWITH_ROUTER=OFF \
    -DWITH_BOOST="/workspace/server/extra/boost/boost_1_87_0" \
    -DWITH_MYSQLX=OFF \
    -DWITH_NDB=OFF \
    -DWITH_CNO=OFF \
    -DMSVC_CPPCHECK=OFF \
    -DMAX_INDEXES=128 \
    -DWITH_AUTHENTICATION_LDAP=OFF \
    -DWITH_RAPIDJSON=system -DWITH_EDITLINE=bundled \
    -DWITH_MYSQLX=0 -DWITH_NDBCLUSTER_STORAGE_ENGINE=OFF -DWITH_NDBMTD=OFF \
    -DWITH_LDAP=OFF -DWITH_SASL=OFF \
    -DWITH_EXT_BACKTRACE=OFF \
    -DWITH_LSAN=OFF -DWITH_ASAN=OFF -DWITH_TSAN=OFF -DWITH_UBSAN=OFF -DWITH_DEBUG=OFF -DWITH_LOCK_ORDER=OFF -DENABLED_PROFILING=OFF -DWITH_NUMA=OFF \
    -DWITH_KERBEROS=none \
    -DWITH_NDB_JAVA=0 \
    -DWITH_RAPID=0 \
    -DWITH_ROUTER=0 \
    -DWITH_UNIT_TESTS=0 \
    -DWITH_ICU=system \
    -DWITH_PROTOBUF=system  \
    -DPROTOBUF_INCLUDE_DIR="/opt/mysql/include" \
    -DPROTOBUF_LIBRARY="$DEPS_DST/lib/$LIBPROTOBUF_BASENAME" \
    -DPROTOBUF_PROTOC_EXECUTABLE="$VCPKG_ROOT/installed/x64-linux-dynamic/tools/protobuf/$PROTOC_BASENAME"  \
    -DPROTOBUF_PROTOC_LIBRARY="/opt/vcpkg/installed/x64-linux-dynamic/lib/libprotoc.so" \
    -DPROTOBUF_LITE_LIBRARY="/opt/vcpkg/installed/x64-linux-dynamic/lib/libprotobuf-lite.so" \
    -DWITH_LIBEVENT=system -DWITH_LZ4=system -DWITH_ZLIB=system -DWITH_ZSTD=system \
    -DCMAKE_INSTALL_RPATH='$ORIGIN/../lib64:$ORIGIN/../lib' \
    -DCMAKE_BUILD_RPATH='$ORIGIN/../lib64:$ORIGIN/../lib' \
    -DWITH_DOCS=OFF -DWITH_MAN_PAGES=OFF -DMYSQL_SERVER_SUFFIX="-indiff" 

    # -DPROTOBUF_LIBRARY="$DEPS_DST/lib/$LIBPROTOBUF_BASENAME" \
    # -DPROTOBUF_PROTOC_EXECUTABLE="$VCPKG_ROOT/installed/x64-linux-dynamic/tools/protobuf/$PROTOC_BASENAME"  \


# cmake .. -LH | tee /workspace/cmake-cache-vars-omysql-centos7.txt

# Ninja 默认详细，便于定位真实失败点
# 只会编译并安装最终产物(不会编译 tests)  [3343/4756]
cmake --build . -j"$(nproc)" --target install
cmake --install .

cd $DEPS_DST
rm -rf $DEPS_DST/sql-bench
rm -rf $DEPS_DST/man
rm -rf $DEPS_DST/mariadb-test
rm -rf $DEPS_DST/mysql-test
rm -rf $DEPS_DST/bin/mysqld-debug
rm -rf $DEPS_DST/sbin/mysqld-debug
rm -f $DEPS_DST/bin/mysqltest_safe_process
rm -f $DEPS_DST/bin/ps_mysqld_helper
rm -f $DEPS_DST/bin/ps-admin
rm -f $DEPS_DST/bin/mysqltest
rm -f $DEPS_DST/bin/mysqlxtest
rm -f $DEPS_DST/bin/mytap
rm -f $DEPS_DST/lib/*.a
rm -f $DEPS_DST/lib64/*.a

rm -rf $DEPS_DST/include/
# 2. 删除测试插件和测试二进制
rm -f $DEPS_DST/lib/plugin/component_test_*
rm -f $DEPS_DST/lib/plugin/libtest_*
rm -f $DEPS_DST/lib/plugin/ha_mock.so
rm -f $DEPS_DST/lib/plugin/mypluglib.so
rm -f $DEPS_DST/bin/mysql_client_test
rm -f $DEPS_DST/bin/mysql_test_event_tracking
rm -f $DEPS_DST/bin/mysql_keyring_encryption_test
# 3. 删除开发文件
rm -rf $DEPS_DST/lib/pkgconfig/ $DEPS_DST/lib64/pkgconfig/
rm -f $DEPS_DST/lib/*.la $DEPS_DST/lib64/*.la
rm -rf $DEPS_DST/share/aclocal/
rm -rf $DEPS_DST/lib/icu/*/Makefile.inc $DEPS_DST/lib/icu/*/pkgdata.inc
rm -rf $DEPS_DST/lib/icu/Makefile.inc $DEPS_DST/lib/icu/pkgdata.inc
# 4. 删除构建工具
rm -rf $DEPS_DST/tools/
rm -rf $DEPS_DST/lib64/mold/
# 5. 删除测试文档
rm -f $DEPS_DST/LICENSE-test $DEPS_DST/README-test
# 6. 删除 man 手册
rm -rf $DEPS_DST/share/man/
# 7. 删除冗余 lib64 中与 lib 重复的库
# (先确认 lib/ 中有同名文件再删)
for f in $DEPS_DST/lib64/libzstd.so*; do
    base=$(basename "$f")
    [ -e "$DEPS_DST/lib/$base" ] && rm -f "$f"
done


zip -r -q -9 /workspace/mysql-${BUILD_OS:-centos7}-x86_64-$MYSQL_BRANCH-$(date +'%Y%m%d_%H%M').xz .

# free memory
free -h
# sync
# echo 3 > /proc/sys/vm/drop_caches
# free -h && df -h

