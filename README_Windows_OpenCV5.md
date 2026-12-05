# OpenEB 5.2.0 on Windows 11 with OpenCV 5

This branch also builds on Windows 11 x64 against **OpenCV 5.0** (the official prebuilt `opencv_world500.dll`)
instead of the OpenCV 4 that upstream OpenEB and the Prophesee Metavision installer use. All changes still build
with OpenCV 4, so the macOS build ([README_macOS_arm64.md](README_macOS_arm64.md)) is unaffected.

Tested with Visual Studio 2026 Community (MSVC 14.52, bundled CMake 4.3.1), vcpkg 2026-09-26, OpenCV 5.0.0.

## Summary of changes

| Area | File | Why |
|---|---|---|
| CMake | `CMakeLists.txt` | OpenCV 5 split `calib3d` into `calib`, `geometry` and `stereo` |
| C API headers | `mostrecent_timestamp_buffer.h`, `video_writer.cpp`, `metavision_viewer.cpp`, `metavision_active_pixel_detection.cpp` | `types_c.h` / `highgui_c.h` were removed in OpenCV 5; `CV_GUI_NORMAL` → `cv::WINDOW_GUI_NORMAL` |
| Error API | `sdk/modules/core/cpp/src/utils/video_writer.cpp` | `cv::error()` takes `cv::Error::Code` instead of `int`; `CV_StsOutOfRange` / `CV_StsBadArg` were removed |
| VideoWriter | `video_writer.h` / `video_writer.cpp` | `cv::VideoWriter::write` returns `bool` in OpenCV 5; `Metavision::VideoWriter::write` follows on OpenCV ≥ 5 |
| HDF5 2.x | `hdf5_ecf` submodule `CMakeLists.txt` ([patch](patches/hdf5_ecf-skip-second-find-hdf5.patch)) | a second `find_package(HDF5)` fails with HDF5 2.x configs ("Some (but not all) targets ... were already defined") |
| Build script | [`utils/windows/11/build_openeb_opencv5.ps1`](utils/windows/11/build_openeb_opencv5.ps1) | configure, build and install in one step |
| Dependencies | [`utils/windows/11/vcpkg-openeb-opencv5.json`](utils/windows/11/vcpkg-openeb-opencv5.json) | vcpkg manifest without OpenCV |

`Metavision::VideoWriter::write` returning `bool` on OpenCV 5 is an API difference for code that overrides it.

## Dependencies

* **OpenCV 5**: extract the official Windows package, e.g. to `C:\dev\opencv` (CMake config in `C:\dev\opencv\build`).
* **Everything else** through vcpkg, in a separate manifest that deliberately does **not** list OpenCV, so no
  OpenCV 4 headers can end up on the include path:
  [`utils/windows/11/vcpkg-openeb-opencv5.json`](utils/windows/11/vcpkg-openeb-opencv5.json)
  (Boost components, libusb, dirent, glew, glfw3, hdf5[cpp,threadsafe,tools,zlib], protobuf).
  Install it into its own folder, outside any other vcpkg tree:

  ```powershell
  mkdir C:\dev\openeb_deps
  copy utils\windows\11\vcpkg-openeb-opencv5.json C:\dev\openeb_deps\vcpkg.json
  cd C:\dev\openeb_deps
  C:\dev\vcpkg\vcpkg.exe install --triplet x64-windows --x-install-root=installed
  ```

  This takes about 35 minutes. Versions resolved at the time of writing: Boost 1.92.0, HDF5 2.2.0,
  protobuf 6.33.4, libusb 1.0.30, glew 2.3.1, glfw 3.5.1.

  If vcpkg downloads fail with `curl ... error code 35 (SSL connect error)`, retry the command: in our case the
  failure was intermittent.

## hdf5_ecf submodule (fresh clone)

As on macOS, the submodule commit is local only. After `git submodule update --init` reports "not our ref":

```powershell
git -C sdk/modules/stream/cpp/3rdparty/hdf5_ecf checkout b982d90
git -C sdk/modules/stream/cpp/3rdparty/hdf5_ecf apply "$PWD/patches/hdf5_ecf-full-chunks-hdf5-2x.patch"
git -C sdk/modules/stream/cpp/3rdparty/hdf5_ecf apply "$PWD/patches/hdf5_ecf-skip-second-find-hdf5.patch"
```

## Build and install

```powershell
powershell -ExecutionPolicy Bypass -File utils\windows\11\build_openeb_opencv5.ps1
```

This configures `build-win64` with Visual Studio 2026, builds Debug and Release, and installs both to
`C:\dev\openeb_install` (libraries get a `_d` suffix in Debug). Python bindings and tests are off.

## Run time

Put the new folders **before** any old Metavision / OpenCV 4 folders on `PATH` (for example
`C:\dev\metavision_v520\bin` and `C:\dev\metavision_v520\third_party\bin`), otherwise the old DLLs are loaded:

```
C:\dev\openeb_install\bin
C:\dev\opencv\build\x64\vc16\bin
C:\dev\openeb_deps\installed\x64-windows\bin
```

and set (as user variables)

```
MV_HAL_PLUGIN_PATH=C:\dev\openeb_install\lib\metavision\hal\plugins
HDF5_PLUGIN_PATH=C:\dev\openeb_install\lib\hdf5\plugin
```

Camera vendor installers (IDS uEye EVS, CenturyArks, ...) may set a **system-wide** `MV_HAL_PLUGIN_PATH` to their
own plugins, which are built for the commercial Metavision SDK. A user variable of the same name takes precedence,
so the system value does not need to be changed.

Check the setup in a new terminal:

```powershell
where.exe opencv_world500.dll metavision_hal.dll    # must point to the folders above
metavision_platform_info                            # lists the connected camera(s)
```

### Debug builds

The install contains the Debug OpenEB libraries (`*_d.dll`), but not the Debug builds of their dependencies
(`libprotobufd.dll`, Debug Boost/abseil/HDF5/libusb). Those are in
`C:\dev\openeb_deps\installed\x64-windows\debug\bin`. Do **not** put that folder on `PATH`: several of its DLLs have
the same names as the release ones (`abseil_dll.dll`, `libusb-1.0.dll`, `hdf5.dll`) and would break release
programs. Copy them next to the Debug executable instead. A missing `libprotobufd.dll` shows up as a Debug program
that hangs at start-up behind a "DLL not found" message box.

### Applications built on OpenEB

Windows loads DLLs from the program folder before `PATH`, so stale copies of the old SDK DLLs (OpenCV 4
`opencv_*4.dll`, Metavision 5.2.0 SDK `metavision_*.dll`, old `vcruntime140*.dll`) next to an application take
precedence over the new install. Remove them, and let the build copy the matching DLLs instead: Release
`metavision_*.dll`, `opencv_world500.dll` and `openeb_deps\installed\x64-windows\bin\*.dll`, or the Debug
equivalents (`*_d.dll`, `opencv_world500d.dll`, `debug\bin\*.dll`), plus OpenCV's `opencv_videoio_*.dll` plugins.
The camera plugins stay in the install and are found through `MV_HAL_PLUGIN_PATH`.

### Camera

The IDS uEye EVS camera is listed by `metavision_platform_info` with this build (see
[Using an IDS uEye EVS camera](README.md#using-an-ids-ueye-evs-camera)). The test machine already had the driver
from the IDS software; otherwise Windows needs a WinUSB driver bound to the device, as described in
[Camera Plugins](README.md#camera-plugins) for the Prophesee EVKs.
