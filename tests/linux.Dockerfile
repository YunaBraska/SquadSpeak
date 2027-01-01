FROM rust:1.100.1-slim-trixie@sha256:391b75c3f92c9be38199a8c5b93a4e05394f1b33e288aac99f327706f918a578 AS rust

FROM ubuntu:26.04@sha256:a8417def3fc37c2d8cf513fe69ef871d415a45a27847779fae461c5047710edd AS runtime

# The Snap and the standalone build use the same native libraries. Only the
# standalone test environment needs to provide its own desktop services.
COPY cmake/linux-runtime.txt /tmp/linux-runtime.txt
RUN apt-get update && DEBIAN_FRONTEND=noninteractive xargs -a /tmp/linux-runtime.txt \
    apt-get install -y --no-install-recommends dbus xdg-desktop-portal \
    && rm -rf /var/lib/apt/lists/*

FROM runtime AS build
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    build-essential ccache clang llvm libclang-rt-dev cmake ninja-build meson pkg-config ca-certificates python3 python3-venv git openssl curl mumble-server protobuf-compiler \
    libssl-dev libopus-dev libsamplerate0-dev libpulse-dev libsecret-1-dev libglib2.0-bin \
    libfontconfig-dev libgl-dev libegl-dev libopengl-dev libvulkan-dev libdbus-1-dev \
    libxkbcommon-dev libxkbcommon-x11-dev libx11-xcb-dev libva-dev libvdpau-dev \
    libx11-dev libxi-dev libxtst-dev xvfb xauth openbox gnome-keyring pulseaudio pulseaudio-utils \
    pipewire pipewire-pulse wireplumber sway xdg-desktop-portal \
    libpipewire-0.3-dev libwayland-dev wayland-protocols libinih-dev libgbm-dev libdrm-dev libsystemd-dev \
    patchelf nasm xz-utils \
    && rm -rf /var/lib/apt/lists/*

# Keep the kit in the build image, including for the separate discovery probes.
# Use the same release manifest and aqt revision as the other desktop builds.
COPY cmake/source_archives.json /tmp/qt-sources.json
COPY tests/linux-qt.sh /tmp/linux-qt.sh
RUN python3 -m venv /opt/aqt \
    && /opt/aqt/bin/pip install --disable-pip-version-check 'git+https://github.com/miurahr/aqtinstall.git@4c759852b1108cc801d8e24979136b895b5155d4' \
    && AQT=/opt/aqt/bin/aqt sh /tmp/linux-qt.sh /tmp/qt-sources.json /opt/squad-qt \
    && rm -f /tmp/qt-sources.json /tmp/linux-qt.sh
ENV CMAKE_PREFIX_PATH=/opt/squad-qt/sdk SQUADSPEAK_QT_ROOT=/opt/squad-qt/sdk

# The distro's wlr 0.8.1 maps unreadable buffers with PipeWire 1.6 and crashes
# capture clients. Pin the upstream release containing the buffer-flags fix.
ADD --checksum=sha256:37f20cfba3bb611b19313e13c071e1f7d5799f0a045c09910ee7dd2f73910a13 \
    https://github.com/emersion/xdg-desktop-portal-wlr/archive/34153094662acd713241ca6cbbb20003ef67da5f.tar.gz /tmp/portal.tar.gz
RUN mkdir /tmp/portal && tar -xzf /tmp/portal.tar.gz --strip-components=1 -C /tmp/portal \
    && meson setup /tmp/portal/build /tmp/portal --prefix=/usr --libexecdir=libexec \
        -Dsystemd=disabled -Dman-pages=disabled -Dsd-bus-provider=libsystemd \
    && meson compile -C /tmp/portal/build && meson install -C /tmp/portal/build \
    && rm -rf /tmp/portal /tmp/portal.tar.gz

# Take only rustup and its proxies. The project selects the compiler, not the base image.
COPY --from=rust /usr/local/cargo/bin /usr/local/cargo/bin
ENV PATH="/usr/local/cargo/bin:${PATH}" RUSTUP_HOME=/usr/local/rustup CARGO_HOME=/usr/local/cargo
ARG RUST_VERSION=stable
ENV RUSTUP_TOOLCHAIN=$RUST_VERSION
RUN rustup toolchain install "$RUST_VERSION" --profile minimal --no-self-update
ENV RUSTUP_AUTO_INSTALL=0
RUN --network=none rustc --version && cargo --version

ENV LANG=C.UTF-8 QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software QT_QUICK_CONTROLS_STYLE=Basic
ENTRYPOINT ["dbus-run-session", "--", "sh", "/source/tests/linux-ci.sh"]
