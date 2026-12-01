# ---- builder: the full Dart SDK, used to fetch deps and build the test snapshot ----
FROM dart:3.14 AS builder

WORKDIR /opt/test-runner

COPY pubspec.lock pubspec.yaml ./
RUN dart pub get

COPY bin/create-dart-snapshot.sh bin/create-dart-snapshot.sh
COPY premade/ premade/
RUN bin/create-dart-snapshot.sh

# `dart test` (JIT) only uses the dartdev / frontend_server / kernel-service snapshots.
# Drop what it never needs: the other tool snapshots (dart2js, analysis server, web
# dev compiler, wasm, bytecode, kernel worker, tooling daemon, debug service, runtime
# service), the sanitizer runtimes, DevTools and the compiler utilities - ~470 MB.
RUN cd /usr/lib/dart/bin && \
    rm -r dartaotruntime_asan dartaotruntime_msan dartaotruntime_tsan \
          dartcliruntime_asan dartcliruntime_msan dartcliruntime_tsan \
          resources/devtools utils && \
    cd snapshots && \
    rm analysis_server.dart.snapshot analysis_server_aot.dart.snapshot \
       dart2bytecode.dart.snapshot dart2js_aot.dart.snapshot \
       dart2wasm_product.snapshot dartdevc.dart.snapshot dartdevc_aot.dart.snapshot \
       gen_kernel_aot.dart.snapshot kernel_worker_aot.dart.snapshot \
       dart_tooling_daemon_aot.dart.snapshot dds_aot.dart.snapshot \
       dart_runtime_service_vm.dart.snapshot dart_runtime_service_vm_aot.dart.snapshot

# ---- final: the shared, pinned Debian 13 (trixie) slim base used by other tracks ----
# The Dart SDK links only glibc, and the builder image is also trixie based, so the
# SDK runs here unchanged - no full dart:3.14 needed.
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0

RUN apt-get update && \
    apt-get install -y --no-install-recommends jq && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

ENV DART_SDK=/usr/lib/dart
ENV PATH=/usr/lib/dart/bin:/root/.pub-cache/bin:${PATH}

COPY --from=builder /usr/lib/dart /usr/lib/dart
COPY --from=builder /root/.pub-cache /root/.pub-cache

# Production runs with a read-only filesystem, where the `dart` command crashes if it
# can't create its analytics config in ~/.dart-tool. Create it now, with analytics off.
RUN dart --disable-analytics

# When pub runs, it records the project in the pub cache's active_roots folder, and
# warns if it can't. Nothing here reads those records, so point the folder at /tmp.
RUN rm -rf /root/.pub-cache/active_roots && ln -s /tmp /root/.pub-cache/active_roots

WORKDIR /opt/test-runner
COPY --from=builder /opt/test-runner /opt/test-runner
COPY . .

ENTRYPOINT ["/opt/test-runner/bin/run.sh"]
