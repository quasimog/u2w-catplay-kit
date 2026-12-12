#!/bin/bash
# A small OpenSSL for CatPlay (it only needs AES-128-CTR; pairing math is pure Rust on this chip).
# Same version and target as CatPlay's Dockerfile, but -Os and dozens of unused parts switched off.
set -e
cd /tmp && tar xzf /dl/openssl-3.3.1.tar.gz && cd openssl-3.3.1
CFLAGS="--sysroot=${SYSROOT} -Os -fPIC -march=armv7-a -mfpu=neon -mfloat-abi=hard -ffunction-sections -fdata-sections" \
./Configure linux-armv4 no-shared no-tests no-dso no-engine no-module no-legacy no-autoload-config no-comp \
  no-ct no-ocsp no-cms no-ts no-srp no-cmp no-rfc3779 no-ssl-trace no-sctp no-srtp no-nextprotoneg no-quic \
  no-dtls no-ssl3 no-tls1 no-tls1_1 no-docs no-apps \
  no-aria no-bf no-blake2 no-camellia no-cast no-des no-idea no-md4 no-mdc2 no-ocb no-rc2 no-rc4 no-rmd160 \
  no-scrypt no-seed no-siphash no-siv no-sm2 no-sm3 no-sm4 no-whirlpool no-gost no-ec2m no-argon2 no-cached-fetch \
  no-ui-console no-padlockeng no-capieng no-afalgeng no-uplink \
  --cross-compile-prefix=arm-linux-musleabihf- --prefix=/usr --openssldir=/etc/ssl --libdir=lib > /o/configure.log 2>&1
make -j"$(nproc)" build_libs > /o/make.log 2>&1
make DESTDIR=/osl install_dev > /o/install.log 2>&1
ls -l /osl/usr/lib/*.a
