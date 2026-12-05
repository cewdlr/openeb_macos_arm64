# Build and install OpenEB (this fork) on Windows 11 against OpenCV 5.
#
# Prerequisites
#   - Visual Studio 2026 (or 2022) with the C++ workload; its bundled CMake is used
#   - OpenCV 5 prebuilt package extracted to $OpenCVDir (folder with OpenCVConfig.cmake)
#   - vcpkg in $VcpkgDir; the other dependencies are listed in vcpkg-openeb-opencv5.json (next to this script),
#     copied to $DepsDir\vcpkg.json and installed with
#       cd $DepsDir; & $VcpkgDir\vcpkg.exe install --triplet x64-windows --x-install-root=installed
#   - see README_Windows_OpenCV5.md at the top of the repository
#
# Usage (from any folder):
#   powershell -ExecutionPolicy Bypass -File C:\dev\openeb_mod\utils\windows\11\build_openeb_opencv5.ps1
#   ... -Configs Release            # only Release
#
# Result: libraries, headers, apps and plugins in $InstallDir. At run time put these on PATH
# (before any other Metavision/OpenCV folders):
#   $InstallDir\bin ; $OpenCVDir\x64\vc16\bin ; $DepsDir\installed\x64-windows\bin
# and set MV_HAL_PLUGIN_PATH=$InstallDir\lib\metavision\hal\plugins,
#         HDF5_PLUGIN_PATH=$InstallDir\lib\hdf5\plugin

param(
    [string]   $SourceDir  = (Resolve-Path "$PSScriptRoot\..\..\..").Path,
    [string]   $BuildDir   = "C:\dev\openeb_mod\build-win64",
    [string]   $InstallDir = "C:\dev\openeb_install",
    [string]   $OpenCVDir  = "C:\dev\opencv\build",
    [string]   $VcpkgDir   = "C:\dev\vcpkg",
    [string]   $DepsDir    = "C:\dev\openeb_deps",
    [string]   $Generator  = "Visual Studio 18 2026",
    # Debug first: libraries get a _d suffix, but executables do not, so the last config installed wins for bin\*.exe
    [string[]] $Configs    = @("Debug", "Release")
)

$ErrorActionPreference = "Stop"

$cmake = "C:\Program Files\Microsoft Visual Studio\18\Community\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe"
if (-not (Test-Path $cmake)) { $cmake = "cmake" }

& $cmake -S $SourceDir -B $BuildDir -G $Generator -A x64 `
    "-DCMAKE_TOOLCHAIN_FILE=$SourceDir\cmake\toolchains\vcpkg.cmake" `
    "-DVCPKG_DIRECTORY=$VcpkgDir" `
    "-DVCPKG_INSTALLED_DIR=$DepsDir\installed" `
    "-DVCPKG_TARGET_TRIPLET=x64-windows" `
    "-DVCPKG_MANIFEST_MODE=OFF" `
    "-DOpenCV_DIR=$OpenCVDir" `
    "-DCMAKE_INSTALL_PREFIX=$InstallDir" `
    "-DCOMPILE_PYTHON3_BINDINGS=OFF" `
    "-DBUILD_TESTING=OFF" `
    "-DBUILD_SAMPLES=ON"
if ($LASTEXITCODE -ne 0) { throw "CMake configure failed" }

foreach ($cfg in $Configs) {
    & $cmake --build $BuildDir --config $cfg --parallel
    if ($LASTEXITCODE -ne 0) { throw "Build ($cfg) failed" }
    & $cmake --install $BuildDir --config $cfg
    if ($LASTEXITCODE -ne 0) { throw "Install ($cfg) failed" }
}

Write-Host "OpenEB installed in $InstallDir"
