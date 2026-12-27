# MIT License
# Copyright (c) 2023 SineStriker
#
# Description: This script calls `qmcorecmd` to deploy dependencies on Windows.

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

trap {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}

$script:ScriptName = [System.IO.Path]::GetFileNameWithoutExtension($PSCommandPath)
$script:InputDir = ''
$script:PluginDir = ''
$script:LibDir = ''
$script:QmlDir = ''
$script:QMakePath = ''
$script:CoreCmdPath = ''
$script:Verbose = $false
$script:ListSources = $false
$script:QmlPath = ''
$script:ExtraPluginPaths = [System.Collections.Generic.List[string]]::new()
$script:Plugins = [System.Collections.Generic.List[string]]::new()
$script:QmlRelativePaths = [System.Collections.Generic.List[string]]::new()
$script:PluginSearchPaths = [System.Collections.Generic.List[string]]::new()
$script:ForwardedArguments = [System.Collections.Generic.List[string]]::new()
$script:ResponseFileArguments = [System.Collections.Generic.List[string]]::new()
$script:InputFiles = [System.Collections.Generic.List[string]]::new()

function Show-Usage {
    [Console]::Out.WriteLine("Usage: $script:ScriptName -i <dir> -m <path>")
    [Console]::Out.WriteLine('                   --plugindir <plugin_dir> --libdir <lib_dir> --qmldir <qml_dir>')
    [Console]::Out.WriteLine('                  [--qmake <qmake_path>] [--extra <extra_path>]...')
    [Console]::Out.WriteLine('                  [--qml <qml_module>]... [--plugin <plugin>]... [--copy <src> <dest>]...')
    [Console]::Out.WriteLine('                  [-L <path>]... [--args-file <file>]...')
    [Console]::Out.WriteLine('                  [-f] [-s] [-V] [--list-sources] [-h]')
}

function Stop-WithError {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message,

        [switch]$WithUsage
    )

    [Console]::Error.WriteLine("Error: $Message")
    if ($WithUsage) {
        Show-Usage
    }
    exit 1
}

function ConvertTo-WindowsPath {
    param([AllowEmptyString()][string]$Path)

    return $Path.Replace('/', '\')
}

function Resolve-ToolPath {
    param([Parameter(Mandatory = $true)][string]$Path)

    # cmd searches the working directory before PATH for a bare executable name.
    if ([System.IO.Path]::GetFileName($Path) -eq $Path) {
        if (Test-Path -LiteralPath ".\$Path" -PathType Leaf) {
            return ".\$Path"
        }
        if (-not [System.IO.Path]::HasExtension($Path)) {
            foreach ($extension in $env:PATHEXT -split ';') {
                if (Test-Path -LiteralPath ".\$Path$extension" -PathType Leaf) {
                    return ".\$Path$extension"
                }
            }
        }
    }
    return $Path
}

function Add-DeployArgument {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Values
    )

    foreach ($value in $Values) {
        $script:ForwardedArguments.Add($value)
    }
}

function Get-QMakeValue {
    param(
        [Parameter(Mandatory = $true)]
        [string]$QMakePath,

        [Parameter(Mandatory = $true)]
        [string]$Query
    )

    $global:LASTEXITCODE = 0
    $output = & $QMakePath -query $Query
    if ($global:LASTEXITCODE -ne 0) {
        throw "qmake -query $Query failed with exit code $global:LASTEXITCODE"
    }

    $result = ''
    foreach ($line in @($output)) {
        $text = ([string]$line).Trim()
        if ($text.Length -gt 0) {
            $result = $text
        }
    }
    return $result
}

function Get-InputFiles {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Directory
    )

    if (-not [System.IO.Directory]::Exists($Directory)) {
        return
    }

    $root = [System.IO.Path]::GetFullPath($Directory)
    foreach ($file in [System.IO.Directory]::EnumerateFiles(
            $root, '*', [System.IO.SearchOption]::AllDirectories)) {
        $extension = [System.IO.Path]::GetExtension($file)
        if ($extension -ieq '.exe' -or $extension -ieq '.dll') {
            Write-Output $file
        }
    }
}

function Test-DebugArtifact {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath
    )

    if ($FilePath.EndsWith('.pdb', [System.StringComparison]::OrdinalIgnoreCase) -or
        $FilePath.EndsWith('.dll.debug', [System.StringComparison]::OrdinalIgnoreCase)) {
        return $true
    }

    if ($FilePath.EndsWith('d.dll', [System.StringComparison]::OrdinalIgnoreCase)) {
        $releasePath = $FilePath.Substring(0, $FilePath.Length - 5) + '.dll'
        if ([System.IO.File]::Exists($releasePath)) {
            return $true
        }
    }

    return $false
}

function Add-Plugin {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Plugin
    )

    if ($Plugin.IndexOf('/') -lt 0) {
        Stop-WithError -Message "Invalid plugin format '$Plugin'. Expected format: <category>/<name>"
    }

    $parts = $Plugin -split '/', 3
    $category = $parts[0]
    $name = $parts[1]
    $destination = [System.IO.Path]::Combine($script:PluginDir, $category)
    $found = [System.Collections.Generic.HashSet[string]]::new(
        [System.StringComparer]::OrdinalIgnoreCase)

    foreach ($searchPath in $script:PluginSearchPaths) {
        $directory = [System.IO.Path]::Combine($searchPath, $category)
        if (-not [System.IO.Directory]::Exists($directory)) {
            continue
        }

        # The batch FOR expanded wildcards in the plugin name. On .NET Framework
        # a pattern ending in .dll can also match longer extensions.
        foreach ($candidate in [System.IO.Directory]::EnumerateFiles($directory, $name + '.dll')) {
            if ([System.IO.Path]::GetExtension($candidate) -ine '.dll' -or
                (Test-DebugArtifact -FilePath $candidate)) {
                continue
            }

            if ($found.Add([System.IO.Path]::GetFileName($candidate))) {
                Add-DeployArgument -Values @('-c', $candidate, $destination)
            }
        }
    }

    if ($found.Count -eq 0) {
        Stop-WithError -Message "Plugin '$Plugin' not found in any search paths."
    }
}

function Add-QmlFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath
    )

    $fullPath = [System.IO.Path]::GetFullPath($FilePath)
    if (Test-DebugArtifact -FilePath $fullPath) {
        return
    }

    $qmlRoot = [System.IO.Path]::GetFullPath($script:QmlPath).TrimEnd('\')
    $relativePath = $fullPath.Substring($qmlRoot.Length).TrimStart('\')
    $target = [System.IO.Path]::Combine($script:QmlDir, $relativePath)
    $targetDirectory = [System.IO.Path]::GetDirectoryName($target)
    $extension = [System.IO.Path]::GetExtension($fullPath)

    if ($extension -ieq '.dll' -or $extension -ieq '.exe') {
        Add-DeployArgument -Values @('-c', $fullPath, $targetDirectory)
    } elseif (-not $script:ListSources) {
        [void][System.IO.Directory]::CreateDirectory($targetDirectory)
        [System.IO.File]::Copy($fullPath, $target, $true)
    }
}

function Add-QmlModule {
    param(
        [Parameter(Mandatory = $true)]
        [string]$RelativePath
    )

    $fullPath = [System.IO.Path]::Combine($script:QmlPath, $RelativePath)
    if ([System.IO.Directory]::Exists($fullPath)) {
        foreach ($file in [System.IO.Directory]::EnumerateFiles(
                $fullPath, '*', [System.IO.SearchOption]::AllDirectories)) {
            Add-QmlFile -FilePath $file
        }
    } elseif ([System.IO.File]::Exists($fullPath)) {
        Add-QmlFile -FilePath $fullPath
    }
}

# Parse the GNU-style command line.
$rawArguments = @($args)
$index = 0
while ($index -lt $rawArguments.Count) {
    $argument = $rawArguments[$index]

    if ($argument -ceq '-i' -or $argument -ceq '-m' -or
        $argument -ceq '--plugindir' -or $argument -ceq '--libdir' -or
        $argument -ceq '--qmldir' -or $argument -ceq '--qmake' -or
        $argument -ceq '--extra' -or $argument -ceq '--plugin' -or
        $argument -ceq '--qml' -or $argument -ceq '-L') {
        $value = ''
        if ($index + 1 -lt $rawArguments.Count) {
            $value = $rawArguments[$index + 1]
        }
        $index += 2

        switch -CaseSensitive ($argument) {
            '-i' { $script:InputDir = $value }
            '-m' { $script:CoreCmdPath = $value }
            '--plugindir' { $script:PluginDir = $value }
            '--libdir' { $script:LibDir = $value }
            '--qmldir' { $script:QmlDir = $value }
            '--qmake' { $script:QMakePath = $value }
            '--extra' { $script:ExtraPluginPaths.Add($value) }
            '--plugin' { $script:Plugins.Add($value) }
            '--qml' { $script:QmlRelativePaths.Add($value) }
            '-L' { Add-DeployArgument -Values @('-L', $value) }
        }
        continue
    }

    if ($argument -ceq '--copy') {
        $source = ''
        $destination = ''
        if ($index + 1 -lt $rawArguments.Count) {
            $source = $rawArguments[$index + 1]
        }
        if ($index + 2 -lt $rawArguments.Count) {
            $destination = $rawArguments[$index + 2]
        }
        $index += 3
        Add-DeployArgument -Values @('-c', $source, $destination)
        continue
    }

    if ($argument -ceq '--args-file') {
        $value = ''
        if ($index + 1 -lt $rawArguments.Count) {
            $value = $rawArguments[$index + 1]
        }
        $index += 2
        $script:ResponseFileArguments.Add("@$value")
        continue
    }

    if ($argument -ceq '-f') {
        Add-DeployArgument -Values @('-f')
        $index++
        continue
    }

    if ($argument -ceq '-s') {
        Add-DeployArgument -Values @('-s')
        $index++
        continue
    }

    if ($argument -ceq '-V') {
        $script:Verbose = $true
        $index++
        continue
    }

    if ($argument -ceq '--list-sources') {
        $script:ListSources = $true
        $index++
        continue
    }

    if ($argument -ceq '-h') {
        Show-Usage
        exit 0
    }

    $index++
}

$script:InputDir = ConvertTo-WindowsPath -Path $script:InputDir
$script:PluginDir = ConvertTo-WindowsPath -Path $script:PluginDir
$script:LibDir = ConvertTo-WindowsPath -Path $script:LibDir
$script:QmlDir = ConvertTo-WindowsPath -Path $script:QmlDir
$script:CoreCmdPath = ConvertTo-WindowsPath -Path $script:CoreCmdPath

$required = @(
    @('INPUT_DIR', $script:InputDir),
    @('PLUGIN_DIR', $script:PluginDir),
    @('LIB_DIR', $script:LibDir),
    @('QML_DIR', $script:QmlDir),
    @('CORECMD_PATH', $script:CoreCmdPath)
)
foreach ($item in $required) {
    if ([string]::IsNullOrEmpty($item[1])) {
        Stop-WithError -Message "Missing required argument '$($item[0])'" -WithUsage
    }
}

$script:CoreCmdPath = Resolve-ToolPath -Path $script:CoreCmdPath
if (-not [string]::IsNullOrEmpty($script:QMakePath)) {
    $script:QMakePath = Resolve-ToolPath -Path $script:QMakePath
    $qmakePluginPath = ConvertTo-WindowsPath -Path (Get-QMakeValue -QMakePath $script:QMakePath -Query 'QT_INSTALL_PLUGINS')
    if (-not [string]::IsNullOrEmpty($qmakePluginPath)) {
        $script:PluginSearchPaths.Add($qmakePluginPath)
    }

    $script:QmlPath = ConvertTo-WindowsPath -Path (Get-QMakeValue -QMakePath $script:QMakePath -Query 'QT_INSTALL_QML')

    $qtBinPath = Get-QMakeValue -QMakePath $script:QMakePath -Query 'QT_INSTALL_BINS'
    Add-DeployArgument -Values @('-L', $qtBinPath)
}

foreach ($path in $script:ExtraPluginPaths) {
    $script:PluginSearchPaths.Add($path)
}

if ($script:QmlRelativePaths.Count -gt 0 -and [string]::IsNullOrEmpty($script:QmlPath)) {
    Stop-WithError -Message 'qmake path must be specified when QML paths are provided'
}

foreach ($file in @(Get-InputFiles -Directory $script:InputDir)) {
    $script:InputFiles.Add($file)
}

foreach ($plugin in $script:Plugins) {
    Add-Plugin -Plugin $plugin
}

foreach ($relativePath in $script:QmlRelativePaths) {
    Add-QmlModule -RelativePath $relativePath
}

$argumentsFile = [System.IO.Path]::Combine(
    (Get-Location -PSProvider FileSystem).ProviderPath, 'windeps_args.txt')
if ([System.IO.File]::Exists($argumentsFile)) {
    [System.IO.File]::Delete($argumentsFile)
}

$lines = [System.Collections.Generic.List[string]]::new()
foreach ($file in $script:InputFiles) {
    $lines.Add($file)
}
foreach ($value in $script:ForwardedArguments) {
    $lines.Add($value)
}
$lines.Add('-o')
$lines.Add($script:LibDir)
if ($script:ListSources) {
    $lines.Add('-n')
    $lines.Add('--list')
    $lines.Add('source')
} elseif ($script:Verbose) {
    $lines.Add('-V')
}

try {
    $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
    [System.IO.File]::WriteAllLines($argumentsFile, $lines.ToArray(), $utf8NoBom)

    $deployArguments = [System.Collections.Generic.List[string]]::new()
    $deployArguments.Add('deploy')
    $deployArguments.Add("@$argumentsFile")
    foreach ($responseFile in $script:ResponseFileArguments) {
        $deployArguments.Add($responseFile)
    }

    $global:LASTEXITCODE = 0
    $nativeErrorPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $nativeArguments = $deployArguments.ToArray()
        & $script:CoreCmdPath @nativeArguments
        $nativeSucceeded = $?
        $deployResult = $global:LASTEXITCODE
    } finally {
        $ErrorActionPreference = $nativeErrorPreference
    }

    if (-not $nativeSucceeded -and $deployResult -eq 0) {
        $deployResult = 1
    }
} finally {
    if ([System.IO.File]::Exists($argumentsFile)) {
        [System.IO.File]::Delete($argumentsFile)
    }
}

exit $deployResult
