param(
    [string]$Log = 'E:\Games\Crimson Desert\bin64\dx12bridge.d3d12.log',
    [string]$Out = 'C:\Users\Filip\Git\RX-VEGA-CRIMSON-DESERT-FIX\docs\vega-faults.csv'
)

$rows = @{}
Select-String -LiteralPath $Log -Pattern 'spirvtriage:\s+([0-9a-f]{16})\s+(\S+)\s+FAULT\s+fanout=(\d+)\s+on\s+(\S+)\s+->\s+(.*?)\s+->\s+STILL (?:FAULT|RISK) at (\d+)' -AllMatches |
    ForEach-Object {
        $m = $_.Matches[0]
        $hash = $m.Groups[1].Value
        if (-not $rows.ContainsKey($hash)) {
            $rows[$hash] = [pscustomobject]@{
                Hash        = $hash
                Stage       = $m.Groups[2].Value
                Fanout      = [int]$m.Groups[3].Value
                Cause       = $m.Groups[4].Value
                Route       = $m.Groups[5].Value
                FaultLine   = $m.Groups[6].Value
                DumpPresent = Test-Path (Join-Path 'E:\Games\Crimson Desert\bin64\shader-dump' ($hash + '.spv'))
            }
        }
    }

$list = $rows.Values | Sort-Object Fanout -Descending
$list | Export-Csv -LiteralPath $Out -NoTypeInformation -Encoding UTF8
Write-Output ("unique shaders still in fault band: " + $list.Count)
$list | Select-Object Hash,Stage,Fanout,Cause,FaultLine,DumpPresent | Format-Table -AutoSize
