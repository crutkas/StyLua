[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $BinaryPath
)

$ErrorActionPreference = "Stop"

if ((node -p "process.arch") -ne "arm64") {
    throw "Windows ARM64 npm validation requires native ARM64 Node.js"
}

$resolvedBinaryPath = (Resolve-Path -LiteralPath $BinaryPath).Path
$repositoryRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$platformDirectory = Join-Path $repositoryRoot "stylua-npm-bin/platforms/win32-arm64"
$mainPackageDirectory = Join-Path $repositoryRoot "stylua-npm-bin"
$platformBinary = Join-Path $platformDirectory "stylua.exe"
$tempDirectory = Join-Path ([IO.Path]::GetTempPath()) "stylua-npm-arm64-$([Guid]::NewGuid())"
$testInstall = Join-Path $tempDirectory "test-install"

if (Test-Path -LiteralPath $platformBinary) {
    throw "Refusing to overwrite $platformBinary"
}

New-Item -ItemType Directory -Path $tempDirectory | Out-Null

try {
    Copy-Item -LiteralPath $resolvedBinaryPath -Destination $platformBinary

    Push-Location $platformDirectory
    try {
        $platformPackageName = (
            npm pack --silent --pack-destination $tempDirectory |
                Select-Object -Last 1
        ).Trim()
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to pack the Windows ARM64 npm package"
        }
        $platformPackage = Join-Path $tempDirectory $platformPackageName
    } finally {
        Pop-Location
    }

    Push-Location $mainPackageDirectory
    try {
        $mainPackageName = (
            npm pack --silent --pack-destination $tempDirectory |
                Select-Object -Last 1
        ).Trim()
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to pack the main npm package"
        }
        $mainPackage = Join-Path $tempDirectory $mainPackageName
    } finally {
        Pop-Location
    }

    New-Item -ItemType Directory -Path $testInstall | Out-Null
    Push-Location $testInstall
    try {
        npm install --no-save $platformPackage $mainPackage
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to install the Windows ARM64 npm packages"
        }

        $fixture = Join-Path $testInstall "lazyvim-e2e.lua"
        [IO.File]::WriteAllText(
            $fixture,
            "local lazyvim={formatter=`"stylua`",architecture=`"arm64`"}`n",
            [Text.UTF8Encoding]::new($false)
        )
        $unformatted = [IO.File]::ReadAllText($fixture)

        & "./node_modules/.bin/stylua.cmd" $fixture
        if ($LASTEXITCODE -ne 0) {
            throw "The npm-packaged formatter failed"
        }

        if ([IO.File]::ReadAllText($fixture) -eq $unformatted) {
            throw "The npm-packaged formatter did not format the runtime fixture"
        }

        & "./node_modules/.bin/stylua.cmd" --check $fixture
        if ($LASTEXITCODE -ne 0) {
            throw "The npm-packaged formatter check failed"
        }
    } finally {
        Pop-Location
    }
} finally {
    if (Test-Path -LiteralPath $platformBinary) {
        Remove-Item -LiteralPath $platformBinary -Force
    }
    Remove-Item -LiteralPath $tempDirectory -Recurse -Force
}

Write-Output "Validated native Windows ARM64 npm package wiring"
