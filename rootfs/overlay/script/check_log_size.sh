#!/bin/sh
# step2: same job as the vendor version, but no console line every check, no cache drop, checks every 2 min.
maxLogSize=10485760 #10M
logFile=/tmp/userspace.log
test -e /tmp/ttyLog && logFile=/tmp/ttyLog
while true
do
	logSize=`stat -c "%s" $logFile`
	if [ $logSize -gt $maxLogSize ]; then
		tail -n 2000 $logFile > /tmp/.last.log
		cat /tmp/.last.log > $logFile
		rm -f /tmp/.last.log
	fi
	sleep 120
done
