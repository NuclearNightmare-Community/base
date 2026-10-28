<#
.SYNOPSIS
  Installs the Nuclear Nightmare base pack (pinned UE4SS + Nucleus) and mod zips into the game, or uninstalls them.
.DESCRIPTION
  Run it from the extracted base pack (or pass -Pack), never from inside the game folder:

    powershell -ExecutionPolicy Bypass -File .\Install-NNMods.ps1 -GameDir "<folder that holds NuclearNightmare\>"

  Before writing anything it checks the pack (the pinned UE4SS files, Nucleus), every -Mod zip and the game's
  NuclearNightmare\Binaries\Win64\ (W):
    fresh     no W\dwmapi.dll, no W\ue4ss\, no UE4SS files directly in W: every pack file is installed;
    existing  W\ue4ss\UE4SS.dll is the pinned build: only missing UE4SS files are added (settings, stock mods
              and mods.txt are kept) and Nucleus is replaced only when absent or older;
    conflict  another dwmapi.dll or UE4SS.dll, a ue4ss\ folder without UE4SS.dll, or UE4SS files directly in
              W: each is named on a "conflict:" line, and the script offers to move them into
              <game>\ue4ss-backup-<date>\ and install as fresh. Nothing changes unless the offer is accepted
              (-Yes, or answering y).
  Then it installs the pack's NuclearNightmare\ files and the -Mod zips, puts "Nucleus : 1" first in
  ue4ss\Mods\mods.txt and each mod's "<Name> : 1" above the comment lines before "Keybinds : 1", and records
  what it did in <game>\nn-mods-install.json. -Uninstall reverses it and restores the backup.

  Output: one report line per action on stdout. Exit 0 when done; 1 with a last line "refused: <reason>"
  (nothing was written unless the reason says otherwise); 2 with "declined: nothing was changed".
  It never starts the game, downloads anything or touches files outside the game folder and the pack.
.PARAMETER GameDir
  The folder that holds NuclearNightmare\ (Steam: right-click the game > Manage > Browse local files).
.PARAMETER Pack
  The extracted base pack folder or its nn-base-<version>.zip. Default: the folder holding this script; run as
  Install-NNMods.exe, the folder holding the exe.
.PARAMETER Mod
  Mod zips (<id>-<version>.zip from the catalog) to install with it; several as -Mod a.zip,b.zip.
.PARAMETER Yes
  Accepts the back-up-and-replace offer without asking.
.PARAMETER Uninstall
  Removes what nn-mods-install.json records and restores the UE4SS backup, if any.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\Install-NNMods.ps1 -GameDir "C:\Program Files (x86)\Steam\steamapps\common\Nuclear Nightmare"
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\Install-NNMods.ps1 -GameDir "D:\Games\Nuclear Nightmare" -Mod .\clock-1.0.0.zip
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\Install-NNMods.ps1 -GameDir "D:\Games\Nuclear Nightmare" -Uninstall
#>
#Requires -Version 5.1
param(
    [string] $GameDir,
    [string] $Pack,
    [string[]] $Mod,
    [switch] $Yes,
    [switch] $Uninstall
)
$ErrorActionPreference = 'Stop'

# SHA-256 of the pinned UE4SS v3.0.1-1181-g83330635 files (base-pack/base.json; base-pack.ps1 checks they match).
$PinnedDwmapi = '93b9431a5a4f32c675d269c5da1c9b3ec6f88552ec20c282ab435f411e9271fb'
$PinnedUe4ssDll = 'ce5e3c46a920cc00b2817ac61e438c9162830290379d0b5b9c4dfc2b29459290'

$PinnedUe4ss = 'v3.0.1-1181-g83330635'
$StateName = 'nn-mods-install.json'
$Win64Rel = 'NuclearNightmare/Binaries/Win64'
$ModsRel = "$Win64Rel/ue4ss/Mods"
$ModsTxtRel = "$ModsRel/mods.txt"
$NucleusRel = "$ModsRel/Nucleus"
$LogicModsRel = 'NuclearNightmare/Content/Paks/LogicMods'
$NucleusPakRel = "$LogicModsRel/Nucleus.pak"
$ExeRel = "$Win64Rel/NuclearNightmare-Win64-Shipping.exe"
$SemverRx = '^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?\z'
$NameRx = '^[A-Za-z0-9_-]+\z'
$BackupRx = '^ue4ss-backup-\d{4}-\d{2}-\d{2}(-\d+)?\z'
$OldLayoutItems = 'UE4SS.dll', 'UE4SS-settings.ini', 'UE4SS.log', 'xinput1_3.dll', 'Mods'
$BackupItemNames = @('dwmapi.dll', 'ue4ss') + $OldLayoutItems
$Ci = [StringComparison]::OrdinalIgnoreCase

$script:refusal = $null
function Refuse([string] $message) { $script:refusal = $message; throw $message }
function Report([string] $line) { [Console]::Out.WriteLine($line) }

function Hex([byte[]] $b) { ([BitConverter]::ToString($b) -replace '-', '').ToLowerInvariant() }
function Sha-Bytes([byte[]] $b) {
    $h = [Security.Cryptography.SHA256]::Create()
    try { Hex $h.ComputeHash($b) } finally { $h.Dispose() }
}
function Sha-File([string] $path) {
    $h = [Security.Cryptography.SHA256]::Create()
    $s = [IO.File]::OpenRead($path)
    try { Hex $h.ComputeHash($s) } finally { $s.Dispose(); $h.Dispose() }
}
function Same-Bytes([byte[]] $a, [byte[]] $b) {
    if ($a.Length -ne $b.Length) { return $false }
    for ($i = 0; $i -lt $a.Length; $i++) { if ($a[$i] -ne $b[$i]) { return $false } }
    $true
}
function Full-Path([string] $p) {
    $f = [IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($p))
    if ($f.Length -gt 3) { $f = $f.TrimEnd('\', '/') }
    $f
}
# A game-relative path ("NuclearNightmare/...") as a full path under the game folder.
function Game-Path([string] $rel) { Join-Path $script:game ($rel -replace '/', '\') }
function Is-Under([string] $child, [string] $parent) {
    $child.Equals($parent, $Ci) -or $child.StartsWith($parent.TrimEnd('\') + '\', $Ci)
}
# Zip-style relative path rule: no \, no leading /, no :, no empty, . or .. segment.
function Is-SafeRel([string] $n) {
    if (-not $n -or $n.Contains('\') -or $n.StartsWith('/') -or $n.Contains(':')) { return $false }
    foreach ($s in $n.Split('/')) { if ($s -eq '' -or $s -eq '.' -or $s -eq '..') { return $false } }
    $true
}
function Utf8-Text([byte[]] $bytes, [string] $what) {
    try { $t = (New-Object Text.UTF8Encoding($false, $true)).GetString($bytes) } catch { Refuse "$what is not UTF-8 text" }
    if ($t.Length -gt 0 -and $t[0] -eq [char]0xFEFF) { $t = $t.Substring(1) }
    $t
}
function File-Version([string] $path) {
    try {
        $vi = (Get-Item -LiteralPath $path -Force).VersionInfo
        foreach ($v in $vi.ProductVersion, $vi.FileVersion) { if ($v -and "$v".Trim()) { return "version $("$v".Trim())" } }
    } catch { }
    'version unknown'
}

# Reads a zip's file entries (names ending in / are folders) into an ordered map path -> bytes.
# Refuses unsafe or duplicate paths (case ignored, as on Windows).
function Read-Zip([string] $path, [string] $what) {
    $files = New-Object Collections.Specialized.OrderedDictionary ([StringComparer]::OrdinalIgnoreCase)
    try { $z = [IO.Compression.ZipFile]::OpenRead($path) } catch { Refuse "$what is not a readable zip: $path" }
    try {
        foreach ($e in $z.Entries) {
            $n = $e.FullName
            if ($n.EndsWith('/') -and $e.Length -eq 0) { continue }
            if (-not (Is-SafeRel $n)) { Refuse "$what has an unsafe path: $n" }
            if ($files.Contains($n)) { Refuse "$what lists $n more than once" }
            $s = $e.Open()
            try { $ms = New-Object IO.MemoryStream; $s.CopyTo($ms) } finally { $s.Dispose() }
            $files[$n] = $ms.ToArray()
        }
    } finally { $z.Dispose() }
    $files
}

# Semver precedence: -1, 0 or 1 (build metadata ignored).
function Compare-Semver([string] $a, [string] $b) {
    $ma = [regex]::Match($a, $SemverRx); $mb = [regex]::Match($b, $SemverRx)
    for ($i = 1; $i -le 3; $i++) {
        $x = $ma.Groups[$i].Value; $y = $mb.Groups[$i].Value
        if ($x.Length -ne $y.Length) { if ($x.Length -lt $y.Length) { return -1 } else { return 1 } }
        $c = [string]::CompareOrdinal($x, $y)
        if ($c -ne 0) { if ($c -lt 0) { return -1 } else { return 1 } }
    }
    $pa = $ma.Groups[4].Value; $pb = $mb.Groups[4].Value
    if (-not $pa -and -not $pb) { return 0 }
    if (-not $pa) { return 1 }
    if (-not $pb) { return -1 }
    $sa = $pa.Substring(1).Split('.'); $sb = $pb.Substring(1).Split('.')
    for ($i = 0; $i -lt [Math]::Min($sa.Count, $sb.Count); $i++) {
        $x = $sa[$i]; $y = $sb[$i]
        $nx = $x -match '^\d+\z'; $ny = $y -match '^\d+\z'
        if ($nx -and $ny) {
            if ($x.Length -ne $y.Length) { if ($x.Length -lt $y.Length) { return -1 } else { return 1 } }
            $c = [string]::CompareOrdinal($x, $y)
        } elseif ($nx) { return -1 } elseif ($ny) { return 1 } else { $c = [string]::CompareOrdinal($x, $y) }
        if ($c -ne 0) { if ($c -lt 0) { return -1 } else { return 1 } }
    }
    if ($sa.Count -eq $sb.Count) { return 0 }
    if ($sa.Count -lt $sb.Count) { return -1 }
    1
}

# --- mods.txt ------------------------------------------------------------------------------------------
# The mod name of a "Name : value" line, or $null for blank, comment and other lines.
function Line-Name([string] $line) {
    $t = $line.Trim()
    if (-not $t -or $t.StartsWith(';')) { return $null }
    $i = $t.IndexOf(':')
    if ($i -lt 1) { return $null }
    $t.Substring(0, $i).Trim()
}
function Split-ModsTxt([byte[]] $bytes) {
    $bom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    $text = Utf8-Text $bytes 'ue4ss\Mods\mods.txt'
    $nl = if ($text.Contains("`r`n")) { "`r`n" } elseif ($text.Contains("`n")) { "`n" } else { "`r`n" }
    $lines = New-Object Collections.Generic.List[string]
    if ($text.Length) { foreach ($l in ($text -split "`r?`n")) { $lines.Add($l) } }
    $trailing = $text.EndsWith("`n")
    if ($trailing) { $lines.RemoveAt($lines.Count - 1) }
    @{ Bom = $bom; Nl = $nl; Lines = $lines; Trailing = $trailing }
}
function Join-ModsTxt($m) {
    $text = [string]::Join($m.Nl, $m.Lines.ToArray())
    if ($m.Trailing) { $text += $m.Nl }
    $b = (New-Object Text.UTF8Encoding($false)).GetBytes($text)
    if ($m.Bom) { $b = [byte[]](@(0xEF, 0xBB, 0xBF) + $b) }
    , $b
}
# Puts "Nucleus : 1" first (other Nucleus lines removed) and each name's "<Name> : 1" directly above the
# comment lines that precede "Keybinds : 1" (at the end when there is none). Returns bytes, reports, added lines.
function Edit-ModsTxt([byte[]] $bytes, [string[]] $names) {
    $m = Split-ModsTxt $bytes
    $L = $m.Lines
    $reports = New-Object Collections.Generic.List[string]
    $added = New-Object Collections.Generic.List[string]
    if (-not $m.Trailing -and $L.Count -eq 0) { $m.Trailing = $true }

    $idx = @(for ($i = 0; $i -lt $L.Count; $i++) { if ((Line-Name $L[$i]) -ieq 'Nucleus') { $i } })
    if (-not ($idx.Count -eq 1 -and $idx[0] -eq 0 -and $L[0].Trim() -ceq 'Nucleus : 1')) {
        if ($idx.Count -eq 0) {
            $added.Add('Nucleus : 1'); $reports.Add('mods.txt: added "Nucleus : 1" as the first line')
        } else {
            $old = @($idx | ForEach-Object { $L[$_].Trim() }) -join '", "'
            $reports.Add("mods.txt: ""Nucleus : 1"" is now the first line (was ""$old"")")
        }
        for ($j = $idx.Count - 1; $j -ge 0; $j--) { $L.RemoveAt($idx[$j]) }
        $L.Insert(0, 'Nucleus : 1')
    }
    foreach ($name in $names) {
        $want = "$name : 1"
        $idx = @(for ($i = 0; $i -lt $L.Count; $i++) { if ((Line-Name $L[$i]) -ieq $name) { $i } })
        $oldLines = @($idx | ForEach-Object { $L[$_].Trim() })
        for ($j = $idx.Count - 1; $j -ge 0; $j--) { $L.RemoveAt($idx[$j]) }
        $k = -1
        for ($i = 0; $i -lt $L.Count; $i++) { if ((Line-Name $L[$i]) -ieq 'Keybinds') { $k = $i; break } }
        if ($k -ge 0) {
            $at = $k
            while ($at -gt 0 -and $L[$at - 1].TrimStart().StartsWith(';')) { $at-- }
            $where = 'above the comment lines before "Keybinds : 1"'
        } else {
            $at = $L.Count
            $where = 'at the end (there is no "Keybinds : 1" line)'
        }
        $L.Insert($at, $want)
        if ($idx.Count -eq 0) {
            $added.Add($want); $reports.Add("mods.txt: added ""$want"" $where")
        } elseif (-not ($idx.Count -eq 1 -and $oldLines[0] -ceq $want -and $idx[0] -eq $at)) {
            $reports.Add("mods.txt: ""$want"" is now $where (was ""$($oldLines -join '", "')"")")
        }
    }
    $new = Join-ModsTxt $m
    if (Same-Bytes $new $bytes) { $reports.Clear(); $reports.Add('mods.txt: unchanged') }
    @{ Bytes = $new; Reports = $reports; Added = $added }
}
# Removes the given "<Name> : 1" lines (uninstall of an existing-mode install).
function Remove-ModsLines([byte[]] $bytes, [string[]] $lines) {
    $m = Split-ModsTxt $bytes
    $removed = New-Object Collections.Generic.List[string]
    foreach ($want in $lines) {
        $name = Line-Name $want
        for ($i = $m.Lines.Count - 1; $i -ge 0; $i--) {
            $t = $m.Lines[$i].Trim()
            if ((Line-Name $t) -ieq $name -and $t.Substring($t.IndexOf(':') + 1).Trim() -ceq '1') { $m.Lines.RemoveAt($i); $removed.Add($want) }
        }
    }
    @{ Bytes = (Join-ModsTxt $m); Removed = $removed }
}

# --- state ---------------------------------------------------------------------------------------------
function Str-Array($v, [string] $field) {
    if ($null -eq $v) { Refuse "$StateName field ${field}: missing" }
    if ($v -isnot [array]) { Refuse "$StateName field ${field}: not an array" }
    foreach ($x in $v) { if ($x -isnot [string]) { Refuse "$StateName field ${field}: not an array of strings" } }
    , [string[]]$v
}
function Read-State([string] $path) {
    try { $s = [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8) | ConvertFrom-Json } catch { Refuse "$StateName is not valid JSON: $path" }
    if ($s -isnot [Management.Automation.PSCustomObject]) { Refuse "$StateName is not a JSON object: $path" }
    $names = @($s.PSObject.Properties | ForEach-Object { $_.Name })
    foreach ($f in 'schema', 'base', 'mode', 'backup', 'backup_items', 'files', 'mods_txt_added') {
        if ($names -cnotcontains $f) { Refuse "$StateName field ${f}: missing" }
    }
    if ($s.schema -isnot [int] -and $s.schema -isnot [long] -or $s.schema -ne 1) { Refuse "$StateName field schema: not 1" }
    if ($s.base -isnot [string] -or $s.base -cnotmatch $SemverRx) { Refuse "$StateName field base: not a semver string" }
    if ($s.mode -cnotin 'fresh', 'replaced', 'existing') { Refuse "$StateName field mode: '$($s.mode)' is not fresh, replaced or existing" }
    if ($null -ne $s.backup -and ($s.backup -isnot [string] -or $s.backup -cnotmatch $BackupRx)) { Refuse "$StateName field backup: '$($s.backup)' is not ue4ss-backup-<yyyy-MM-dd>[-<n>]" }
    $items = Str-Array $s.backup_items 'backup_items'
    foreach ($i in $items) { if (-not ($BackupItemNames | Where-Object { $_ -ieq $i })) { Refuse "$StateName field backup_items: '$i' is not one of $($BackupItemNames -join ', ')" } }
    if (@($items | Select-Object -Unique).Count -ne $items.Count) { Refuse "$StateName field backup_items: an item is listed twice" }
    if ($null -eq $s.backup -and $items.Count) { Refuse "$StateName field backup_items: items without a backup folder" }
    if ($s.mode -ceq 'replaced' -and $null -eq $s.backup) { Refuse "$StateName field backup: null in mode replaced" }
    if ($s.mode -ceq 'existing' -and $null -ne $s.backup) { Refuse "$StateName field backup: set in mode existing" }
    $files = Str-Array $s.files 'files'
    foreach ($f in $files) {
        if (-not (Is-SafeRel $f) -or -not $f.StartsWith('NuclearNightmare/', [StringComparison]::Ordinal)) { Refuse "$StateName field files: '$f' is not a path under NuclearNightmare/" }
    }
    $added = Str-Array $s.mods_txt_added 'mods_txt_added'
    foreach ($a in $added) { if ($a -cnotmatch '^[A-Za-z0-9_-]+ : 1\z') { Refuse "$StateName field mods_txt_added: '$a' is not ""<Name> : 1""" } }
    [pscustomobject]@{ base = $s.base; mode = $s.mode; backup = $s.backup; backup_items = $items; files = $files; mods_txt_added = $added }
}
function Write-State([string] $path, $st) {
    $o = [ordered]@{
        schema = 1; base = $st.base; mode = $st.mode; backup = $st.backup
        backup_items = [string[]]@($st.backup_items); files = [string[]]@($st.files); mods_txt_added = [string[]]@($st.mods_txt_added)
    }
    $json = ConvertTo-Json -InputObject $o -Depth 5
    [IO.File]::WriteAllText($path, $json + "`r`n", (New-Object Text.UTF8Encoding($false)))
}
function Union([string[]] $a, [string[]] $b) {
    $set = New-Object Collections.Generic.HashSet[string] ([StringComparer]::OrdinalIgnoreCase)
    $out = New-Object Collections.Generic.List[string]
    foreach ($x in @($a) + @($b)) { if ($null -ne $x -and $set.Add($x)) { $out.Add($x) } }
    $arr = $out.ToArray(); [Array]::Sort($arr, [StringComparer]::Ordinal)
    , [string[]]$arr
}

# --- file system ---------------------------------------------------------------------------------------
# Deletes a file or folder; never follows links (a link is removed, not its target).
function Remove-Tree([string] $path) {
    $item = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
    if (-not $item) { return }
    $isLink = ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0
    if ($item.PSIsContainer) {
        if (-not $isLink) { foreach ($c in @(Get-ChildItem -LiteralPath $path -Force)) { Remove-Tree $c.FullName } }
        $item.Attributes = [IO.FileAttributes]::Directory
        [IO.Directory]::Delete($path, $false)
    } else {
        $item.Attributes = [IO.FileAttributes]::Normal
        [IO.File]::Delete($path)
    }
}
# Removes empty folders from $dir up to (not including) $stop.
function Remove-EmptyUp([string] $dir, [string] $stop) {
    while ($dir -and -not $dir.Equals($stop, $Ci) -and (Is-Under $dir $stop) -and (Test-Path -LiteralPath $dir -PathType Container)) {
        if (@(Get-ChildItem -LiteralPath $dir -Force).Count) { break }
        [IO.Directory]::Delete($dir, $false)
        $dir = Split-Path -LiteralPath $dir
    }
}

# --- checks --------------------------------------------------------------------------------------------
function Check-Game {
    if (-not $GameDir) { Refuse '-GameDir is required: the folder that holds NuclearNightmare\' }
    $script:game = Full-Path $GameDir
    if (-not (Test-Path -LiteralPath $script:game -PathType Container)) { Refuse "-GameDir is not a folder: $($script:game)" }
    $exe = Game-Path $ExeRel
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
        Refuse "-GameDir has no NuclearNightmare\Binaries\Win64\NuclearNightmare-Win64-Shipping.exe (give the folder that holds NuclearNightmare\): $($script:game)"
    }
    $running = @(Get-Process -Name 'NuclearNightmare-Win64-Shipping' -ErrorAction SilentlyContinue | Where-Object {
            $p = $null; try { $p = $_.Path } catch { }
            $p -and ([IO.Path]::GetFullPath($p)).Equals($exe, $Ci)
        })
    if ($running.Count) { Refuse "the game is running from $($script:game) (process $($running[0].Id)); close it first" }
    # A process path can be spelled differently (8.3 names, links); a running exe also can't be opened for writing.
    try { $f = [IO.File]::Open($exe, [IO.FileMode]::Open, [IO.FileAccess]::Write, [IO.FileShare]'ReadWrite, Delete'); $f.Dispose() }
    catch {
        $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }
        if (($e.HResult -band 0xFFFF) -eq 32) { Refuse "the game is running from $($script:game) (its exe is in use); close it first" }
    }
}

function Load-Pack {
    # Install-NNMods.exe runs a temp copy of this script and names both (NN_INSTALLER_EXE, NN_INSTALLER_SCRIPT):
    # then the default pack is the exe's folder, not the temp one.
    $p = if ($Pack) { Full-Path $Pack }
    elseif ($env:NN_INSTALLER_EXE -and $env:NN_INSTALLER_SCRIPT -and $env:NN_INSTALLER_SCRIPT -eq $PSCommandPath) { Full-Path (Split-Path -Parent $env:NN_INSTALLER_EXE) }
    else { Full-Path $PSScriptRoot }
    $files = New-Object Collections.Specialized.OrderedDictionary ([StringComparer]::OrdinalIgnoreCase)
    if (Test-Path -LiteralPath $p -PathType Container) {
        if ((Is-Under $p $script:game) -or (Is-Under $script:game $p)) { Refuse "the pack folder and the game folder are the same or one is inside the other: $p, $($script:game)" }
        $root = Join-Path $p 'NuclearNightmare'
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { Refuse "the pack has no NuclearNightmare\ folder: $p" }
        foreach ($f in @(Get-ChildItem -LiteralPath $root -Recurse -File -Force)) {
            $files['NuclearNightmare/' + $f.FullName.Substring($root.Length + 1).Replace('\', '/')] = [IO.File]::ReadAllBytes($f.FullName)
        }
        $readmePath = Join-Path $p 'README.txt'
        $readme = if (Test-Path -LiteralPath $readmePath -PathType Leaf) { [IO.File]::ReadAllBytes($readmePath) } else { $null }
    } elseif (Test-Path -LiteralPath $p -PathType Leaf) {
        if ((Split-Path -Leaf $p) -notlike 'nn-base-*.zip') { Refuse "-Pack is neither a folder nor an nn-base-<version>.zip: $p" }
        $all = Read-Zip $p 'the pack zip'
        foreach ($k in @($all.Keys)) { if ($k.StartsWith('NuclearNightmare/', [StringComparison]::Ordinal)) { $files[$k] = $all[$k] } }
        $readme = $all['README.txt']
    } else { Refuse "-Pack not found: $p" }
    foreach ($k in @($files.Keys)) {
        if (-not ($k -ieq "$Win64Rel/dwmapi.dll" -or $k.StartsWith("$Win64Rel/ue4ss/", $Ci) -or $k -ieq $NucleusPakRel)) {
            Refuse "the pack holds $k; a base pack only holds $Win64Rel/dwmapi.dll, $Win64Rel/ue4ss/ and $NucleusPakRel"
        }
    }

    $dw = $files["$Win64Rel/dwmapi.dll"]
    if ($null -eq $dw) { Refuse "the pack has no $Win64Rel/dwmapi.dll" }
    if ((Sha-Bytes $dw) -cne $PinnedDwmapi) { Refuse "the pack's $Win64Rel/dwmapi.dll (SHA-256 $(Sha-Bytes $dw)) is not the pinned UE4SS $PinnedUe4ss proxy" }
    $ue = $files["$Win64Rel/ue4ss/UE4SS.dll"]
    if ($null -eq $ue) { Refuse "the pack has no $Win64Rel/ue4ss/UE4SS.dll" }
    if ((Sha-Bytes $ue) -cne $PinnedUe4ssDll) { Refuse "the pack's $Win64Rel/ue4ss/UE4SS.dll (SHA-256 $(Sha-Bytes $ue)) is not the pinned UE4SS $PinnedUe4ss" }
    foreach ($need in $ModsTxtRel, "$NucleusRel/mod.json", $NucleusPakRel) { if (-not $files.Contains($need)) { Refuse "the pack has no $need" } }
    $nm = $null
    try { $nm = (Utf8-Text $files["$NucleusRel/mod.json"] 'the pack''s Nucleus mod.json') | ConvertFrom-Json } catch { }
    if ($nm -isnot [Management.Automation.PSCustomObject]) { Refuse "the pack's $NucleusRel/mod.json is not a JSON object" }
    if ($nm.id -cne 'nucleus') { Refuse "the pack's Nucleus mod.json id '$($nm.id)' is not nucleus" }
    if ($nm.version -isnot [string] -or $nm.version -cnotmatch $SemverRx) { Refuse "the pack's Nucleus mod.json version '$($nm.version)' is not semver" }
    $base = $null
    if ($null -ne $readme) {
        $first = ((Utf8-Text $readme 'the pack''s README.txt') -split "`r?`n")[0]
        if ($first -cmatch '^Nuclear Nightmare base pack (\S+)\s*\z') { $v = $Matches[1]; if ($v -cmatch $SemverRx) { $base = $v } }
    }
    if (-not $base) { Refuse "the pack's README.txt does not name its version (first line ""Nuclear Nightmare base pack <version>""): $p" }
    @{ Path = $p; Files = $files; Nucleus = $nm.version; Base = $base }
}

# Each -Mod zip: only Mods/<Name>/ (one Name), LogicMods/<X>.pak and <X>_P.pak entries.
function Load-Mods {
    $paths = New-Object Collections.Generic.List[string]
    foreach ($m in @($Mod)) {
        if (-not $m) { continue }
        if (Test-Path -LiteralPath $m -PathType Leaf) { $paths.Add($m) } else { foreach ($x in $m.Split(',')) { if ($x.Trim()) { $paths.Add($x.Trim()) } } }
    }
    $mods = New-Object Collections.Generic.List[object]
    $names = New-Object Collections.Generic.HashSet[string] ([StringComparer]::OrdinalIgnoreCase)
    $owner = @{}
    foreach ($mp in $paths) {
        $full = Full-Path $mp
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { Refuse "-Mod not found: $full" }
        $leafName = Split-Path -Leaf $full
        $what = "-Mod $leafName"
        $z = Read-Zip $full $what
        if (-not $z.Count) { Refuse "$what holds no files" }
        $name = $null; $hasJson = $false
        foreach ($k in @($z.Keys)) {
            $leaf = $k.Substring($k.LastIndexOf('/') + 1)
            if ($leaf -ieq 'UE4SS.dll' -or $leaf -ieq 'dwmapi.dll') { Refuse "$what holds $k; a mod zip never holds UE4SS" }
            if ($k.StartsWith("$ModsRel/", $Ci)) {
                $segs = $k.Substring($ModsRel.Length + 1).Split('/')
                if ($segs.Count -lt 2) { Refuse "$what holds $k directly in ue4ss/Mods/; only files in a Mods/<Name>/ folder" }
                $n = $segs[0]
                if ($n -cnotmatch $NameRx) { Refuse "$what has a mod folder name '$n' that is not letters, digits, _ or -" }
                if ($n -ieq 'Nucleus') { Refuse "$what holds $k; Nucleus comes only with the base pack" }
                if ($name -and $name -cne $n) { Refuse "$what has more than one mod folder: $name, $n" }
                $name = $n
                if ($segs.Count -eq 2 -and $segs[1] -ieq 'mod.json') { $hasJson = $true }
            } elseif ($k -match '^NuclearNightmare/Content/Paks/LogicMods/[^/]+\.pak\z') {
                if ($leaf -ieq 'Nucleus.pak') { Refuse "$what holds $k; Nucleus comes only with the base pack" }
            } elseif ($k -match '^NuclearNightmare/Content/Paks/[^/]+_P\.pak\z') {
            } else {
                Refuse "$what holds $k, which is not under $ModsRel/<Name>/, $LogicModsRel/<Name>.pak or NuclearNightmare/Content/Paks/<Name>_P.pak"
            }
            if ($owner.ContainsKey($k.ToLowerInvariant())) { Refuse "$what and $($owner[$k.ToLowerInvariant()]) both hold $k" }
            $owner[$k.ToLowerInvariant()] = $leafName
        }
        if ($name -and -not $hasJson) { Refuse "$what has no $ModsRel/$name/mod.json" }
        if ($name -and -not $names.Add($name)) { Refuse "two -Mod zips hold the mod folder $name" }
        $mods.Add(@{ Zip = $leafName; Name = $name; Files = $z })
    }
    , $mods
}

# Classifies W = NuclearNightmare\Binaries\Win64\ as fresh, existing or conflict (returns conflict lines).
function Check-Ue4ss {
    $W = Game-Path $Win64Rel
    $c = New-Object Collections.Generic.List[string]
    $dw = Join-Path $W 'dwmapi.dll'; $ueDir = Join-Path $W 'ue4ss'; $ueDll = Join-Path $ueDir 'UE4SS.dll'
    $pinned = $false
    if (Test-Path -LiteralPath $dw -PathType Leaf) {
        $h = Sha-File $dw
        if ($h -cne $PinnedDwmapi) { $c.Add("conflict: $Win64Rel/dwmapi.dll sha256 $h $(File-Version $dw): a dwmapi.dll that is not the pinned UE4SS $PinnedUe4ss proxy (another UE4SS build or another mod loader)") }
    } elseif (Test-Path -LiteralPath $dw) { $c.Add("conflict: $Win64Rel/dwmapi.dll sha256 none version unknown: a folder where UE4SS's dwmapi.dll goes") }
    if (Test-Path -LiteralPath $ueDir -PathType Container) {
        if (Test-Path -LiteralPath $ueDll -PathType Leaf) {
            $h = Sha-File $ueDll
            if ($h -cne $PinnedUe4ssDll) { $c.Add("conflict: $Win64Rel/ue4ss/UE4SS.dll sha256 $h $(File-Version $ueDll): another UE4SS build, not the pinned $PinnedUe4ss") } else { $pinned = $true }
        } else { $c.Add("conflict: $Win64Rel/ue4ss/ sha256 none version unknown: a ue4ss folder without UE4SS.dll") }
    } elseif (Test-Path -LiteralPath $ueDir) {
        $c.Add("conflict: $Win64Rel/ue4ss sha256 $(Sha-File $ueDir) version unknown: a file where UE4SS's ue4ss folder goes")
    }
    foreach ($o in 'UE4SS.dll', 'UE4SS-settings.ini') {
        $op = Join-Path $W $o
        if (Test-Path -LiteralPath $op -PathType Leaf) { $c.Add("conflict: $Win64Rel/$o sha256 $(Sha-File $op) $(File-Version $op): UE4SS files directly in Win64 (an older UE4SS layout)") }
        elseif (Test-Path -LiteralPath $op) { $c.Add("conflict: $Win64Rel/$o sha256 none version unknown: UE4SS files directly in Win64 (an older UE4SS layout)") }
    }
    $mode = if ($c.Count) { 'replaced' } elseif ($pinned) { 'existing' } else { 'fresh' }
    @{ Mode = $mode; Conflicts = $c }
}

function Ask-Accept([string] $question) {
    if ($Yes) { Report 'answer: yes (-Yes)'; return $true }
    $answer = $null
    try {
        if ([Console]::IsInputRedirected) { $answer = [Console]::In.ReadLine() }
        else { $answer = Read-Host $question }
    } catch { $answer = $null }
    $a = "$answer".Trim()
    if ($a -ieq 'y' -or $a -ieq 'yes') { Report "answer: $a"; return $true }
    $false
}

# --- install -------------------------------------------------------------------------------------------
function Install {
    Check-Game
    $pk = Load-Pack
    $mods = Load-Mods
    $statePath = Join-Path $script:game $StateName
    $prior = $null
    if (Test-Path -LiteralPath $statePath) { $prior = Read-State $statePath }
    $chk = Check-Ue4ss
    $mode = $chk.Mode
    $W = Game-Path $Win64Rel
    Report "game: $($script:game)"
    Report "pack: nn-base $($pk.Base) (Nucleus $($pk.Nucleus)) from $($pk.Path)"

    $backup = $null; $items = @()
    if ($mode -ceq 'replaced') {
        if ($prior -and $prior.backup) { Refuse "an earlier install's UE4SS backup $($prior.backup) is still recorded in $StateName; run -Uninstall first" }
        foreach ($l in $chk.Conflicts) { Report $l }
        $date = (Get-Date).ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
        $backup = "ue4ss-backup-$date"
        for ($n = 2; Test-Path -LiteralPath (Join-Path $script:game $backup); $n++) { $backup = "ue4ss-backup-$date-$n" }
        $items = @(foreach ($n in $BackupItemNames) {
                $it = Get-Item -LiteralPath (Join-Path $W $n) -Force -ErrorAction SilentlyContinue
                if ($it) { $it.Name }
            })
        Report "why: the catalog's C++ mods (Nucleus first) are built against UE4SS $PinnedUe4ss and need exactly that build"
        Report "offer: move $(($items | ForEach-Object { "Win64\$_" }) -join ', ') into $(Join-Path $script:game $backup)\ (put back by -Uninstall), then install the pinned UE4SS"
        if (-not (Ask-Accept 'Back up and replace? [y/N]')) { Report 'declined: nothing was changed'; exit 2 }
    }

    # Plan every write in memory first.
    $writes = New-Object Collections.Specialized.OrderedDictionary ([StringComparer]::OrdinalIgnoreCase)
    $clear = New-Object Collections.Generic.List[string]
    $notes = New-Object Collections.Generic.List[string]
    $nucleusFiles = @($pk.Files.Keys | Where-Object { $_.StartsWith("$NucleusRel/", $Ci) -or $_ -ieq $NucleusPakRel })
    if ($mode -cne 'existing') {
        foreach ($k in @($pk.Files.Keys)) { $writes[$k] = $pk.Files[$k] }
        $notes.Add("nucleus: installed $($pk.Nucleus)")
    } else {
        $missing = 0
        foreach ($k in @($pk.Files.Keys)) {
            if ($nucleusFiles -contains $k -or -not $k.StartsWith("$Win64Rel/", $Ci)) { continue }
            if (-not (Test-Path -LiteralPath (Game-Path $k))) { $writes[$k] = $pk.Files[$k]; $missing++ }
        }
        $notes.Add("ue4ss: kept the installed pinned UE4SS $PinnedUe4ss (settings, stock mods and mods.txt kept; $missing missing files added)")
        $have = $null
        $nj = Game-Path "$NucleusRel/mod.json"
        if (Test-Path -LiteralPath $nj -PathType Leaf) {
            try { $o = [IO.File]::ReadAllText($nj) | ConvertFrom-Json; if ($o.version -is [string] -and $o.version -cmatch $SemverRx) { $have = $o.version } else { $have = 'unknown' } } catch { $have = 'unknown' }
        } elseif (Test-Path -LiteralPath (Game-Path $NucleusRel)) { $have = 'unknown' }
        if ($null -eq $have) {
            foreach ($k in $nucleusFiles) { $writes[$k] = $pk.Files[$k] }
            $notes.Add("nucleus: installed $($pk.Nucleus)")
        } elseif ($have -ceq 'unknown' -or (Compare-Semver $have $pk.Nucleus) -lt 0) {
            $clear.Add($NucleusRel)
            foreach ($k in $nucleusFiles) { $writes[$k] = $pk.Files[$k] }
            $notes.Add("nucleus: updated $have -> $($pk.Nucleus)")
        } else {
            $notes.Add("nucleus: kept $have (the pack has $($pk.Nucleus))")
        }
    }
    $names = New-Object Collections.Generic.List[string]
    foreach ($m in $mods) {
        if ($m.Name) { $clear.Add("$ModsRel/$($m.Name)"); $names.Add($m.Name) }
        foreach ($k in @($m.Files.Keys)) { $writes[$k] = $m.Files[$k] }
        $label = if ($m.Name) { $m.Name } else { 'paks only' }
        $notes.Add("mod: $($m.Zip) ($label, $($m.Files.Count) files)")
    }
    $recorded = [string[]]@($writes.Keys)
    $modsPath = Game-Path $ModsTxtRel
    $modsBefore = if ($writes.Contains($ModsTxtRel)) { $writes[$ModsTxtRel] } elseif (Test-Path -LiteralPath $modsPath -PathType Leaf) { [IO.File]::ReadAllBytes($modsPath) } else { $pk.Files[$ModsTxtRel] }
    $edit = Edit-ModsTxt $modsBefore $names.ToArray()
    $modsChanged = $writes.Contains($ModsTxtRel) -or -not (Same-Bytes $edit.Bytes $modsBefore)
    if ($modsChanged) { $writes[$ModsTxtRel] = $edit.Bytes }

    # State before the first change, so -Uninstall can undo an interrupted install. backup_items grows with
    # each move, so the state never names an item the backup folder doesn't hold.
    if ($backup) { $bk = Join-Path $script:game $backup; $null = [IO.Directory]::CreateDirectory($bk) }
    $st = [pscustomobject]@{ base = $pk.Base; mode = $mode; backup = $backup; backup_items = [string[]]@()
        files = (Union @() $recorded); mods_txt_added = (Union @() $edit.Added.ToArray()) }
    if ($prior) {
        if ($mode -ceq 'existing') { $st.mode = $prior.mode; $st.backup = $prior.backup; $st.backup_items = $prior.backup_items }
        elseif ($mode -ceq 'fresh' -and $prior.backup) { $st.mode = 'replaced'; $st.backup = $prior.backup; $st.backup_items = $prior.backup_items }
        $st.files = Union $prior.files $recorded
        $st.mods_txt_added = Union $prior.mods_txt_added $edit.Added.ToArray()
    }
    Write-State $statePath $st

    if ($backup) {
        foreach ($i in $items) {
            Move-Item -LiteralPath (Join-Path $W $i) -Destination (Join-Path $bk $i)
            $st.backup_items = [string[]](@($st.backup_items) + $i)
            Write-State $statePath $st
            Report "backup: moved Win64\$i to $backup\$i"
        }
    }
    foreach ($d in $clear) { Remove-Tree (Game-Path $d) }
    foreach ($k in @($writes.Keys)) {
        $dst = Game-Path $k
        $null = [IO.Directory]::CreateDirectory((Split-Path -LiteralPath $dst))
        [IO.File]::WriteAllBytes($dst, [byte[]]$writes[$k])
    }
    Write-State $statePath $st

    Report "mode: $mode$(if ($st.mode -cne $mode) { " (recorded as $($st.mode) by an earlier install)" })"
    Report "installed: $($recorded.Count) files"
    foreach ($l in $notes) { Report $l }
    foreach ($l in $edit.Reports) { Report $l }
    Report "state: $statePath"
    Report "done: base pack $($pk.Base) installed in $($script:game)"
}

# --- uninstall -----------------------------------------------------------------------------------------
function Uninstall {
    if (@($Mod | Where-Object { $_ }).Count) { Refuse '-Mod can not be used with -Uninstall' }
    Check-Game
    $statePath = Join-Path $script:game $StateName
    if (-not (Test-Path -LiteralPath $statePath -PathType Leaf)) { Refuse "no $StateName in $($script:game): nothing installed by this script to remove" }
    $st = Read-State $statePath
    $W = Game-Path $Win64Rel
    Report "game: $($script:game)"
    Report "mode: $($st.mode)"
    $removed = 0
    if ($st.mode -cne 'existing') {
        $bk = $null
        if ($st.backup) {
            $bk = Join-Path $script:game $st.backup
            if (-not (Test-Path -LiteralPath $bk -PathType Container)) { Refuse "the recorded UE4SS backup folder is missing: $bk" }
        }
        # Only the pinned build is ours to delete: a foreign dwmapi.dll / UE4SS.dll (not yet moved by an
        # interrupted install, or already put back by an interrupted uninstall) stays.
        $keep = @()
        $dwp = Join-Path $W 'dwmapi.dll'; $uep = Join-Path $W 'ue4ss\UE4SS.dll'
        if ((Test-Path -LiteralPath $dwp -PathType Leaf) -and (Sha-File $dwp) -cne $PinnedDwmapi) { $keep += 'dwmapi.dll' }
        if ((Test-Path -LiteralPath $uep -PathType Leaf) -and (Sha-File $uep) -cne $PinnedUe4ssDll) { $keep += 'ue4ss' }
        if ($bk) {
            foreach ($i in $st.backup_items) {
                if (-not (Test-Path -LiteralPath (Join-Path $bk $i))) { Refuse "the backup folder $($st.backup) lacks $i" }
                if ((($i -ine 'dwmapi.dll' -and $i -ine 'ue4ss') -or $keep -contains $i) -and (Test-Path -LiteralPath (Join-Path $W $i))) { Refuse "Win64\$i exists, so the backup's $i can't be put back; move it away first" }
            }
        }
        foreach ($n in 'dwmapi.dll', 'ue4ss') {
            $p = Join-Path $W $n
            if (-not (Test-Path -LiteralPath $p)) { continue }
            if ($keep -contains $n) { Report "kept: Win64\$n (not the pinned UE4SS build)"; continue }
            Remove-Tree $p; Report "removed: $($p.Substring($script:game.TrimEnd('\').Length + 1))"
        }
        foreach ($f in $st.files) {
            if ($f.StartsWith("$Win64Rel/ue4ss/", $Ci) -or $f -ieq "$Win64Rel/dwmapi.dll") { continue }
            $p = Game-Path $f
            if (Test-Path -LiteralPath $p -PathType Leaf) { Remove-Tree $p; $removed++ }
        }
        Report "removed: $removed other recorded files"
        if ($bk) {
            foreach ($i in @($st.backup_items)) {
                Move-Item -LiteralPath (Join-Path $bk $i) -Destination (Join-Path $W $i)
                $st.backup_items = [string[]]@($st.backup_items | Where-Object { $_ -cne $i })
                Write-State $statePath $st
                Report "restored: $($st.backup)\$i to Win64\$i"
            }
            if (@(Get-ChildItem -LiteralPath $bk -Force).Count) { Report "kept: $($st.backup)\ (not empty)" }
            else { [IO.Directory]::Delete($bk, $false); Report "removed: $($st.backup)\" }
        }
    } else {
        $stop = Game-Path "$Win64Rel/ue4ss"
        foreach ($f in $st.files) {
            $p = Game-Path $f
            if (Test-Path -LiteralPath $p -PathType Leaf) { Remove-Tree $p; $removed++ }
            if ($f.StartsWith("$Win64Rel/ue4ss/", $Ci)) { Remove-EmptyUp (Split-Path -LiteralPath $p) $stop }
        }
        Report "removed: $removed recorded files"
        $mp = Game-Path $ModsTxtRel
        if ($st.mods_txt_added.Count -and (Test-Path -LiteralPath $mp -PathType Leaf)) {
            $before = [IO.File]::ReadAllBytes($mp)
            $r = Remove-ModsLines $before $st.mods_txt_added
            if (-not (Same-Bytes $r.Bytes $before)) { [IO.File]::WriteAllBytes($mp, $r.Bytes) }
            if ($r.Removed.Count) { foreach ($l in $r.Removed) { Report "mods.txt: removed ""$l""" } } else { Report 'mods.txt: unchanged' }
        }
    }
    Remove-EmptyUp (Game-Path $LogicModsRel) (Game-Path 'NuclearNightmare/Content/Paks')
    [IO.File]::Delete($statePath)
    Report "removed: $StateName"
    Report "done: uninstalled from $($script:game)"
}

$code = 1
try {
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    if ($Uninstall) { Uninstall } else { Install }
    $code = 0
} catch {
    if ($script:refusal) { Report "refused: $($script:refusal)" }
    else { Report "refused: unexpected failure: $($_.Exception.Message)" }
}
exit $code
