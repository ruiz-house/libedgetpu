# Building with only a Makefile

If only building for native systems, it is possible to significantly reduce the complexity of the build by removing Bazel (and Docker). This simple approach builds only what is needed, removes build-time depenency fetching, increases the speed, and uses upstream Debian packages.

To prepare your system, you'll need the following packages (both available on Debian Bullseye):
```
sudo apt install libabsl-dev libflatbuffers-dev
```

Next, you'll need to clone the [Tensorflow Repo](https://github.com/tensorflow/tensorflow) at the desired checkout (using TF head isn't advised). If you are planning to use libcoral or pycoral libraries, this should match the ones in those repos' WORKSPACE files. For example, if you are using TF2.5, we can check that [tag in the TF Repo](https://github.com/tensorflow/tensorflow/commit/a4dfb8d1a71385bd6d122e4f27f86dcebb96712d) and then checkout that address:
```
git clone https://github.com/tensorflow/tensorflow
git checkout a4dfb8d1a71385bd6d122e4f27f86dcebb96712d -b tf2.5
```

To build the library:
```
TFROOT=<Directory of Tensorflow> make -j$(nproc) libedgetpu
```

## Ubuntu 26.04 and LiteRT 2.4.1

This native amd64 recipe targets the LiteRT 2.4.1 delegate API. It builds libedgetpu only:
it does not build or install a Python wheel, install system packages, or modify Frigate.
Run the build as an ordinary user on Ubuntu 26.04 or inside a suitably isolated Ubuntu 26.04
build container.

Install the native build dependencies:

```sh
sudo apt-get update
sudo apt-get install --no-install-recommends \
  ca-certificates git build-essential pkg-config xxd libabsl-dev \
  libflatbuffers-dev flatbuffers-compiler libusb-1.0-0-dev
```

From the libedgetpu repository root:

```sh
bash makefile_build/build_ubuntu26.sh
```

The script fetches commit `28e1e805d5abc7ecd1951f8cf0fbde739cd6f709` (LiteRT v2.4.1) from
[`ruiz-house/LiteRT`](https://github.com/ruiz-house/LiteRT) with depth 1. Its source checkout,
generated headers, and intermediate build products are temporary. The checkout must remain
unchanged; cleanup runs on exit, including build failures and handled interrupt/termination signals.
`BUILD_JOBS` controls parallelism and defaults to 3.

The retained outputs are:

```text
out/ubuntu26/direct/k8/libedgetpu.so.1.0
out/ubuntu26/throttled/k8/libedgetpu.so.1.0
out/ubuntu26/build-info.txt
```

Each library directory also contains a relative `libedgetpu.so.1` symlink and a native-dependency
report. The script rejects missing dependencies or undefined symbols reported by `ldd -r`;
the linker also rejects undefined symbols during the build. Both variants support PCIe;
the throttled variant reduces USB operating frequency. `k8` is the existing amd64 output name.

`LITERT_ROOT` selects the modern `core/c/common.cc`, `core/c/operator.cc`, `array.cc`, and
`util.cc` sources. The Makefile generates the model-schema C++ header with the installed
`flatc` and searches that generated-header directory before the source checkout. Ubuntu's
FlatBuffers compiler and C++ development headers must match; Ubuntu 26.04 supplies 23.5.26.
The `tensorflow/lite` compatibility symlink is also confined to the build directory.
There is no need to change LiteRT's checked-in header or its own build dependencies.

For an already available checkout, invoke the Makefile directly:

```sh
make -C makefile_build -j3 \
  LITERT_ROOT=/path/to/LiteRT \
  BUILDDIR=/path/to/fresh/build-directory all
```

Use the pinned LiteRT revision above for the documented combination. The Makefile rejects
a compatibility symlink pointing at a different checkout; choose a fresh `BUILDDIR` when
changing `LITERT_ROOT`. The legacy `TFROOT` mode remains for the older TensorFlow tree layout.

The build uses C++17, obtains Abseil flags from `pkg-config`, uses the system linker rather
than requiring gold, and places libraries after objects on the link command. Generated
headers and firmware are ready before parallel compilation begins.

### Runtime compatibility and installation

The companion Python package for this recipe is `ai-edge-litert==2.4.1`. Its wheel must match
the application's Python ABI and platform. Matching LiteRT source is a starting point for
delegate ABI compatibility, not a substitute for inference testing.

On the Ubuntu 26.04 machine or application image that will load the library, install its
runtime dependencies and the desired variant. For the throttled variant:

```sh
sudo apt-get install libabsl20260107 libflatbuffers23.5.26 libusb-1.0-0
sudo install -m 0755 out/ubuntu26/throttled/k8/libedgetpu.so.1.0 /usr/local/lib/
sudo ln -sfn libedgetpu.so.1.0 /usr/local/lib/libedgetpu.so.1
sudo ldconfig
```

This replaces a library at that installation path; stop applications using it before doing
so. Select `out/ubuntu26/direct/k8/` instead if the unthrottled variant is intended.

For PCIe, the host also needs the patched Gasket/Apex driver, matching kernel headers, and
access to `/dev/apex_0`. Installing these files on a host does not change an existing Frigate
container: that image has its own Python packages and userspace libraries. The inspected
Frigate 0.18.2 image uses `tflite-runtime 2.17.1` and a different native runtime package.
These Ubuntu 26.04 outputs are not a claimed drop-in replacement for that image, and a host
OS upgrade does not itself require changing the container's existing runtime pair.

The earlier Ubuntu 26.04.1/Python 3.14.4 experiment used the LiteRT 2.4.1 API sources and
Google's published 2.4.1 wheel for 303 successful physical-TPU inferences, including a reboot.
The temporary-checkout recipe was validated in an isolated Ubuntu 26.04.1 amd64 container:
both variants built, passed native dependency resolution and immediate library loading, and
remained usable after the temporary directory was removed. Cleanup was also checked after
a failed fetch. These artifacts have not been retested on the physical Coral.
