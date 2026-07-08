[CmdletBinding()]
param(
    [ValidateSet('render', 'config', 'reset-config', 'show-config', 'help')]
    [string]$Command = 'render',
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$workspaceRoot = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $PSCommandPath }
$configPath = Join-Path $workspaceRoot '.video-wizard.config.json'

function Write-Rule {
    param(
        [int]$Length = 72,
        [string]$Character = '=',
        [ConsoleColor]$Color = [ConsoleColor]::DarkCyan
    )

    Write-Host ($Character * $Length) -ForegroundColor $Color
}

function Write-Banner {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Title,
        [string]$Subtitle
    )

    Write-Host ''
    Write-Rule
    Write-Host ("  {0}" -f $Title) -ForegroundColor Cyan

    if (-not [string]::IsNullOrWhiteSpace($Subtitle)) {
        Write-Host ("  {0}" -f $Subtitle) -ForegroundColor Gray
    }

    Write-Rule
}

function Write-Section {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Title
    )

    Write-Host ''
    Write-Rule -Character '-' -Color DarkCyan
    Write-Host ("  {0}" -f $Title) -ForegroundColor Cyan
    Write-Rule -Character '-' -Color DarkCyan
}

function Write-StatusLine {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('Info', 'Success', 'Warning', 'Error', 'Hint', 'Action')]
        [string]$Level,
        [Parameter(Mandatory = $true)]
        [string]$Message
    )

    $style = switch ($Level) {
        'Info' { @{ Label = '[INFO]'; Color = 'Cyan' } }
        'Success' { @{ Label = '[ OK ]'; Color = 'Green' } }
        'Warning' { @{ Label = '[WARN]'; Color = 'Yellow' } }
        'Error' { @{ Label = '[FAIL]'; Color = 'Red' } }
        'Hint' { @{ Label = '[TIP ]'; Color = 'DarkCyan' } }
        'Action' { @{ Label = '[DO  ]'; Color = 'Magenta' } }
    }

    Write-Host '  ' -NoNewline
    Write-Host $style.Label -NoNewline -ForegroundColor $style.Color
    Write-Host (" {0}" -f $Message)
}

function Write-InfoLine {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Label,
        [Parameter(Mandatory = $true)]
        [string]$Value
    )

    Write-Host '  ' -NoNewline
    Write-Host ("{0,-16}" -f ($Label + ':')) -NoNewline -ForegroundColor DarkCyan
    Write-Host $Value
}

function Write-CommandPreview {
    param(
        [Parameter(Mandatory = $true)]
        [string]$CommandLine
    )

    Write-Host ''
    Write-Host '  Command preview' -ForegroundColor DarkCyan
    Write-Rule -Length 72 -Character '.' -Color DarkGray
    Write-Host $CommandLine -ForegroundColor Gray
    Write-Rule -Length 72 -Character '.' -Color DarkGray
}

function Get-CommandDefinitions {
    return @(
        [PSCustomObject]@{
            Name = 'render'
            Description = 'Start the render wizard using the saved root folder. This is the default command.'
        },
        [PSCustomObject]@{
            Name = 'render -DryRun'
            Description = 'Preview the ffmpeg command and selected files without rendering the video.'
        },
        [PSCustomObject]@{
            Name = 'config'
            Description = 'Set or change the saved root folder that contains one folder per song.'
        },
        [PSCustomObject]@{
            Name = 'reset-config'
            Description = 'Clear saved settings and prompt for the root folder again.'
        },
        [PSCustomObject]@{
            Name = 'show-config'
            Description = 'Display the current saved settings and where the config file lives.'
        },
        [PSCustomObject]@{
            Name = 'help'
            Description = 'Show this command list, setup notes, and example usage.'
        }
    )
}

function Write-CommandList {
    foreach ($definition in Get-CommandDefinitions) {
        Write-Host '  ' -NoNewline
        Write-Host ("{0,-18}" -f $definition.Name) -NoNewline -ForegroundColor Green
        Write-Host $definition.Description -ForegroundColor Gray
    }
}

function Load-Config {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $config = @{}

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return $config
    }

    try {
        $rawConfig = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
        foreach ($property in $rawConfig.PSObject.Properties) {
            $config[$property.Name] = [string]$property.Value
        }
    }
    catch {
        Write-Warning "Could not read config file at $Path. A new one will be created if needed."
    }

    return $config
}

function Save-Config {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Config,
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $json = $Config | ConvertTo-Json
    Set-Content -LiteralPath $Path -Value $json -Encoding UTF8
}

function Resolve-ExistingPath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$InputPath,
        [Parameter(Mandatory = $true)]
        [ValidateSet('File', 'Directory')]
        [string]$PathType
    )

    $resolvedPath = Resolve-Path -LiteralPath $InputPath -ErrorAction Stop |
        Select-Object -First 1 -ExpandProperty Path

    if ($PathType -eq 'File' -and -not (Test-Path -LiteralPath $resolvedPath -PathType Leaf)) {
        throw "Path is not a file: $resolvedPath"
    }

    if ($PathType -eq 'Directory' -and -not (Test-Path -LiteralPath $resolvedPath -PathType Container)) {
        throw "Path is not a directory: $resolvedPath"
    }

    return $resolvedPath
}

function Read-YesNo {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Prompt,
        [bool]$DefaultYes = $true
    )

    $suffix = if ($DefaultYes) { '[Y/n]' } else { '[y/N]' }

    while ($true) {
        $answer = (Read-Host "$Prompt $suffix").Trim().ToLowerInvariant()

        if ([string]::IsNullOrWhiteSpace($answer)) {
            return $DefaultYes
        }

        if ($answer -in @('y', 'yes')) {
            return $true
        }

        if ($answer -in @('n', 'no')) {
            return $false
        }

        Write-Warning 'Please answer y or n.'
    }
}

function Open-RenderedFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath
    )

    try {
        Start-Process -FilePath $FilePath | Out-Null
    }
    catch {
        Write-Warning "Could not open the rendered video: $FilePath"
    }
}

function Open-RenderedFileLocation {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath
    )

    try {
        Start-Process -FilePath 'explorer.exe' -ArgumentList "/select,`"$FilePath`"" | Out-Null
    }
    catch {
        Write-Warning "Could not open the file location for: $FilePath"
    }
}

function Read-MenuSelection {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Title,
        [Parameter(Mandatory = $true)]
        [string[]]$Options,
        [string]$CustomLabel,
        [switch]$AllowQuit
    )

    while ($true) {
        Write-Section $Title

        for ($index = 0; $index -lt $Options.Count; $index++) {
            Write-Host '  ' -NoNewline
            Write-Host ("[{0}]" -f ($index + 1)) -NoNewline -ForegroundColor Green
            Write-Host (" {0}" -f $Options[$index])
        }

        if ($CustomLabel) {
            Write-Host '  ' -NoNewline
            Write-Host '[C]' -NoNewline -ForegroundColor Yellow
            Write-Host (" {0}" -f $CustomLabel)
        }

        if ($AllowQuit) {
            Write-Host '  ' -NoNewline
            Write-Host '[Q]' -NoNewline -ForegroundColor DarkGray
            Write-Host ' Quit'
        }

        $hintParts = @('type a number')
        if ($CustomLabel) {
            $hintParts += 'C = custom path'
        }
        if ($AllowQuit) {
            $hintParts += 'Q = quit'
        }

        Write-Host ''
        Write-StatusLine -Level Hint -Message (($hintParts -join ' | ') + '.')

        $choice = (Read-Host 'Choose').Trim()

        if ([string]::IsNullOrWhiteSpace($choice)) {
            Write-Warning 'Please choose one of the listed options.'
            continue
        }

        if ($CustomLabel -and $choice.Equals('C', [System.StringComparison]::OrdinalIgnoreCase)) {
            return '__CUSTOM__'
        }

        if ($AllowQuit -and $choice.Equals('Q', [System.StringComparison]::OrdinalIgnoreCase)) {
            return '__QUIT__'
        }

        $selectionNumber = 0
        if ([int]::TryParse($choice, [ref]$selectionNumber)) {
            if ($selectionNumber -ge 1 -and $selectionNumber -le $Options.Count) {
                return $selectionNumber - 1
            }
        }

        Write-Warning 'That option is not valid.'
    }
}

function Select-Directory {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Title,
        [Parameter(Mandatory = $true)]
        [System.IO.DirectoryInfo[]]$Directories,
        [Parameter(Mandatory = $true)]
        [string]$CustomPrompt
    )

    $options = @()
    foreach ($directory in $Directories) {
        $options += "{0}  [{1}]" -f $directory.Name, $directory.FullName
    }

    while ($true) {
        $choice = Read-MenuSelection -Title $Title -Options $options -CustomLabel 'Enter a custom folder path' -AllowQuit

        if ($choice -eq '__QUIT__') {
            throw 'Cancelled by user.'
        }

        if ($choice -eq '__CUSTOM__') {
            $customPath = (Read-Host $CustomPrompt).Trim()
            if ([string]::IsNullOrWhiteSpace($customPath)) {
                Write-Warning 'Folder path cannot be empty.'
                continue
            }

            try {
                return Resolve-ExistingPath -InputPath $customPath -PathType Directory
            }
            catch {
                Write-Warning $_.Exception.Message
                continue
            }
        }

        return $Directories[$choice].FullName
    }
}

function Test-AllowedExtension {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,
        [Parameter(Mandatory = $true)]
        [string[]]$AllowedExtensions
    )

    $extension = [System.IO.Path]::GetExtension($FilePath).ToLowerInvariant()
    return $AllowedExtensions -contains $extension
}

function Select-File {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Title,
        [Parameter(Mandatory = $true)]
        [System.IO.FileInfo[]]$Files,
        [Parameter(Mandatory = $true)]
        [string[]]$AllowedExtensions,
        [Parameter(Mandatory = $true)]
        [string]$CustomPrompt
    )

    $options = @()
    foreach ($file in $Files) {
        $sizeInMb = [Math]::Round(($file.Length / 1MB), 2)
        $options += "{0}  ({1} MB)" -f $file.Name, $sizeInMb
    }

    while ($true) {
        $choice = Read-MenuSelection -Title $Title -Options $options -CustomLabel 'Enter a custom file path' -AllowQuit

        if ($choice -eq '__QUIT__') {
            throw 'Cancelled by user.'
        }

        if ($choice -eq '__CUSTOM__') {
            $customPath = (Read-Host $CustomPrompt).Trim()
            if ([string]::IsNullOrWhiteSpace($customPath)) {
                Write-Warning 'File path cannot be empty.'
                continue
            }

            try {
                $resolvedFile = Resolve-ExistingPath -InputPath $customPath -PathType File
            }
            catch {
                Write-Warning $_.Exception.Message
                continue
            }

            if (-not (Test-AllowedExtension -FilePath $resolvedFile -AllowedExtensions $AllowedExtensions)) {
                Write-Warning ("Allowed file types: {0}" -f ($AllowedExtensions -join ', '))
                continue
            }

            return $resolvedFile
        }

        return $Files[$choice].FullName
    }
}

function Get-FilesByExtension {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FolderPath,
        [Parameter(Mandatory = $true)]
        [string[]]$Extensions,
        [string[]]$ExcludeNames = @()
    )

    $excludeLookup = @{}
    foreach ($excludeName in $ExcludeNames) {
        $excludeLookup[$excludeName.ToLowerInvariant()] = $true
    }

    $files = Get-ChildItem -LiteralPath $FolderPath -File |
        Where-Object {
            ($Extensions -contains $_.Extension.ToLowerInvariant()) -and
            (-not $excludeLookup.ContainsKey($_.Name.ToLowerInvariant()))
        } |
        Sort-Object Name

    return @($files)
}

function Read-OutputPath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$SongFolderPath,
        [Parameter(Mandatory = $true)]
        [string]$DefaultFileName
    )

    while ($true) {
        $inputValue = (Read-Host "Output file name or path [$DefaultFileName]").Trim()

        if ([string]::IsNullOrWhiteSpace($inputValue)) {
            $candidatePath = Join-Path $SongFolderPath $DefaultFileName
        }
        elseif ([System.IO.Path]::IsPathRooted($inputValue)) {
            $candidatePath = $inputValue
        }
        else {
            $candidatePath = Join-Path $SongFolderPath $inputValue
        }

        if ([System.IO.Path]::GetExtension($candidatePath).ToLowerInvariant() -ne '.mp4') {
            Write-Warning 'Output file must use the .mp4 extension.'
            continue
        }

        $parentFolder = Split-Path -Parent $candidatePath
        if (-not (Test-Path -LiteralPath $parentFolder -PathType Container)) {
            Write-Warning "Folder does not exist: $parentFolder"
            continue
        }

        $resolvedParent = Resolve-ExistingPath -InputPath $parentFolder -PathType Directory
        return Join-Path $resolvedParent (Split-Path -Leaf $candidatePath)
    }
}

function Quote-Argument {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Value
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return '""'
    }

    if ($Value -match '[\s"]') {
        return '"' + $Value.Replace('"', '\"') + '"'
    }

    return $Value
}

function Format-CommandLine {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ExecutablePath,
        [Parameter(Mandatory = $true)]
        [string[]]$Arguments
    )

    $allParts = @($ExecutablePath) + $Arguments
    return ($allParts | ForEach-Object { Quote-Argument -Value $_ }) -join ' '
}

function Get-ConfiguredRootFolder {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Config,
        [switch]$Silent
    )

    $savedPath = ''
    if ($Config.ContainsKey('rootFolder')) {
        $savedPath = $Config['rootFolder']
    }

    if ([string]::IsNullOrWhiteSpace($savedPath)) {
        return $null
    }

    try {
        return Resolve-ExistingPath -InputPath $savedPath -PathType Directory
    }
    catch {
        if (-not $Silent) {
            Write-Warning "Saved root folder is no longer available: $savedPath"
        }

        return $null
    }
}

function Migrate-LegacyConfig {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Config
    )

    if ($Config.ContainsKey('rootFolder')) {
        return
    }

    if (-not $Config.ContainsKey('lastBandFolder')) {
        return
    }

    $legacyRootFolder = $Config['lastBandFolder']
    if ([string]::IsNullOrWhiteSpace($legacyRootFolder)) {
        $Config.Remove('lastBandFolder') | Out-Null
        Save-Config -Config $Config -Path $configPath
        return
    }

    $Config['rootFolder'] = $legacyRootFolder
    $Config.Remove('lastBandFolder') | Out-Null
    Save-Config -Config $Config -Path $configPath
}

function Show-Welcome {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Config
    )

    $rootFolder = Get-ConfiguredRootFolder -Config $Config -Silent
    $rootFolderDisplay = if ($rootFolder) {
        $rootFolder
    }
    elseif ($Config.ContainsKey('rootFolder') -and -not [string]::IsNullOrWhiteSpace($Config['rootFolder'])) {
        "$($Config['rootFolder']) (missing)"
    }
    else {
        '(not configured yet)'
    }

    Write-Banner -Title 'MYBand Video Wizard' -Subtitle 'Create YouTube videos from an audio track plus a cover image or looping video.'
    Write-InfoLine -Label 'Root folder' -Value $rootFolderDisplay
    Write-InfoLine -Label 'Config file' -Value $configPath
    Write-StatusLine -Level Hint -Message 'Use .\video-wizard.cmd help for examples and setup notes.'
    Write-Host ''
    Write-Host '  Available commands' -ForegroundColor Cyan
    Write-CommandList
}

function Show-Help {
    Write-Section 'Help'
    Write-StatusLine -Level Info -Message 'The root folder should contain one folder per song.'
    Write-StatusLine -Level Hint -Message 'Example: if files live in V:\MYBand\WEH8ME\<song title>, use V:\MYBand\WEH8ME.'
    Write-Host ''
    Write-Host '  Available commands' -ForegroundColor Cyan
    Write-CommandList
    Write-Host ''
    Write-Host '  Examples' -ForegroundColor Cyan
    Write-Host '    .\video-wizard.cmd' -ForegroundColor Gray
    Write-Host '    .\video-wizard.cmd render -DryRun' -ForegroundColor Gray
    Write-Host '    .\video-wizard.cmd config' -ForegroundColor Gray
    Write-Host '    .\video-wizard.cmd reset-config' -ForegroundColor Gray
    Write-Host '    .\video-wizard.cmd show-config' -ForegroundColor Gray
}

function Show-CurrentConfig {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Config
    )

    $rootFolder = Get-ConfiguredRootFolder -Config $Config -Silent
    $savedRootDisplay = if ($rootFolder) {
        $rootFolder
    }
    elseif ($Config.ContainsKey('rootFolder') -and -not [string]::IsNullOrWhiteSpace($Config['rootFolder'])) {
        "$($Config['rootFolder']) (missing)"
    }
    else {
        '(not configured)'
    }

    $savedFfmpegDisplay = if ($Config.ContainsKey('ffmpegPath') -and -not [string]::IsNullOrWhiteSpace($Config['ffmpegPath'])) {
        if (Test-Path -LiteralPath $Config['ffmpegPath'] -PathType Leaf) {
            $Config['ffmpegPath']
        }
        else {
            "$($Config['ffmpegPath']) (missing)"
        }
    }
    else {
        '(not saved, auto-detect will be used)'
    }

    Write-Section 'Current Settings'
    Write-InfoLine -Label 'Root folder' -Value $savedRootDisplay
    Write-InfoLine -Label 'ffmpeg path' -Value $savedFfmpegDisplay
    Write-InfoLine -Label 'Config file' -Value $configPath
}

function Configure-RootFolder {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Config
    )

    Write-Section 'Root Folder Setup'
    Write-StatusLine -Level Info -Message 'Choose the folder that contains one folder per song.'
    Write-StatusLine -Level Hint -Message 'Example: if songs live in V:\MYBand\WEH8ME\<song title>, choose V:\MYBand\WEH8ME.'

    $candidateDirectories = @(Get-ChildItem -LiteralPath $workspaceRoot -Directory | Sort-Object Name)

    $selectedRootFolder = Select-Directory `
        -Title 'Select root folder' `
        -Directories $candidateDirectories `
        -CustomPrompt 'Enter the full path to the root folder'

    $Config['rootFolder'] = $selectedRootFolder
    Save-Config -Config $Config -Path $configPath

    Write-Host ''
    Write-StatusLine -Level Success -Message "Saved root folder: $selectedRootFolder"
    return $selectedRootFolder
}

function Ensure-RootFolderConfigured {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Config
    )

    $rootFolder = Get-ConfiguredRootFolder -Config $Config -Silent
    if ($rootFolder) {
        return $rootFolder
    }

    if ($Config.ContainsKey('rootFolder') -and -not [string]::IsNullOrWhiteSpace($Config['rootFolder'])) {
        Write-Warning "Saved root folder is no longer available: $($Config['rootFolder'])"
    }
    else {
        Write-Host ''
        Write-StatusLine -Level Warning -Message 'No root folder is configured yet. Let''s set it up now.'
    }

    return Configure-RootFolder -Config $Config
}

function Reset-Settings {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Config
    )

    Write-Section 'Reset Settings'

    if (-not (Read-YesNo -Prompt 'Clear saved settings and configure the root folder again now?' -DefaultYes $true)) {
        Write-Warning 'Reset cancelled.'
        return
    }

    $Config.Clear()
    Save-Config -Config $Config -Path $configPath
    Write-StatusLine -Level Success -Message 'Saved settings cleared.'

    Configure-RootFolder -Config $Config | Out-Null
}

function Get-FfmpegPath {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Config
    )

    $commandMatch = Get-Command ffmpeg.exe -ErrorAction SilentlyContinue |
        Select-Object -First 1 -ExpandProperty Source

    if (-not $commandMatch) {
        $commandMatch = Get-Command ffmpeg -ErrorAction SilentlyContinue |
            Select-Object -First 1 -ExpandProperty Source
    }

    $candidates = @(
        $Config['ffmpegPath'],
        $commandMatch,
        (Join-Path $workspaceRoot 'ffmpeg.exe'),
        (Join-Path $workspaceRoot 'tools\ffmpeg\bin\ffmpeg.exe'),
        (Join-Path $workspaceRoot '.tools\ffmpeg\bin\ffmpeg.exe'),
        "$env:LOCALAPPDATA\Microsoft\WinGet\Links\ffmpeg.exe",
        "$env:ProgramFiles\ffmpeg\bin\ffmpeg.exe",
        "${env:ProgramFiles(x86)}\ffmpeg\bin\ffmpeg.exe",
        'C:\ffmpeg\bin\ffmpeg.exe'
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }

    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            return Resolve-ExistingPath -InputPath $candidate -PathType File
        }
    }

    Write-Section 'ffmpeg Setup'
    Write-StatusLine -Level Warning -Message 'ffmpeg.exe was not found automatically.'
    Write-StatusLine -Level Info -Message 'If you already have it, paste the full path to ffmpeg.exe.'
    Write-StatusLine -Level Hint -Message 'If not, install ffmpeg first and rerun the wizard.'

    while ($true) {
        $customPath = (Read-Host 'Path to ffmpeg.exe (blank to cancel)').Trim()

        if ([string]::IsNullOrWhiteSpace($customPath)) {
            return $null
        }

        try {
            $resolvedFile = Resolve-ExistingPath -InputPath $customPath -PathType File
        }
        catch {
            Write-Warning $_.Exception.Message
            continue
        }

        if ([System.IO.Path]::GetFileName($resolvedFile).ToLowerInvariant() -ne 'ffmpeg.exe') {
            Write-Warning 'Please choose ffmpeg.exe.'
            continue
        }

        if (Read-YesNo -Prompt 'Remember this ffmpeg path for next time?' -DefaultYes $true) {
            $Config['ffmpegPath'] = $resolvedFile
            Save-Config -Config $Config -Path $configPath
        }

        return $resolvedFile
    }
}

function Build-FfmpegArguments {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('image', 'video')]
        [string]$Mode,
        [Parameter(Mandatory = $true)]
        [string]$VisualPath,
        [Parameter(Mandatory = $true)]
        [string]$AudioPath,
        [Parameter(Mandatory = $true)]
        [string]$OutputPath,
        [bool]$OverwriteOutput
    )

    $videoFilter = 'scale=1920:1080:force_original_aspect_ratio=decrease,pad=1920:1080:(ow-iw)/2:(oh-ih)/2:black,format=yuv420p'
    $arguments = @()

    if ($OverwriteOutput) {
        $arguments += '-y'
    }
    else {
        $arguments += '-n'
    }

    $arguments += '-hide_banner'

    if ($Mode -eq 'image') {
        $arguments += @(
            '-loop', '1',
            '-framerate', '1',
            '-i', $VisualPath,
            '-i', $AudioPath,
            '-map', '0:v:0',
            '-map', '1:a:0',
            '-c:v', 'libx264',
            '-preset', 'medium',
            '-tune', 'stillimage',
            '-vf', $videoFilter,
            '-r', '30',
            '-c:a', 'aac',
            '-b:a', '320k',
            '-shortest',
            '-movflags', '+faststart',
            '-pix_fmt', 'yuv420p',
            $OutputPath
        )
    }
    else {
        $arguments += @(
            '-stream_loop', '-1',
            '-i', $VisualPath,
            '-i', $AudioPath,
            '-map', '0:v:0',
            '-map', '1:a:0',
            '-c:v', 'libx264',
            '-preset', 'medium',
            '-vf', $videoFilter,
            '-r', '30',
            '-c:a', 'aac',
            '-b:a', '320k',
            '-shortest',
            '-movflags', '+faststart',
            '-pix_fmt', 'yuv420p',
            $OutputPath
        )
    }

    return ,$arguments
}

function Start-RenderWizard {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Config,
        [switch]$DryRunMode
    )

    $rootFolderPath = Ensure-RootFolderConfigured -Config $Config

    Write-Section 'Render Wizard'
    Write-StatusLine -Level Info -Message 'This wizard will combine an audio file with either a still image or a looping video.'
    Write-StatusLine -Level Action -Message "Using root folder: $rootFolderPath"

    $songDirectories = @(Get-ChildItem -LiteralPath $rootFolderPath -Directory | Sort-Object Name)
    if (-not $songDirectories) {
        throw "No song folders were found inside $rootFolderPath"
    }

    $songFolderPath = Select-Directory `
        -Title 'Select song folder' `
        -Directories $songDirectories `
        -CustomPrompt 'Enter the full path to the song folder'

    $audioFiles = Get-FilesByExtension -FolderPath $songFolderPath -Extensions @('.mp3', '.wav', '.flac', '.m4a', '.aac')
    if (-not $audioFiles) {
        throw "No audio files were found in $songFolderPath"
    }

    $audioPath = Select-File `
        -Title 'Select audio file' `
        -Files $audioFiles `
        -AllowedExtensions @('.mp3', '.wav', '.flac', '.m4a', '.aac') `
        -CustomPrompt 'Enter the full path to the audio file'

    $visualModeChoice = Read-MenuSelection `
        -Title 'Choose visual source type' `
        -Options @('Still image', 'Looping video') `
        -AllowQuit

    if ($visualModeChoice -eq '__QUIT__') {
        throw 'Cancelled by user.'
    }

    $visualMode = if ($visualModeChoice -eq 0) { 'image' } else { 'video' }

    if ($visualMode -eq 'image') {
        $visualFiles = Get-FilesByExtension `
            -FolderPath $songFolderPath `
            -Extensions @('.png', '.jpg', '.jpeg', '.webp', '.bmp')

        if (-not $visualFiles) {
            $visualFiles = @()
        }

        $visualPath = Select-File `
            -Title 'Select cover image' `
            -Files $visualFiles `
            -AllowedExtensions @('.png', '.jpg', '.jpeg', '.webp', '.bmp') `
            -CustomPrompt 'Enter the full path to the image file'
    }
    else {
        $visualFiles = Get-FilesByExtension `
            -FolderPath $songFolderPath `
            -Extensions @('.mp4', '.mov', '.mkv', '.webm', '.avi') `
            -ExcludeNames @('output.mp4')

        if (-not $visualFiles) {
            $visualFiles = @()
        }

        $visualPath = Select-File `
            -Title 'Select loop video' `
            -Files $visualFiles `
            -AllowedExtensions @('.mp4', '.mov', '.mkv', '.webm', '.avi') `
            -CustomPrompt 'Enter the full path to the loop video file'
    }

    $defaultOutputName = 'output.mp4'

    while ($true) {
        $outputPath = Read-OutputPath -SongFolderPath $songFolderPath -DefaultFileName $defaultOutputName
        if (-not (Test-Path -LiteralPath $outputPath -PathType Leaf)) {
            $overwriteOutput = $false
            break
        }

        if (Read-YesNo -Prompt "Output already exists at $outputPath. Overwrite it?" -DefaultYes $false) {
            $overwriteOutput = $true
            break
        }
    }

    $ffmpegPath = Get-FfmpegPath -Config $Config
    if (-not $ffmpegPath) {
        Write-Warning 'Rendering was cancelled because ffmpeg.exe is not configured.'
        return
    }

    $arguments = Build-FfmpegArguments `
        -Mode $visualMode `
        -VisualPath $visualPath `
        -AudioPath $audioPath `
        -OutputPath $outputPath `
        -OverwriteOutput $overwriteOutput

    Write-Section 'Render Summary'
    Write-InfoLine -Label 'Root folder' -Value $rootFolderPath
    Write-InfoLine -Label 'Song folder' -Value $songFolderPath
    Write-InfoLine -Label 'Audio' -Value $audioPath
    Write-InfoLine -Label 'Visual mode' -Value $visualMode
    Write-InfoLine -Label 'Visual file' -Value $visualPath
    Write-InfoLine -Label 'Output' -Value $outputPath
    Write-InfoLine -Label 'ffmpeg' -Value $ffmpegPath

    $commandPreview = Format-CommandLine -ExecutablePath $ffmpegPath -Arguments $arguments
    Write-CommandPreview -CommandLine $commandPreview

    if ($DryRunMode) {
        Write-Host ''
        Write-StatusLine -Level Warning -Message 'Dry run finished. No video was rendered.'
        return
    }

    if (-not (Read-YesNo -Prompt 'Start rendering now?' -DefaultYes $true)) {
        Write-Warning 'Rendering cancelled.'
        return
    }

    Write-Section 'Rendering'
    Write-StatusLine -Level Action -Message 'Running ffmpeg now. Progress output will appear below.'
    Write-Rule -Length 72 -Character '.' -Color DarkGray
    & $ffmpegPath @arguments
    $exitCode = $LASTEXITCODE
    Write-Rule -Length 72 -Character '.' -Color DarkGray

    if ($exitCode -ne 0) {
        throw "ffmpeg exited with code $exitCode"
    }

    Write-Section 'Done'
    Write-StatusLine -Level Success -Message "Video created successfully: $outputPath"

    if (Read-YesNo -Prompt 'Open the rendered video now?' -DefaultYes $true) {
        Open-RenderedFile -FilePath $outputPath
    }

    if (Read-YesNo -Prompt 'Open the file location in Explorer?' -DefaultYes $true) {
        Open-RenderedFileLocation -FilePath $outputPath
    }
}

try {
    $config = Load-Config -Path $configPath
    Migrate-LegacyConfig -Config $config
    Show-Welcome -Config $config

    switch ($Command) {
        'help' {
            Show-Help
        }
        'config' {
            Configure-RootFolder -Config $config | Out-Null
        }
        'reset-config' {
            Reset-Settings -Config $config
        }
        'show-config' {
            Show-CurrentConfig -Config $config
        }
        'render' {
            Start-RenderWizard -Config $config -DryRunMode:$DryRun
        }
    }
}
catch {
    Write-Host ''
    Write-StatusLine -Level Error -Message $_.Exception.Message
    exit 1
}
