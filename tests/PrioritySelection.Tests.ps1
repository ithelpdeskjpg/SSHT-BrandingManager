Describe 'South Seas Branding image priority rules' {
    BeforeAll {
        function Get-TestSelection([string[]]$Names) {
            $priority=@()
            foreach ($name in $Names) {
                if ($name -match '^(\d+)-.+\.(png|jpe?g|bmp)$') {
                    $priority += [pscustomobject]@{Name=$name;Number=[long]$Matches[1]}
                }
            }
            if ($priority.Count -gt 0) { return ($priority | Sort-Object Number,Name | Select-Object -First 1).Name }
            if ($Names -contains 'lockscreen.png') { return 'lockscreen.png' }
            return $null
        }
    }
    It 'selects the lowest numeric prefix' {
        Get-TestSelection @('15-Diwali.png','01-Christmas.png','002-Matariki.png') | Should -Be '01-Christmas.png'
    }
    It 'treats leading zeroes as numeric priority' {
        Get-TestSelection @('002-Matariki.png','01-Christmas.png') | Should -Be '01-Christmas.png'
    }
    It 'uses lockscreen.png when no numbered image exists' {
        Get-TestSelection @('Christmas.png','lockscreen.png') | Should -Be 'lockscreen.png'
    }
    It 'ignores unnumbered images without a fallback' {
        Get-TestSelection @('Christmas.png','holiday.jpg') | Should -BeNullOrEmpty
    }
}