FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    # Kernel & U-Boot build toolchain
    build-essential \
    gcc \
    g++ \
    clang \
    lld \
    llvm \
    make \
    bc \
    bison \
    flex \
    libssl-dev \
    libelf-dev \
    libncurses-dev \
    libgnutls28-dev \
    uuid-dev \
    swig \
    pkg-config \
    python3 \
    python3-dev \
    python3-setuptools \
    python3-pyelftools \
    python3-cryptography \
    dwarves \
    kmod \
    rsync \
    git \
    curl \
    wget \
    ca-certificates \
    cmake \
    ninja-build \
    ccache \
    # Device Tree & Android boot image tools
    device-tree-compiler \
    mkbootimg \
    u-boot-tools \
    lz4 \
    xz-utils \
    zstd \
    gzip \
    cpio \
    busybox-static \
    # SD card / filesystem / rootfs tools
    dosfstools \
    e2fsprogs \
    gdisk \
    parted \
    debootstrap \
    tar \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /workspace

CMD ["/bin/bash"]
