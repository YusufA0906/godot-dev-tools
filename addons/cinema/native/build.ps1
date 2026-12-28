# Builds the Cinema add-on's motion-blur writer (cinema_blur DLLs -> ../bin).
#   powershell -ExecutionPolicy Bypass -File addons/cinema/native/build.ps1 -GodotCpp <godot-cpp folder>
# Needs Visual Studio (C++), CMake and Python (godot-cpp's generator). Close
# Godot first: Windows can't replace a DLL that is in use. The build folder
# goes to %TEMP% (it is large), never into the project.
param([Parameter(Mandatory = $true)][string]$GodotCpp)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$GodotCpp = (Resolve-Path $GodotCpp).Path
foreach ($target in "template_debug", "template_release") {
	$dir = Join-Path $env:TEMP "cinema_blur_build\$target"
	cmake -S $root -B $dir -A x64 "-DGODOTCPP_TARGET=$target" "-DGODOT_CPP_DIR=$GodotCpp"
	if ($LASTEXITCODE -ne 0) { exit 1 }
	cmake --build $dir --config Release --target cinema_blur --parallel
	if ($LASTEXITCODE -ne 0) { exit 1 }
}
Get-ChildItem (Join-Path $root "..\bin")
