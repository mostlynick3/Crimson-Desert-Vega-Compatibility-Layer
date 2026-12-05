param([string]$Exe = 'C:\Users\Filip\Git\Crimson-Desert-Vega-Compat\backups\CrimsonDesert.exe.original')

$b = [System.IO.File]::ReadAllBytes($Exe)
function U16($o){ [BitConverter]::ToUInt16($b,$o) }
function U32($o){ [BitConverter]::ToUInt32($b,$o) }
function U64($o){ [BitConverter]::ToUInt64($b,$o) }
$pe = U32 0x3C
$nsec = U16 ($pe+6)
$sizeOpt = U16 ($pe+20)
$opt = $pe+24
$imageBase = U64 ($opt+24)
$sec = $opt + $sizeOpt
$importRva = U32 ($opt+120)

function MapRva($r){
  for($i=0;$i -lt $nsec;$i++){
    $s=$sec+$i*40
    $vs=U32 ($s+8); $vr=U32 ($s+12); $raw=U32 ($s+20)
    if($r -ge $vr -and $r -lt ($vr+$vs)){ return [int]($raw+($r-$vr)) }
  }
  return -1
}

Write-Output ("imageBase=0x{0:X} sections={1} importRva=0x{2:X}" -f $imageBase,$nsec,$importRva)
$targets = @{}
$p = MapRva $importRva
while($p -gt 0 -and (U32 $p) -ne 0 -and (U32 ($p+16)) -ne 0){
  $nameOff = MapRva (U32 ($p+12))
  $dll = ''
  if($nameOff -gt 0){ $j=$nameOff; while($b[$j] -ne 0){ $dll += [char]$b[$j]; $j++ } }
  if($dll -match 'user32'){
    $oft = MapRva (U32 $p)
    $ft  = MapRva (U32 ($p+16))
    $idx = 0
    while($oft -gt 0 -and (U64 ($oft+$idx*8)) -ne 0){
      $v = U64 ($oft+$idx*8)
      if(($v -band 0x8000000000000000) -eq 0){
        $no = MapRva ([int]($v -band 0xFFFFFFFF))
        if($no -gt 0){
          $nm=''; $k=$no+2
          while($k -lt $b.Length -and $b[$k] -ne 0){ $nm += [char]$b[$k]; $k++ }
          if($nm -in @('MessageBoxW','MessageBoxA','MessageBoxTimeoutW','MessageBoxTimeoutA')){
            $iatVa = $imageBase + (U32 ($p+16)) + $idx*8
            $targets[$nm] = $iatVa
            Write-Output ("{0} IAT VA=0x{1:X} index={2}" -f $nm,$iatVa,$idx)
          }
        }
      }
      $idx++
    }
  }
  $p += 20
}

foreach($nm in $targets.Keys){
  $iatVa=[uint64]$targets[$nm]
  $found=@()
  for($i=0;$i -lt $nsec;$i++){
    $s=$sec+$i*40
    $vs=U32 ($s+8); $vr=U32 ($s+12); $rawsz=U32 ($s+16); $raw=U32 ($s+20)
    $name=[Text.Encoding]::ASCII.GetString($b,$s,8).Trim([char]0)
    $flags = U32 ($s+36)
    if(($flags -band 0x20000000) -eq 0){ continue }
    $start=[int]$raw; $end=[int]($raw+$rawsz)
    for($o=$start;$o -lt ($end-6);$o++){
      if($b[$o] -eq 0xFF -and $b[$o+1] -eq 0x15){
        $rel=[BitConverter]::ToInt32($b,$o+2)
        $instrVa=$imageBase+$vr+($o-$raw)
        $tgt=[uint64]([int64]$instrVa + 6 + $rel)
        if($tgt -eq $iatVa){ $found += [pscustomobject]@{FileOff=('0x{0:X}' -f $o);VA=('0x{0:X}' -f $instrVa);Bytes=(($b[$o..($o+5)] | ForEach-Object {$_.ToString('X2')}) -join ' ')} }
      }
    }
  }
  Write-Output ("--- {0}: {1} call site(s) ---" -f $nm,$found.Count)
  $found | Format-Table -AutoSize
}
