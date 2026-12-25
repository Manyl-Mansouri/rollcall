# Runs on the PC through ssh. Same output as mac.sh. Installs nothing.
$ErrorActionPreference='SilentlyContinue'; $ProgressPreference='SilentlyContinue'
$inv=[Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture=$inv
$out=New-Object IO.StreamWriter([Console]::OpenStandardOutput(),(New-Object Text.UTF8Encoding($false)))
$n=[Environment]::ProcessorCount; $name=((Get-CimInstance Win32_Processor).Name -replace '\s+\d+-Core Processor','').Trim()
$epoch=[datetime]'1970-01-01'; $prev=@{}; $at=[Diagnostics.Stopwatch]::StartNew(); $last=0
# Windows does not end this script when the connection drops, so watch the ssh session it belongs to.
$id=$PID; $ssh=$null
while($id -and !$ssh){ $w=Get-CimInstance Win32_Process -Filter "ProcessId=$id"; if($w.Name -eq 'sshd.exe'){$ssh=[Diagnostics.Process]::GetProcessById($id); [void]$ssh.Handle}; $id=$w.ParentProcessId }
if(!$ssh){exit}
$wait=1
while($true){
  if($ssh.HasExited){exit}
  $b=New-Object Text.StringBuilder
  function add { [void]$b.Append(($args -join "`t")+"`n") }
  $os=Get-CimInstance Win32_OperatingSystem
  $total=[int64]$os.TotalVisibleMemorySize*1024
  add info $name $total
  add boot ([int64]($os.LastBootUpTime.ToUniversalTime()-$epoch).TotalSeconds)
  add cpu (Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'").PercentProcessorTime
  add mem ($total-[int64]$os.FreePhysicalMemory*1024) $total
  $g="$(nvidia-smi --query-gpu=utilization.gpu,temperature.gpu,memory.used,memory.total --format=csv,noheader,nounits | Select-Object -First 1)" -split ',\s*'
  if($g.Count -eq 4){ add gpu $g[0] $g[1] ([int64]$g[2]*1MB) ([int64]$g[3]*1MB) }
  Get-CimInstance Win32_LogicalDisk -Filter DriveType=3 | ForEach-Object { add disk ('Disk '+$_.DeviceID.Trim(':')) ($_.Size-$_.FreeSpace) $_.Size }
  $i=0;$o=0
  [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object { $_.OperationalStatus -eq 'Up' -and $_.GetIPProperties().GatewayAddresses.Count } | ForEach-Object { $s=$_.GetIPStatistics(); $i+=$s.BytesReceived; $o+=$s.BytesSent }
  add net $i $o
  $now=$at.Elapsed.TotalSeconds; $cur=@{}; $rows=@{}
  foreach($p in [Diagnostics.Process]::GetProcesses()){
    if($p.Id -eq 0){continue}
    $c=0; try{$c=$p.TotalProcessorTime.TotalSeconds}catch{}
    $cur[$p.Id]=$c; $d=$c; if($prev.ContainsKey($p.Id)){$d=[Math]::Max(0,$c-$prev[$p.Id])}
    $r=$rows[$p.ProcessName]; if(!$r){$r=[pscustomobject]@{N=$p.ProcessName;C=0.0;M=[int64]0}; $rows[$p.ProcessName]=$r}
    $r.C+=100*$d/($now-$last)/$n; $r.M+=$p.WorkingSet64; $p.Dispose()
  }
  if($prev.Count){ @($rows.Values | Sort-Object C -Descending | Select-Object -First 4)+@($rows.Values | Sort-Object M -Descending | Select-Object -First 4) | Sort-Object N -Unique | ForEach-Object { add proc $_.N $_.C.ToString('0.00',$inv) $_.M } }
  $prev=$cur; $last=$now
  add end
  try{ $out.Write($b.ToString()); $out.Flush() }catch{ exit }
  Start-Sleep $wait; $wait=10
}
