# Kit build tools: ARM kernel cross compiler, image tools, squashfs, Pillow, ludwig-v's JFFS2 reader.
FROM debian:bookworm
RUN apt-get update && apt-get install -y --no-install-recommends gcc-arm-linux-gnueabi gcc libc6-dev make bc bison \
      flex libssl-dev libelf-dev xz-utils python3 python3-pil cpio kmod lzma lzop patch curl ca-certificates \
      device-tree-compiler git file mtd-utils python3-lzo python3-pip python3-venv xxd openssl squashfs-tools qemu-user-static binutils-arm-linux-gnueabi \
    && rm -rf /var/lib/apt/lists/*
ARG JEFFERSON_REF=master
RUN git clone -q https://github.com/ludwig-v/jefferson_carlinkit /opt/tool/jefferson_carlinkit \
 && cd /opt/tool/jefferson_carlinkit && git checkout -q "$JEFFERSON_REF" && git log -1 --format=%H > /opt/tool/jefferson_carlinkit.commit \
 && python3 -m pip install -q --break-system-packages --target /opt/tool/jefferson_carlinkit/.deps /opt/tool/jefferson_carlinkit
WORKDIR /w
