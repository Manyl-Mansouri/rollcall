# Runs on a Linux machine through ssh. Same output as mac.sh. Installs nothing.
# Needs only sh, awk, ls, df and sleep, so it also works with BusyBox. Ends when the connection closes.
export LC_ALL=C
page=$(getconf PAGESIZE 2>/dev/null || awk '/KernelPageSize/{print $2*1024; exit}' /proc/self/smaps 2>/dev/null)
chip=$(awk -F': *' '/^model name/{print $2; exit}' /proc/cpuinfo)
[ -n "$chip" ] || chip=$(tr -d '\0' 2>/dev/null </proc/device-tree/model)
[ -n "$chip" ] || chip=$(lscpu 2>/dev/null | awk -F': *' '/^Model name/ && $2!="-"{print $2; exit}')
[ -n "$chip" ] || chip="Linux $(uname -m)"
smi=$(command -v nvidia-smi 2>/dev/null)
amd=$(ls /sys/class/drm/card*/device/gpu_busy_percent 2>/dev/null | head -1)
exec awk -v page="${page:-4096}" -v chip="$chip" -v smi="$smi" -v amd="$amd" '
function first(file,  l) { l=""; getline l < file; close(file); return l }
function disks(  cmd,l,f,n,name,seen,count) {
  cmd="df -kP 2>/dev/null"; count=0
  while ((cmd | getline l) > 0) {
    n=split(l,f," "); if (n<6 || f[2]+0<=0) continue
    if (f[6]!="/" && (f[1] !~ /^\/dev\// || f[1] ~ /loop/ || f[6] ~ /^\/(boot|snap|etc|var\/lib\/docker)/ || f[1] in seen)) continue
    seen[f[1]]=1; name="Disk"
    if (f[6]!="/") { name=f[6]; sub(/.*\//,"",name) }
    if (++count<=6) printf "disk\t%s\t%.0f\t%.0f\n", name, (f[2]-f[4])*1024, f[2]*1024
  }
  close(cmd)
}
function net(  l,f,i,name,inb,outb) {
  inb=0; outb=0
  while ((getline l < "/proc/net/dev") > 0) {
    if (!(i=index(l,":"))) continue
    name=substr(l,1,i-1); gsub(/ /,"",name)
    if (name ~ /^(lo|docker|veth|br-|virbr|tun|tap|wg|tailscale|cni|flannel|cali|bond|dummy)/) continue
    split(substr(l,i+1),f," "); inb+=f[1]; outb+=f[9]
  }
  close("/proc/net/dev"); printf "net\t%.0f\t%.0f\n", inb, outb
}
function procs(span,  l,f,a,b,pid,name,t,C,R,k,cur,used,n,best,m) {
  while (("ls /proc" | getline pid) > 0) {
    if (pid !~ /^[0-9]+$/) continue
    l=first("/proc/" pid "/stat"); a=index(l,"("); if (!a) continue
    b=length(l); while (b>a && substr(l,b,1)!=")") b--
    name=substr(l,a+1,b-a-1); gsub(/\t/," ",name); split(substr(l,b+2),f," ")
    t=f[12]+f[13]; cur[pid]=t
    if (span>0) { used=(pid in before) ? t-before[pid] : t; if (used>0) C[name]+=100*used/span }
    R[name]+=f[22]*page
  }
  close("ls /proc")
  for (k in before) delete before[k]
  for (k in cur) before[k]=cur[k]
  if (span<=0) return
  for (m=0;m<2;m++) for (n=0;n<4;n++) {
    best=""; for (k in R) if (!(k in got) && (best=="" || (m ? R[k]>R[best] : C[k]+0>C[best]+0))) best=k
    if (best=="") break
    got[best]=1; printf "proc\t%s\t%.2f\t%.0f\n", best, (C[best]>100?100:C[best]), R[best]
  }
  for (k in got) delete got[k]
}
BEGIN {
  wait=1
  for (;;) {
    while ((getline l < "/proc/meminfo") > 0) { split(l,f," "); M[f[1]]=f[2]*1024 }
    close("/proc/meminfo")
    while ((getline l < "/proc/stat") > 0) {
      split(l,f," ")
      if (f[1]=="cpu") { all=f[2]+f[3]+f[4]+f[5]+f[6]+f[7]+f[8]+f[9]; idle=f[5]+f[6] }
      if (f[1]=="btime") boot=f[2]
    }
    close("/proc/stat")
    free=("MemAvailable:" in M) ? M["MemAvailable:"] : M["MemFree:"]+M["Buffers:"]+M["Cached:"]
    span=seen ? all-oldall : 0
    printf "info\t%s\t%.0f\nboot\t%s\n", chip, M["MemTotal:"], boot
    if (seen) printf "cpu\t%.1f\n", (span>0 ? 100*(1-(idle-oldidle)/span) : 0)
    printf "mem\t%.0f\t%.0f\nswap\t%.0f\n", M["MemTotal:"]-free, M["MemTotal:"], M["SwapTotal:"]-M["SwapFree:"]
    if (smi!="") {
      g=""; cmd=smi " --query-gpu=utilization.gpu,temperature.gpu,memory.used,memory.total --format=csv,noheader,nounits 2>/dev/null"
      cmd | getline g; close(cmd)
      if (split(g,f,/, */)==4) printf "gpu\t%s\t%s\t%.0f\t%.0f\n", f[1], f[2], f[3]*1048576, f[4]*1048576
    } else if (amd!="") { g=first(amd); if (g!="") printf "gpu\t%s\n", g }
    disks(); net(); procs(span)
    if (seen) print "end"; else print "skip"
    fflush()
    oldall=all; oldidle=idle; seen=1
    if (system("sleep " wait)) exit
    wait=10
  }
}'
