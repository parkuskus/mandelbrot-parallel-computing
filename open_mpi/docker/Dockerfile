FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        build-essential \
        ca-certificates \
        libopencv-core-dev \
        libopencv-imgcodecs-dev \
        libopencv-imgproc-dev \
        libopenmpi-dev \
        openmpi-bin \
        openssh-client \
        openssh-server \
        pkg-config \
        procps \
    && rm -rf /var/lib/apt/lists/*

# Paket libopencv-dev menyediakan opencv4.pc untuk seluruh modul OpenCV dan
# menarik banyak dependency yang tidak dipakai. Program ini hanya membutuhkan
# core, imgproc, dan imgcodecs, jadi metadata pkg-config dibuat minimal.
RUN multiarch="$(gcc -print-multiarch)" \
    && pcdir="/usr/lib/${multiarch}/pkgconfig" \
    && mkdir -p "${pcdir}" \
    && printf '%s\n' \
        'prefix=/usr' \
        'exec_prefix=${prefix}' \
        "libdir=\${exec_prefix}/lib/${multiarch}" \
        'includedir=${prefix}/include/opencv4' \
        '' \
        'Name: OpenCV' \
        'Description: Minimal OpenCV modules for Mandelbrot JPG output' \
        'Version: 4.6.0' \
        'Libs: -L${libdir} -lopencv_imgcodecs -lopencv_imgproc -lopencv_core' \
        'Libs.private: -ldl -lm -lpthread -lrt' \
        'Cflags: -I${includedir}' \
        > "${pcdir}/opencv4.pc"

RUN usermod --login mpi --home /home/mpi --move-home ubuntu \
    && groupmod --new-name mpi ubuntu \
    && usermod --shell /bin/bash mpi \
    && install -d -m 0700 -o mpi -g mpi /home/mpi/.ssh \
    && ssh-keygen -q -t ed25519 -N '' -f /home/mpi/.ssh/id_ed25519 \
    && cp /home/mpi/.ssh/id_ed25519.pub /home/mpi/.ssh/authorized_keys \
    && printf '%s\n' \
        'Host mpi-node*' \
        '    StrictHostKeyChecking no' \
        '    UserKnownHostsFile /dev/null' \
        '    IdentityFile /home/mpi/.ssh/id_ed25519' \
        > /home/mpi/.ssh/config \
    && chown -R mpi:mpi /home/mpi/.ssh \
    && chmod 0600 /home/mpi/.ssh/authorized_keys /home/mpi/.ssh/config \
    && install -d -m 0755 /run/sshd \
    && ssh-keygen -A \
    && printf '%s\n' \
        'PasswordAuthentication no' \
        'PermitRootLogin no' \
        'AllowUsers mpi' \
        > /etc/ssh/sshd_config.d/mpi.conf

WORKDIR /workspace/open_mpi

EXPOSE 22

CMD ["/usr/sbin/sshd", "-D", "-e"]
