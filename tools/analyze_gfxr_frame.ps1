# analyze_gfxr_frame.ps1 - summarise one frame of a gfxrecon JSONL conversion.
#
# gfxrecon-convert --format jsonl writes one JSON object per recorded Vulkan call
# per line (~10k lines per steady-state frame), so this prints the frame's shape
# instead: function census, vkCmdBeginRendering targets, bound pipelines with
# bind counts, draw/dispatch counts, and copy/blit/write activity.
#
# Usage:
#   powershell -File tools\analyze_gfxr_frame.ps1 -File <frame.jsonl> [-Top 40]

param(
    [Parameter(Mandatory = $true)][string]$File,
    [int]$Top = 40
)

$ErrorActionPreference = 'Stop'

$census = @{}
$rend   = New-Object System.Collections.Generic.List[string]
$pipes  = @{}
$draws  = New-Object System.Collections.Generic.List[string]
$copies = @{}
$threads = @{}

$n = 0
foreach ($line in [System.IO.File]::ReadLines($File)) {
    if (-not $line.StartsWith('{')) { continue }
    $n++
    $j = $line | ConvertFrom-Json
    $fn = $j.function.name
    if (-not $fn) { continue }
    if ($census.ContainsKey($fn)) { $census[$fn]++ } else { $census[$fn] = 1 }
    $th = [string]$j.function.thread
    if ($threads.ContainsKey($th)) { $threads[$th]++ } else { $threads[$th] = 1 }
    $a = $j.function.args

    switch -Regex ($fn) {
        '^vkCmdBeginRendering$' {
            $ri = $a.pRenderingInfo
            $ca = ($ri.pColorAttachments | ForEach-Object {
                $c = $_.clearValue.color
                "view=$($_.imageView) load=$($_.loadOp) store=$($_.storeOp) clear=$($c)"
            }) -join ' ; '
            $da = $ri.pDepthAttachment
            $depth = if ($da) { "depth: view=$($da.imageView) load=$($da.loadOp) clear=$($da.clearValue.depthStencil)" } else { 'depth: none' }
            $rend.Add(("{0}x{1} layers={2} colors={3} [{4}] {5}" -f $ri.renderArea.extent.width, $ri.renderArea.extent.height, $ri.layerCount, $ri.colorAttachmentCount, $ca, $depth))
        }
        '^vkCmdBindPipeline$' {
            $key = "$($a.pipelineBindPoint) pipeline=$($a.pipeline)"
            if ($pipes.ContainsKey($key)) { $pipes[$key]++ } else { $pipes[$key] = 1 }
        }
        '^vkCmd(Draw|DrawIndexed|DrawIndirect|DrawIndexedIndirect|DrawIndirectCount|DrawIndexedIndirectCount|Dispatch|DispatchIndirect)$' {
            $nums = ($a.PSObject.Properties | Where-Object { $_.Value -is [int] -or $_.Value -is [long] } | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join ' '
            $draws.Add("$fn $nums")
        }
        '^vk(CmdCopy|CmdBlit)' { if ($copies.ContainsKey($fn)) { $copies[$fn]++ } else { $copies[$fn] = 1 } }
    }
}

"lines: $n"
"===== function census (top $Top) ====="
$census.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First $Top | ForEach-Object { "{0,8}  {1}" -f $_.Value, $_.Name }

"===== recording threads ====="
$threads.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { "thread {0}: {1} calls" -f $_.Name, $_.Value }

"===== vkCmdBeginRendering grouped by target shape ====="
$rend | Group-Object | Sort-Object Count -Descending | Select-Object -First 30 | ForEach-Object { "{0,4}x  {1}" -f $_.Count, $_.Name }

"===== bound pipelines ====="
$pipes.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 30 | ForEach-Object { "{0,6}  {1}" -f $_.Value, $_.Key }

"===== draws/dispatches grouped ====="
$draws | ForEach-Object { (($_ -split ' ')[0]) + ' ' + ((($_ -split ' ')[1..2] | Where-Object { $_ -match 'Count=|groupCountX' }) -join ' ') } | Group-Object | Sort-Object Count -Descending | Select-Object -First 30 | ForEach-Object { "{0,6}  {1}" -f $_.Count, $_.Name }

"===== copy/blit ====="
$copies.GetEnumerator() | ForEach-Object { "{0}  {1}" -f $_.Value, $_.Name }
