# Builds a static libopenmpt.a for iphoneos arm64 on Windows (xcross / LLVM).
# Output: ios/OpenMPT/lib/libopenmpt.a and ios/OpenMPT/lib/include/libopenmpt
#Requires -Version 7.0
$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$Version = if ($env:OPENMPT_VERSION) { $env:OPENMPT_VERSION } else { '0.8.10' }
$MinIos = if ($env:IPHONEOS_DEPLOYMENT_TARGET) { $env:IPHONEOS_DEPLOYMENT_TARGET } else { '15.0' }
$SrcRoot = Join-Path $Root 'src'
$OutDir = Join-Path $Root 'lib'
$ObjDir = Join-Path $Root 'obj-ios-arm64'
$TarballName = "libopenmpt-$Version+release.autotools.tar.gz"
$Tarball = Join-Path $SrcRoot $TarballName
$SrcDir = Join-Path $SrcRoot "libopenmpt-$Version+release.autotools"
$Sdk = $env:XCROSS_IOS_SDK
if (-not $Sdk) {
    $Sdk = Join-Path $env:APPDATA 'xcross\swift-sdks\xcross-darwin.artifactbundle\Developer\Platforms\iPhoneOS.platform\Developer\SDKs\iPhoneOS27.3.sdk'
}
if (-not (Test-Path (Join-Path $Sdk 'usr\include\zlib.h'))) {
    throw "iPhoneOS SDK with zlib not found: $Sdk"
}

$Clangxx = (Get-Command clang++ -ErrorAction SilentlyContinue)?.Source
if (-not $Clangxx) { $Clangxx = 'C:\Program Files\LLVM\bin\clang++.exe' }
$Ar = (Get-Command llvm-ar -ErrorAction SilentlyContinue)?.Source
if (-not $Ar) { $Ar = 'C:\Program Files\LLVM\bin\llvm-ar.exe' }
if (-not (Test-Path $Clangxx)) { throw "clang++ not found" }
if (-not (Test-Path $Ar)) { throw "llvm-ar not found" }

New-Item -ItemType Directory -Force -Path $SrcRoot, $OutDir | Out-Null

if (-not (Test-Path (Join-Path $SrcDir 'libopenmpt\libopenmpt.h'))) {
    if (-not (Test-Path $Tarball)) {
        Write-Host "==> Downloading libopenmpt $Version…"
        $url = "https://lib.openmpt.org/files/libopenmpt/src/$TarballName"
        & curl.exe -fsSL -o $Tarball $url
        if ($LASTEXITCODE -ne 0) { throw "Failed to download $url" }
    }
    Write-Host '==> Extracting sources…'
    & "$env:SystemRoot\System32\tar.exe" -xzf $Tarball -C $SrcRoot
    if ($LASTEXITCODE -ne 0) { throw 'Failed to extract libopenmpt sources' }
}

$sources = @(
    Get-ChildItem (Join-Path $SrcDir 'common') -Filter '*.cpp' -File
    Get-ChildItem (Join-Path $SrcDir 'sounddsp') -Filter '*.cpp' -File
    Get-ChildItem (Join-Path $SrcDir 'soundlib') -Filter '*.cpp' -File
    Get-ChildItem (Join-Path $SrcDir 'soundlib\plugins') -Filter '*.cpp' -File
    Get-ChildItem (Join-Path $SrcDir 'soundlib\plugins\dmo') -Filter '*.cpp' -File
    Get-ChildItem (Join-Path $SrcDir 'libopenmpt') -Filter '*.cpp' -File
)
if ($sources.Count -lt 100) {
    throw "Unexpected libopenmpt source count: $($sources.Count)"
}

if (Test-Path $ObjDir) { Remove-Item $ObjDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $ObjDir | Out-Null

$includes = @(
    "-I$SrcDir",
    "-I$(Join-Path $SrcDir 'common')",
    "-I$(Join-Path $SrcDir 'src')"
)
$flags = @(
    '-target', "arm64-apple-ios$MinIos",
    '-isysroot', $Sdk,
    '-O2',
    '-fPIC',
    '-std=c++17',
    '-DLIBOPENMPT_BUILD',
    '-DMPT_WITH_ZLIB',
    '-DNDEBUG'
) + $includes

Write-Host "==> Compiling $($sources.Count) files for iphoneos arm64…"
$failures = [System.Collections.Concurrent.ConcurrentBag[string]]::new()
$sources | ForEach-Object -ThrottleLimit ([Math]::Max(2, [Environment]::ProcessorCount)) -Parallel {
    $src = $_
    $obj = Join-Path $using:ObjDir ($src.BaseName + '.o')
    $clangArgs = $using:flags + @('-c', $src.FullName, '-o', $obj)
    $output = & $using:Clangxx @clangArgs 2>&1
    if ($LASTEXITCODE -ne 0) {
        $bag = $using:failures
        $bag.Add("$($src.Name)`n$output")
    }
}
if ($failures.Count -gt 0) {
    $failures | Select-Object -First 8 | ForEach-Object { Write-Host $_ }
    throw "libopenmpt compile failed for $($failures.Count) file(s)"
}

$archive = Join-Path $OutDir 'libopenmpt.a'
if (Test-Path $archive) { Remove-Item $archive -Force }
$objects = @(Get-ChildItem $ObjDir -Filter '*.o' | ForEach-Object { $_.FullName })
Write-Host "==> Archiving $($objects.Count) objects…"
& $Ar rcs $archive @objects
if ($LASTEXITCODE -ne 0) { throw 'llvm-ar failed' }

$headerOut = Join-Path $OutDir 'include\libopenmpt'
if (Test-Path $headerOut) { Remove-Item $headerOut -Recurse -Force }
New-Item -ItemType Directory -Force -Path $headerOut | Out-Null
Copy-Item (Join-Path $SrcDir 'libopenmpt\libopenmpt*.h') $headerOut

# xcross stages local plugins into its cache, so the sources must live inside
# the plugin tree rather than being referenced from ios/OpenMPT.
$pluginSrc = Join-Path $Root '..\..\packages\nazrin_openmpt\ios\nazrin_openmpt\Vendor\src'
if (Test-Path $pluginSrc) { Remove-Item $pluginSrc -Recurse -Force }
New-Item -ItemType Directory -Force -Path $pluginSrc | Out-Null
foreach ($dir in @('common', 'sounddsp', 'soundlib', 'libopenmpt', 'src', 'build')) {
    $from = Join-Path $SrcDir $dir
    if (Test-Path $from) {
        Copy-Item $from (Join-Path $pluginSrc $dir) -Recurse
    }
}

$size = (Get-Item $archive).Length
Write-Host "Built $archive ($size bytes)"
Write-Host "Vendored libopenmpt sources into $pluginSrc"
