# OpenEB 5.2.0 on macOS arm64 (Apple silicon)

This branch (`macos-arm64-build`) builds OpenEB 5.2.0 natively on Apple silicon. It also adds support for the
IDS uEye EVS camera (IMX636) to the Prophesee camera plugin. This document lists what had to change compared with
upstream [prophesee-ai/openeb](https://github.com/prophesee-ai/openeb) at `v5.2.0`, and how the build was done.

Tested on a Mac with an M4 chip, macOS 26.6, Apple clang 21.0.0 and Homebrew in `/opt/homebrew`.
Upstream OpenEB officially supports only Linux and Windows.

## Summary of changes

| Area | File | Why |
|---|---|---|
| HDF5 2.x API | `sdk/modules/stream/cpp/src/hdf5_event_file_reader.cpp` | `H5Dread_chunk` became `H5Dread_chunk2` |
| HDF5 2.x filter | `sdk/modules/stream/cpp/3rdparty/hdf5_ecf/ecf_h5filter.h` (submodule) | HDF5 2.x needs filters to decode full chunks |
| Apple clang 21 | `hal_psee_plugins/src/utils/tz_device_control.cpp` | `-Werror=unused-but-set-variable` |
| Camera | `hal_psee_plugins/src/plugin/psee_universal.cpp` | IDS uEye EVS has its own USB IDs |
| Repository | `.gitignore` | ignore the `install-arm64/` output folder |

### 1. HDF5 2.x: `H5Dread_chunk` → `H5Dread_chunk2`

Homebrew ships HDF5 2.x (2.3.0 at the time of writing). In HDF5 2.0, `H5Dread_chunk` maps to
`H5Dread_chunk2`, which has an extra argument for the size of the destination buffer, so the HDF5 event file reader
no longer compiled.

`hdf5_event_file_reader.cpp` now uses a small wrapper, `read_raw_chunk()`, which calls `H5Dread_chunk2` on
HDF5 >= 2 and `H5Dread_chunk` on 1.x. Building against HDF5 1.x still works.

The same change fixes a buffer size bug. A raw chunk always holds a full chunk (`chunk_size_` elements), including
the last, partially filled chunk of a file. Previously that last chunk was read into a buffer sized for the events
actually present. The event and index buffers are now sized to a full chunk before reading and shrunk afterwards.

### 2. HDF5 2.x: ECF filter must return full chunks

Symptom: reading a Metavision `.hdf5` event file with **h5py** (linked against HDF5 2.x) fails on the last chunk with
`chunk size is incorrect after being unfiltered`.

Cause: HDF5 2.0 checks that a filter's decoded output is exactly one chunk long. The ECF codec encodes only the events
actually present in the last chunk, so decoding it gives less than a chunk.

The fix is in the `hdf5_ecf` submodule (`ecf_h5filter.h`):
- A `set_local` callback stores the chunk size in bytes in the filter parameters (`cd_values[0]`) when a dataset is
  created.
- When decoding, a partial chunk is zero-padded to that size. HDF5 never returns elements past the end of the dataset,
  so the padding is never visible. Files written without this parameter (all existing recordings) fall back to the
  writer's fixed chunk size of 16384 events × 16 bytes.
- The filter now reports the size of the buffer it allocated via `buf_size`.

> **Important — the submodule commit is local only.** This branch points the submodule at commit `c66f568`, which
> exists only in the local checkout. It is **not** in `prophesee-ai/hdf5_ecf` or any other remote, so
> `git submodule update` fails in a fresh clone. The same change is saved in
> [`patches/hdf5_ecf-full-chunks-hdf5-2x.patch`](patches/hdf5_ecf-full-chunks-hdf5-2x.patch). For a fresh clone:
>
> ```bash
> git clone -b macos-arm64-build https://github.com/cewdlr/openeb_macos_arm64.git openeb
> cd openeb
> git submodule update --init      # clones hdf5_ecf, then reports "not our ref c66f568..." — expected
> git -C sdk/modules/stream/cpp/3rdparty/hdf5_ecf checkout b982d90   # upstream v1.0.1
> git -C sdk/modules/stream/cpp/3rdparty/hdf5_ecf apply "$PWD/patches/hdf5_ecf-full-chunks-hdf5-2x.patch"
> ```
>
> To make fresh clones work without these steps, push the submodule commit to a fork of `hdf5_ecf` and point
> `.gitmodules` at that fork.
>
> The C++ SDK (`Metavision::HDF5EventFileReader`) reads raw chunks and decodes them itself. It does not need this
> patch, only change 1. The patch is required for h5py and other tools that go through HDF5's filter pipeline.

### 3. Apple clang 21: unused variables in `tz_device_control.cpp`

`TzDeviceControl::start()` and `stop()` bound the result of `dynamic_cast<TzMainDevice *>` to a variable `main_dev`
that was never used. With Apple clang 21, OpenEB's `-Werror` flags turn this into a build error
(`-Werror=unused-but-set-variable`). The variable was removed; the `dynamic_cast` is kept as the condition.

### 4. Camera: IDS uEye EVS (UE-39B0XCP, IMX636)

Without this change, OpenEB on this Mac found no camera. The camera is an IDS uEye EVS. It uses the same Treuzell USB
protocol as the Prophesee EVK4, but under IDS's own vendor/product IDs `0x1409:0x8E00` (interface subclass `0x19`).
OpenEB's Treuzell discovery only knows Prophesee's IDs. One line in `psee_universal.cpp` registers the IDS IDs:

```cpp
tz_cam_discovery->add_usb_id(0x1409, 0x8E00, 0x19);
```

The camera then works with OpenEB's own `hal_plugin_prophesee`. No IDS software and no driver are needed. On macOS,
the plugin opens the camera through Homebrew's libusb. udev rules, root access and a kernel extension are not needed.
See [Using an IDS uEye EVS camera](README.md#using-an-ids-ueye-evs-camera) in the main README for checking the camera
and for Linux notes.

The camera was tested with `metavision_platform_info`, `metavision_viewer` and the Python API (about 9 M events/s).

## Building

### Toolchain and dependencies

Use the **native arm64 Homebrew** in `/opt/homebrew`. On this machine `/usr/local` also contains an old x86 Homebrew
and an x86 `cmake`. Put `/opt/homebrew/bin` first in `PATH` and tell CMake to ignore `/usr/local` (see below).
Otherwise CMake can pick up x86 libraries and the link fails.

```bash
brew install cmake ninja pkgconf boost eigen hdf5 opencv@4 libusb glew glfw protobuf ffmpeg
```

Versions used:

| Package | Version | Notes |
|---|---|---|
| cmake / ninja | 4.5.1 / 1.13.2 | |
| hdf5 | 2.3.0 | requires changes 1 and 2 |
| opencv@4 | 4.14.0 | **not** `opencv`: Homebrew's `opencv` is 5.x, and OpenEB needs OpenCV 4 (`calib3d`) |
| boost | 1.92.0 | |
| libusb | 1.0.30 | camera support |
| eigen, glew, glfw, protobuf, ffmpeg | 5.0.1, 2.3.1, 3.5.1, 36.2, 9.1 | |

### Python environment (for the Python bindings)

The bindings were built for the python.org Python 3.15.2 framework build. OpenEB's
`utils/python/requirements_openeb.txt` pins don't install on 3.15, so newer versions were used:

```bash
/Library/Frameworks/Python.framework/Versions/3.15/bin/python3 -m venv .venv315
source .venv315/bin/activate
pip install "numpy==2.5.*" "numba==0.68.*" "pybind11==3.1.*" "scikit-image==0.27.0rc1" networkx \
            "opencv-python<4.12" pytest
HDF5_DIR=/opt/homebrew pip install --no-binary h5py h5py   # build h5py against Homebrew's HDF5 2.x
```

h5py must be built from source against the same HDF5 that OpenEB uses. The pre-built h5py wheels bundle their own
HDF5, which can't load the ECF plugin built here. The bindings themselves needed no source changes.

Known harmless warning: both the pip `opencv-python` package and Homebrew `opencv@4` define the same Cocoa classes,
so importing both prints an objc "Class ... is implemented in both" warning. It matters only if you open `cv2`
HighGUI windows.

### Configure, build, install

```bash
export PATH=/opt/homebrew/bin:$PATH
SRC=$PWD                      # the openeb checkout
INSTALL=$SRC/install-arm64

cmake -S . -B build-arm64 -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_PREFIX_PATH="/opt/homebrew/opt/opencv@4;/opt/homebrew" \
  -DCMAKE_IGNORE_PREFIX_PATH="/usr/local;/opt/anaconda3" \
  -DCMAKE_INSTALL_PREFIX="$INSTALL" \
  -DCMAKE_INSTALL_RPATH="$INSTALL/lib;$INSTALL/lib/metavision/hal/plugins" \
  -DCOMPILE_PYTHON3_BINDINGS=ON \
  -DPython3_EXECUTABLE="$SRC/.venv315/bin/python" \
  -Dpybind11_DIR="$("$SRC/.venv315/bin/python" -m pybind11 --cmakedir)" \
  -DBUILD_TESTING=OFF

cmake --build build-arm64 -j
cmake --install build-arm64
```

Notes:
- **`CMAKE_INSTALL_RPATH` is required.** Without it, the installed binaries have no `LC_RPATH` and can't find
  `libmetavision_*.dylib` or the plugins.
- **Run `cmake --install` after every rebuild.** Tools in `install-arm64/bin` load the plugins from
  `install-arm64/lib/metavision/hal/plugins`. If you only rebuild, they keep using the old plugins.
- `cmake --install` also copies the Python modules into the venv's `site-packages`.
- To switch an existing build directory to another Python, clear the cached Python entries instead of editing
  `CMakeCache.txt`. Its multi-line entries break easily when edited by hand:
  `cmake build-arm64 -U 'Python3_*' -U '_Python3_*' -U 'pybind11_*' -DPython3_EXECUTABLE=... -Dpybind11_DIR=...`

### Runtime environment

```bash
export MV_HAL_PLUGIN_PATH=$INSTALL/lib/metavision/hal/plugins   # camera / RAW plugins
export HDF5_PLUGIN_PATH=$INSTALL/lib/hdf5/plugin                # ECF filter, for h5py and HDF5 tools
```

Without the plugin path the HAL reports `No plugin available for input stream`. On this machine `HDF5_PLUGIN_PATH`
is set in `.venv315/bin/activate`. You can also source `build-arm64/utils/scripts/setup_env.sh`, which sets both
paths and `PYTHONPATH` for running from the build tree.

### Checking the build

```bash
metavision_platform_info                 # lists the attached camera
metavision_viewer                        # live view from the camera
metavision_viewer -i recording.raw       # play back a RAW file
python -c "import h5py; f = h5py.File('recording.hdf5'); print(f['CD/events'][-5:])"   # exercises change 2
```
