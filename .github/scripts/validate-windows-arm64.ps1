[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $BinaryPath
)

$ErrorActionPreference = "Stop"

$arm64 = [System.Runtime.InteropServices.Architecture]::Arm64
$runtime = [System.Runtime.InteropServices.RuntimeInformation]

if ($runtime::OSArchitecture -ne $arm64) {
    throw "Windows ARM64 validation requires an ARM64 operating system"
}

if ($runtime::ProcessArchitecture -ne $arm64) {
    throw "Windows ARM64 validation requires a native ARM64 PowerShell process"
}

$resolvedBinaryPath = (Resolve-Path -LiteralPath $BinaryPath).Path
$stream = [IO.File]::OpenRead($resolvedBinaryPath)
$reader = [IO.BinaryReader]::new($stream)

try {
    if ($reader.ReadUInt16() -ne 0x5A4D) {
        throw "$resolvedBinaryPath is not a PE executable"
    }

    $stream.Position = 0x3C
    $peOffset = $reader.ReadUInt32()
    if ($peOffset -gt $stream.Length - 6) {
        throw "$resolvedBinaryPath has an invalid PE header offset"
    }

    $stream.Position = $peOffset
    if ($reader.ReadUInt32() -ne 0x00004550) {
        throw "$resolvedBinaryPath has an invalid PE signature"
    }

    $machine = $reader.ReadUInt16()
} finally {
    $reader.Dispose()
}

if ($machine -ne 0xAA64) {
    throw "Expected PE machine 0xAA64, found 0x$($machine.ToString('X4'))"
}

$tempDirectory = Join-Path ([IO.Path]::GetTempPath()) "stylua-arm64-$([Guid]::NewGuid())"
New-Item -ItemType Directory -Path $tempDirectory | Out-Null

try {
    $fixture = Join-Path $tempDirectory "lazyvim-e2e.lua"
    [IO.File]::WriteAllText(
        $fixture,
        "local lazyvim={formatter=`"stylua`",architecture=`"arm64`"}`n",
        [Text.UTF8Encoding]::new($false)
    )
    $unformatted = [IO.File]::ReadAllText($fixture)

    & $resolvedBinaryPath $fixture
    if ($LASTEXITCODE -ne 0) {
        throw "StyLua failed to format the ARM64 runtime fixture"
    }

    if ([IO.File]::ReadAllText($fixture) -eq $unformatted) {
        throw "StyLua did not format the ARM64 runtime fixture"
    }

    & $resolvedBinaryPath --check $fixture
    if ($LASTEXITCODE -ne 0) {
        throw "StyLua failed its ARM64 formatter check"
    }
} finally {
    Remove-Item -LiteralPath $tempDirectory -Recurse -Force
}

Write-Output "Validated native ARM64 execution and PE machine 0x$($machine.ToString('X4'))"
