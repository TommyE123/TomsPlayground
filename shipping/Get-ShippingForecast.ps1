<#
.SYNOPSIS
    Reads any Git repository as if it were the late-night Shipping Forecast.

.DESCRIPTION
    Every directory is a sea area, and every phrase is a real measurement:

      Wind force      lines changed in the period, on a log scale (Beaufort 0-12)
      Wind trend      first half of the period compared with the second half
      North / south   deleting code blows cold from the north, adding it blows warm from the south
      East / west     office-hours commits come from the east, evenings and weekends from the west
      Sea state       follows the wind
      Weather         share of commits that are fixes, bugs, reverts or hotfixes
      Visibility      median length of the commit messages, over the area's whole life

    The period ends at the newest commit, not today, so an abandoned repository
    still has weather: the weather on the day everybody left.

.EXAMPLE
    ./Get-ShippingForecast.ps1

.EXAMPLE
    ./Get-ShippingForecast.ps1 -Path ~/src/some-repo -Days 30 -Html chart.html
    Also writes a self-contained page with a synoptic chart that reads itself aloud.

.EXAMPLE
    ./Get-ShippingForecast.ps1 -PassThru | ForEach-Object Areas | Sort-Object Force -Descending
#>
#Requires -Version 7.3
[CmdletBinding()]
param(
    [string] $Path = '.',
    [ValidateRange(2, 36500)] [int] $Days = 365,
    [ValidateRange(1, 10)] [int] $Depth = 2,
    [string] $Html,
    [switch] $PassThru
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$culture = [cultureinfo]::InvariantCulture
$harbour = '(top level)'

function Invoke-Git {
    $previous = [Console]::OutputEncoding
    try {
        [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
        $output = & git -C $Path -c core.quotepath=false @args
        if ($LASTEXITCODE -ne 0) { throw "git $($args[0]) failed in '$Path'." }
        $output
    } finally {
        [Console]::OutputEncoding = $previous
    }
}

function Get-AreaKey([string] $File) {
    $parts = $File.Trim('"').Split('/')
    if ($parts.Count -eq 1) { return $harbour }
    $parts[0..([Math]::Min($Depth, $parts.Count - 1) - 1)] -join '/'
}

function Get-SpokenName([string] $Text) {
    $words = ($Text -replace '[._\-/]+', ' ').Trim().ToLowerInvariant()
    $words ? $culture.TextInfo.ToTitleCase($words) : $Text
}

function Get-Force([int] $Churn) {
    [Math]::Min(12, [int][Math]::Round([Math]::Log2(1 + $Churn)))
}

function Get-ForceName([int] $Force) {
    switch ($Force) {
        8 { 'gale 8' }
        9 { 'severe gale 9' }
        10 { 'storm 10' }
        11 { 'violent storm 11' }
        12 { 'hurricane force 12' }
        default { "$([Math]::Max(2, $Force))" }
    }
}

function Get-Direction($Commits) {
    $added = ($Commits | Measure-Object Added -Sum).Sum
    $deleted = ($Commits | Measure-Object Deleted -Sum).Sum
    $office = @($Commits | Where-Object {
            $_.Date.DayOfWeek -notin 'Saturday', 'Sunday' -and $_.Date.Hour -ge 9 -and $_.Date.Hour -lt 18
        }).Count
    $north = ($deleted - $added) / [Math]::Max(1, $added + $deleted)
    $east = (2 * $office - $Commits.Count) / $Commits.Count
    if ($north -eq 0 -and $east -eq 0) { return $null }
    $degrees = ([Math]::Atan2($east, $north) * 180 / [Math]::PI + 360) % 360
    [int][Math]::Round($degrees / 45) % 8 * 45
}

function Join-Name([string[]] $Names) {
    if ($Names.Count -eq 1) { return $Names[0] }
    "$($Names[0..($Names.Count - 2)] -join ', ') and $($Names[-1])"
}

# --- Observations -----------------------------------------------------------

if ((Invoke-Git rev-parse --is-shallow-repository) -eq 'true') {
    Write-Warning 'Shallow clone: most of the weather is missing. Run "git fetch --unshallow".'
}
$areaKeys = @(Invoke-Git ls-tree -r --full-tree --name-only HEAD | ForEach-Object { Get-AreaKey $_ } | Sort-Object -Unique)

$commits = [Collections.Generic.List[object]]::new()
foreach ($line in Invoke-Git log --no-merges --no-renames --numstat '--format=%x1e%aI%x1f%s' HEAD) {
    if ($line.StartsWith([char]0x1e)) {
        $date, $subject = $line.Substring(1).Split([char]0x1f, 2)
        $commits.Add([pscustomobject]@{
                Date    = [DateTimeOffset]::Parse($date, $culture)
                Subject = $subject
                Files   = [Collections.Generic.List[object]]::new()
            })
    } elseif ($line -match '^(\d+|-)\t(\d+|-)\t(.+)$') {
        # Binary files report "-"; count them as a single changed line.
        $commits[-1].Files.Add([pscustomobject]@{
                Area    = Get-AreaKey $Matches[3]
                Added   = $Matches[1] -eq '-' ? 1 : [int]$Matches[1]
                Deleted = $Matches[2] -eq '-' ? 0 : [int]$Matches[2]
            })
    }
}
if ($commits.Count -eq 0) { throw 'No commits, no weather.' }

$latest = $commits | Sort-Object { $_.Date.UtcTicks } | Select-Object -Last 1
$issued = $latest.Date
$start = $issued.AddDays(-$Days)
$middle = $issued.AddDays(-$Days / 2)

$history = @{}
foreach ($commit in $commits) {
    foreach ($group in $commit.Files | Group-Object Area) {
        if (-not $history.ContainsKey($group.Name)) { $history[$group.Name] = [Collections.Generic.List[object]]::new() }
        $history[$group.Name].Add([pscustomobject]@{
                Date    = $commit.Date
                Subject = $commit.Subject
                Added   = [int]($group.Group | Measure-Object Added -Sum).Sum
                Deleted = [int]($group.Group | Measure-Object Deleted -Sum).Sum
            })
    }
}

# --- Forecast ---------------------------------------------------------------

$compass = 'Northerly', 'Northeasterly', 'Easterly', 'Southeasterly', 'Southerly', 'Southwesterly', 'Westerly', 'Northwesterly'
$shortNames = @{}
foreach ($key in $areaKeys) { $shortNames[$key] = $key -eq $harbour ? 'Harbour' : (Get-SpokenName $key.Split('/')[-1]) }
$ambiguous = @($shortNames.Values | Group-Object | Where-Object Count -GT 1 | ForEach-Object Name)

$areas = @(foreach ($key in $areaKeys) {
        $all = @($history.ContainsKey($key) ? $history[$key] : @())
        $recent = @($all | Where-Object { $_.Date -gt $start })
        $churn = [int]($recent | ForEach-Object { $_.Added + $_.Deleted } | Measure-Object -Sum).Sum
        $early = Get-Force ($recent | Where-Object { $_.Date -le $middle } | ForEach-Object { $_.Added + $_.Deleted } | Measure-Object -Sum).Sum
        $late = Get-Force ($recent | Where-Object { $_.Date -gt $middle } | ForEach-Object { $_.Added + $_.Deleted } | Measure-Object -Sum).Sum
        $force = [Math]::Max($early, $late)
        $direction = $recent.Count ? (Get-Direction $recent) : $null

        $wind = if ($force -le 2) {
            'Variable 2 or less'
        } else {
            $from = $null -eq $direction ? 'Cyclonic' : $compass[$direction / 45]
            if ([Math]::Abs($early - $late) -lt 2) { "$from $(Get-ForceName $force)" }
            elseif ($early -lt $late) { "$from $(Get-ForceName $early), increasing $(Get-ForceName $late) later" }
            else { "$from $(Get-ForceName $early), decreasing $(Get-ForceName $late) later" }
        }

        $sea = switch ($force) {
            { $_ -le 2 } { 'Smooth'; break }
            { $_ -le 4 } { 'Slight'; break }
            { $_ -le 5 } { 'Moderate'; break }
            { $_ -le 7 } { 'Rough'; break }
            { $_ -le 9 } { 'Very rough'; break }
            { $_ -le 11 } { 'High'; break }
            default { 'Phenomenal' }
        }

        $fixes = @($recent | Where-Object Subject -Match '\b(fix(es|ed)?|bug\w*|revert\w*|hotfix\w*|oops)\b').Count
        $share = $recent.Count ? $fixes / $recent.Count : 0
        $weather = $share -eq 0 ? 'Fair' : $share -lt 0.25 ? 'Showers' : $share -lt 0.5 ? 'Rain' : 'Thundery showers'

        $lengths = @($all | ForEach-Object { $_.Subject.Length } | Sort-Object)
        $median = $lengths.Count ? $lengths[[Math]::Floor($lengths.Count / 2)] : 0
        $visibility = $median -ge 30 ? 'Good' : $median -ge 15 ? 'Moderate' : $median -ge 8 ? 'Poor' : 'Very poor'

        $name = $shortNames[$key]
        [pscustomobject]@{
            Name       = $name -in $ambiguous -and $key -ne $harbour ? (Get-SpokenName $key) : $name
            Path       = $key
            Force      = $force
            Direction  = $direction
            Churn      = $churn
            Commits    = $recent.Count
            Wind       = $wind
            Sea        = $sea
            Weather    = $weather
            Visibility = $visibility
        }
    })

# --- Bulletin ---------------------------------------------------------------

$repository = Split-Path -Leaf (Invoke-Git rev-parse --show-toplevel)
$stamp = $issued.ToString("HHmm 'on' dddd d MMMM yyyy", $culture)
$bulletin = [Collections.Generic.List[object]]::new()
$bulletin.Add([pscustomobject]@{
        Heading = "And now the Shipping Forecast for $repository"
        Text    = "Issued by the Git Office at $stamp."
        Areas   = @()
    })

$gales = @($areas | Where-Object Force -GE 8)
$bulletin.Add([pscustomobject]@{
        Heading = 'Warnings'
        Text    = $gales.Count ? "There are warnings of gales in $(Join-Name $gales.Name)." : 'There are no warnings of gales.'
        Areas   = @($gales | ForEach-Object Path)
    })

$centre = $areas | Sort-Object Churn -Descending -Stable | Select-Object -First 1
$pressure = 1032 - 5 * $centre.Force
$lastWords = $latest.Subject.Length -gt 60 ? $latest.Subject.Substring(0, 57) + '...' : $latest.Subject
$synopsis = if ($centre.Force -gt 2) {
    "Low `"$lastWords`" $pressure, centred $($centre.Name), losing its identity."
} else {
    "High `"$lastWords`" $pressure, slow moving, with little change."
}
$bulletin.Add([pscustomobject]@{ Heading = 'The general synopsis'; Text = $synopsis; Areas = @($centre.Path) })

# Neighbouring areas with identical weather are read together, as on the wireless.
$run = [Collections.Generic.List[object]]::new()
foreach ($area in @($areas) + $null) {
    $text = $area ? "$($area.Wind). $($area.Sea). $($area.Weather). $($area.Visibility)." : $null
    if ($run.Count -and $text -cne $runText) {
        $bulletin.Add([pscustomobject]@{ Heading = $run.Name -join ', '; Text = $runText; Areas = @($run.Path) })
        $run.Clear()
    }
    if ($area) { $run.Add($area); $runText = $text }
}

$forecast = [pscustomobject]@{
    Repository = $repository
    Issued     = $stamp
    Pressure   = $pressure
    Centre     = $centre.Path
    Areas      = $areas
    Bulletin   = $bulletin.ToArray()
}

if ($Html) {
    # EscapeHtml keeps commit messages and file names from breaking out of the script block.
    $json = $forecast | ConvertTo-Json -Depth 5 -Compress -EscapeHandling EscapeHtml
    $page = (Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'chart.html')).Replace('/*FORECAST*/null', $json)
    Set-Content -LiteralPath $Html -Value $page -Encoding utf8NoBOM
}

if ($PassThru) {
    $forecast
} else {
    foreach ($item in $bulletin) { "$($item.Heading).", "  $($item.Text)", '' }
}
