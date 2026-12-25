# Runs on a remote Mac through ssh. Prints one tab-separated block every few seconds.
# Installs nothing; it ends by itself when the connection closes.
export LC_ALL=C
trap 'exit 0' PIPE HUP TERM
ncpu=$(sysctl -n hw.ncpu); total=$(sysctl -n hw.memsize); page=$(sysctl -n hw.pagesize)
wait=1
while :; do
  cpu=$(iostat -n 0 -w $wait -c 2 | awk 'END{print $1+$2}')
  wait=10
  {
    printf 'info\t%s\t%s\n' "$(sysctl -n machdep.cpu.brand_string)" "$total"
    printf 'boot\t%s\n' "$(sysctl -n kern.boottime | sed 's/^{ sec = \([0-9]*\).*/\1/')"
    printf 'cpu\t%s\n' "$cpu"
    vm_stat | awk -v p=$page -v t=$total -F: '{gsub(/[ .]/,"",$2); v[$1]=$2}
      END{printf "mem\t%.0f\t%.0f\n",(v["Anonymous pages"]-v["Pages purgeable"]+v["Pages wired down"]+v["Pages occupied by compressor"])*p,t}'
    sysctl -n vm.swapusage | awk '{gsub("M","",$6); printf "swap\t%.0f\n",$6*1048576}'
    printf 'pressure\t%s\n' "$(sysctl -n kern.memorystatus_vm_pressure_level)"
    ioreg -r -d 1 -w 0 -c IOAccelerator | sed -n 's/.*"Device Utilization %"=\([0-9]*\).*/gpu	\1/p' | head -1
    df -k /System/Volumes/Data | awk 'END{printf "disk\tDisk\t%.0f\t%.0f\n",($2-$4)*1024,$2*1024}'
    netstat -ibn | awk '$1~/^en[0-9]+$/ && $3~/^<Link/ {i+=$(NF-4); o+=$(NF-1)} END{printf "net\t%.0f\t%.0f\n",i,o}'
    ps -Aceo pcpu=,rss=,comm= | awk -v n=$ncpu '{c=$1; r=$2; $1="";$2=""; sub(/^ +/,""); sub(/ Helper.*/,""); C[$0]+=c; R[$0]+=r}
      END{for(k in C) printf "proc\t%s\t%.2f\t%.0f\n",k,C[k]/n,R[k]*1024}' | {
        all=$(cat); { echo "$all" | sort -t'	' -k3,3nr | head -4; echo "$all" | sort -t'	' -k4,4nr | head -4; } | sort -u; }
    echo end
  } || exit 0
done
