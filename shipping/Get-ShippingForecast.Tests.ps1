BeforeAll {
    $script:tool = Join-Path $PSScriptRoot 'Get-ShippingForecast.ps1'
    $script:repo = Join-Path $TestDrive 'fleet'

    function Add-Commit([string] $File, [int] $Lines, [string] $Date, [string] $Subject) {
        $target = Join-Path $repo $File
        New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
        Set-Content -LiteralPath $target -Value (1..$Lines | ForEach-Object { "$Subject $_" })
        $env:GIT_AUTHOR_DATE = $env:GIT_COMMITTER_DATE = $Date
        git -C $repo add -A
        git -C $repo -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false commit -qm $Subject
        Remove-Item Env:GIT_AUTHOR_DATE, Env:GIT_COMMITTER_DATE
    }

    git init -q $repo
    Add-Commit 'quiet/a.txt' 500 '2020-01-06T10:00:00+00:00' 'Describe the harbour wall in some detail'
    Add-Commit 'storm/a.txt' 600 '2024-06-03T22:00:00+01:00' 'fix'
    Add-Commit 'top.txt' 5 '2024-06-04T00:48:00+01:00' '</script><b>hello</b>'
    $script:forecast = & $tool -Path $repo -PassThru
    $script:byPath = @{}
    $forecast.Areas | ForEach-Object { $byPath[$_.Path] = $_ }
}

Describe 'Get-ShippingForecast' {
    It 'is becalmed where nothing changed in the period' {
        $byPath['quiet'].Wind | Should -Be 'Variable 2 or less'
        $byPath['quiet'].Visibility | Should -Be 'Good'
    }

    It 'warns of gales where a lot changed, late at night, in a hurry' {
        $byPath['storm'].Force | Should -Be 9
        $byPath['storm'].Direction | Should -Be 225
        $byPath['storm'].Weather | Should -Be 'Thundery showers'
        $byPath['storm'].Visibility | Should -Be 'Very poor'
        $forecast.Bulletin[1].Text | Should -Be 'There are warnings of gales in Storm.'
    }

    It 'is issued at the newest commit' {
        $forecast.Issued | Should -Be '0048 on Tuesday 4 June 2024'
    }

    It 'works from a subdirectory' {
        (& $tool -Path (Join-Path $repo 'storm') -PassThru).Areas.Count | Should -Be 3
    }

    It 'does not let commit messages inject markup into the page' {
        $page = Join-Path $TestDrive 'chart.html'
        & $tool -Path $repo -Html $page | Out-Null
        $content = Get-Content -Raw $page
        $content | Should -Not -Match '<b>hello'
        [regex]::Matches($content, '</script>').Count | Should -Be 1
    }

    It 'fails clearly outside a repository' {
        { & $tool -Path $TestDrive 2>$null } | Should -Throw '*git rev-parse failed*'
    }
}
